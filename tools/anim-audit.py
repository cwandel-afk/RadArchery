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

# WHAT THIS CANNOT CHECK: the engine keys its clip map by each clip's INTERNAL
# action name (ModelManager.addAnimationClip -> the HashMap that
# AnimationPlayer.play() at AnimationPlayer.java:427 reads), not by filename. This
# script only proves that a FILE with a matching name exists. An export whose
# internal action name drifted from its filename would pass here and still warn
# 'Anim Clip not found' at runtime. Keeping internal name == filename on every
# export is the invariant that makes this check meaningful.

# Clips the user has not authored yet. Nodes are wired to them on purpose; these
# are the only tolerated 'Anim Clip not found' warnings. Remove a name from here
# once its .glb lands.
EXPECTED_MISSING = {
    # Not authored yet. NO node currently references it: LoadBow.xml and
    # UnloadBow.xml were temporarily pointed at Bob_Reload_Crossbow because a
    # missing clip on a reload node hangs the Reload action forever. This entry
    # stays so the allowance is already correct when the clip lands and those two
    # m_AnimName lines are swapped back.
    "Bob_RadBow_Reload",
    # Not authored yet, and sprint/sprint_bow.xml still points at it: a missing
    # sprint clip degrades harmlessly (bind pose, and the node's two Footstep
    # events cannot fire, so bow sprinting is silent).
    "Bob_RadSprint_Bow",
}

DEFAULT_VANILLA_ANIMS = (
    r"D:/SteamLibrary/steamapps/common/ProjectZomboid/media/anims_X/Bob"
)

MOD_ROOT = Path(__file__).resolve().parent.parent
ANIMSETS = MOD_ROOT / "42" / "media" / "AnimSets"
MOD_ANIMS = MOD_ROOT / "42" / "media" / "anims_X" / "Bob"


def clip_index(directory, fold_case):
    """Map clip stem -> filename, for one anims directory.

    fold_case=False (MOD clips): keys keep their exact case. The engine's clip
    lookup is a case-SENSITIVE HashMap get, and the mod owns its own filenames,
    so a case mismatch in a node file is a real defect and must fail here.

    fold_case=True (VANILLA clips): keys are lowercased. Vanilla ships mixed-case
    stems and both .x and .X, and node files spell vanilla clip names
    inconsistently, so matching those exactly would produce false failures on
    clips that do load fine in game.
    """
    index = {}
    if not directory.is_dir():
        return index
    for entry in directory.iterdir():
        if entry.is_file():
            key = entry.stem.lower() if fold_case else entry.stem
            index[key] = entry.name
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
    mod_index = clip_index(MOD_ANIMS, fold_case=False)
    vanilla_index = clip_index(vanilla_dir, fold_case=True)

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
        # Mod clips: exact match. Vanilla clips: case-insensitive. See clip_index.
        if name not in mod_index and name.lower() not in vanilla_index:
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
