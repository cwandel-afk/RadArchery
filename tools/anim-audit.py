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
#   3. RIG OBJECT NAMES. The exporter's scene must still contain objects named
#      exactly 'Dummy01' and 'Translation_Data'. Both are EXACT-match lookups in
#      ImportedSkeleton.readSkeleton (ImportedSkeleton.java:57 and :77), and the
#      classic way to break them is to import the rig into a Blender scene that
#      already holds one: Blender uniquifies OBJECT names with a '.001' suffix
#      (bone names live inside the armature datablock, so they survive untouched
#      and 114 of 115 channels keep resolving -- which is what makes this so hard
#      to see). Losing 'Dummy01' sends FindNode down the null branch, which sets
#      bVehicle=true and falls back to rootBoneNode=<scene root>, so the whole
#      scene is collected as bones and the anim file supplies bind/skin-offset
#      matrices it is never meant to supply. The character renders ENORMOUS.
#      Losing 'Translation_Data' orphans the clip's displacement channel: that
#      bone is every node's default DEFERRED BONE (AnimNode.java:58), which
#      AnimLayer.java:984 hands to AnimationPlayer.java:453 and which
#      calculateDeferredMovement -> IsoGameCharacter.java:1592 turns into actual
#      character displacement. Without it the character animates in place and
#      never travels. Do NOT try to disprove that by grepping the jar for the
#      string -- the consumer reaches the bone through params.deferredBoneName and
#      never spells it. Both names broke together in the 2026-08-25 prone crawl.
#
# Vanilla .x clips are not parsed; only their presence is checked.

# Exact-match rig objects. See note 3 above.
RIG_OBJECTS = ("Dummy01", "Translation_Data")

# Clips deliberately referenced before they are authored. Every such name is a
# tolerated 'Anim Clip not found' warning at runtime.
#
# EMPTY, and it should stay that way: the whole bow clip set is authored. Before
# adding a name here, check what kind of node references it. A missing clip on a
# LOCOMOTION node degrades harmlessly (bind pose, and its events cannot fire). A
# missing clip on an ACTION node such as actions/LoadBow.xml HANGS THE PLAYER,
# because the action waits on a loadFinished event that a non-existent
# AnimationTrack can never deliver.
EXPECTED_MISSING = set()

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


def glb_json(path):
    """The glTF JSON chunk of one .glb, or None if it is not parseable."""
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
    return gltf


def glb_animations(path, gltf=None):
    """Map internal animation name -> duration in seconds, for one .glb.

    Durations come from each sampler's input accessor 'max', so the binary chunk
    never has to be decoded.
    """
    if gltf is None:
        gltf = glb_json(path)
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
        clip_path = MOD_ANIMS / mod_index[name]
        gltf = glb_json(clip_path)
        animations = glb_animations(clip_path, gltf) if gltf is not None else None
        if animations is None:
            defects.append("UNREADABLE {} -- not a parseable .glb".format(name))
            continue

        node_names = [n.get("name", "") for n in gltf.get("nodes", [])]
        for required in RIG_OBJECTS:
            if required in node_names:
                continue
            suffixed = sorted(n for n in node_names
                              if n.split(".")[0] == required and n != required)
            defects.append(
                "RIG-OBJECT-RENAMED {} -- no object named exactly '{}'{}. The "
                "engine resolves this name exactly (ImportedSkeleton.java:57/:77); "
                "re-export from a Blender scene holding a single copy of the rig, "
                "or rename the object back. Losing Dummy01 renders the character "
                "enormous; losing Translation_Data leaves it animating in place, "
                "never travelling.".format(
                    name, required,
                    " (found {} instead)".format(", ".join(suffixed))
                    if suffixed else ""))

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
