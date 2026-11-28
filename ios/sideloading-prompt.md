# Task: Set up low-maintenance iPhone sideloading from this Linux computer

Install my own iOS app, JW Pocket, on an iPhone using SideStore and a free Apple Account, with automatic signature renewal, so the phone keeps working without a computer for as long as possible.

The iPhone is connected by USB to this Linux computer. You have a terminal: do every step you technically can yourself, and only hand me the steps that need my hands on the phone, my credentials, or a click in a desktop app.

## The app

- Download: https://github.com/madroots/jw-pocket/releases/download/ios-latest/JWPocket-unsigned.ipa
  (always the newest test build; the release page "iPhone test build" says which build and commit it is).
- Unsigned: SideStore signs it. Bundle ID `app.jwpocket`, iOS 17 or newer, iPhone only, arm64.
- Uses: background audio, background fetch, picture-in-picture, local notifications, microphone and speech recognition (voice search). No push notifications, app groups or extensions: it needs one App ID and nothing a free account can't sign. Verify this yourself from the IPA's Info.plist before installing.
- It is a test build: if it misbehaves after a successful install, note what happened (screenshot + steps) in the README instead of trying to fix the app.

## Constraints

- No jailbreak, no paid developer account, no third-party or enterprise certificates, no LiveContainer.
- Use SideStore with iloader and LocalDevVPN, the method SideStore's official docs currently describe (https://docs.sidestore.io). Check the docs and the latest iloader and SideStore releases first; don't follow older tutorials (AltServer, idevicepair-only guides, StosVPN) unless the official docs send you there.
- Apple Account: the iPhone owner's own Apple Account. She types the password and the two-factor code herself; never ask me to paste them into the terminal, and never store credentials in files, scripts, shell history or logs.
- Never: update or reset the iPhone, install configuration profiles other than the LocalDevVPN one, delete apps from the phone, or revoke anything except when SideStore itself asks to create/revoke its signing certificate.
- Ask before any `sudo` command beyond installing packages and managing `usbmuxd`.

## 1. Discover

- Linux distribution, architecture (`uname -m`), package manager.
- The connected iPhone: model, iOS version, trust/pairing state (`usbmuxd`, `idevice_id`/`ideviceinfo` if available).
- Current official docs and release notes for SideStore, iloader, LocalDevVPN; known issues for this iOS version.

## 2. Set up SideStore

- Install `usbmuxd` and iloader (official DEB/RPM/AppImage from github.com/nab138/iloader releases; check the download is from that repo).
- iloader is a desktop app with a window: install and launch it, then tell me exactly what to click (sign in, select the iPhone, "Install SideStore (Stable)").
- On the phone, guide me step by step: install LocalDevVPN from the App Store and connect it; trust the developer app in Settings › General › VPN & Device Management; turn on Developer Mode (Settings › Privacy & Security, phone restarts); open SideStore, sign in, refresh SideStore itself from My Apps.
- Confirm the pairing file is in place (iloader places it) and back up a copy to `~/iphone-sideload/` with `chmod 600`.

## 3. Install JW Pocket

- Download the IPA above and check it (Info.plist: bundle ID, minimum iOS, background modes, no entitlements a free account can't sign).
- Get it onto the phone and install it **through SideStore** (not iloader), so SideStore refreshes it: e.g. serve it on a temporary local HTTP link over Wi-Fi and open it in Safari / save to Files, then SideStore › My Apps › +. Stop the temporary server afterwards.
- Verify JW Pocket launches, plays a video, and asks for notification permission when that setting is turned on.
- Note the bundle ID SideStore gave it (it appends the team ID, e.g. `app.jwpocket.XXXXXXXXXX`).

## 4. Automatic renewal

Apps signed with a free account expire after 7 days. Refreshing every 2–3 days is enough; daily is acceptable if it is the more reliable trigger.

- Find SideStore's current Shortcuts actions on this iOS version (don't assume names). Build a Shortcuts personal automation, set to "Run Immediately":
  connect LocalDevVPN → wait until connected → open `sidestore://` if needed (known fix for the refresh action failing) → SideStore "Refresh All Apps" → wait → optionally disconnect the VPN → notify on failure if Shortcuts allows.
- Shortcuts can't be created from Linux: give me exact tap-by-tap steps.
- Test it for real: set the time trigger 2 minutes ahead, lock the phone, put it on the charger, and check the result in SideStore (days counter back to 7). If it fails while locked, set up a fallback trigger (charger connected, or opening an app she uses daily) and test that too.
- Keeping LocalDevVPN connected permanently is acceptable if it makes renewal more reliable (it only talks to the phone itself); say which you chose and why.

## 5. Verify before declaring done

- SideStore and JW Pocket launch; both show a valid expiry in SideStore.
- Manual refresh on the phone works with the USB cable unplugged.
- The automation ran successfully at least once in the test above.
- JW Pocket keeps its data across a refresh (e.g. mark a favorite, refresh, check it is still there).
- Separate clearly what you verified from what you expect.

## 6. README

Write `~/iphone-sideload/README.md` (no credentials in it) with:

- Installed software and versions, installation method, iPhone model and iOS version.
- Where the pairing file backup is.
- The automation exactly as configured, and which trigger proved reliable.
- **Updating JW Pocket without losing data:** download the newest IPA from the link above and install it through SideStore over the existing app, with the same Apple Account. Never delete the app first; iOS deletes its data with it. Installing through a different tool or account gives a different bundle ID, which iOS treats as a new, empty app.
- Recovery: app expired (data is kept; connect LocalDevVPN and refresh in SideStore), SideStore itself expired (reinstall with iloader from a computer), pairing file invalid (new pairing file via iloader; happens after iOS updates, resets, and sometimes randomly), after an iOS update.
- Limits: needs a computer again whenever the pairing file breaks; 3 sideloaded apps at once and 10 App IDs per week on a free account; Apple may change things that break SideStore until it updates.

Start by inspecting the Linux environment and detecting the connected iPhone.
