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

import json
import os
import struct
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

# For MOD clips this also opens the .glb and checks two things a filename cannot
# tell you:
#
#   1. INTERNAL ACTION NAME. The engine keys its clip map by each clip's internal
#      action name (ModelManager merges every clip in a file into one map, which
#      AnimationPlayer.java:427 reads), not by filename. An export whose internal
#      name drifted from its filename would still warn 'Anim Clip not found'.
#
#   2. NON-ZERO DURATION. A zero-duration clip (a single keyframe) is a landmine
#      in any blend space. AnimLayer.findSyncTrack (AnimLayer.java:1047) picks the
#      highest-blend-weight track as the sync track without checking duration; then
#      AnimLayer.java:328 takes syncTrack.getCurrentTimeFraction(), which is
#      currentTime / duration -> 0.0/0.0 -> NaN, and AnimLayer.java:340 forces every
#      other looping track in the layer to that NaN fraction. PZMath.wrap guards a
#      zero range but not a NaN value, so every clip in the blend space ends up
#      sampling at NaN and the skeleton collapses. This is exactly what a
#      single-keyframe Bob_RadBow_Aim did to strafe-while-aiming: a held pose still
#      needs two keyframes.
#
# Vanilla .x clips are not parsed; only their presence is checked.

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


def glb_animations(path):
    """Map internal animation name -> duration in seconds, for one .glb.

    Reads only the glTF JSON chunk; durations come from each sampler's input
    accessor 'max', so the binary chunk never has to be decoded.
    """
    data = path.read_bytes()
    if data[:4] != b"glTF":
        return None
    offset, end, gltf = 12, len(data), None
    while offset < end:
        chunk_len, chunk_type = struct.unpack_from("<I4s", data, offset)
        if chunk_type == b"JSON":
            gltf = json.loads(data[offset + 8:offset + 8 + chunk_len].decode("utf-8"))
            break
        offset += 8 + chunk_len
    if gltf is None:
        return None

    accessors = gltf.get("accessors", [])
    durations = {}
    for anim in gltf.get("animations", []):
        longest = 0.0
        for sampler in anim.get("samplers", []):
            accessor = accessors[sampler["input"]] if sampler.get("input") is not None else {}
            bounds = accessor.get("max") or [0.0]
            longest = max(longest, float(bounds[0]))
        durations[anim.get("name", "")] = longest
    return durations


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

    # Mod clips only: verify the internal action name and a usable duration.
    defects = []
    for name in sorted(references):
        if name not in mod_index:
            continue
        animations = glb_animations(MOD_ANIMS / mod_index[name])
        if animations is None:
            defects.append("UNREADABLE {} -- not a parseable .glb".format(name))
            continue
        if name not in animations:
            defects.append(
                "NO-INTERNAL-CLIP {} -- file exists but contains no animation of "
                "that name (has: {}). The engine looks clips up by internal action "
                "name, so this warns 'Anim Clip not found' at runtime.".format(
                    name, ", ".join(sorted(animations)[:4]) or "none"))
        elif animations[name] <= 0.0:
            defects.append(
                "ZERO-DURATION {} -- single keyframe. In a blend space this becomes "
                "the sync track, getCurrentTimeFraction() returns 0/0 = NaN, and "
                "every other clip in the layer is forced to NaN time: the skeleton "
                "collapses. A held pose needs two keyframes.".format(name))

    for defect in defects:
        print(defect)

    unexpected = [n for n in unresolved if n not in EXPECTED_MISSING]
    if unexpected:
        print("FAIL {} unexpected missing clip(s)".format(len(unexpected)))
        return 1
    if defects:
        print("FAIL {} unusable clip(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
