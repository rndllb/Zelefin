# Changelog

All notable changes to Zelefin. iPhone, iPad, and Mac share one version number, and Android uses the same version number and build number.

## 1.0.2 (24) · 2026-11-29

### Features

- **Custom row Save confirms.** Saving a custom Home row now shows "Saved" on the Save button, and the editor stays open. Editing a field brings Save back. (iPhone, iPad, Mac, Android)
- **Android custom row editor has a Save button.** Edits are staged until you tap Save in the toolbar. Before, each change was written as you typed, with no confirmation. (Android)

### Bug fixes

- **Wrong audio track with external subtitles.** When a movie had external subtitle files, Direct Play could start on the wrong audio track, such as English instead of German. Zelefin now matches the track you picked to the file's own tracks. (iPhone, iPad, Mac)
- **Playback kept going after you left the app.** With Picture in Picture When Leaving off, playback now pauses when you leave Zelefin. With it on, playback continues in Picture in Picture as before. (iPhone, iPad)
- **Mini player on iPhone.** Swiping on the home-indicator area no longer slides the now-playing icon around. The collapsed mini player has a close button.
- **Library rows clipped on iPhone.** Library rows are sized to the screen width, so titles and posters are no longer cut off on the left and right.

## 1.0.1 (23) · 2026-11-21

### Features

- **App language.** Settings → Interface can follow the device or a language you pick, on iPhone, iPad, Mac, and Android.
- **Languages.** English, Simplified Chinese, Hindi, Spanish, Arabic (right to left), French, Brazilian Portuguese, Russian, German, Japanese, and Indonesian.
- **Avatar.** The profile photo sits larger inside the glass ring.
- **Volume gesture.** A swipe on the right side of the player changes the device volume. Brightness stays on the left.
- **Random dice.** The Random button rolls through dice faces while it picks a title.
- **Created by.** Series title pages say Created by when the server lists creators.

### Bug fixes

- **Back to the library.** On iPhone, iPad, and Mac, returning to a library cleared the grid and showed No Titles Yet. Loaded titles now stay on screen while a refresh runs.
- **Missing directors.** A director who was also in the cast dropped off Directed by.

## 1.0.0 (22)

Custom Home rows, SharePlay and Chromecast, account PIN, and a round of playback fixes. See the [1.0.0 release notes](https://github.com/rndllb/Zelefin/releases/tag/android-v1.0.0-22).
