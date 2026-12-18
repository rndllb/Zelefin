<div align="center">

<img src=".github/assets/zelefin-logo.png" width="140" alt="Zelefin logo" />

# Zelefin

**Native Jellyfin, Silo, and Emby for iPhone, iPad, Mac, and Android.**  
Your server. Direct play. No Plus, no subscription, no in-app purchase.  
Apple TV, Android TV, and Roku TV are coming; all three are in development now.

<img src="https://img.shields.io/badge/iOS-18+-111111?style=for-the-badge&logo=apple&logoColor=white" alt="iOS 18+" />
<img src="https://img.shields.io/badge/macOS-15+%20·%20Intel%20%26%20Apple%20silicon-111111?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 15+, Intel and Apple silicon" />
<img src="https://img.shields.io/badge/Android-8+-3DDC84?style=for-the-badge&logo=android&logoColor=111" alt="Android 8+" />
<img src="https://img.shields.io/badge/Jellyfin-ready-00A4DC?style=for-the-badge&logoColor=white" alt="Jellyfin ready" />
<img src="https://img.shields.io/badge/Silo-ready-2ad4fc?style=for-the-badge&labelColor=111111&color=2ad4fc" alt="Silo ready" />
<img src="https://img.shields.io/badge/Emby-ready-52B54B?style=for-the-badge&labelColor=111111&color=52B54B" alt="Emby ready" />

<img src="https://img.shields.io/badge/Direct%20Play-on%20device-2ad4fc?style=flat-square&labelColor=111111" alt="Direct Play" />
<img src="https://img.shields.io/badge/HDR%20%2F%20Dolby%20Vision-yes-7c5cff?style=flat-square&labelColor=111111" alt="HDR" />
<img src="https://img.shields.io/badge/Atmos-yes-ff6b4a?style=flat-square&labelColor=111111" alt="Atmos" />
<img src="https://img.shields.io/badge/SyncPlay-Jellyfin-00A4DC?style=flat-square&labelColor=111111" alt="SyncPlay" />
<img src="https://img.shields.io/badge/Seerr%20%C2%B7%20Ombi-requests-22c55e?style=flat-square&labelColor=111111" alt="Seerr and Ombi" />

