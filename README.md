<p align="center">
  <img src="docs/img/logo.svg" width="96" alt="JW Pocket logo">
</p>

<h1 align="center">JW Pocket</h1>

<p align="center">
  Watch jw.org videos, listen to the Bible and music, and pick up right where you left off:<br>
  on your phone, tablet, TV, in the car and on iPhone. Free, no account, no ads.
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
- **The Bible read aloud**, with the verse being read on screen.
- **Any language mix**: hear a video in one language with subtitles in another.
- **Keeps playing** in the background or in a floating window; **just listen** to save data.
- **Works offline**, with Up next, speed, sleep timer, voice search and five colour themes in 14 languages.

Tablets get their own layout, Android TV a remote-friendly version, and Android Auto plays the Bible, music and downloads in the car.

## Install

| | Requires | How |
|---|---|---|
| **Android phone & tablet** | Android 6.0+ | [Download the APK](https://github.com/madroots/jw-pocket/releases/latest/download/jw-pocket-phone.apk) and allow the install. Updates arrive in the app. |
| **Android TV** | Android TV / Google TV | In the free *Downloader* app, type `jw-pocket.pages.dev/tv`. |
| **iPhone** | iOS 17+ | Install [the app file](https://github.com/madroots/jw-pocket/releases/download/ios-latest/JWPocket-unsigned.ipa) with [SideStore](https://docs.sidestore.io) and a free Apple Account. |

## History

JW Pocket continues [JW TV](https://github.com/madroots/jwtv) (Android TV, July to November 2026). In November 2026 it became one project for phones, tablets, TV, Android Auto and iPhone.

## For developers

Android apps in Kotlin and Jetpack Compose: `core` (API, data, settings), `media` (playback and downloads), `app-phone`, `app-tv`, `brand` (icon and launch animation). The iPhone app (SwiftUI) is in [`ios/`](ios/README.md).

- Build: `./gradlew :app-phone:assembleRelease :app-tv:assembleRelease` (add `-Pfdroid` for the F-Droid build, without the in-app updater).
- Test: `./gradlew :core:testDebugUnitTest`. Pull requests also run layout checks on phone and tablet emulators (`ci/ui_check.py`).
- Release: bump the version in `gradle.properties`, write the F-Droid changelogs with `tools/fdroid_changelogs.py notes.json`, then `gh release create vX.Y.Z -F notes.md notes.json`. The Release workflow builds and attaches the APKs.

## Disclaimer

A personal, non-commercial project. Not affiliated with, endorsed by, or connected to Jehovah's Witnesses. All media belongs to its owners and comes from the public jw.org video service.

Licensed under the Apache License 2.0.
