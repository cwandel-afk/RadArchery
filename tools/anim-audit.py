#!/usr/bin/env python3
"""Offline audit: every m_AnimName referenced by a RadArchery AnimSets node must
resolve to a clip file.

The engine loads media/anims_X/Bob/<m_AnimName>.glb for mod clips and the vanilla
.x files for stock clips, so a typo in a node file is silent at parse time and only
shows up as an 'Anim Clip not found' warning in console.txt at runtime. This checks
it without launching the game.

It also owns ROOT MOTION, because in PZ the clip's root travel IS the character's
ground speed and a wrong one is silent: sprint, the four sneak gaits and the walk
node all shipped at up to +60% of vanilla while animating perfectly. See the ROOT
MOTION block below and section 7 of 2026-08-24-movement-animation-fixes.md (Obsidian vault).

Usage:  python RadArchery/tools/anim-audit.py
        RADARCHERY_VANILLA_ANIMS=<path> python RadArchery/tools/anim-audit.py
        RADARCHERY_VANILLA_ANIMSETS=<path> python RadArchery/tools/anim-audit.py
"""

import hashlib
import json
import math
import os
import re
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

# Vanilla AnimSets, for the per-corner root-travel comparison below. Same override
# convention as DEFAULT_VANILLA_ANIMS.
DEFAULT_VANILLA_ANIMSETS = (
    r"D:/SteamLibrary/steamapps/common/ProjectZomboid/media/AnimSets/player"
)

# ---------------------------------------------------------------------------
# ROOT MOTION -- the clip IS the speed
# ---------------------------------------------------------------------------
# PZ does not pick a movement speed in code and then play a matching animation. It
# reads how far the clip's Translation_Data bone slid this frame and physically
# moves the character that far. The chain is spelled out in
# .claude/rules/animation-clips.md; the short form is AnimNode.java:58 defaults
# every node's deferred bone to Translation_Data, AnimationTrack maps the bone
# position to the ground plane, and calculateDeferredMovement ->
# IsoGameCharacter.java:1592 displaces the character by it.
#
# So a locomotion node is a small grid of clips and THE MIX IS THE SPEED. Vanilla
# parks a SLOWER clip on the low-WalkSpeed and injured corners; point every corner
# at one full-speed clip and there is nothing to blend down into, so a slowed, hurt
# or encumbered character keeps covering ground at full pace. That shipped --
# sprint, both sneak-runs, both sneak-walks and walk slot 6, up to +60% over the
# same character holding a rifle -- and it is invisible from every angle a developer
# normally looks: the character animates correctly, nothing reaches console.txt, and
# only a stopwatch against a vanilla firearm shows it. Fixed 2026-08-26. The checks
# below are section 7 of 2026-08-24-movement-animation-fixes.md (Obsidian vault) and exist
# so it cannot come back silently.
#
# THE PER-SLOT <m_SpeedScale> IS NOT A LEVER. AnimLayer.startLiveNodeTracks
# (:911-950) reads the NODE's m_SpeedScale once (:913) and passes that one value to
# every blend track it starts, so the value inside <m_2DBlends> is ignored. A clip's
# own root travel is the only thing that sets its corner's speed.

# Distance is measured the way the engine measures it: AnimationClip
# .getTranslationLength takes sqrt(dx^2 + dz^2) between the FIRST AND LAST
# KEYFRAMES ONLY. Y is genuinely unused (BoneAxis.Y maps the bone to (x, -z)), so
# it is excluded here rather than folded into a 3D distance.
#
# SIGN IS DELIBERATELY NOT CHECKED. The mod's clips run Z positive where vanilla's
# run Z negative, and X the same way round on both sides; that inversion is
# consistent across all ten measured pairs and the shipped set demonstrably walks
# forwards in game, so a direction rule derived from the sign would be a guess
# dressed as a check. animation-clips.md records that an earlier strafe rule was
# written, measured against the shipped set, found false and REMOVED rather than
# carried with an exception list. Same discipline here.
TRAVEL_SCALE = 100.0     # mod clips are centimetres, vanilla clips metres

