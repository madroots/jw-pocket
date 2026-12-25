#!/usr/bin/env python3
"""Converts the Android app's string resources into the iPhone app's
Localizable.strings / Localizable.stringsdict, so both apps use the same words
and the same keys (the Android resource names).

Usage: python3 -I convert_strings.py <android-project-root> <ios-resources-dir>
"""
import os
import re
import sys
import xml.etree.ElementTree as ET

MODULES = ["app-phone/src/main/res", "core/src/main/res", "media/src/main/res"]
LANGS = ["en", "cs", "sk", "de", "es", "fr", "it", "pt", "pl", "nl", "hu", "ro", "ru", "uk"]
# Plurals whose count Android doesn't pass as an argument ("days · ended %1$s"); iOS passes the count
# first (tp), so their texts take each argument one place later.
COUNT_NOT_PASSED = {"runs_days_ended", "runs_days_finished"}


def android_to_ios(text: str) -> str:
    text = text.strip()
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        text = text[1:-1]
    text = text.replace("\\'", "'").replace('\\"', '"').replace("\\n", "\n").replace("\\@", "@").replace("\\?", "?")
    text = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m.group(1), 16)), text)
    text = re.sub(r"%(\d+\$)?s", lambda m: "%" + (m.group(1) or "") + "@", text)
    return text


def escape_strings(text: str) -> str:
    return text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def escape_xml(text: str) -> str:
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def inner_text(el) -> str:
    # Keeps text of nested tags such as <xliff:g>.
    return "".join(el.itertext())


def read(root: str, folder: str):
    strings, plurals = {}, {}
    for module in MODULES:
        d = os.path.join(root, module, folder)
        if not os.path.isdir(d):
            continue
        for name in sorted(os.listdir(d)):
            if not (name.startswith("strings") and name.endswith(".xml")):
                continue
            tree = ET.parse(os.path.join(d, name))
            for el in tree.getroot():
                key = el.get("name")
                if el.tag == "string" and key:
                    strings[key] = android_to_ios(inner_text(el))
                elif el.tag == "plurals" and key:
                    plurals[key] = {i.get("quantity"): android_to_ios(inner_text(i)) for i in el if i.tag == "item"}
    return strings, plurals


def write(out: str, lang: str, strings, plurals):
    d = os.path.join(out, f"{lang}.lproj")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "Localizable.strings"), "w", encoding="utf-8") as f:
        f.write("/* Generated from the Android app's resources by tools/convert_strings.py. */\n\n")
        for k in sorted(strings):
            f.write(f'"{k}" = "{escape_strings(strings[k])}";\n')
    with open(os.path.join(d, "Localizable.stringsdict"), "w", encoding="utf-8") as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n')
        for k in sorted(plurals):
            items = plurals[k]
            if k in COUNT_NOT_PASSED:
                if any(re.search(r"%(\d+\$)?d|%@", v) for v in items.values()):
                    sys.exit(f"{lang} {k}: expected only positional %n$@ arguments, got {items}")
                items = {q: re.sub(r"%(\d+)\$", lambda m: f"%{int(m.group(1)) + 1}$", v) for q, v in items.items()}
                outer = "%1$#@v@"
            # Positional texts ("%1$d videos · %2$@") keep positions; plain ones ("%d songs") don't.
            else:
                if not any(re.search(r"%(1\$)?d", v) for v in items.values()) and any("%" in v.replace("%%", "") for v in items.values()):
                    sys.exit(f"{lang} {k}: no count among the arguments; add it to COUNT_NOT_PASSED if Android leaves it out")
                outer = "%1$#@v@" if any("%1$" in v for v in items.values()) else "%#@v@"
            f.write(f"\t<key>{k}</key>\n\t<dict>\n\t\t<key>NSStringLocalizedFormatKey</key>\n\t\t<string>{outer}</string>\n")
            f.write("\t\t<key>v</key>\n\t\t<dict>\n\t\t\t<key>NSStringFormatSpecTypeKey</key>\n\t\t\t<string>NSStringPluralRuleType</string>\n")
            f.write("\t\t\t<key>NSStringFormatValueTypeKey</key>\n\t\t\t<string>d</string>\n")
            for q in ["zero", "one", "two", "few", "many", "other"]:
                if q in items:
                    # Plain %d inside a variable means the counted number; positional ones stay.
                    f.write(f"\t\t\t<key>{q}</key>\n\t\t\t<string>{escape_xml(items[q])}</string>\n")
            f.write("\t\t</dict>\n\t</dict>\n")
        f.write("</dict>\n</plist>\n")


def main():
    root, out = sys.argv[1], sys.argv[2]
    base_strings, base_plurals = read(root, "values")
    for lang in LANGS:
        if lang == "en":
            s, p = base_strings, base_plurals
        else:
            s, p = read(root, f"values-{lang}")
            # Anything not translated falls back to English, like on Android.
            s = {**base_strings, **s}
            p = {**base_plurals, **p}
        write(out, lang, s, p)
        print(lang, len(s), "strings,", len(p), "plurals")


if __name__ == "__main__":
    main()
