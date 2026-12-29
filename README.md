<div align="center">

<img src=".github/assets/zelefin-icon.png" width="128" alt="Zelefin" />

# Zelefin

**A native client for Jellyfin, Emby, Evey, and Silo.**
Your server, direct play, no subscription, no in-app purchase.

[**iPhone · iPad · Mac · Apple TV**](https://testflight.apple.com/join/hHBVNKTj)  ·  [**Android**](https://zelefin.app/android)  ·  [Website](https://zelefin.app)  ·  [Changelog](CHANGELOG.md)

<br />

<img src="https://img.shields.io/badge/iOS-18+-111111?style=flat-square&logo=apple&logoColor=white" alt="iOS 18+" />
<img src="https://img.shields.io/badge/macOS-26+-111111?style=flat-square&logo=apple&logoColor=white" alt="macOS 26+" />
<img src="https://img.shields.io/badge/tvOS-18+-111111?style=flat-square&logo=apple&logoColor=white" alt="tvOS 18+" />
<img src="https://img.shields.io/badge/Android-8+-3DDC84?style=flat-square&logo=android&logoColor=111" alt="Android 8+" />
<img src="https://img.shields.io/badge/license-GPL--3.0-111111?style=flat-square" alt="GPL-3.0" />

</div>

---

## Get Zelefin

| | |
| :--- | :--- |
| **iPhone, iPad, Mac, and Apple TV** | Join the [TestFlight beta](https://testflight.apple.com/join/hHBVNKTj). One link covers all four. |
| **Android** | Download the APK for your device from [zelefin.app/android](https://zelefin.app/android). Android 8 or later. |
| **Android TV and webOS** | In development. |

---

## Your server

| | |
| :--- | :--- |
| **Jellyfin** | Sign in with a URL and password, or Quick Connect. Admin tools, SyncPlay, Live TV, and alerts through the optional [Zelefin plugin](https://github.com/rndllb/Zelefin-Plugin). |
| **Emby** | Its own API, not a Jellyfin fallback. Intro and credit skip, scrubbing previews, collections, playlists, admin tools, Live TV, and alerts through Emby's Webhooks. |
| **Evey** | Requests, Watch Together, per-profile stats, collections, playlists, sessions, and Evey's Weather, Librarian, and Switcher plugins. Encrypted alerts, even when the app is closed, with nothing to set up on the server (Evey 0.1.24 or newer). |
| **Silo** | Household profiles with PINs, new-episode and request alerts. Runs on Silo's Jellyfin-compatible API, so its address must be reachable wherever you watch. |

Addresses take LAN IPs, `.local` names, Tailscale, and reverse-proxy paths like `example.com/jellyfin`. Without a scheme Zelefin tries HTTPS first; only LAN and Tailscale addresses fall back to HTTP.

---

## What it does

**Watch**
- Direct play whenever the device can decode, transcode only when it can't. HDR, Dolby Vision, and Atmos.
- MPV by default with every audio and subtitle track in the file. ExoPlayer on Android, Apple's player and AetherEngine on Apple devices.
- Skip Recap, Intro, Credits, and Preview, each with its own auto-skip. Styled anime subtitles with your size, color, and position.
- Add missing subtitles from OpenSubtitles, SubDL, SubSource, Subvault, or a file, kept on your own device, on every server. Zelefin tries to line its timing up with the video automatically (from 1.1.0, build 28).
- Pick between versions or debrid sources per movie or episode.
- SyncPlay on Jellyfin and Watch Together on Evey, including with the official web client.

**Browse**
- Home rows you can reorder or hide, with continue watching, next up, and recently added.
- Libraries with filters, sorting, A–Z jump, and a random pick. Grouped search across movies, shows, episodes, people, genres, and studios.
- Cast and crew pages, collections, playlists, favorites, and a watchlist.
- Request missing titles through Seerr, Ombi, or Evey's own requests.
- Watch stats for every profile.

**Take it with you**
- Downloads for offline play. Zelefin opens even when the server can't be reached.
- Alerts for new titles, your requests, and (for administrators) server activity, delivered while the app is closed.
- Sessions and remote control of other devices.

**Make it yours**
- Accent colors and backgrounds, Liquid Glass or Material 3 on Android, and 11 languages: English, Simplified Chinese, Hindi, Spanish, Arabic, French, Brazilian Portuguese, Russian, German, Japanese, and Indonesian.
- Choose which tabs sit in the dock and where the app opens.
- A built-in log for troubleshooting. Passwords and tokens are never written to it.

---

## Build it

| Apple | Android |
| :--- | :--- |
| 1. Open `Apple/Zelefin.xcodeproj`<br />2. Pick a simulator, a device, **My Mac (Mac Catalyst)**, or an Apple TV<br />3. Run | 1. Open the `Android/` folder in Android Studio<br />2. Pick an emulator or a USB-debugged device<br />3. Run the `app` configuration |

MPV is too large for git. Build it once with `Apple/scripts/build-mpv.sh` before the first Apple run. `Apple/project.yml` regenerates the project with XcodeGen. More in [Apple/README.md](Apple/README.md) and [Android/README.md](Android/README.md).

```bash
cd Apple
xcodebuild test -scheme Zelefin -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

---

## Feedback

Found a problem? [Open an issue](https://github.com/rndllb/Zelefin/issues/new/choose) and fill in the template: it asks for your platform, server type, and version, which makes it much quicker to fix.

## License

Zelefin is free software under the [GNU General Public License v3.0](LICENSE). It plays video with [mpv](https://mpv.io) through an MPVKit build with AVFoundation video output on iPhone and iPad and [MPVKit](https://github.com/mpvkit/MPVKit) on the Mac (GPL-3.0; `Apple/scripts/build-mpv.sh` names the exact releases), alongside [AetherEngine](https://github.com/superuser404notfound/AetherEngine) and FFmpeg (LGPL-2.1). Skip times can come from [TheIntroDB](https://theintrodb.org).

<div align="center">

<br />

[Website](https://zelefin.app) · [Plugin](https://github.com/rndllb/Zelefin-Plugin) · [Privacy](https://zelefin.app/privacy) · [Terms](https://zelefin.app/terms) · [Support](https://zelefin.app/support)

</div>