# Root travel agreement, percent. Every authored bow clip sits within 0.4% of its
# vanilla reference; 1% leaves room for export rounding without hiding a real gap
# (the smallest genuine defect this class produced was 12%).
TRAVEL_TOL_PCT = 1.0

# Every LOCOMOTION clip is 3200 ticks at 4800 ticks/sec -- vanilla and this mod
# alike. 16 frames at 24fps, 20 at 30fps. The 2D blends depend on that uniformity:
# AnimLayer.findSyncTrack picks the highest-weight track and AnimLayer.java:328/:340
# force every other looping track in the layer to that track's TIME FRACTION, so a
# clip of a different length in the same blend space plays at the wrong phase.
#
# THIS IS NOT A GLOBAL RULE, and reading it as one blocks a change it should not.
# Vanilla's ACTION clips are whatever length the action takes: Bob_Reload_Shotgun_Load
# 0.700s, Bob_Reload_Handgun_Load 1.500s, Bob_Reload_Rifle_Load 1.733s,
# Bob_Reload_DBShotgun_Load 2.133s, Bob_Reload_Shotgun 4.000s. This mod's own
# Bob_RadReload_Bow is 2.033s. The check below already derives the exemption
# correctly -- only a clip sharing a blend space with a DIFFERENT clip can be forced
# out of phase by a sync track -- so it was only this comment that overstated it.
CLIP_SECONDS = 2.0 / 3.0
LENGTH_TOL_SECONDS = 0.002

# Mod clip pairs allowed to hold identical animation content.
#
# EMPTY, and every entry would cost something: a duplicate is exactly how the walk
# light limp shipped as a copy of the RUN light limp, playing a running limp cycle
# at 1.5x vanilla speed under the walk name for months. Key is a frozenset of the
# two clip stems, value the reason.
DUPLICATE_ALLOW = {}

# Blend slots knowingly holding a clip the mod never authored for that corner,
# keyed by (node path relative to AnimSets/player, 1-based slot number).
#
# EVERY ENTRY HERE IS A REAL SPEED DEFECT. They are tolerated because they predate
# the 2026-08-26 movement pass and sit in the strafe nodes, which that pass did not
# cover -- not because they are correct. Each node's header comment already says the
# slot borrows the nearest clip on hand. DO NOT add to this table to silence a new
# failure: author the clip, or repoint the slot at one that already fits.
BORROWED_SLOTS = {
    ("strafe/strafeRifle_bow.xml", 2): (
        "Bob_RadWalk_Bow borrowed for the forward walk-while-aiming corner. "
        "Vanilla puts Bob_WalkAimRifle there at 59.06, so aimed forward strafing "
        "covers ~60% too much ground. Needs an authored walk-aim bow clip."),
    ("strafe/strafeRifle_NoAim_bow.xml", 2): (
        "the same borrow unaimed: vanilla's Bob_WalkNoAimRifle is 59.06 against "
        "Bob_RadWalk_Bow's 94.75."),
    ("strafe/strafeRifle_NoAim_bow.xml", 3): (
        "the BACKWARD corner (0.00, -1.00) borrows the forward walk too. Note the "
        "aimed sibling strafe/strafeRifle_bow.xml fills the same slot with "
        "Bob_RadWalkBwdAimRifle_Bow and measures within 0.3%, and that clip's Z "
        "runs the opposite way to Bob_RadWalk_Bow's -- so this slot disagrees with "
        "its own sibling on direction as well as on distance."),
}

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


def glb_chunks(path):
    """(glTF JSON, binary chunk) for one .glb, or (None, None).

    glb_json above stops at the JSON chunk because it never needs keyframe values.
    The root-motion checks do, so this reads both.
    """
    data = path.read_bytes()
    if data[:4] != b"glTF":
        return None, None
    offset, end, gltf, binary = 12, len(data), None, b""
    while offset < end:
        chunk_len, chunk_type = struct.unpack_from("<I4s", data, offset)
        body = data[offset + 8:offset + 8 + chunk_len]
        if chunk_type == b"JSON":
            gltf = json.loads(body.decode("utf-8"))
        elif chunk_type.startswith(b"BIN"):
            binary = body
        offset += 8 + chunk_len
    return gltf, binary


