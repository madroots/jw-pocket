# JW Pocket for iPhone

The native iPhone app (Swift, SwiftUI, AVKit) of JW Pocket. It works like the Android phone app:
the same five tabs, the same player, Bible, audio, library, downloads, settings, colour themes,
the same 14 languages (with the Android app's own translations) and the same new-video
notifications. It uses the same bundle id as the Android package, `app.jwpocket`.

## Build and install it

**Without a Mac** (how it's done now): every change in `ios/` pushed to `main` is built by the
**iOS** GitHub workflow on a cloud Mac, started on an iPhone simulator (screenshots kept with the
run), and published as an unsigned app file on the "iPhone test build" pre-release:

    https://github.com/madroots/jw-pocket/releases/download/ios-latest/JWPocket-unsigned.ipa

SideStore on the iPhone signs it with a free Apple Account and installs it over the existing app,
keeping its data (same SideStore, same Apple Account; never delete the app first).

**With a Mac**: open `JWPocket.xcodeproj` in **Xcode 16 or newer**, select the **JWPocket** target ›
*Signing & Capabilities*, pick your Team (a free Apple ID works for your own iPhone), choose an
iPhone or a simulator and press **Run**.

Requires iOS 17 or newer. No third-party libraries.

Files are picked up from the `JWPocket/` folder automatically (Xcode's synchronized folders),
so new Swift files need no project edits.

## Editing without Xcode

- `JWPocket/Core` uses only Foundation: it can be type-checked on Linux with a Swift toolchain
  (stub `Network` and `Compression`). Everything else needs the cloud build.
- Don't use `@State private var` in views built elsewhere: it makes the memberwise init private.
- Keep `Info.plist` in `Support/`, outside the synchronized `JWPocket/` folder.
- Avoid tuple patterns in `if let` / `guard let`.
- Don't mix `CGFloat` and `Double` in one expression (`.degrees(...)` takes a `Double`); that has
  broken the build once.
- Debug builds take `-shotTheme <theme> -shotTab <tab>` (and `-shotRoute settings`) to open a page
  for the workflow's screenshots; `-shotRuns demo` and the other `-shotRuns…` arguments (see `Root.swift`)
  show the reading cycles; `-shotTour menu | entry | sheet` shows a step of the guided tour.

## Regenerate the translations; the icon

The translations come straight from the Android app's `strings.xml` files (run from this `ios/` folder):

    python3 -I tools/convert_strings.py .. JWPocket/Resources

The app icon (`AppIcon.appiconset`: default, dark and tinted) comes as finished files from the icon
package (C6 "Flat", built from one VectorCraft master); replace the files, don't edit them. The splash
draws the same mark in code (`PocketMark` in `UI/Brand.swift`).

No Mac? The **iOS** GitHub workflow builds the app on a cloud Mac at every change in `ios/`: once for the
simulator (does it compile?) and once unsigned for iPhones. The unsigned `.ipa` is kept with the run;
a sideloading tool (Sideloadly, AltStore) signs it with your Apple ID to install it on your own iPhone.

## Where things are

| Folder | What's in it |
|---|---|
| `JWPocket/Core` | Models, the jw.org API client and its offline cache, library, search, Bible (with an EPUB reader for the verse text), settings, progress, reading runs, History, favorites, languages and language tips. |
| `JWPocket/Media` | The player (queue, Up next, series order, subtitles in any language, the video's other languages, quality, speed, sleep timer, Listen mode, lock screen controls, picture-in-picture) and background downloads. |
| `JWPocket/Notify` | New JW Broadcasting / Governing Body update notifications (background refresh). |
| `JWPocket/UI` | Every screen. |

## What works differently on iPhone (on purpose)

- **Long press** on a video shows a menu (Play, Favorite, Download, Share) instead of playing at once.
- **Updates** come as a new app file installed through SideStore (or the App Store / TestFlight, once
  published there); the in-app GitHub updater doesn't exist on iPhone.
- **Downloads** show their progress in the app; a notification says when one finishes in the background
  (iPhones have no ongoing progress notifications).
- **Picture-in-picture** floats videos; the Bible and songs play on the lock screen and in the
  Dynamic Island instead of a floating window.
- **CarPlay** (the Android Auto counterpart) needs an entitlement from Apple first, so it isn't in this version.
- **New-video checks** run when iOS allows background refresh, and also when the app opens (at most twice a day).
- **Subtitles** are drawn by the app over its own player, so they don't show in picture-in-picture or on AirPlay.
