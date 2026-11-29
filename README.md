# JW Pocket

Watch the jw.org video library on your **phone** and your **Android TV**, built for playback first: it keeps playing with the screen locked, shrinks into a floating window, has a mini player like a music app, and keeps every download in one place.

The successor of JW TV, rebuilt from scratch with a clean structure and a shared playback engine.

**Website:** [jw-pocket.pages.dev](https://jw-pocket.pages.dev): features, screenshots and downloads for phone, Android TV and iPhone. Short links that always fetch the newest build: `jw-pocket.pages.dev/phone`, `/tv` (easy to type into a TV's Downloader app) and `/ios`.

## What's new compared to JW TV

**Phone**
- **Keeps playing** with the screen locked or in other apps (as audio), with lock-screen, notification, headset and Bluetooth controls. Can be turned off in Settings.
- **Picture-in-picture**: leave the app during a video and it shrinks to a floating window (automatic on Android 12+, or with the button in the player). The Bible and audio float too, from any screen: sound bars, the title and the verse being read. Play/pause and next in the window; closing it (×) pauses, expanding it returns to where you were.
- **Mini player** above the tab bar: browse while the video keeps playing; tap it to open the full player, swipe the full player down to shrink it again. After the app is closed, the last thing played waits there, paused where it was left (until you close it with ×).
- **Bible tab**: the Bible read aloud (New World Translation), chapter by chapter. Continue where you stopped, chapters heard per book, download a whole book. A book shows every chapter as a tile: heard (✓), started (progress bar), downloaded, playing; hold a chapter to play it from the start, mark it heard or not, download or remove it. The player follows the reading verse by verse with the verse text on screen (from jw.org's Bible EPUB, downloaded once), tap a verse to jump to it, step a verse or a chapter back and forward. A small link under the title plays the book's introduction video, then the chapter goes on where it was. The Bible has its own language in Settings (the video language unless changed), and each language keeps its own progress: switch languages to read the Bible through in several of them.
- **Audio**: Browse › Audio has the music collections as albums (Play all, Shuffle, Download all, find a song by number), audio dramas and dramatic Bible readings, played with sound bars over the cover. Search finds them too.
- **Full player**: Up next list with autoplay (the parts of a series and numbered episodes always follow in order), subtitles in any language, quality, playback speed, sleep timer, share, download and favorite in one row. The app stays upright; the full-screen button turns the video sideways (double-tap a side there to skip 10 s).
- **Language for what's playing only**: the Language pill plays the video or song in any language it's published in, from the same moment, and the subtitle pill changes the subtitles; both only for that video. The defaults are in Settings › Language (rows that follow the video language show it dimmed). Picking the same language or subtitles for video after video brings a one-time tip to make it the default. The two languages you pick most stay at the top of every language list.
- **Library tab**: one overview page with storage used and free, downloads in progress, Favorites, what's on this phone by kind (Videos, Music, Bible by language and book, Audio dramas; pause/resume/retry/delete), Clips and Recently played, each with its full list; ⋮ has Wi-Fi only and Delete all downloads.
- **Share a moment**: Share › Share a moment opens a full-screen clip editor (the video pauses): set the start and end with the handles on the trim bar, or tap the first and last subtitle line; tap the video to preview. The phone makes a short MP4 (subtitles drawn in, if wanted). Clips are kept in Library › Clips and are for personal sharing only, not for social media or anywhere public.
- **Search** across the whole library, by title and description.
- **Downloaded videos are marked everywhere** with a green check; "Ready offline" row on Home and an offline banner when there's no internet.
- **New-video notifications** for the monthly JW Broadcasting program and Governing Body updates, each with its own switch in Settings; tapping one opens the video.
- **Android Auto**: browse Continue watching, the Bible, Music, Downloads, Favorites, Latest, audio dramas and every category in the car and listen (sound only).
- **Saves data when only listening**: with the screen off or the app in the background (and in the car), videos stream in the smallest quality, on mobile data by default; the **Listen** button in the player does it anytime and shows moving sound bars with the subtitles instead of the picture. The picture isn't decoded meanwhile, which saves battery.
- **Colour themes**: Charcoal (the original near-black and red), Navy pinstripe (navy and brass), Tweed (warm brown and copper) and Linen (light). Picked once when the app first starts (or after updating to the version that brought them), changed any time in Settings › Appearance.

**TV**
- New **Downloads**, **Favorites**, **History** and **Search** pages in the sidebar; downloaded videos marked on every card.
- Same remote-friendly player: OK shows the controls, left/right skip (hold to go faster), CC opens the subtitle list.
- The remote's **search/mic button** opens Search and listens.

**Both**
- **In your language**: the app speaks English, Czech, Slovak, German, Spanish, French, Italian, Portuguese, Polish, Dutch, Hungarian, Romanian, Russian and Ukrainian, and starts in the device's language. App, video, subtitle and Bible languages are set separately in Settings; changing the app language offers to change the videos too.
- **Subtitles in any language** a video is published in, for that video (the default is in Settings); saved with downloads so they work offline.
- **Voice search** with the microphone button on the search field, in the app's language.
- **Downloads run in the background** with a progress notification, resume after a dropped connection, and play through the same player as streams.
- **Faster**: a category is now one request instead of one per row, the last copy shows instantly (and offline) while a fresh one loads, and release builds are about 3 MB.
- **Updates itself** from this repository's releases.

## Project layout

| Module | What's in it |
|---|---|
| `core` | API client, response cache, database (progress, favorites), settings, repositories and the screen logic both apps share. No UI. |
| `media` | The playback engine: a Media3 session service that owns the player, the connection screens use to control it, and downloads. |
| `brand` | The launcher icon (a phone in a suit's breast pocket) and the launch animation: the phone pops out of the pocket and flies at you until its screen becomes the app. |
| `app-phone` | Phone screens (Jetpack Compose, Material 3). |
| `app-tv` | TV screens (Jetpack Compose for TV). |
| `ios` | The native iPhone app (Swift, SwiftUI): the same screens and features as the phone app, built on a cloud Mac by the iOS workflow (see `ios/README.md`). |
| `baselineprofile` | Phone app journeys on an emulator (start, every tab, scrolling, a Bible book, the player): they make the baseline profile shipped in the phone APK, so its code is prepared at install and first taps are smooth, and they measure startup and frame times. |

Build: `./gradlew :app-phone:assembleRelease :app-tv:assembleRelease`. Tests: `./gradlew :core:testDebugUnitTest`.

Performance, with an emulator running (`ANDROID_SERIAL` set; the version makes the update dialog stay away):
- Baseline profile (commit the result in `app-phone/src/release/generated/baselineProfiles/`): `./gradlew :app-phone:generateReleaseBaselineProfile -PreleaseVersionName=9.9.9`
- Benchmarks: `./gradlew :baselineprofile:connectedBenchmarkReleaseAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=app.jwpocket.baselineprofile.JourneyBenchmarks -Pandroid.testInstrumentationRunnerArguments.compilation=profile -PreleaseVersionName=9.9.9` (`compilation=none` measures without the profile).

## Releasing

Publish a GitHub release with a higher tag, e.g. `gh release create v1.0.1 --notes "- change" notes.json`. The Release workflow tests, builds and attaches `jw-pocket-phone.apk` and `jw-pocket-tv.apk`; installed apps then offer the update, listing the notes of every release since the installed version. An attached `notes.json` (`{"en": "- …", "sk": "- …", …}`, keys are app language tags) gives the notes in the app's language; the release text is the English fallback. Put the signing keystore (base64) in the `RELEASE_KEYSTORE_B64` secret and keep it forever.

## Disclaimer

A personal, non-commercial project. Not affiliated with, endorsed by, or connected to Jehovah's Witnesses. All media belongs to its owners and comes from the public jw.org video service.

## License

Apache License 2.0.
