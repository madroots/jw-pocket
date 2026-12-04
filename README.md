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
  <img src="docs/img/hero.webp" width="760" alt="JW Pocket on Android TV and two phones: the home screen and the player with Up next, subtitles and quality">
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

**Tablets** get their own layout: tabs in a rail, and sideways the player with Up next beside it. **Android TV** gets a calm, remote-friendly version with voice search from the remote, and **Android Auto** plays the Bible, music, audio dramas and your downloads in the car.

## Install

| | Requires | How |
|---|---|---|
| **Android phone & tablet** | Android 6.0+ | [Download the APK](https://github.com/madroots/jw-pocket/releases/latest/download/jw-pocket-phone.apk) on the device and allow the install. Updates arrive in the app. |
| **Android TV** | Android TV / Google TV | In the free *Downloader* app, type `jw-pocket.pages.dev/tv`. |
| **iPhone** | iOS 17+ | Not in the App Store yet: install [the app file](https://github.com/madroots/jw-pocket/releases/download/ios-latest/JWPocket-unsigned.ipa) with [SideStore](https://docs.sidestore.io) and a free Apple Account. |

## For developers

| Folder | What's in it |
|---|---|
| `core` | API client, cache, database, settings and screen logic shared by both Android apps. |
| `media` | Playback engine (Media3 session service) and downloads. |
| `app-phone` · `app-tv` | Phone/tablet and TV screens (Jetpack Compose). Tablet differences sit behind `isLargeScreen()` (shorter side ≥ 600 dp); phones keep the phone layout. |
| `brand` | Launcher icon and launch animation. |
| `baselineprofile` | Startup/scroll journeys that make the shipped baseline profile, and benchmarks. |
| `ios` | The native iPhone app (SwiftUI), built on a cloud Mac; see [`ios/README.md`](ios/README.md). |

<details>
<summary>Build, test, release</summary>

- Build: `./gradlew :app-phone:assembleRelease :app-tv:assembleRelease`
- Tests: `./gradlew :core:testDebugUnitTest`
- Layout checks (every PR touching the phone app): the phone app before and after must lay out every screen
  identically on a phone emulator, and tablet rules are asserted on a tablet emulator (`ci/ui_check.py`,
  screenshots kept with the run). Locally: `python3 ci/ui_check.py phone|tablet <apk> <out>` with an emulator running.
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
