## Unreleased
- Fixed a second recording never starting until the app was closed and reopened

## v1.7.5 - 10/2026
- Fixed "Add photo as video" always failing for HEIC photos (e.g. photos from iPhones or received in messages); they're now converted before being turned into a video
- Videos can now be saved on devices where the preview can't play them: the page says the preview isn't available and lets you choose how many seconds to keep from the start
- Fixed daily reminders arriving at the chosen time in UTC instead of your local time, and coming back after being turned off whenever a video was saved
- The calendar no longer loads the selected day's video twice when it opens
- Fixed errors logged after saving a video for a past day, and when saving with a fully transparent date color
- Fixed movie creation failing ("Cannot map stream") when a clip was cut from a video exported by an editing app, which carries a timecode track

## v1.7.4 - 10/2026
- Fixed daily reminder notifications never arriving on Android 12 and newer since v1.7.0 (the app asked for an exact alarm it had no permission for, so nothing was scheduled); reminders are now scheduled as inexact alarms and survive reboots and app updates again

## v1.7.3 - 10/2026
- Fixed "Permission denied" when creating a movie on devices where the Movies folder still holds files from a previous install; the movie is now assembled in app storage and published through the media library, under a name the folder doesn't already use
- Fixed the progress text on the "Create" button showing in purple instead of white while a movie is being created

## v1.7.2 - 10/2026
- Fixed the "Include location" option turning itself back on for every new clip after being disabled
- Fixed the calendar jumping back to today when a day's video couldn't be played; it now shows an error for that day instead
- Fixed saving a video failing with an ffmpeg error when the clip couldn't be loaded; the app now explains the clip couldn't be loaded instead
- Movie creation now leaves out clips that can't be read instead of failing the whole movie
- Fixed movies stopping partway through when a clip had no sound (e.g. a silent gallery video saved with v1.5.2); such clips now get a silent audio track
- Logs now include the app version, device model and Android/iOS version, plus errors that were previously not recorded, to help diagnose reports

## v1.7.1 - 09/2026
- Fixed "Permission denied" error when saving videos or creating movies on some devices after updating to v1.7.0
- Fixed vertical video thumbnails overlapping each other when selecting videos for a movie
- Fixed duration buttons overflowing the screen when saving a photo as a video
- Save photo page now matches the save video page design
- Save photo page now remembers the last selected duration

## v1.7.0 - 09/2026
- Updated Flutter and dependencies
- Dropped support for Android 7.0/7.1
- Increased minimum iOS deployment target from 11.0 to 15.0 for Flutter Upgrade
- Initial iOS support (not released yet)
- Encoder is now picked from the available ffmpeg build instead of being hardcoded
- App folders are now resolved on every launch instead of being read back from preferences
- Added ability to save picture as a video
- Added portrait/vertical videos support
- Added Belarusian localization
- Added Hungarian localization
- Improved UI/UX for some pages

## v1.6.0 - 12/2023
- Added option to receive persistent notifications
- Added option to change calendar days color for colorblind users
- Added option to disable date filter in experimental file picker
- Added reverse filter order button in experimental file picker
- Added option to start recording by pressing volume buttons
- Store location metadata in video when geotagging is enabled
- Autofocus and capitalize first letter of custom locale and subtitles text fields
- Remember last recording settings (which camera was used and geotagging checkbox)
- Automatically retry geotagging when it fails for the first time
- Added Catalan localization

## v1.5.2 - 09/2023
- Added quick trim shortcuts in save video page for a more precise editing
- Added a new "lock orientation" button in the recording page
- Added a new experimental file picker with:
    - Filter support: past dates will show videos recorded on that date on the top
    - Preview support: videos can be fully watched before being selected
- Added Czech localization
- Added option to change profile in save video page
- Added option to send logs when contacting developer
- Improved video saving speed by processing only the selected part instead of the whole video
- Improved save video page by separating options in tabs
- Improved subtitles text field making it fully visible with longer texts by using a dialog
- Fixed saving video error when locale has special characters
- Fixed saving video error when color parsing fails
- Fixed calendar page resetting to current date after returning from save video page for past dates
- Fixed videoplayer showing some landscape videos rotated in preview
- Fixed videos deletion not working if files were manually moved to app folder
- Fixed movie creation that includes videos from before v1.5
- Fixed movie deletion not updating the movie list correctly

## v1.5.1 - 02/2023
- Improved movies viewer page ordering movies by most recent
- Fixed subtitles text field not recognizing some cyrillic characters
- Fixed edit button not wrapping text correctly in some languages
- Fixed saving videos for profiles with white spaces in the name
- Fixed error when saving videos due missing audio permission in some devices
- Fixed UI in save recording page not updating after a custom locale is set twice

## v1.5 - 01/2023
- New features:
    - Upload from gallery
    - Vertical video support
    - Calendar page
    - Movies viewer page
    - Profiles
    - Subtitles
    - Video trimming
    - Automatic and manual geotagging
    - Option to create a movie by time period or with selected videos
    - Scheduled notifications
    - Chinese, German, Indonesian, French and Russian localization
- Fixed issues:
    - Resolved issue where video recordings could not be saved
- Improvements:
    - Increased video recording quality to 1080p
    - Audio is now also recorded
    - Video save percentage indicator
    - Movie progress indicator
    - Routine to save logs in txt files
    - Recording page now supports portrait mode, zoom and focus controls
    - Date editing preferences are now saved
    - Added option to use native camera for in-app video recording

## v1.1 - 05/2021
- Added feature to receive daily notifications
- Added feature to record up to 10 seconds video
- Added feature to change date format and color
- Added feature to display a timer before recording
- Minor layout and performance improvements

## v1.0 - 04/2021
- First version