[Jump](#what-you-get) · [Servers](#servers) · [Platforms](#who-gets-what) · [Run](#run-it) · [Changelog](CHANGELOG.md) · [Plugin](https://github.com/rndllb/Zelefin-Plugin) · [Site](https://zelefin.app)

</div>

---

## Servers

<table>
<tr>
<td width="33%" valign="top">

**🪼 Jellyfin** · ready

Sign in with URL, username, and password, or Quick Connect. Extra accounts live in the profile sheet. Full admin, SyncPlay, Live TV (iOS), and lock-screen alerts through the Zelefin plugin.

</td>
<td width="33%" valign="top">

**🗄️ Silo** · ready

Sign in with your Silo account to pick a household profile (PINs and Silo’s avatars included), or as `username#profile` / Quick Connect. Libraries and playback run on Silo’s Jellyfin-compatible API, so its public address must be reachable wherever you watch; sign-in warns when it only works at home. Lock-screen alerts come from a personal webhook on the profile. Jellyfin-only tools Silo doesn’t serve stay hidden.

</td>
<td width="33%" valign="top">

**🟢 Emby** · ready

Its own API, not a Jellyfin fallback. Intro and credit skip from chapter markers, BIF scrubbing previews, collections, playlists, remote control, metadata and image editing, admin tools, Live TV, and the Open Subtitles plugin. Lock-screen alerts come from Emby’s Webhooks (Emby Premiere).

</td>
</tr>
</table>

Lock-screen alerts arrive while the app is closed on all three. Jellyfin uses the optional [Zelefin plugin](https://github.com/rndllb/Zelefin-Plugin), which also carries dashboard messages and Seerr requests. Emby and Silo can’t run it, so Settings → Notifications adds a webhook to your account that posts to Zelefin’s push service; Silo’s are signed and checked.

---

## What you get

<table>
<tr>
<td width="33%" valign="top">

### 🏠 Home

Continue watching, next up, and recently added movies and shows across every library, where new episodes bring a show back to the front. Reorder or hide rows. Featured hero from Interface settings.

</td>
<td width="33%" valign="top">

### 📚 Library

Movies, shows, collections, favorites, playlists. Filter by type, genre, year, rating. Sort, randomize, A–Z jump. Library cards open instantly from the last visit, even on a slow connection. YouTube, Anime, and Recordings libraries get their own icons, and Anime libraries can pick from a set of character icons.

</td>
<td width="33%" valign="top">

### 🔎 Search

Search the signed-in server. **Discover** and request missing titles through Seerr or Ombi, with studio and network rows on Seerr and genre rows on Ombi. Titles already requested show their status, and admins approve, decline, or edit requests from the request sheet. Request pages show the title's logo from your library, or from TMDB with your own key.

</td>
</tr>
<tr>
<td width="33%" valign="top">

### 🎞️ Title

Backdrop, overview, seasons, similar, chapters, extras, special features. Play / resume with progress. Titles with several versions or debrid sources (Remux and similar) pick one per movie or per episode, from the title page or the player's More menu.

</td>
<td width="33%" valign="top">

### 👥 People

Cast and crew photos from the server. Open a person and browse their titles.

</td>
<td width="33%" valign="top">

### ⬇️ Downloads

Movies and episodes for offline play. Downloads tab with storage totals. Progress on posters and detail. Zelefin opens even when the server can't be reached, so downloads still play.

</td>
</tr>
<tr>
<td width="33%" valign="top">

### ▶️ Playback

Play, pause, skip, speed, audio, subtitles, chapters. Resume from the server. Direct play when the device can decode; transcode only when it cannot. MPV by default on both platforms, with every audio and subtitle track in the file in the menus; AetherEngine and Apple’s player on iPhone, ExoPlayer on Android. Playback pauses when you leave the app, unless Picture in Picture When Leaving is on.

</td>
<td width="33%" valign="top">

### 🎨 Picture & sound

HDR, Dolby Vision, Atmos badges when the file has them. Cinema bumpers. Skip Recap, Intro, Credits, and Preview, each with its own auto-skip. Styled anime subtitles. Subtitle size, color, and position.

</td>
<td width="33%" valign="top">

### 👯 SyncPlay

Jellyfin groups. Pause, seek, and play stay together — including with the official web client. The group waits, then everyone starts.

</td>
</tr>
<tr>
<td width="33%" valign="top">

### 📡 Sessions

See other devices, send play / playstate, send a Display Message. In-app popup while Zelefin is open.

</td>
<td width="33%" valign="top">

### 🔔 Notifications

Jellyfin: library adds, streams, users online, tasks, Seerr requests. Emby: new media, playback, recordings, sign-ins, tasks, server updates. Silo: new episodes of followed shows and request updates. Per-kind toggles and a test alert.

</td>
<td width="33%" valign="top">

### 🛠️ Admin

Jellyfin and Emby administrators: users, libraries, plugins, scheduled tasks, activity, scan, dashboard, metadata and image editing, identify. Backups and branding on Jellyfin.

</td>
</tr>
<tr>
<td width="33%" valign="top">

### ⚙️ Settings

Appearance, home rows, app language, playback languages, downloads, notifications, which tabs sit in the dock, and the page the app opens to. Theme and poster text. The accent color defaults to the sign-in screen's periwinkle and tints controls and surfaces throughout. A built-in **Log** shows what Zelefin did and what failed, to read, search, or send; passwords and tokens are never written to it.

</td>
<td width="33%" valign="top">

### 🔌 Plugins

Intro Skipper or TheIntroDB, Open Subtitles (Jellyfin and Emby), Jellyfin Enhanced, Seerr / Jellyseerr (requests work without Sonarr or Radarr too), and Ombi. Emby gets skip times straight from TheIntroDB. First-run setup can install the Zelefin companion.

</td>
<td width="33%" valign="top">

### 🎲 Extra

Randomize in the library. Show tab names on the dock (on by default on Android). Review Demo on iPhone / iPad — no server.

</td>
</tr>
</table>

---

## Who gets what

| | iPhone / iPad | Mac | Android |
| :--- | :---: | :---: | :---: |
| Jellyfin · Silo · Emby | ✅ | ✅ | ✅ |
| Home, library, search, Discover | ✅ | ✅ | ✅ |
| Downloads & resume | ✅ | ✅ | ✅ |
| Direct play · HDR · Atmos | ✅ | ✅ | ✅ |
| Subtitle looks | ✅ | ✅ | ✅ |
| SyncPlay + official web | ✅ | ✅ | ✅ |
| Sessions & messages | ✅ | ✅ | ✅ |
| Lock-screen alerts (plugin or webhooks) | ✅ | Soon | ✅ |
| Jellyfin admin | ✅ | ✅ | ✅ |
| Seerr · Ombi requests | ✅ | ✅ | ✅ |
| Version and debrid source picking | ✅ | ✅ | ✅ |
| Built-in log | ✅ | ✅ | ✅ |
| App language | ✅ | ✅ | ✅ |
| Keyboard playback controls | iPad | ✅ | — |
| Tablet sidebar layout | ✅ | — | ✅ |
| Live TV guide | ✅ | ✅ | — |
| Picture in Picture · AirPlay | ✅ | — | — |
| SharePlay | ✅ | — | — |
| Review Demo | ✅ | ✅ | — |
| Chromecast | ✅ | — | ✅ |
| MPV (default) | ✅ | ✅ | ✅ |
| ExoPlayer | — | — | ✅ |
| AetherEngine | ✅ | — | — |
| Material 3 chrome | — | — | ✅ |
| AVPlayer / VideoToolbox | ✅ | ✅ | — |

The Mac app is the iPad app built for the Mac (Mac Catalyst) and runs natively on Intel and Apple silicon (M-series) Macs with macOS 15 or later. It has a fixed sidebar like the TV app, with grids and rows sized for a Mac window. AetherEngine isn’t on the Mac until its FFmpeg ships Mac Catalyst builds, so the Mac plays with MPV or Apple’s player.

On the Mac, and on an iPad with a keyboard, the player takes keyboard controls:

| Key | Does |
| :--- | :--- |
| Space or K | Play / pause |
| ← → or J L | Skip back / forward |
| ↑ ↓ | Volume |
| M | Mute |
| C | Subtitles on / off |
| [ ] | Slower / faster |
| Z | Fill or fit |
| I | Playback info |
| S or Return | Skip intro, recap, or credits |
| N | Next episode |
| 0–9 | Jump to 0–90% |
| Esc | Close the menu, then the player |

Android UI is Material 3: edge-to-edge navigation bar, accent-tinted surfaces, settings hub. Android tablets get the iPad layout: tabs in a capsule at the top, and a liquid glass sidebar with **Edit** to reorder and hide tabs. Home and title pages run on under the sidebar, their shelves scrolling beneath it.

---

## Run it

<table>
<tr>
<td width="50%" valign="top">

### 🍎 Xcode

1. Open `Apple/Zelefin.xcodeproj`
2. Pick a simulator, a signed-in device, or **My Mac (Mac Catalyst)**
3. Run

MPV ships as a framework too large for git. Build it once with `Apple/scripts/build-mpv.sh` before the first run; it builds the iPhone, simulator, and Mac slices.

`Apple/project.yml` regenerates the project if you need XcodeGen.

[Apple notes →](Apple/README.md)

</td>
<td width="50%" valign="top">

### 🤖 Android Studio

1. Open the `Android/` folder
2. Pick an emulator or a USB-debugged device
3. Run the `app` configuration

Needs Android 8 (API 26)+.

[Android notes →](Android/README.md)

</td>
</tr>
</table>

**Needs:** iOS 18 (Liquid Glass on iOS 26), macOS 15 on an Intel or Apple silicon Mac, or Android 8+, and a Jellyfin or Emby server, or a Silo server with its Jellyfin-compatible API on, that the device can reach.

Server, Seerr, and Ombi addresses take any capitalization of `http://` or `https://`, LAN IPs and `.local` names, Tailscale addresses, and reverse-proxy paths like `example.com/jellyfin`. Typed without a scheme, they try HTTPS first; LAN and Tailscale addresses fall back to plain HTTP, public addresses never do.

```bash
cd Apple
xcodebuild test -scheme Zelefin -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

---

## Languages

Settings → Interface → App Language follows the device, or you can pick one. Menus, tabs, settings, and empty states use that language on iPhone, iPad, Mac, and Android. Library folder names, movie and show titles, and genres stay as the server sends them.

English, Simplified Chinese, Hindi, Spanish, Arabic (right to left), French, Brazilian Portuguese, Russian, German, Japanese, and Indonesian.

---

## Coming soon

📺 **Apple TV · Android TV · Roku TV** — in development now.

---

## License

Zelefin is free software under the [GNU General Public License v3.0](LICENSE). It plays video with [mpv](https://mpv.io) through an MPVKit build with AVFoundation video output on iPhone and iPad and [MPVKit](https://github.com/mpvkit/MPVKit) on the Mac (GPL-3.0; `Apple/scripts/build-mpv.sh` names the exact releases), alongside [AetherEngine](https://github.com/superuser404notfound/AetherEngine) and FFmpeg (LGPL-2.1). Skip times can come from [TheIntroDB](https://theintrodb.org).

---

<div align="center">

[Plugin](https://github.com/rndllb/Zelefin-Plugin) · [Privacy](https://zelefin.app/privacy) · [Terms](https://zelefin.app/terms) · [Support](https://zelefin.app/support) · [License](LICENSE)

</div>
