#!/usr/bin/env python3
"""Offline audit: the Archery custom-skill data files must be well-formed.

Every failure this catches is SILENT at runtime, which is why it exists:

  * CustomPerks.parse (CustomPerks.java:98-123) warns to the debug log and DROPS a
    malformed perk block. The skill then simply does not exist, and every
    Perks.Archery lookup in Lua returns nil.
  * A missing IGUI_perks_Archery key makes the skills panel render the raw key
    string, because PerkFactory.AddPerk resolves the display name through
    Translator.getText("IGUI_perks_" + translation) (PerkFactory.java:78).
  * A missing MultiplierConfig.Archery sandbox option is worse than silent. AddXP
    dereferences getOptionByName("MultiplierConfig." + perk) with NO null check
    (IsoGameCharacter.java:18212). That branch is reached whenever a game has
    MultiplierConfig.GlobalToggle set to false, so every Archery XP award would
    throw NPE. Perk.toString() returns the perk id (PerkFactory.java:322-325), so
    the required option name is exactly "MultiplierConfig.Archery".

Usage:  python RadArchery/tools/archery-skill-audit.py
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"

PERKS_FILE = MEDIA / "perks.txt"
SANDBOX_FILE = MEDIA / "sandbox-options.txt"
IGUI_FILE = MEDIA / "lua" / "shared" / "Translate" / "EN" / "IG_UI.json"

# Verbatim from Aiming's AddPerk call, PerkFactory.java:108. PerkFactory.AddPerk
# multiplies each by 1.5 internally (:79-88) -- these are the pre-multiplier values.
EXPECTED_XP = [50, 100, 200, 500, 1000, 2000, 3000, 4000, 5000, 6000]


def strip_comments(text):
    """PZ's ScriptParser.stripComments equivalent: /* */ and // forms."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def check_no_line_comments(path, defects):
    """A '//' comment destroys these files, so reject them outright.

    CustomPerks.readFile / CustomSandboxOptions.readFile build the content with
    stringBuilder.append(str) per line and NEVER append a newline
    (CustomPerks.java:84-86, CustomSandboxOptions.java:62-64). The file is therefore
    one single line by the time ScriptParser.stripComments sees it, so one '//'
    swallows the entire remainder of the file -- including the block it precedes.
    Use block comments instead.

    A '//' that already sits inside a well-formed /* ... */ block is harmless --
    the whole block is one comment either way, stripped as a unit by
    strip_comments -- so block-comment bodies are masked to blank space (keeping
    line numbers intact) before scanning for stray '//' outside them.
    """
    text = path.read_text(encoding="utf-8")
    masked = re.sub(r"/\*.*?\*/",
                    lambda m: re.sub(r"[^\n]", " ", m.group(0)),
                    text, flags=re.S)
    for number, line in enumerate(masked.splitlines(), start=1):
        if "//" in line:
            defects.append("{}:{} uses a '//' comment. The engine concatenates this file "
                           "without newlines, so everything after it is swallowed and the "
                           "whole file is lost. Use /* ... */ instead.".format(path.name, number))


def block_body(text, header):
    """Body of the `{...}` following `header`, or None if absent."""
    match = re.search(re.escape(header) + r"\s*\{(.*?)\}", text, flags=re.S)
    return match.group(1) if match else None


def block_values(body):
    """Comma-separated `key = value` pairs into a lowercased-key dict."""
    values = {}
    for chunk in body.split(","):
        if "=" in chunk:
            key, _, value = chunk.partition("=")
            values[key.strip().lower()] = value.strip()
    return values


