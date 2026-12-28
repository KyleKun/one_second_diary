import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_android_volume_keydown/flutter_android_volume_keydown.dart';
import 'package:get/get.dart';
import 'package:native_device_orientation/native_device_orientation.dart';

import '../../controllers/recording_settings_controller.dart';
import '../../routes/app_pages.dart';
import '../../utils/camera_permission.dart';
import '../../utils/constants.dart';
import '../../utils/custom_dialog.dart';
import '../../utils/platform_utils.dart';
import '../../utils/shared_preferences_util.dart';
import '../../utils/theme.dart';
import '../../utils/utils.dart';

// TODO(KyleKun): refactor this in the future ffs lol
class RecordingPage extends StatefulWidget {
  @override
  _RecordingPageState createState() => _RecordingPageState();
}

class _RecordingPageState extends State<RecordingPage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final logTag = '[CAMERA] - ';
  late CameraController _cameraController;
  // _cameraController is only assigned once permissions are granted and a
  // camera is picked; everything that can run before that (build, lifecycle
  // changes such as the permission prompt pausing the app, the volume-button
  // shortcut, dispose) checks this first instead of touching the late field.
  bool _controllerCreated = false;
  late List<CameraDescription> _availableCameras;
  late CameraDescription _frontCamera;
  late CameraDescription _backCamera;
  late StreamSubscription<HardwareButton>? volumeButtonStream;

  final RecordingSettingsController _recordingSettingsController = Get.find();

  late bool _isRecording;
  late int _recordingSeconds;

  Timer? _timer;
  int _timerSeconds = 3;
  late bool _isTimerEnable;

  // Zoom properties
  double _minAvailableZoom = 1.0;
  double _maxAvailableZoom = 1.0;
  double _currentScale = 1.0;
  double _baseScale = 1.0;
  // Counting pointers (number of user fingers on screen)
  int _pointers = 0;
  int previewQuarterTurns = 0;
  String elapsedSeconds = '00';

  // Create a Stopwatch to track elapsed recording time
  Stopwatch stopwatch = Stopwatch();

  // Updates the elapsed time and stops the recording when the time is up
  StreamSubscription<void>? _recordingTicker;

  DeviceOrientation currentOrientation = DeviceOrientation.portraitUp;
  bool lockOrientation = false;
  DateTime timeOfLastChange = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

    // iOS gives no supported way to intercept the volume buttons, so the
    // shortcut is Android only.
    if (PlatformUtils.isAndroid) {
      volumeButtonStream = FlutterAndroidVolumeKeydown.stream.listen((event) {
        if (event == HardwareButton.volume_down ||
            event == HardwareButton.volume_up) {
          if (!_isRecording) {
            volumeButtonStream?.cancel();
            setState(() => _isRecording = true);
            startVideoRecording();
          }
        }
      });
    }

    _isRecording = false;

    _isTimerEnable = _recordingSettingsController.isTimerEnable.value;
    _recordingSeconds = _recordingSettingsController.recordingSeconds.value;

    _getAvailableCameras();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    volumeButtonStream?.cancel();
    stopwatch.stop();
    stopwatch.reset();
    _timer?.cancel();
    _recordingTicker?.cancel();
    if (_controllerCreated) _cameraController.dispose();
    super.dispose();
  }

  /// Start countdown timer if it is actived
  void startTimer() {
    const oneSec = Duration(seconds: 1);
    _timer = Timer.periodic(oneSec, (Timer timer) {
      if (_timerSeconds == 0) {
        setState(() {
          // Remove  countdown from screen
          _isTimerEnable = false;
          timer.cancel();
        });
        Future.delayed(const Duration(milliseconds: 500), () {
          startVideoRecording();
        });
      } else {
        setState(() {
          _timerSeconds--;
        });
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controllerCreated || !_cameraController.value.isInitialized) {
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _cameraController.dispose();
    } else if (state == AppLifecycleState.resumed) {
      if (_cameraController.value.isInitialized) {
        _handleCameraLens(desc: _cameraController.description, toggle: false);
      }
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _baseScale = _currentScale;
  }

  Future<void> _handleScaleUpdate(ScaleUpdateDetails details) async {
    // When there are not exactly two fingers on screen don't scale
    if (_pointers != 2) {
      return;
    }

    _currentScale = (_baseScale * details.scale).clamp(
      _minAvailableZoom,
      _maxAvailableZoom,
    );

    await _cameraController.setZoomLevel(_currentScale);
  }

  void onViewFinderTap(TapDownDetails details, BoxConstraints constraints) {
    final offset = Offset(
      details.localPosition.dx / constraints.maxWidth,
      details.localPosition.dy / constraints.maxHeight,
    );
    final _overlayEntry = OverlayEntry(
      builder: (context) {
        return Positioned(
          left: details.globalPosition.dx,
          top: details.globalPosition.dy,
          child: const Material(
            color: Colors.transparent,
            child: Icon(Icons.brightness_7_rounded),
          ),
        );
      },
    );
    Overlay.of(context).insert(_overlayEntry);
    Future.delayed(const Duration(seconds: 1), _overlayEntry.remove);

    _cameraController.setExposurePoint(offset);
    _cameraController.setFocusPoint(offset);
  }

  Future<void> _getAvailableCameras() async {
    WidgetsFlutterBinding.ensureInitialized();
    // The record buttons already check this before opening the page; this
    // covers every other way in (e.g. "retake" from the save page) and
    // permissions revoked while the app was in the background.
    if (!await CameraPermission.ensureGranted()) {
      if (mounted) Get.back();
      return;
    }
    final recordWithFrontCamera =
        SharedPrefsUtil.getBool('recordWithFrontCamera') ?? false;
    _availableCameras = await availableCameras();
    _frontCamera = _availableCameras.firstWhere(
      (description) => description.lensDirection == CameraLensDirection.front,
    );
    _backCamera = _availableCameras.firstWhere(
      (description) => description.lensDirection == CameraLensDirection.back,
    );
    _initCamera(recordWithFrontCamera ? _frontCamera : _backCamera);
  }

  Future<void> _initCamera(CameraDescription description) async {
    const ResolutionPreset _resolution = ResolutionPreset.veryHigh;
    _cameraController = CameraController(
      description,
      _resolution,
      enableAudio: true,
    );
    _controllerCreated = true;
    _cameraController.addListener(() {
      if (mounted) {
        setState(() {});
      }
    });
    try {
      await _cameraController.initialize();
      await Future.wait([
        _cameraController.getMaxZoomLevel().then(
          (value) => _maxAvailableZoom = value,
        ),
        _cameraController.getMinZoomLevel().then(
          (value) => _minAvailableZoom = value,
        ),
      ]);

      await _cameraController.lockCaptureOrientation(
        DeviceOrientation.portraitUp,
      );
    } catch (e) {
      Utils.logError('${logTag}failed to initialize camera: ${e.toString()}');
      showDialog(
        barrierDismissible: false,
        context: Get.context!,
        builder: (context) => CustomDialog(
          isDoubleAction: false,
          title: 'recordingErrorTitle'.tr,
          content: 'tryAgainMsg'.tr,
          actionText: 'Ok',
          actionColor: Colors.red,
          sendLogs: true,
          action: () => Get.back(),
        ),
      );
    }
  }

  void _handleCameraLens({var desc, required bool toggle}) async {
    final lensDirection = desc.lensDirection;

    await _cameraController.dispose();

    if (toggle) {
      CameraDescription newDescription;
      if (lensDirection == CameraLensDirection.front) {
        newDescription = _backCamera;
        SharedPrefsUtil.putBool('recordWithFrontCamera', false);
        Utils.logInfo('${logTag}Changed to back camera');
      } else {
        newDescription = _frontCamera;
        SharedPrefsUtil.putBool('recordWithFrontCamera', true);
        Utils.logInfo('${logTag}Changed to front camera');
      }
      _initCamera(newDescription);
    } else {
      if (desc != null) {
        _initCamera(desc);
      } else {
        Utils.logWarning('${logTag}Asked camera not available');
      }
    }
  }

  void _enableTimer() {
    setState(() {
      _isTimerEnable = true;
    });

    /// Save on SharedPrefs
    _recordingSettingsController.enableTimer();
  }

  void _disableTimer() {
    setState(() {
      _isTimerEnable = false;
    });

    /// Save on SharedPrefs
    _recordingSettingsController.disableTimer();
  }

  void _openRecordingSettings(quarterTurns) {
    final bool isDark = ThemeService().isDarkTheme();
    final Color textColor = isDark ? Colors.white : AppColors.dark;
    final Color mutedTextColor = isDark ? Colors.white60 : Colors.black54;
    final Color sectionColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.04);

    showDialog(
      context: context,
      builder: (context) => RotatedBox(
        quarterTurns: quarterTurns,
        child: Dialog(
          backgroundColor: isDark ? AppColors.dark : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  /// Header
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.mainColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.tune_rounded,
                          color: AppColors.mainColor,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'recordingSettings'.tr,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  /// Clip length
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    decoration: BoxDecoration(
                      color: sectionColor,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Obx(() {
                      final int seconds =
                          _recordingSettingsController.recordingSeconds.value;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.hourglass_bottom_rounded,
                                size: 20,
                                color: mutedTextColor,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'clipLength'.tr,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: textColor,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.mainColor,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${seconds}s',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 6,
                              activeTrackColor: AppColors.mainColor,
                              inactiveTrackColor: AppColors.mainColor
                                  .withValues(alpha: 0.18),
                              thumbColor: AppColors.mainColor,
                              overlayColor: AppColors.mainColor.withValues(
                                alpha: 0.12,
                              ),
                              activeTickMarkColor: Colors.white.withValues(
                                alpha: 0.6,
                              ),
                              inactiveTickMarkColor: AppColors.mainColor
                                  .withValues(alpha: 0.4),
                              showValueIndicator: ShowValueIndicator.never,
                            ),
                            child: Slider(
                              value: seconds.toDouble(),
                              min: 2,
                              max: 10,
                              divisions: 8,
                              onChanged: (double value) {
                                if (value.round() != seconds) {
                                  HapticFeedback.selectionClick();
                                }
                                _recordingSeconds = value.round();

                                /// Save on SharedPrefs
                                _recordingSettingsController
                                    .setRecordingSeconds(value.round());
                              },
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '2s',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: mutedTextColor,
                                  ),
                                ),
                                Text(
                                  '10s',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: mutedTextColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    }),
                  ),
                  const SizedBox(height: 12),

                  /// Countdown timer
                  Material(
                    color: sectionColor,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () =>
                          _recordingSettingsController.isTimerEnable.value
                          ? _disableTimer()
                          : _enableTimer(),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                        child: Row(
                          children: [
                            Icon(
                              Icons.timer_outlined,
                              size: 20,
                              color: mutedTextColor,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'countdown'.tr,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: textColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'countdownHint'.tr,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: mutedTextColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Obx(
                              () => Switch(
                                value: _recordingSettingsController
                                    .isTimerEnable
                                    .value,
                                thumbColor: WidgetStateProperty.resolveWith(
                                  (states) =>
                                      states.contains(WidgetState.selected)
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.white70
                                            : Colors.black45),
                                ),
                                trackColor: WidgetStateProperty.resolveWith(
                                  (states) =>
                                      states.contains(WidgetState.selected)
                                      ? AppColors.mainColor
                                      : sectionColor,
                                ),
                                trackOutlineColor:
                                    WidgetStateProperty.resolveWith(
                                      (states) =>
                                          states.contains(WidgetState.selected)
                                          ? Colors.transparent
                                          : (isDark
                                                ? Colors.white30
                                                : Colors.black26),
                                    ),
                                onChanged: (value) =>
                                    value ? _enableTimer() : _disableTimer(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  /// Done
                  SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.mainColor,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => Get.back(),
                      child: Text(
                        'done'.tr,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).then((_) {
      // Refresh the remaining-time label with the new clip length, however
      // the dialog was closed (Done, back button or tapping outside).
      if (mounted) setState(() {});
    });
  }

  Future<void> startVideoRecording() async {
    Utils.logInfo('${logTag}Started recording video');
    if (!_controllerCreated || !_cameraController.value.isInitialized) {
      Utils.logWarning('${logTag}Controller is not initialized');
      return null;
    }

    if (_cameraController.value.isRecordingVideo) {
      return null;
    }

    try {
      setState(() {
        previewQuarterTurns = getQuarterTurns();
      });
      await _cameraController.lockCaptureOrientation(currentOrientation);

      /// Start video recording with max duration
      final int milliseconds = _recordingSeconds * 1000;

      Utils.logInfo('${logTag}Started recording video with $milliseconds ms');

      stopwatch.start();

      await _cameraController.startVideoRecording();

      const tick = Duration(milliseconds: 200);
      _recordingTicker = Stream<void>.periodic(tick).listen((_) async {
        if (mounted)
          setState(() {
            elapsedSeconds =
                stopwatch.elapsed.inMilliseconds >= milliseconds &&
                    milliseconds < 10000
                ? '0${milliseconds ~/ 1000}'
                : stopwatch.elapsed.inMilliseconds >= 10000
                ? '10'
                : '0${stopwatch.elapsed.inSeconds}';
          });
        if (stopwatch.elapsed.inMilliseconds >= milliseconds + 1000) {
          // Stop only once: a second stopVideoRecording() call while the first
          // is still finalizing never completes, and swallows the start event
          // of the next recording.
          _recordingTicker?.cancel();
          final file = await _cameraController.stopVideoRecording();
          Utils.logInfo('${logTag}Video recorded to ${file.path}');
          setState(() {
            _isRecording = false;
          });
          stopwatch.stop();
          stopwatch.reset();

          Get.offNamed(
            Routes.SAVE_VIDEO,
            arguments: {
              'videoPath': file.path,
              'isFromRecordingPage': true,
              'currentDate': DateTime.now(),
            },
          );
        }
      });
    } on CameraException catch (e) {
      Utils.logError('$logTag${e.toString()}');
      stopwatch.stop();
      stopwatch.reset();
      setState(() {
        _isRecording = false;
      });
      showDialog(
        barrierDismissible: false,
        context: Get.context!,
        builder: (context) => CustomDialog(
          isDoubleAction: false,
          title: 'recordingErrorTitle'.tr,
          content: 'tryAgainMsg'.tr,
          actionText: 'Ok',
          actionColor: Colors.red,
          sendLogs: true,
          action: () => Get.back(),
        ),
      );
      return null;
    }
  }

  BoxDecoration? _screenBorderDecoration() {
    if (_cameraController.value.isRecordingVideo) {
      return BoxDecoration(
        color: Colors.black,
        border: Border.all(
          color: Colors.red,
          style: BorderStyle.solid,
          width: 3,
        ),
      );
    } else {
      return null;
    }
  }

  Widget _addCameraScreen(BuildContext context) {
    return Container(
      decoration: _screenBorderDecoration(),
      child: Center(
        child: Listener(
          onPointerDown: (_) => _pointers++,
          onPointerUp: (_) => _pointers--,
          child: CameraPreview(
            _cameraController,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: _handleScaleStart,
                  onScaleUpdate: _handleScaleUpdate,
                  onTapDown: (details) => onViewFinderTap(details, constraints),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_controllerCreated) {
      return const Scaffold(backgroundColor: AppColors.dark);
    }
    return Scaffold(
      backgroundColor: AppColors.dark,
      body: Stack(
        children: [
          NativeDeviceOrientedWidget(
            useSensor: true,
            fallback: (BuildContext context) {
              setCurrentOrientation(DeviceOrientation.landscapeLeft);
              return cameraPreview(1, _cameraController);
            },
            portraitUp: (context) {
              setCurrentOrientation(DeviceOrientation.portraitUp);
              return cameraPreview(0, _cameraController);
            },
            portraitDown: (context) {
              setCurrentOrientation(DeviceOrientation.portraitDown);
              return cameraPreview(2, _cameraController);
            },
            landscapeLeft: (context) {
              setCurrentOrientation(DeviceOrientation.landscapeLeft);
              return cameraPreview(1, _cameraController);
            },
            landscapeRight: (context) {
              setCurrentOrientation(DeviceOrientation.landscapeRight);
              return cameraPreview(-1, _cameraController);
            },
          ),

          /// Remaining time counter
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(1.0),
              child: Text(
                !_isRecording
                    ? _recordingSeconds >= 10
                          ? '00:10'
                          : '00:0$_recordingSeconds'
                    : '00:$elapsedSeconds',
                style: const TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> setCurrentOrientation(DeviceOrientation orientation) async {
    if (_isRecording || lockOrientation) return;
    timeOfLastChange = DateTime.now();
    Future.delayed(const Duration(milliseconds: 500), () async {
      if (DateTime.now().difference(timeOfLastChange).inMilliseconds > 500) {
        if (orientation != currentOrientation) {
          setState(() {
            currentOrientation = orientation;
          });
        }
      }
    });
  }

  Widget cameraPreview(int quarterTurns, CameraController controller) {
    return SafeArea(
      child: Container(
        color: AppColors.dark,
        width: MediaQuery.of(context).size.width,
        height: MediaQuery.of(context).size.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            /// Camera preview
            Align(
              alignment: Alignment.center,
              child: RotatedBox(
                quarterTurns: previewQuarterTurns,
                child: _addCameraScreen(context),
              ),
            ),

            /// Countdown timer
            Opacity(
              opacity: _isTimerEnable ? 1.0 : 0.0,
              child: Align(
                alignment: Alignment.center,
                child: RotatedBox(
                  quarterTurns: quarterTurns,
                  child: Container(
                    height: MediaQuery.of(context).size.width * 0.35,
                    decoration: const BoxDecoration(
                      color: Colors.black26,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        /// Avoid showing 0 in countdown
                        _timerSeconds == 0 ? r'\(*v*)/' : '$_timerSeconds',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 56.0,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            /// Record button
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(30.0),
                child: ElevatedButton(
                  child: SizedBox(
                    width: MediaQuery.of(context).size.width * 0.2,
                    height: MediaQuery.of(context).size.width * 0.2,
                    child: Center(
                      child: Icon(
                        Icons.circle,
                        color: !_isRecording ? Colors.red : Colors.grey,
                        size: MediaQuery.of(context).size.width * 0.1,
                      ),
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: !_isRecording
                        ? Colors.white.withValues(alpha: 0.8)
                        : Colors.grey.withValues(alpha: 0.5),
                    elevation: 8.0,
                    shape: const CircleBorder(),
                  ),
                  onPressed: () {
                    if (!_isRecording) {
                      setState(() {
                        _isRecording = true;
                      });

                      _isTimerEnable ? startTimer() : startVideoRecording();
                    }
                  },
                ),
              ),
            ),

            /// Change camera button
            Positioned(
              right: 15.0,
              bottom: 15.0,
              child: GestureDetector(
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: !_isRecording
                        ? AppColors.green.withValues(alpha: 0.8)
                        : Colors.grey.withValues(alpha: 0.4),
                  ),
                  width: MediaQuery.of(context).size.width * 0.12,
                  height: MediaQuery.of(context).size.height * 0.12,
                  child: Icon(
                    Icons.cameraswitch,
                    color: Colors.white,
                    size: MediaQuery.of(context).size.width * 0.06,
                  ),
                ),
                onTap: () async {
                  if (!_isRecording) {
                    _handleCameraLens(
                      desc: _cameraController.description,
                      toggle: true,
                    );
                  }
                },
              ),
            ),

            /// Lock orientation button
            Positioned(
              right: MediaQuery.of(context).size.width / 5,
              bottom: 15.0,
              child: GestureDetector(
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: !_isRecording
                        ? AppColors.orange.withValues(alpha: 0.8)
                        : Colors.grey.withValues(alpha: 0.4),
                  ),
                  width: MediaQuery.of(context).size.width * 0.12,
                  height: MediaQuery.of(context).size.height * 0.12,
                  child: Icon(
                    getOrientationIcon(),
                    color: Colors.white,
                    size: MediaQuery.of(context).size.width * 0.06,
                  ),
                ),
                onTap: () async {
                  if (!_isRecording) {
                    setState(() {
                      lockOrientation = !lockOrientation;
                    });
                  }
                },
              ),
            ),

            /// Recording settings button
            Positioned(
              left: 15.0,
              bottom: 15.0,
              child: GestureDetector(
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: !_isRecording
                        ? Colors.blueGrey.withValues(alpha: 0.8)
                        : Colors.grey.withValues(alpha: 0.4),
                  ),
                  width: MediaQuery.of(context).size.width * 0.12,
                  height: MediaQuery.of(context).size.height * 0.12,
                  child: Icon(
                    Icons.settings,
                    color: Colors.white,
                    size: MediaQuery.of(context).size.width * 0.06,
                  ),
                ),
                onTap: () {
                  if (!_isRecording) _openRecordingSettings(quarterTurns);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  int getQuarterTurns() {
    switch (currentOrientation) {
      case DeviceOrientation.portraitUp:
        return 0;
      case DeviceOrientation.landscapeLeft:
        return 1;
      case DeviceOrientation.portraitDown:
        return 2;
      case DeviceOrientation.landscapeRight:
        return -1;
    }
  }

  IconData? getOrientationIcon() {
    if (!lockOrientation) return Icons.lock_open;
    switch (currentOrientation) {
      case DeviceOrientation.portraitUp:
        return Icons.screen_lock_portrait;
      case DeviceOrientation.landscapeLeft:
        return Icons.screen_lock_landscape;
      case DeviceOrientation.portraitDown:
        return Icons.screen_lock_portrait;
      case DeviceOrientation.landscapeRight:
        return Icons.screen_lock_landscape;
    }
  }
}
