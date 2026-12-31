# Changelog

All notable changes to Zelefin. iPhone, iPad, and Mac share one version number, and Android uses the same version number and build number.

## 1.2.0 (30) · 2026-12-30

Fixes for iPhone, iPad, Mac and Apple TV. Android stays on build 29.

### Bug fixes

- **The sign-in form fits the screen on servers with a splash picture.** It ran off both sides on iPhone and on an upright iPad as soon as the address was entered. (iPhone, iPad)
- **The selected text field is readable on Apple TV.** On the sign-in screen, white text sat on a white field. (Apple TV)
- **Server notices on the sign-in screen no longer show HTML** such as `<br/>`. (iPhone, iPad, Mac, Apple TV)
- **Hours watched stays on one line.** On iPhone, a number like 32.4 split in two in the Library stats. (iPhone)

## 1.2.0 (29) · 2026-12-30

### Features

- **Subtitles on your own device, on every server.** Anyone can now use Add Subtitles: search with your own OpenSubtitles.com account, or import an SRT, VTT or ASS file (not on Apple TV). The file stays on your device and follows the title across Jellyfin, Emby, Silo and Evey. You get a warning if a file ends long before the video does. People allowed to manage subtitles can still save to a Jellyfin or Emby server. (iPhone, iPad, Mac, Apple TV, Android)
- **Automatic timing for subtitles on your device.** The first time you play a title with a saved subtitle, Zelefin checks its timing in the background and fixes subtitles that run early or late, or drift because they were made for another frame rate. It compares against a text subtitle the video already has, even in another language, or listens to the speech. Playback starts right away, the fix applies once it's found and is remembered for that video, and the saved file itself is never changed. If the match isn't clear, nothing moves. Listening to speech is skipped when streaming over mobile data, and on Android this needs the default MPV player. (iPhone, iPad, Mac, Apple TV, Android)
- **More subtitle sources.** Add Subtitles can also search SubDL and SubSource with a free API key, and Subvault for TV episodes with no account. Turn on any of them, including together, and the results are ranked in one list. Each source keeps its own daily limit. A hash match still comes only from OpenSubtitles. (iPhone, iPad, Mac, Apple TV, Android)
- **Updates inside the app.** Zelefin checks for a new version once a day, shows what’s new, then downloads, checks and installs it. You can also check yourself in Settings → About. (Android)
- **Anonymous usage counts.** Zelefin counts how often it’s opened, with the device model, Android version and Zelefin version, and nothing that identifies you or your device. Turn it off in Settings → About. (Android)
- **Buttons match the tab bar.** The profile picture, back, sort, filter and other floating buttons use the same dark glass as the tab bar again, and so do the Library shortcuts. (Android)
- **No page titles on tablets.** Pages show only their buttons beside the tab bar, as on iPad. (Android tablets)
- **Library cards in one row.** Your libraries sit in a row you swipe sideways, like on Apple TV, so Stats and Collections are close to the top. Phones and narrow windows keep the stacked list. (iPad, Android tablets)
- **Library stats that use the whole screen.** On a wide page the Stats section adds time per active day, active days, day streak, top shows, movies and genres, days of the week, time of day and highlights, instead of stretching the iPhone layout. On Evey it adds Most Played, Genres and Monthly Activity. (iPad, Mac, Android tablets)
- **Cleaner episode cards.** A show’s episodes have fully rounded pictures with the details underneath, no box around them. (iPhone, iPad, Mac, Apple TV, Android)
- **Pulsing placeholders while loading.** Posters, cards, title text and whole pages show their shape while they load, in place of spinners. (iPhone, iPad, Mac, Apple TV, Android)
- **More choices during setup.** Pick your accent color and see the whole page change to it, choose colored, artwork or plain backgrounds, turn on Hide Spoilers and automatic skipping, and turn on any of the four subtitle sources, each with a short explanation. Everything can be skipped, and Settings → Run Setup Again opens it any time. (iPhone, iPad, Mac, Apple TV, Android)
- **Setup uses the whole screen on tablets.** In landscape, iPad and Android tablets show the explanation on the left and the choices on the right, like Apple TV. Mac does too. (iPad, Mac, Android)
- **Wider player controls in landscape.** The timeline now stretches to the edges of the screen, and the top buttons sit in the corners. (iPhone, iPad, Android)
- **Lock Screen and Control Center controls.** Play, pause, skip and scrub from outside the app, with headphones, or with Mac media keys, in the default player too. (iPhone, iPad, Mac)
- **Apple TV player laid out like the iPhone one:** options along the top, skip and play in the middle, timeline at the bottom, with scrub previews. (Apple TV)
- **New Apple TV scrubbing:** Left and Right seek right away, holding speeds up, and a preview follows the timeline. With the controls hidden, only the timeline appears. (Apple TV)
- **Add User is a pop-up:** it opens over the page you’re on, with the system’s Liquid Glass look on Apple devices and your chosen theme on Android. Where the server allows it, the new user can sign in with a Quick Connect code instead of a password.
- **Setup languages on Apple TV:** Audio and Subtitles open a one-screen grid, so Skip and Continue are right below. (Apple TV)
- **Apple TV playback on your iPhone’s Lock Screen,** with play, pause and skip. (Apple TV)
- **Audio adjustments.** Move the sound earlier or later, reduce loud sounds in Dolby audio, and boost voices (Apple devices). MPV player. (iPhone, iPad, Mac, Apple TV, Android)
- **Hide spoilers.** Optionally cover unwatched episode pictures with glitter and a Spoiler label, and hide the description under a glitter cloud shaped like the text. Tap or click to reveal that episode. The picture glitter fades inside the poster, and the description glitter fades off the words with no box around the text. If you haven't started a show, its first episode stays visible. Upcoming episodes stay uncovered, and their cards do not play. (iPhone, iPad, Mac, Apple TV, Android)
- **Next Up cutoff.** Optionally show only shows watched in the last three months, on Jellyfin. (iPhone, iPad, Mac, Apple TV, Android)
- **Home Screen widgets:** Continue Watching, Watch Stats, and Now Watching. (iPhone, iPad)
- **Matching frame rate and HDR** in the MPV player, when Match Content is on. (Apple TV)
- **Skip buttons on downloads.** Skip times are saved with each new download, so Skip Intro, Recap, Credits and Preview work offline. Download a title again to add them to an older one. (iPhone, iPad, Mac, Android)
- **Import watch history on Evey.** With the Switcher plugin, administrators get Settings → Import Watch History: add a Jellyfin or Plex server, choose who each person is in Evey, preview the changes, then import. (iPhone, iPad, Mac, Apple TV, Android)
- **Match Artwork accent color.** A new accent choice: the interface takes the primary color of the title you're on, and a focused poster is ringed in its own color. On Home, the featured banner and the dock follow the featured title. (Apple TV)
- **More button on the details page.** It opens sideways into one wide pill with every action as an icon, and Play makes room while it is open. (Apple TV)
- **Resume or Start Over.** Clicking Play on a title with saved progress splits it into Resume and Start Over. (Apple TV)
- **Hold for details.** Holding Select on a card that plays when clicked opens its details page instead. (Apple TV)
- **Larger cast, About, and reviews on a title page.** Cast portraits, About cards, and the reviews and awards at the bottom are sized for the couch, with a round focus ring on each person. Cast & Crew opens as a grid. (Apple TV)
- **Blurred backdrop behind title pages.** A movie or show page sits on a blurred copy of that title's backdrop, and the hero fades into it. **Title Page Artwork Backdrop** under Settings → Interface starts on. Turn it off for a plain background. (iPhone, iPad, Mac, Apple TV, Android)
- **Liquid Glass About and rating cards.** The About, ratings, and Apple TV fact boxes on a title page are glass instead of solid grey. (iPhone, iPad, Mac, Apple TV, Android)
- **Blurred backdrop on Home.** Turn on **Home Artwork Backdrop** under Settings → Interface to put a blurred copy of the featured banner behind Home. The banner fades into it, and the backdrop follows the banner as the featured title changes. It is off by default. (iPhone, iPad, Mac, Apple TV, Android)
- **Genre cards show a poster.** Each genre card uses a random poster from a title in that genre, and the genre name stays on the card. Cards on the same page never share a poster. If the first batch of titles misses a genre, Zelefin looks up a title in that genre so the card still gets a poster. A genre with no unused poster keeps its color card. (iPhone, iPad, Mac, Apple TV, Android)