def check_perks(defects):
    if not PERKS_FILE.exists():
        defects.append("MISSING {} -- the engine entry point for the whole skill; "
                       "without it Perks.Archery is nil.".format(PERKS_FILE))
        return
    check_no_line_comments(PERKS_FILE, defects)
    text = strip_comments(PERKS_FILE.read_text(encoding="utf-8"))

    if not re.search(r"\bVERSION\s*=\s*1\b", text):
        defects.append("perks.txt lacks 'VERSION = 1'. CustomPerks.parse "
                       "(CustomPerks.java:107) throws on any other value and the "
                       "whole file is dropped.")

    body = block_body(text, "perk Archery")
    if body is None:
        defects.append("perks.txt has no 'perk Archery { ... }' block.")
        return

    values = block_values(body)
    if values.get("parent") != "Firearm":
        defects.append("perk Archery parent is {!r}, expected 'Firearm'. The parent is "
                       "what groups it beside Aiming and Reloading in the skills panel "
                       "(ISCharacterInfo.lua:265-283).".format(values.get("parent")))
    if values.get("translation") != "Archery":
        defects.append("perk Archery translation is {!r}, expected 'Archery' to match "
                       "the IGUI_perks_Archery key.".format(values.get("translation")))

    for index, expected in enumerate(EXPECTED_XP, start=1):
        key = "xp{}".format(index)
        raw = values.get(key)
        if raw is None:
            defects.append("perk Archery is missing {}. CustomPerks.parsePerk "
                           "(CustomPerks.java:151-159) leaves an absent level at 0, "
                           "which makes that level instantly complete.".format(key))
        elif raw != str(expected):
            defects.append("perk Archery {} is {!r}, expected {!r} to match every other "
                           "skill's curve.".format(key, raw, str(expected)))


def check_sandbox(defects):
    if not SANDBOX_FILE.exists():
        defects.append("MISSING {} -- without MultiplierConfig.Archery, any Archery XP "
                       "award NPEs at IsoGameCharacter.java:18212 on a game with the "
                       "global XP multiplier toggle off.".format(SANDBOX_FILE))
        return
    check_no_line_comments(SANDBOX_FILE, defects)
    text = strip_comments(SANDBOX_FILE.read_text(encoding="utf-8"))

    if not re.search(r"\bVERSION\s*=\s*1\b", text):
        defects.append("sandbox-options.txt lacks 'VERSION = 1'; the file is dropped "
                       "(CustomSandboxOptions.java:85-100).")

    body = block_body(text, "option MultiplierConfig.Archery")
    if body is None:
        defects.append("sandbox-options.txt has no 'option MultiplierConfig.Archery' "
                       "block. SandboxOptions.newCustomOption (SandboxOptions.java:1115) "
                       "uses the block id verbatim as the option name, so this string "
                       "must match exactly.")
        return

    values = block_values(body)
    if values.get("type") != "double":
        defects.append("MultiplierConfig.Archery type is {!r}, expected 'double' to "
                       "match the vanilla per-skill multipliers "
                       "(SandboxOptions.java:1787).".format(values.get("type")))
    for key in ("min", "max", "default"):
        if key not in values:
            defects.append("MultiplierConfig.Archery is missing '{}'. "
                           "CustomDoubleSandboxOption.parse returns None unless min, max "
                           "and default are all present, and the option is then "
                           "dropped.".format(key))


def check_translation(defects):
    if not IGUI_FILE.exists():
        defects.append("MISSING {} -- the skills panel would show the raw string "
                       "'IGUI_perks_Archery'.".format(IGUI_FILE))
        return
    try:
        data = json.loads(IGUI_FILE.read_text(encoding="utf-8"))
    except ValueError as error:
        defects.append("{} is not valid JSON: {}".format(IGUI_FILE, error))
        return

    if "IGUI_perks_Archery" not in data:
        defects.append("{} has no 'IGUI_perks_Archery' key.".format(IGUI_FILE))
    if not any(key.startswith("HEADER_IG_UI_EN_") for key in data):
        defects.append("{} has no 'HEADER_IG_UI_EN_<modid>' marker key; B42 merges "
                       "translation categories across mods and expects one.".format(IGUI_FILE))


def main():
    defects = []
    check_perks(defects)
    check_sandbox(defects)
    check_translation(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
