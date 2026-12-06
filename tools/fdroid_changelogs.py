#!/usr/bin/env python3
"""Writes the F-Droid changelogs for the version in gradle.properties from a release's notes.json.

    python3 tools/fdroid_changelogs.py /path/to/notes.json

notes.json is the file attached to each GitHub release ({"en": "- ...", "cs": "- ...", ...}, all
14 languages). Each app gets <app>/fastlane/metadata/android/<locale>/changelogs/<versionCode>.txt;
commit them with the version bump, in the commit the release tag points at.
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APPS = ("app-phone", "app-tv")
LANGUAGES = ("en", "cs", "sk", "de", "es", "fr", "it", "pt", "pl", "nl", "hu", "ro", "ru", "uk")
LIMIT = 500  # F-Droid's limit for a changelog


def locale(language: str) -> str:
    return "en-US" if language == "en" else language


def main() -> None:
    notes = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
    missing = [lang for lang in LANGUAGES if not notes.get(lang, "").strip()]
    if missing:
        sys.exit(f"notes.json has no notes in: {', '.join(missing)}")
    props = dict(line.split("=", 1) for line in (ROOT / "gradle.properties").read_text().splitlines() if "=" in line and not line.startswith("#"))
    code = props["appVersionCode"].strip()
    for lang in LANGUAGES:
        text = notes[lang].strip() + "\n"
        if len(text) > LIMIT:
            sys.exit(f"{lang}: {len(text)} characters, F-Droid allows {LIMIT}")
        for app in APPS:
            out = ROOT / app / "fastlane/metadata/android" / locale(lang) / "changelogs" / f"{code}.txt"
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_text(text, encoding="utf-8")
    print(f"changelogs/{code}.txt for {len(APPS)} apps in {len(LANGUAGES)} languages")


if __name__ == "__main__":
    main()
