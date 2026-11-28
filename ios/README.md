# JW Pocket for iPhone

The native iPhone app (Swift, SwiftUI, AVKit) of JW Pocket. It works like the Android phone app:
the same five tabs, the same player, Bible, audio, library, downloads, settings, colour themes,
the same 14 languages (with the Android app's own translations) and the same new-video
notifications. It uses the same bundle id as the Android package, `app.jwpocket`.

## Build it

1. On a Mac with **Xcode 16 or newer**, open `JWPocket.xcodeproj`.
2. Select the **JWPocket** target › *Signing & Capabilities* and pick your Team
   (a free Apple ID works for your own iPhone).
3. Choose an iPhone (or a simulator) and press **Run**.

Requires iOS 17 or newer. No third-party libraries.

Files are picked up from the `JWPocket/` folder automatically (Xcode's synchronized folders),
so new Swift files need no project edits.

## Regenerate the translations and the icon

The translations come straight from the Android app's `strings.xml` files (run from this `ios/` folder):

    python3 -I tools/convert_strings.py .. JWPocket/Resources
    python3 -I tools/make_icon.py JWPocket/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png

No Mac? The **iOS** GitHub workflow builds the app on a cloud Mac at every change in `ios/`: once for the
simulator (does it compile?) and once unsigned for iPhones. The unsigned `.ipa` is kept with the run;
a sideloading tool (Sideloadly, AltStore) signs it with your Apple ID to install it on your own iPhone.

## Where things are

| Folder | What's in it |
|---|---|
| `JWPocket/Core` | Models, the jw.org API client and its offline cache, library, search, Bible (with an EPUB reader for the verse text), settings, progress, favorites, languages and language tips. |
| `JWPocket/Media` | The player (queue, Up next, series order, subtitles in any language, the video's other languages, quality, speed, sleep timer, Listen mode, lock screen controls, picture-in-picture) and background downloads. |
| `JWPocket/Notify` | New JW Broadcasting / Governing Body update notifications (background refresh). |
| `JWPocket/Clips` | "Share a moment" clips. |
| `JWPocket/UI` | Every screen. |

## What works differently on iPhone (on purpose)

- **Long press** on a video shows a menu (Play, Favorite, Download, Share) instead of playing at once.
- **Updates** come through the App Store / TestFlight; the in-app GitHub updater doesn't exist on iPhone.
- **Downloads** show their progress in the app; a notification says when one finishes in the background
  (iPhones have no ongoing progress notifications).
- **Picture-in-picture** floats videos; the Bible and songs play on the lock screen and in the
  Dynamic Island instead of a floating window.
- **CarPlay** (the Android Auto counterpart) needs an entitlement from Apple first, so it isn't in this version.
- **New-video checks** run when iOS allows background refresh, and also when the app opens (at most twice a day).
- **Subtitles** are drawn by the app over its own player, so they don't show in picture-in-picture or on AirPlay.