_COMPONENT = {5120: ("b", 1), 5121: ("B", 1), 5122: ("h", 2),
              5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}
_COUNT = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def accessor_values(gltf, binary, index):
    """Decode one glTF accessor into a list of tuples."""
    acc = gltf["accessors"][index]
    fmt, size = _COMPONENT[acc["componentType"]]
    count = _COUNT[acc["type"]]
    view = gltf["bufferViews"][acc["bufferView"]]
    base = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    stride = view.get("byteStride") or size * count
    return [struct.unpack_from("<" + fmt * count, binary, base + i * stride)
            for i in range(acc["count"])]


def ground_distance(first, last):
    """The engine's own measure: sqrt(dx^2 + dz^2) between two keyframes."""
    dx = last[0] - first[0]
    dz = last[2] - first[2]
    return math.sqrt(dx * dx + dz * dz)


def glb_root_motion(path, clip_name):
    """(travel, z_sign, duration, pose fingerprint) for one mod clip, or None.

    'travel' is ground_distance across the whole clip -- the quantity the engine
    integrates into character displacement.

    The POSE FINGERPRINT hashes every channel EXCEPT the root one. Two clips
    sharing it are the same pose sequence differing only in how far they travel,
    i.e. one was built by rescaling the other's root track. Vanilla's own _Slow
    clips are not built that way -- only 7-23 of 35-45 bones' rotation curves match
    their fast counterpart -- because the leg cycle has to plant at the distance the
    root actually covers. A rescaled copy moves at the right speed with the feet
    skating, which is a real defect but a cosmetic one, so it is reported as a NOTE
    rather than a failure.
    """
    gltf, binary = glb_chunks(path)
    if gltf is None:
        return None
    for anim in gltf.get("animations", []):
        if anim.get("name") != clip_name:
            continue
        duration = 0.0
        for sampler in anim.get("samplers", []):
            bounds = gltf["accessors"][sampler["input"]].get("max") or [0.0]
            duration = max(duration, float(bounds[0]))
        channels = []
        for channel in anim.get("channels", []):
            target = channel["target"]
            if target.get("node") is None:
                continue
            channels.append((gltf["nodes"][target["node"]].get("name", ""),
                             target["path"], channel["sampler"]))
        travel, z_sign, pose = 0.0, 0, hashlib.sha1()
        for bone, path_name, sampler_index in sorted(channels):
            values = accessor_values(
                gltf, binary, anim["samplers"][sampler_index]["output"])
            if bone == "Translation_Data" and path_name == "translation":
                travel = ground_distance(values[0], values[-1])
                delta_z = values[-1][2] - values[0][2]
                z_sign = (delta_z > 0.01) - (delta_z < -0.01)
                continue
            pose.update(bone.encode())
            pose.update(path_name.encode())
            pose.update(repr(values).encode())
        return travel, z_sign, duration, pose.hexdigest()
    return None


def x_root_motion(path):
    """(travel, duration) for one vanilla .X clip, or None.

    Vanilla ships TEXT .x files ('xof 0303txt'). The frame displacement lives in
    the Animation block that references the Translation_Data frame, in its
    AnimationKey of key type 2 (position). Ticks run at 4800/sec, so vanilla's
    universal 3200-tick clip is the same 0.6667s the mod exports.
    """
    try:
        text = path.read_text(errors="replace")
    except OSError:
        return None
    for match in re.finditer(r"Animation\s*\{", text):
        index, depth = match.end(), 1
        while depth and index < len(text):
            depth += (text[index] == "{") - (text[index] == "}")
            index += 1
        block = text[match.end():index - 1]
        reference = re.search(r"\{\s*([A-Za-z0-9_]+)\s*\}", block)
        if not reference or reference.group(1) != "Translation_Data":
            continue
        for key in re.finditer(
                r"AnimationKey[^{]*\{\s*(\d+);\s*(\d+);(.*?)\}", block, re.S):
            if key.group(1) != "2":
                continue
            frames = re.findall(
                r"(\d+);3;([-\d.]+),([-\d.]+),([-\d.]+);;", key.group(3))
            if not frames:
                return None
            first = tuple(float(v) for v in frames[0][1:])
            last = tuple(float(v) for v in frames[-1][1:])
            return ground_distance(first, last), int(frames[-1][0]) / 4800.0
    return None


