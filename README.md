<p align="center">
  <img src="docs/img/logo.svg" width="96" alt="JW Pocket logo">
</p>

<h1 align="center">JW Pocket</h1>

<p align="center">
  <b>Your favourite JW content. Delivered better.</b><br>
  Watch jw.org videos, listen to the Bible and music, and pick up right where you left off:<br>
  on your phone, your TV, in the car and on iPhone. Free, no account, no ads.
</p>

<p align="center">
  <a href="https://jw-pocket.pages.dev"><b>Website</b></a> ·
  <a href="https://github.com/madroots/jw-pocket/releases/latest/download/jw-pocket-phone.apk">Android phone</a> ·
  <a href="https://github.com/madroots/jw-pocket/releases/latest/download/jw-pocket-tv.apk">Android TV</a> ·
  <a href="https://github.com/madroots/jw-pocket/releases/download/ios-latest/JWPocket-unsigned.ipa">iPhone (sideload)</a>
</p>

<p align="center">
  <img src="docs/img/09-home-navy.webp" width="200" alt="Home">
  <img src="docs/img/15-player.webp" width="200" alt="Player with Up next, subtitles and quality">
  <img src="docs/img/bible-player.webp" width="200" alt="The Bible read aloud, verse by verse">
  <img src="docs/img/11-home-linen.webp" width="200" alt="Linen, the light theme">
</p>

## What it does

- **Picks up where you left off**: every video, song and Bible chapter remembers its place.
- **Keeps playing** with the screen locked or in other apps; videos shrink into a floating window.
- **The Bible read aloud**, with the verse being read on screen; track chapters heard, download whole books.
- **Any language mix**: hear a video in one language with subtitles in another.
- **Just listen** to save mobile data: videos play as sound only in the smallest quality.
- **Works offline**: download videos, music and Bible books.
- **Streaming-app comforts**: Up next, series in order, speed, sleep timer, quality, voice search, new-video alerts.
- **Four colour themes**, **14 languages**, and the whole app is about 4 MB.

<p align="center">
  <img src="docs/img/tv-home.webp" width="410" alt="Android TV home">
  <img src="docs/img/tv-player.webp" width="410" alt="Android TV player">
</p>

**Android TV** gets a calm, remote-friendly version with voice search from the remote, and **Android Auto** plays the Bible, music, audio dramas and your downloads in the car.

## Install

| | Requires | How |
|---|---|---|
| **Android phone** | Android 6.0+ | [Download the APK](https://github.com/madroots/jw-pocket/releases/latest/download/jw-pocket-phone.apk) on the phone and allow the install. Updates arrive in the app. |
| **Android TV** | Android TV / Google TV | In the free *Downloader* app, type `jw-pocket.pages.dev/tv`. |
| **iPhone** | iOS 17+ | Not in the App Store yet: install [the app file](https://github.com/madroots/jw-pocket/releases/download/ios-latest/JWPocket-unsigned.ipa) with [SideStore](https://docs.sidestore.io) and a free Apple Account. |

## For developers

| Folder | What's in it |
|---|---|
| `core` | API client, cache, database, settings and screen logic shared by both Android apps. |
| `media` | Playback engine (Media3 session service) and downloads. |
| `app-phone` · `app-tv` | Phone and TV screens (Jetpack Compose). |
| `brand` | Launcher icon and launch animation. |
| `baselineprofile` | Startup/scroll journeys that make the shipped baseline profile, and benchmarks. |
| `ios` | The native iPhone app (SwiftUI), built on a cloud Mac; see [`ios/README.md`](ios/README.md). |

<details>
<summary>Build, test, release</summary>

- Build: `./gradlew :app-phone:assembleRelease :app-tv:assembleRelease`
- Tests: `./gradlew :core:testDebugUnitTest`
- Baseline profile (emulator running, commit the result in `app-phone/src/release/generated/baselineProfiles/`):
  `./gradlew :app-phone:generateReleaseBaselineProfile -PreleaseVersionName=9.9.9`
- Benchmarks: `./gradlew :baselineprofile:connectedBenchmarkReleaseAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=app.jwpocket.baselineprofile.JourneyBenchmarks -Pandroid.testInstrumentationRunnerArguments.compilation=profile -PreleaseVersionName=9.9.9`
- Release: `gh release create v1.2.3 --notes "- change" notes.json`. The Release workflow builds and attaches
  `jw-pocket-phone.apk` and `jw-pocket-tv.apk`, which installed apps offer as an update. `notes.json`
  (`{"en": "- …", "sk": "- …", …}`) gives the notes in each app language. The signing keystore lives in the
  `RELEASE_KEYSTORE_B64` secret; keep it forever.
- iPhone: every change in `ios/` is built and published to the `ios-latest` pre-release; the
  **iOS screenshots** workflow takes website screenshots on a simulator.

</details>

## Disclaimer

A personal, non-commercial project. Not affiliated with, endorsed by, or connected to Jehovah's Witnesses. All media belongs to its owners and comes from the public jw.org video service.

Licensed under the Apache License 2.0.
