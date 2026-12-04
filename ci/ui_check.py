#!/usr/bin/env python3
"""
Drives the phone app on an emulator for the checks in .github/workflows/layout-checks.yml.

  ui_check.py phone  APK OUT      every screen's layout (as the accessibility tree sees it) and a screenshot
  ui_check.py compare BASE PR     the phone app must lay out every screen exactly as before
  ui_check.py tablet APK OUT      large-screen rules, as assertions, plus screenshots

Only adb and the standard library; the emulator's language is English.
"""
import json
import os
import re
import struct
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = "app.jwpocket"
ACTIVITY = f"{PKG}/{PKG}.phone.MainActivity"
# Clock-like text (positions, durations, "4 min left") moves between runs; the layout must not.
MOVING = re.compile(r"\d+:\d\d|\d+ min|\d+(\.\d+)? (MB|GB)")


def adb(*args, check=False):
    r = subprocess.run(["adb", *args], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise RuntimeError(f"adb {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def screenshot(path):
    data = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True).stdout
    with open(path, "wb") as f:
        f.write(data)
    return struct.unpack(">II", data[16:24])  # PNG width, height


def dump():
    for _ in range(5):
        adb("shell", "uiautomator", "dump", "/sdcard/ui.xml")
        xml = adb("shell", "cat", "/sdcard/ui.xml")
        if xml.startswith("<?xml"):
            return ET.fromstring(xml[xml.index("<hierarchy"):])
        time.sleep(1)
    raise RuntimeError("uiautomator dump failed")


def nodes(root):
    return [n for n in root.iter("node") if n.get("package") == PKG]


def bounds(node):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
    return x1, y1, x2, y2


def find(label, root=None):
    root = root if root is not None else dump()
    for n in nodes(root):
        if label in (n.get("text"), n.get("content-desc")):
            return n
    return None


def wait_for(label, timeout=40):
    end = time.time() + timeout
    while time.time() < end:
        n = find(label)
        if n is not None:
            return n
        time.sleep(1)
    raise AssertionError(f"'{label}' never appeared")


def tap_node(n):
    x1, y1, x2, y2 = bounds(n)
    adb("shell", "input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))


def tap(label, timeout=40):
    tap_node(wait_for(label, timeout))


def settle(seconds=2.5):
    time.sleep(seconds)


def fresh_start(apk, ready="Latest"):
    adb("install", "-r", "-g", apk, check=True)  # -g: notification permission, so no system dialog
    adb("shell", "pm", "clear", PKG)
    adb("shell", "pm", "grant", PKG, "android.permission.POST_NOTIFICATIONS")
    adb("shell", "input", "keyevent", "KEYCODE_HOME")  # close anything the launcher had open
    started = False
    for _ in range(4):
        print(adb("shell", "am", "start", "-W", "-n", ACTIVITY).strip().splitlines()[:3])
        end = time.time() + 20
        while time.time() < end and not started:
            started = bool(nodes(dump()))
            time.sleep(1)
        if started:
            break
    if not started:
        os.makedirs("shots", exist_ok=True)
        screenshot("shots/app-did-not-start.png")
        print("on screen:", [n.get("package") + ":" + (n.get("text") or n.get("content-desc") or "") for n in dump().iter("node")][:30])
        print(adb("shell", "dumpsys", "activity", "activities")[:1500])
        print(adb("logcat", "-d", "-t", "300")[-6000:])
        raise AssertionError("the app didn't start")
    # The system's one-time "Viewing full screen" hint would swallow the next Back press.
    adb("shell", "settings", "put", "secure", "immersive_mode_confirmations", "confirmed")
    # First start: the theme picker, then (debug builds report 1.0.0) the update dialog, which
    # comes once GitHub answers.
    tap("Continue", timeout=60)
    end = time.time() + 15
    while time.time() < end:
        if find("Later") is not None:
            tap("Later")
            break
        time.sleep(1)
    wait_for(ready, timeout=60)
    settle(4)


def layout(root):
    """What a screen shows and where: class, label and bounds of every node of the app."""
    out = []
    for n in nodes(root):
        text = n.get("text") or ""
        desc = n.get("content-desc") or ""
        out.append([n.get("class"), MOVING.sub("#", text), MOVING.sub("#", desc), n.get("bounds")])
    return out


def capture(name, out, results):
    screenshot(os.path.join(out, f"{name}.png"))
    results[name] = layout(dump())


def set_rotation(rotation):
    adb("shell", "settings", "put", "system", "accelerometer_rotation", "0")
    adb("shell", "settings", "put", "system", "user_rotation", str(rotation))
    settle(3)


def orientation_now(out):
    w, h = screenshot(os.path.join(out, "_now.png"))
    return "landscape" if w > h else "portrait"


def turn(target, out):
    """Turns the emulator to [target]; which rotation number that is depends on the device."""
    for rotation in (0, 1):
        set_rotation(rotation)
        if orientation_now(out) == target:
            return
    held = re.findall(r"requestedOrientation=SCREEN_ORIENTATION_(\w+)", adb("shell", "dumpsys", "activity", "activities"))
    raise AssertionError(f"couldn't turn the device to {target}: the app holds it ({held[:1]})")


def open_player():
    tap("Home")
    settle()
    play = find("Play")
    if play is None:  # off-screen: open the first Latest video's details instead
        raise AssertionError("Home's Play button isn't on screen")
    tap_node(play)
    wait_for("Up next", timeout=40)
    settle(4)


def video_area():
    """The player's picture: between the top bar and the title."""
    root = dump()
    top = bounds(find("Minimize", root))[3]
    title = min((bounds(n)[1] for n in nodes(root) if n.get("class") == "android.widget.TextView" and bounds(n)[1] > top), default=top + 400)
    return (bounds(find("Minimize", root))[0] + 200, (top + title) // 2)


def press_fullscreen():
    """The full-screen button sits on the picture's controls, which hide after a few seconds of
    playback: pause, make sure they show, press it, play on."""
    adb("shell", "input", "keyevent", "KEYCODE_MEDIA_PAUSE")
    time.sleep(1.5)
    button = find("Full screen")
    if button is None:
        x, y = video_area()
        adb("shell", "input", "tap", str(x), str(y))
        time.sleep(1)
        button = find("Full screen")
    assert button is not None, "no full-screen button on the player"
    tap_node(button)
    settle(3)
    adb("shell", "input", "keyevent", "KEYCODE_MEDIA_PLAY")
    settle(2)


# --- phone ---------------------------------------------------------------

def phone(apk, out):
    os.makedirs(out, exist_ok=True)
    turn("portrait", out)
    fresh_start(apk)
    results = {}
    capture("home", out, results)
    tap("Browse"); wait_for("Videos"); settle(3); capture("browse", out, results)
    tap("Audio"); settle(4); capture("browse-audio", out, results)
    tap("Bible"); wait_for("Genesis", timeout=60); settle(2); capture("bible", out, results)
    tap("Genesis"); wait_for("1"); settle(2); capture("bible-book", out, results)
    adb("shell", "input", "keyevent", "KEYCODE_BACK"); settle()
    tap("Search"); settle(3); capture("search", out, results)
    tap("Library"); settle(3); capture("library", out, results)
    tap("Home"); settle(); tap("Settings"); settle(3); capture("settings", out, results)
    adb("shell", "input", "keyevent", "KEYCODE_BACK"); settle()
    open_player()
    adb("shell", "input", "keyevent", "KEYCODE_MEDIA_PAUSE"); settle()
    capture("player", out, results)
    # Phones: full screen turns the video sideways; leaving it turns back upright.
    press_fullscreen()
    assert orientation_now(out) == "landscape", "phone: full screen didn't turn the video sideways"
    screenshot(os.path.join(out, "player-fullscreen.png"))
    adb("shell", "input", "keyevent", "KEYCODE_BACK"); settle(4)
    assert orientation_now(out) == "portrait", "phone: leaving full screen didn't turn back upright"
    with open(os.path.join(out, "layout.json"), "w") as f:
        json.dump(results, f, indent=1, ensure_ascii=False)
    print(f"phone: {len(results)} screens captured")


def compare(base, pr):
    a = json.load(open(os.path.join(base, "layout.json")))
    b = json.load(open(os.path.join(pr, "layout.json")))
    failed = []
    for screen in sorted(set(a) | set(b)):
        if a.get(screen) == b.get(screen):
            print(f"  same   {screen}")
            continue
        failed.append(screen)
        print(f"  CHANGED {screen}")
        old = {tuple(x) for x in a.get(screen, [])}
        new = {tuple(x) for x in b.get(screen, [])}
        for x in sorted(old - new)[:15]:
            print("     -", x)
        for x in sorted(new - old)[:15]:
            print("     +", x)
    if failed:
        sys.exit(f"The phone layout changed on: {', '.join(failed)}")
    print("Phone layout identical on every screen.")


# --- tablet --------------------------------------------------------------

def assert_fills_screen(out, where):
    w, h = screenshot(os.path.join(out, "_now.png"))
    letterboxed = re.findall(r"letterboxReason=(\w+)", adb("shell", "dumpsys", "activity", "activities"))
    root = dump()
    app_nodes = nodes(root)
    assert app_nodes, f"{where}: the app isn't on screen"
    x1, y1, x2, y2 = bounds(app_nodes[0])
    assert not letterboxed, f"{where}: letterboxed ({letterboxed[0]})"
    assert x2 - x1 >= w * 0.98, f"{where}: the app is {x2 - x1} px wide on a {w} px screen"
    print(f"  ok  {where}: fills the {w}x{h} screen")


def tablet(apk, out):
    os.makedirs(out, exist_ok=True)
    turn("landscape", out)
    fresh_start(apk, ready="Home")  # (in landscape, Home's rows may start below the fold)
    checks = 0
    for target in ("landscape", "portrait"):
        turn(target, out)
        assert_fills_screen(out, f"Home, {target}"); checks += 1
        for tab in ("Home", "Browse", "Bible", "Library"):
            tap(tab); settle(4)
            screenshot(os.path.join(out, f"{target}-{tab.lower()}.png"))
    # The player: turning the tablet doesn't decide full screen; the button does.
    # (The normal player's top bar has "Minimize"; the full-screen one doesn't.)
    turn("portrait", out)
    open_player()
    screenshot(os.path.join(out, "portrait-player.png"))
    turn("landscape", out)
    assert find("Minimize") is not None, "turning the tablet sideways put the player in full screen"
    print("  ok  player, turned sideways: still the normal player"); checks += 1
    screenshot(os.path.join(out, "landscape-player.png"))
    turn("portrait", out)
    press_fullscreen()
    assert find("Minimize") is None, "the full-screen button didn't fill the screen"
    assert orientation_now(out) == "portrait", "full screen turned the tablet"
    print("  ok  full-screen button: video fills the screen, orientation kept"); checks += 1
    screenshot(os.path.join(out, "portrait-player-fullscreen.png"))
    turn("landscape", out)
    assert find("Minimize") is None, "turning the tablet left full screen"
    print("  ok  full screen kept when turned sideways"); checks += 1
    screenshot(os.path.join(out, "landscape-player-fullscreen.png"))
    adb("shell", "input", "keyevent", "KEYCODE_BACK"); settle(3)
    wait_for("Minimize", timeout=10)
    print("  ok  back leaves full screen"); checks += 1
    state = re.findall(r"state=PlaybackState \{state=(\w+)", adb("shell", "dumpsys", "media_session"))
    assert state and state[0] in ("PLAYING", "BUFFERING"), f"playback stopped while turning: {state[:1]}"
    print("  ok  playback carried on through every turn"); checks += 1
    print(f"tablet: {checks} checks passed")


if __name__ == "__main__":
    mode, *args = sys.argv[1:]
    {"phone": phone, "compare": compare, "tablet": tablet}[mode](*args)