### Changes

- **Add Subtitles prefers the file you are watching.** An OpenSubtitles search checks that file and puts subtitles linked to it by hash first. Other results follow the release name, then the most downloaded, instead of the order OpenSubtitles happened to return. If none of the results match that file, the list says so. (iPhone, iPad, Mac, Apple TV, Android)
- **Evey alerts need no setup.** The webhook and the Zelefin Companion for EVEY plugin are gone. Each device now registers with your server when you sign in, using Evey's own Web Push, and alerts are encrypted so only your device can read them. Turning **Notifications** on in Settings is all it takes. Needs Evey 0.1.24 or newer. Someone Starts Watching now shows only while Zelefin is open. (iPhone, iPad, Mac, Android)
- **Library Cleanup keeps up with Librarian.** Set a group aside as Not a Duplicate (shared with the plugin's page), and see why each trashed file is there. (iPhone, iPad, Mac, Apple TV, Android)
- **Pages built for the TV.** The pages that open from More (collections, Play On, subtitles, editing and the rest), More Info, About, and SyncPlay are now full Apple TV screens instead of sheets. (Apple TV)
- **Play and More Info buttons** match the side dock's accent colors and edge line, Home and the details page read the same, and More Info is an icon. (Apple TV)
- **Smoother color changes.** The background fades between accent colors instead of snapping. (Apple TV)

### Bug fixes

- **The clock and status icons are readable** when the device is in light mode. They were black on Zelefin’s dark pages. (Android)
- **Episodes show their own pictures.** A show’s episode row repeated the show’s banner on every card when the server had one. (Android)
- **Pages started underneath the tab bar.** The top of Library, Movies, Shows and other pages could sit behind the tab bar at the top of the screen until something redrew the window. Pages now check where the bar is and start below it, and so does Home when the featured banner is off. (iPad)
- **Jellyfin alerts could stop without a word.** Signing out of one account removed the whole device from the Zelefin plugin, and a failed registration was only tried again on a fresh launch. Zelefin now registers each time you open it, and Send Test Alert says when this device isn’t registered. On Apple devices it also asks Apple for a new push address after an update and with each test, because an old one could stop working without notice. (iPhone, iPad, Mac, Android)
- **Title details icons stayed tiny on Mac.** The Rotten Tomatoes mark now matches the star and rating badges, and the Dolby Vision and Dolby Atmos logos grow with the text. (Mac)
- **Subtitles missing on converted videos.** When Jellyfin, Emby or Evey converted a video, or an Evey subtitle was a file beside it, the MPV player had no subtitle to show. The chosen one is now downloaded and loaded; the first time can take a minute on a large file. (iPhone, iPad, Mac, Apple TV)
- **No way out of the player.** Every state now leads out: each Back press closes one layer, then leaves the player, and there is a Close button. (Apple TV)
- **Sort & Filter showed on title pages** with the top dock turned on. (Apple TV)
- **Rows snapped back when reordered on macOS 27.** A macOS 27 bug stops drag reordering inside sheets, so Settings now opens as a panel within the window there, and sidebar libraries and Home rows can be rearranged again. (Mac)
- **Header buttons did nothing on macOS 27.** Clicks are handed to the app the way version 1.0.2 did it. (Mac)
- **The Continue Watching widget could list unwatched titles** from other Home rows when you had only a few in progress. (iPhone, iPad)
- **Apple TV focus ring sat inside the poster.** Focused cards drew a square inset in the artwork instead of a ring around it. The ring now follows the card. (Apple TV)
- **Pictures could stay blank after a failed load.** Posters and episode pictures now try again a few times on their own. (iPhone, iPad, Mac, Apple TV, Android)
- **Profile picture flickered when changing pages.** (iPhone, iPad, Mac, Apple TV, Android)
- **Server Info no longer lists the operating system,** which current Jellyfin servers don’t report.
- **Weather city region.** Picking a city also saves its region and country, so the Weather plugin's own screens don't show the old city's. (iPhone, iPad, Mac, Android)

## 1.1.0 (26) · 2026-12-21

### Bug fixes

- **Sign-in screen was cut off on iPhone (in 1.1.0, build 25).** The four server buttons were wider than the screen, which pushed the form and the Sign In button past both edges, worst on small phones such as iPhone 13 mini. The buttons now shrink to fit. (iPhone) ([#7](https://github.com/rndllb/Zelefin/issues/7))

## 1.1.0 (25) · 2026-12-17

This is a minor version because it adds whole new features. Versions follow MAJOR.MINOR.PATCH: a minor number for new features, a patch number for fixes only, and a build number that goes up with every release.

### Features

- **Alerts for Evey servers, even when Zelefin is closed.** Evey has no mobile push of its own, so an administrator adds **one webhook** for the whole server and everyone else just turns on **Alerts When Zelefin Is Closed** in Settings → Notifications. New titles, your request answers, and (for administrators) new requests, someone starting to watch, and server problems arrive within a second or two, naming the title and the person. Needs the free Zelefin Companion for EVEY plugin on Evey 0.1.22 or newer, which vouches for each user so request answers reach only the person who asked and admin alerts reach only administrators. Includes Send Test Alert, per-category switches, and a Connected status for the webhook. (iPhone, iPad, Mac, Android)
- **Alerts while the app is open on Evey.** The app checks Evey's notification list every 15 seconds for new titles, request answers, and for administrators server notices and someone starting a title, and shows each as a notification. It stays quiet for anything push already sent, so you are not told twice. (iPhone, iPad, Mac, Android)
- **Evey servers.** Sign in to and play from Evey on iPhone, iPad, Mac, Apple TV, and Android, with its own API client. Includes requests, Watch Together (reconnect, Sync Everyone, Catch Up), sessions and remote control, per-profile My Stats and server stats for administrators, recommendations, collections with their own artwork, title logos, trailers, original-file downloads, profile pictures and avatar upload, and a Video Type filter. Evey's Weather and Librarian plugins have screens in the app.
- **Evey Watchlist.** Watchlist on Evey is a playlist named "Watchlist" that Zelefin creates and keeps. (iPhone, iPad, Mac, Apple TV, Android)
- **Apple TV.** Focus-first player chrome with scrub and hold seeking, MPV on tvOS, a top dock that floats over detail heroes, one shared catalog page with Sort & Filter in the dock row, and icon-only Sort & Filter buttons. The accent background is softer on a TV. Also a redesigned player, the new app icon, and Top Shelf with links that open the title in the app.
- **Android Theme page.** Switch between Liquid Glass and Material 3 (dock, icons, sliders, switch, progress, buttons, alerts). New themes can be added later.
- **New Zelefin logo** across Apple and Android, and a new default accent, **Midnight**, taken from the icon. If Zelefin had saved the old default, Periwinkle, it changes to Midnight once. You can pick Periwinkle again in Settings → Interface.
- **Watch stats.** A stats engine and pages on every platform, with count-up numbers and a Library stats section.
- **Search** is grouped into Movies, Series, Episodes, Collections, Live TV, Directors, Actors, Genres, and Studios.
- **Accent-matched backgrounds.** Picture backgrounds with a frosted look, and an accent background that now draws identically on iOS and Android.
- **Arrange and Home.** A native Arrange page with a draggable Stats block and a card-picture option. Language has its own Settings page.
- **Sort and Filter** pages match Settings on iOS and Android.
- **Download Live Activity** redesign.
- **Quick Connect first.** Sign-in starts Quick Connect by default on iPhone, iPad, Mac, and Android, like Apple TV, and the avatar menu has Quick Connect for signing in another device. The sign-in screen shows just the server address until it checks out, with a spinner while it looks and a checkmark when the server is found. (iPhone, iPad, Mac, Android)
- **Two-column sign-in on tablets.** iPad, Mac, and Android tablets in landscape use the Apple TV sign-in layout: server on the left, Quick Connect or username and password on the right. Portrait and phones keep the single-column layout.
- **Android avatar menu** is a pop-up that matches iPhone, with Switch User in the same style.

### Bug fixes

- **Library card names broke mid-word.** On iPhone, iPad, and Mac a name like Collections could split as "Collec-tions". Names now stay on one line and shrink to fit.
- **Movies and Shows grids were slow to open** on large libraries. Zelefin worked out each title's A–Z group several times on every redraw, which now happens once. (iPhone, iPad, Mac, Apple TV)
- **Every device reported itself as an iPhone.** Your server's device list now shows iPad, Mac, and Apple TV models correctly, such as Apple TV 4K (3rd generation). (iPad, Mac, Apple TV)
- **Android accent color card** showed only 6 of the 13 colors and clipped the selected ring. All 13 are in a grid, and the glow behind the large color dot is a soft fade like iOS.
- **Mac: dead Back and menu buttons.** Clicks in the top strip of the window went to the title bar instead of the buttons on pushed pages.
- **Mac: black video, and a shader crash with a third-party GPU driver.** Audio played but the picture stayed black in MPV on some graphics drivers.
- **Mac: season menu** was far wider than its season names and now fits them.
- **Mac: player controls** came back only after a click. Moving the mouse now shows them.
- **Evey Genres were empty** on iPhone, iPad, Mac, Apple TV, and Android. They now list your libraries' genres and open each genre's titles.
- **Evey Home rows.** Android now fills Genres, Recently Watched, and custom rows. On iPhone, iPad, and Mac, rows follow the order set in Settings. Upcoming Episodes isn't offered on Evey, which has no data for it.
- **Evey library pages on Android** no longer fall through to Collections, and the Movies and Shows tabs load.
- **Evey pictures.** Collection art loads and opens, episode cards show their own picture, and logos and trailers appear on title pages.
- **Downloaded episodes** show their own thumbnail on cards, not the show poster, and keep it offline. (iPhone, iPad, Mac, Apple TV, Android)
- **Pick Tonight removed.** The Library dice picks one random movie or series on every server, including Evey, instead of opening Evey's Marquee picker.
- **Apple TV focus ring** on the weather and profile pill sits outside the pill instead of cutting through the photo.
- **Sheets** close with an X instead of Close or Done.
- **Sign-in screens** name the problem with a server URL, and the forgot-password button is gone.
- **Android.** Posters stay when card pictures are off, and stat tiles and Library cards match iOS.
- **Stats** no longer disappear after a failed load.
- **Notifications settings missing on Evey.** The Notifications page now shows for Evey accounts on iPhone, iPad, Mac, and Android.
- **Test alerts on Evey** show even while the app is open.
- **Apple TV Season** picker no longer draws a focus box around its label.
- **Apple episode cards** use a neutral surface instead of the accent.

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