def node_blend_slots(root):
    """The m_AnimName of every <m_2DBlends> slot, in file order."""
    return [(slot.findtext("m_AnimName") or "").strip()
            for slot in root.findall("m_2DBlends")]


def vanilla_node_index(animsets_dir):
    """(state directory, lowercased m_Name) -> vanilla node path.

    The mod deliberately names each of its nodes after the vanilla node it shadows
    -- a transition is matched against the DESTINATION node's name
    (AnimNode.java:224), so a uniquely named node would be unreachable by every
    transition in the game. That convention is what makes this lookup possible:
    same state folder plus same m_Name means the same blend space. And vanilla's
    own weapon variants override their base node's slots POSITIONALLY (see
    movement/walkrifle.xml, x_extends="defaultWalk.xml", which respells six
    m_AnimName values and nothing else), so slot i means slot i on both sides.
    """
    index = {}
    if not animsets_dir.is_dir():
        return index
    for path in sorted(animsets_dir.rglob("*.xml")):
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError:
            continue
        name = (root.findtext("m_Name") or "").strip().lower()
        if name:
            index.setdefault((path.parent.name.lower(), name), path)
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


def root_motion_audit(mod_index, vanilla_dir):
    """The four root-motion checks. Returns (defects, notes).

    A. LENGTH      every clip is 0.6667s, unless it is the sole occupant of every
                   blend space it appears in (nothing to desync against).
    B. DUPLICATES  no two mod clips hold identical animation content.
    C. CORNERS     no blend corner carries MORE root travel than the corner vanilla
                   puts there -- i.e. the speed axis has not been flattened.
    D. CLIPS       each mod clip's travel matches its vanilla reference x100, where
                   the node wiring names that reference unambiguously.

    A and B are self-contained. C and D read the vanilla clips and AnimSets, and
    are skipped with a loud note when either is not found.

    That skip is a narrow safety net, NOT a way to run this tool without the game:
    the reference check earlier in main() already fails on every vanilla clip name
    a mod node mentions when the anims folder is missing, so it returns before this
    ever runs. The skip really only covers an AnimSets folder that moved.
    """
    defects, notes = [], []
    animsets_dir = Path(os.environ.get(
        "RADARCHERY_VANILLA_ANIMSETS", DEFAULT_VANILLA_ANIMSETS))

    # Measure every mod clip once.
    measured = {}
    for name, filename in sorted(mod_index.items()):
        motion = glb_root_motion(MOD_ANIMS / filename, name)
        if motion is not None:
            measured[name] = motion

    # ---- A. LENGTH ---------------------------------------------------------
    # Which clips share a blend space with a DIFFERENT clip? Only those are held to
    # the 0.6667s rule: the sync-track machinery forces one time fraction on every
    # looping track in a layer, so a lone clip cannot be forced out of phase by
    # anything. Deriving the exemption beats an allow-list by name -- it starts
    # failing the moment someone mixes the odd-length clip with a normal one.
    mixed = set()
    for path in sorted(ANIMSETS.rglob("*.xml")):
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError:
            continue
        slots = [s for s in node_blend_slots(root) if s]
        if len(set(slots)) > 1:
            mixed.update(slots)
    for name, (_, _, duration, _) in sorted(measured.items()):
        if abs(duration - CLIP_SECONDS) <= LENGTH_TOL_SECONDS:
            continue
        if name not in mixed:
            notes.append(
                "length {} is {:.4f}s, not {:.4f}s -- tolerated because it is the "
                "only clip in every blend space it occupies, so no sync track can "
                "force it out of phase. Mixing it with a 0.6667s clip makes this a "
                "failure.".format(name, duration, CLIP_SECONDS))
            continue
        defects.append(
            "CLIP-LENGTH {} is {:.4f}s, not {:.4f}s, and shares a blend space with "
            "other clips. AnimLayer forces every looping track in the layer to the "
            "sync track's TIME FRACTION (:328/:340), so an odd-length clip plays at "
            "the wrong phase against its neighbours.".format(
                name, duration, CLIP_SECONDS))

    # ---- B. DUPLICATES -----------------------------------------------------
    # Content, not bytes. Byte-identity is what the walk light limp shipped as, but
    # it survives only until someone re-exports; identical channel data catches the
    # same mistake through a re-export under a different name.
    by_content = {}
    for name, filename in sorted(mod_index.items()):
        gltf, binary = glb_chunks(MOD_ANIMS / filename)
        if gltf is None or name not in measured:
            continue
        travel, _, duration, pose = measured[name]
        digest = hashlib.sha1(
            "{}|{:.6f}|{:.6f}".format(pose, travel, duration).encode()).hexdigest()
        by_content.setdefault(digest, []).append(name)
    for names in by_content.values():
        if len(names) < 2:
            continue
        for i, first in enumerate(names):
            for second in names[i + 1:]:
                if frozenset((first, second)) in DUPLICATE_ALLOW:
                    continue
                defects.append(
                    "DUPLICATE-CLIP {} and {} hold identical animation content. "
                    "One of them is an export under the wrong name -- that is how "
                    "Bob_RadWalkLightLimpL_Bow shipped as a copy of the RUN light "
                    "limp, playing a running cycle at 1.5x vanilla walk speed. Add "
                    "to DUPLICATE_ALLOW only with a reason.".format(first, second))

    # Same pose, different root track: a slow clip built by rescaling a fast one.
    # The 2% floor keeps out the two strafe pairs, which share a pose deliberately
    # (strafeRifle_bow.xml's header explains why the aimed and unaimed cardinal
    # strafes are the same drawn-bow pose) and travel within 0.1% of each other --
    # those are one clip under two names, not a rescale.
    by_pose, rescaled = {}, []
    for name, (travel, _, _, pose) in sorted(measured.items()):
        by_pose.setdefault(pose, []).append((name, travel))
    for group in by_pose.values():
        if len(group) < 2:
            continue
        group.sort(key=lambda pair: -pair[1])
        (fast, fast_travel), (slow, slow_travel) = group[0], group[-1]
        if fast_travel <= 0.01 or slow_travel / fast_travel > 0.98:
            continue
        rescaled.append("{} ({:.2f}) from {} ({:.2f})".format(
            slow, slow_travel, fast, fast_travel))
    if rescaled:
        notes.append(
            "{} clip(s) differ from another clip ONLY in the Translation_Data "
            "channel, so their root was rescaled rather than the gait authored: {}. "
            "They cover the right ground with the feet skating -- vanilla's own "
            "_Slow clips share just 7-23 of 35-45 bones' rotation curves with their "
            "fast counterpart, because the leg cycle has to plant at the distance "
            "the root actually covers. Cosmetic, not a speed defect.".format(
                len(rescaled), "; ".join(rescaled)))

    # ---- C / D. against vanilla -------------------------------------------
    vanilla_index = clip_index(vanilla_dir, fold_case=True)
    vanilla_nodes = vanilla_node_index(animsets_dir)
    if not vanilla_index or not vanilla_nodes:
        notes.append(
            "SKIPPED the per-corner and per-clip travel checks: vanilla clips or "
            "AnimSets not found ({} / {}). Set RADARCHERY_VANILLA_ANIMS and "
            "RADARCHERY_VANILLA_ANIMSETS. These two are the ones that catch a "
            "flattened speed axis, so a green run without them proves less."
            .format(vanilla_dir, animsets_dir))
        return defects, notes

    vanilla_travel = {}

    def vanilla_clip_travel(name):
        if name not in vanilla_travel:
            filename = vanilla_index.get(name.lower())
            motion = x_root_motion(vanilla_dir / filename) if filename else None
            vanilla_travel[name] = motion[0] if motion else None
        return vanilla_travel[name]

    references = {}   # mod clip -> {vanilla clip names it stands in for}
    unmatched = []
    for path in sorted(ANIMSETS.rglob("*.xml")):
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError:
            continue
        mod_slots = node_blend_slots(root)
        if not mod_slots:
            continue
        rel = str(path.relative_to(ANIMSETS / "player")).replace("\\", "/")
        key = (path.parent.name.lower(),
               (root.findtext("m_Name") or "").strip().lower())
        vanilla_path = vanilla_nodes.get(key)
        if vanilla_path is None:
            unmatched.append((rel, key[1]))
            continue
        vanilla_slots = node_blend_slots(ET.parse(vanilla_path).getroot())
        for number, (mod_clip, vanilla_clip) in enumerate(
                zip(mod_slots, vanilla_slots), 1):
            if mod_clip not in measured or not vanilla_clip:
                continue
            expected = vanilla_clip_travel(vanilla_clip)
            if expected is None:
                continue
            references.setdefault(mod_clip, set()).add(vanilla_clip)
            actual = measured[mod_clip][0]
            ceiling = expected * TRAVEL_SCALE * (1.0 + TRAVEL_TOL_PCT / 100.0)
            if actual <= ceiling:
                continue
            excess = (actual / (expected * TRAVEL_SCALE) - 1.0) * 100.0 \
                if expected > 0 else float("inf")
            reason = BORROWED_SLOTS.get((rel, number))
            message = (
                "{} slot {} holds {} at {:.2f}, where vanilla {} puts {} at "
                "{:.2f} -- {:+.1f}%. The corner covers more ground than vanilla's, "
                "so the speed axis is flattened there.".format(
                    rel, number, mod_clip, actual, vanilla_path.name,
                    vanilla_clip, expected * TRAVEL_SCALE, excess))
            if reason:
                notes.append("TOLERATED " + message + " Known: " + reason)
            else:
                defects.append("FLAT-CORNER " + message)

    for rel, name in unmatched:
        notes.append(
            "no vanilla counterpart for {} (node '{}') -- it shadows a third-party "
            "node, so there is no vanilla corner to measure against. "
            "node-selection-audit.py owns those.".format(rel, name))

    # D: a clip whose slots all point at ONE vanilla clip has an unambiguous
    # reference, and must match it both ways. Where the wiring gives a clip two
    # different references (Bob_RadWalk_Bow stands in for the rifle walk in the
    # locomotion nodes and for the walk-aim clips in the strafe nodes) there is no
    # single right answer, so only the one-sided corner check above applies.
    for mod_clip, vanilla_clips in sorted(references.items()):
        if len(vanilla_clips) != 1:
            continue
        vanilla_clip = next(iter(vanilla_clips))
        expected = vanilla_clip_travel(vanilla_clip) * TRAVEL_SCALE
        actual = measured[mod_clip][0]
        if expected < 0.01:
            continue
        error = (actual / expected - 1.0) * 100.0
        if abs(error) <= TRAVEL_TOL_PCT:
            continue
        defects.append(
            "CLIP-TRAVEL {} travels {:.2f} where its only reference {} travels "
            "{:.2f} ({:+.1f}%). Root travel is the character's ground speed, so "
            "this plays correctly and moves wrong.".format(
                mod_clip, actual, vanilla_clip, expected, error))

    return defects, notes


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

    # Root motion. Kept after the checks above because it assumes every reference
    # already resolves and every internal name is right.
    motion_defects, motion_notes = root_motion_audit(mod_index, vanilla_dir)
    print("\n=== root motion ({} clip(s) measured) ===".format(
        sum(1 for n in mod_index if (MOD_ANIMS / mod_index[n]).is_file())))
    for note in motion_notes:
        print("  note: {}".format(note))
    for defect in motion_defects:
        print("  {}".format(defect))
    if motion_defects:
        print("FAIL {} root-motion defect(s)".format(len(motion_defects)))
        return 1

    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
