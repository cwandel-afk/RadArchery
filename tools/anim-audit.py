#!/usr/bin/env python3
"""Offline audit: every m_AnimName referenced by a RadArchery AnimSets node must
resolve to a clip file.

The engine loads media/anims_X/Bob/<m_AnimName>.glb for mod clips and the vanilla
.x files for stock clips, so a typo in a node file is silent at parse time and only
shows up as an 'Anim Clip not found' warning in console.txt at runtime. This checks
it without launching the game.

Usage:  python RadArchery/tools/anim-audit.py
        RADARCHERY_VANILLA_ANIMS=<path> python RadArchery/tools/anim-audit.py
"""

import os
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

# Clips the user has not authored yet. Nodes are wired to them on purpose; these
# are the only tolerated 'Anim Clip not found' warnings. Remove a name from here
# once its .glb lands.
EXPECTED_MISSING = {
    "Bob_RadBow_Reload",
    "Bob_RadSprint_Bow",
}

DEFAULT_VANILLA_ANIMS = (
    r"D:/SteamLibrary/steamapps/common/ProjectZomboid/media/anims_X/Bob"
)

MOD_ROOT = Path(__file__).resolve().parent.parent
ANIMSETS = MOD_ROOT / "42" / "media" / "AnimSets"
MOD_ANIMS = MOD_ROOT / "42" / "media" / "anims_X" / "Bob"


def clip_index(directory):
    """Map lowercased clip stem -> filename, for one anims directory."""
    index = {}
    if not directory.is_dir():
        return index
    for entry in directory.iterdir():
        if entry.is_file():
            index[entry.stem.lower()] = entry.name
    return index


def referenced_names():
    """Every non-empty m_AnimName in every mod AnimSets XML, with its source file."""
    found = {}
    for path in sorted(ANIMSETS.rglob("*.xml")):
        try:
            tree = ET.parse(path)
        except ET.ParseError as exc:
            print("PARSE-ERROR {}: {}".format(path, exc))
            sys.exit(2)
        for element in tree.iter("m_AnimName"):
            name = (element.text or "").strip()
            if name:
                found.setdefault(name, set()).add(
                    str(path.relative_to(MOD_ROOT)).replace("\\", "/")
                )
    return found


def main():
    vanilla_dir = Path(os.environ.get("RADARCHERY_VANILLA_ANIMS", DEFAULT_VANILLA_ANIMS))
    mod_index = clip_index(MOD_ANIMS)
    vanilla_index = clip_index(vanilla_dir)

    if not vanilla_index:
        print("WARN vanilla anims not found at {} -- vanilla clip names will be "
              "reported as MISSING. Set RADARCHERY_VANILLA_ANIMS.".format(vanilla_dir))

    references = referenced_names()
    if not references:
        print("FAIL no m_AnimName references found under {} -- "
              "the scan is broken, not the graph".format(ANIMSETS))
        return 1
    unresolved = []
    for name in sorted(references):
        key = name.lower()
        if key not in mod_index and key not in vanilla_index:
            unresolved.append(name)

    for name in unresolved:
        print("MISSING {}  <- {}".format(name, ", ".join(sorted(references[name]))))

    print("resolved {} / referenced {}".format(
        len(references) - len(unresolved), len(references)))

    unexpected = [n for n in unresolved if n not in EXPECTED_MISSING]
    if unexpected:
        print("FAIL {} unexpected missing clip(s)".format(len(unexpected)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
