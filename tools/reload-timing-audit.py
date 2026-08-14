#!/usr/bin/env python3
"""Offline audit: the server's nock timer must match the nock ANIMATION.

THE BUG THIS EXISTS TO PREVENT is multiplayer-only and looks like an art problem rather
than a code one, which is what makes it expensive: the whole nock animation plays TWICE,
every single reload, on a server and never in single-player.

The chain, verified against projectzomboid.jar rather than the decompile:

  * ISReloadWeaponAction:serverStart hardcodes 1000 ms for any weapon that is not a
    shotgun/revolver/bolt-action/double-barrel (:180). Bows declare
    WeaponReloadType = handgun, so every bow lands in that else-branch.

  * ISReloadWeaponAction:animEvent puts its ENTIRE loadFinished branch behind
    `if not isClient()` (:199). So when the clip ends on an MP client, nothing clears
    isLoading and nothing completes the action. Single-player clears it inside loadAmmo
    (:248) at that same instant, which is why this cannot reproduce locally.

  * LoadBow.xml sets m_EarlyTransitionOut, so LiveAnimNode.addMainTrack arms
    triggerOnNonLoopedAnimFadeOutEvent (:351-359) and the End event fires one blend-out
    BEFORE the last frame (AnimationTrack.java:425-431). Delivering it sets that node's
    transitioningOut flag (LiveAnimNode.java:531-538; on by default, Animation.java:12),
    AnimLayer.findLiveNode then refuses to reuse the node (:889-905), and
    getOrCreateLiveNode allocates a fresh one whose tracks start the clip again from zero
    (:875-887) -- because LoadBow's conditions all still pass, isLoading among them.

  * That replay runs until the server's timer finally completes the action. The wider the
    gap between the clip and the server timer, the more of a second nock you watch.

RadArcheryNockAction closes it from both ends: animEvent clears isLoading on the client so
the node cannot be re-entered at all, and serverStart replaces the 1000 with
RadArchery.BowActionEndMs. This audit is the guard on the second half -- it re-derives that
constant from the clip file and the node file, so re-exporting a longer nock animation or
editing m_BlendTime can never silently desynchronise them again.

The blend-out term is what makes the expected value 467 rather than the clip's 667:
AnimNode.getBlendOutTime falls back to m_BlendTime when m_BlendOutTime is unset (:256-261).

Usage:  python RadArchery/tools/reload-timing-audit.py
"""

import json
import re
import shutil
import struct
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"
NODE = MEDIA / "AnimSets" / "player" / "actions" / "LoadBow.xml"
UNLOAD_NODE = MEDIA / "AnimSets" / "player" / "actions" / "UnloadBow.xml"
ANIMS = MEDIA / "anims_X" / "Bob"
REGISTRY = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"
ACTION = MEDIA / "lua" / "shared" / "TimedActions" / "RadArcheryNockAction.lua"
UNLOAD_ACTION = MEDIA / "lua" / "shared" / "TimedActions" / "RadArcheryUnnockAction.lua"

# One constant serves both actions, so the two nodes have to agree on when their End event
# lands. They are the same clip today (UnloadBow just plays it with m_AnimReverse); if someone
# gives the un-nock its own animation or its own blend, that shared constant stops being valid
# and this is what says so.
NODES = (("LoadBow.xml", NODE), ("UnloadBow.xml", UNLOAD_NODE))

# How far the constant may sit from the derived figure before this fails. A millisecond or
# two of rounding is fine; the failure being guarded against is hundreds.
TOLERANCE_MS = 5


def glb_animations(path):
    """Map internal animation name -> duration in seconds, for one .glb.

    Reads only the glTF JSON chunk. Durations come from each sampler's input accessor max,
    which is the same field tools/anim-audit.py reads; kept as a local copy so the two
    audits stay independently runnable.
    """
    try:
        data = path.read_bytes()
    except OSError:
        return None
    if len(data) < 20 or data[:4] != b"glTF":
        return None
    length = struct.unpack("<I", data[12:16])[0]
    if data[16:20] != b"JSON":
        return None
    try:
        gltf = json.loads(data[20:20 + length].decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        return None

    durations = {}
    for anim in gltf.get("animations", []):
        longest = 0.0
        for sampler in anim.get("samplers", []):
            accessor = gltf["accessors"][sampler["input"]]
            for value in accessor.get("max", []):
                longest = max(longest, float(value))
        durations[anim.get("name", "")] = longest
    return durations


def node_fields(node_path):
    """(m_AnimName, blend-out seconds) for one anim node, or (None, None)."""
    try:
        root = ET.parse(node_path).getroot()
    except (OSError, ET.ParseError):
        return None, None

    def text(tag):
        el = root.find(tag)
        return el.text.strip() if el is not None and el.text else None

    anim_name = text("m_AnimName")

    # AnimNode.getBlendOutTime (:256-261): m_BlendOutTime wins when set, otherwise it falls
    # back to m_BlendTime. Reproduce that fallback rather than reading one field.
    blend = text("m_BlendOutTime")
    if blend is None:
        blend = text("m_BlendTime")
    try:
        blend = float(blend) if blend is not None else 0.0
    except ValueError:
        blend = 0.0

    # LiveAnimNode.addMainTrack (:351-359) only arms the early fade-out for a non-looped
    # node that asks for it. Without it the End event lands on the last frame instead.
    looped = (text("m_Looped") or "false").lower() == "true"
    early = (text("m_EarlyTransitionOut") or "false").lower() == "true"
    if looped or not early or blend <= 0.0:
        blend = 0.0

    return anim_name, blend


def lua_number(path, name):
    """Read `RadArchery.<name> = <number>` out of a Lua file."""
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return None
    match = re.search(r"^\s*RadArchery\.%s\s*=\s*([0-9.]+)" % re.escape(name),
                      text, re.MULTILINE)
    return float(match.group(1)) if match else None


def node_end_ms(label, node_path, anims_dir):
    """(end-event ms, defect) for one node. Exactly one of the two is None."""
    anim_name, blend_s = node_fields(node_path)
    if not anim_name:
        return None, "{}: no m_AnimName -- cannot derive its duration".format(label)

    animations = glb_animations(anims_dir / (anim_name + ".glb"))
    if animations is None:
        return None, "{}.glb: missing or unreadable".format(anim_name)
    if anim_name not in animations:
        return None, "{}.glb: holds no clip named {}".format(anim_name, anim_name)

    clip_ms = animations[anim_name] * 1000.0
    if clip_ms <= 0.0:
        return None, "{}: zero-duration clip".format(anim_name)

    return clip_ms - blend_s * 1000.0, None


# Each action: (label, file, class, the anim variable its animEvent must clear on the client,
# the vanilla duration it is overriding, and where that hardcode lives).
ACTIONS = (
    ("RadArcheryNockAction.lua", "nock", "RadArcheryNockAction", "isLoading",
     "1000 ms", "ISReloadWeaponAction.lua:180"),
    ("RadArcheryUnnockAction.lua", "un-nock", "RadArcheryUnnockAction", "isUnloading",
     "2300 ms", "ISUnloadBulletsFromFirearm.lua:40"),
)


def audit(node_paths, anims_dir, registry_path, action_paths):
    defects = []

    ends = {}
    for label, node_path in node_paths:
        end_ms, defect = node_end_ms(label, node_path, anims_dir)
        if defect:
            defects.append(defect)
        else:
            ends[label] = end_ms
    if not ends:
        return defects

    # One constant covers both actions, so a node that ends at a different moment invalidates
    # it. Reported before the constant itself, because it is the reason the constant is wrong.
    if len(set(round(v) for v in ends.values())) > 1:
        defects.append(
            "the bow action nodes no longer end together ({}) -- one shared "
            "RadArchery.BowActionEndMs cannot match both".format(
                ", ".join("{} at {:.0f} ms".format(k, v) for k, v in sorted(ends.items()))))

    expected = list(ends.values())[0]
    declared = lua_number(registry_path, "BowActionEndMs")
    if declared is None:
        defects.append("RadArcheryRegistry.lua: RadArchery.BowActionEndMs is not declared")
    elif abs(declared - expected) > TOLERANCE_MS:
        defects.append(
            "RadArchery.BowActionEndMs is {:.0f} but the clip ends its action at {:.0f} ms. "
            "That gap is what plays the animation twice on a server.".format(declared, expected))

    # The arrow has to be back before the un-nock is allowed to finish, or the count guard at
    # ISUnloadBulletsFromFirearm.lua:89 refuses to complete and it waits a whole extra cycle.
    ret = lua_number(registry_path, "UnnockReturnMs")
    if ret is None:
        defects.append("RadArcheryRegistry.lua: RadArchery.UnnockReturnMs is not declared")
    elif ret <= 0:
        defects.append(
            "RadArchery.UnnockReturnMs is {:.0f}: an emulated event repeats every duration "
            "(AnimEventEmulator.update), so 0 fires it every server tick".format(ret))
    elif declared is not None and ret >= declared:
        defects.append(
            "RadArchery.UnnockReturnMs ({:.0f}) must be less than BowActionEndMs ({:.0f}) -- "
            "the arrow has to be returned before unloadFinished is emulated".format(ret, declared))

    for filename, what, cls, variable, vanilla_ms, vanilla_ref in ACTIONS:
        try:
            text = action_paths[filename].read_text(encoding="utf-8")
        except (OSError, KeyError):
            text = ""

        # The constant is inert unless serverStart actually uses it: leaving vanilla's
        # duration in place would fail nothing else here. Anchored on a word boundary rather
        # than a plain substring, because `serverStartDISABLED` contains `serverStart` and a
        # rename is exactly how this override would get lost.
        if not re.search(r"function\s+%s:serverStart\b\s*\(" % cls, text):
            defects.append(
                "{}: no serverStart override -- the server would fall back to vanilla's "
                "hardcoded {} ({})".format(filename, vanilla_ms, vanilla_ref))
        elif "RadArchery.BowActionEndMs" not in text:
            defects.append(
                "{}: serverStart does not use RadArchery.BowActionEndMs".format(filename))

        # The half that actually stops the replay. A serverStart tightened to the clip length
        # still leaves a stub of a second play without this.
        if 'clearVariable("%s")' % variable not in text:
            defects.append(
                "{}: animEvent does not clear {} on the client, so the node can be re-entered "
                "and the {} plays twice on a server".format(filename, variable, what))

    return defects


CASES = [
    ("clip re-exported longer, constant left behind",
     lambda root: _set_clip_duration(root, 1.2)),
    ("m_BlendTime raised without updating the constant",
     lambda root: _set_node_field(root, "LoadBow.xml", "m_BlendTime", "0.40")),
    ("un-nock node given its own blend, breaking the shared constant",
     lambda root: _set_node_field(root, "UnloadBow.xml", "m_BlendTime", "0.05")),
    ("constant reverted to vanilla's 1000",
     lambda root: _set_lua(root, "RadArchery.BowActionEndMs = 467",
                           "RadArchery.BowActionEndMs = 1000")),
    ("arrow return moved after the un-nock completes",
     lambda root: _set_lua(root, "RadArchery.UnnockReturnMs = 100",
                           "RadArchery.UnnockReturnMs = 900")),
    ("arrow return set to 0, firing every server tick",
     lambda root: _set_lua(root, "RadArchery.UnnockReturnMs = 100",
                           "RadArchery.UnnockReturnMs = 0")),
    ("nock serverStart override deleted",
     lambda root: _set_lua(root, "function RadArcheryNockAction:serverStart",
                           "function RadArcheryNockAction:serverStartDISABLED",
                           action="RadArcheryNockAction.lua")),
    ("nock serverStart no longer reads the constant",
     lambda root: _set_lua(root, "RadArchery.BowActionEndMs", "1000",
                           action="RadArcheryNockAction.lua")),
    ("client-side isLoading clear removed",
     lambda root: _set_lua(root, 'clearVariable("isLoading")', 'clearVariable("isNotLoading")',
                           action="RadArcheryNockAction.lua")),
    ("un-nock serverStart override deleted",
     lambda root: _set_lua(root, "function RadArcheryUnnockAction:serverStart",
                           "function RadArcheryUnnockAction:serverStartDISABLED",
                           action="RadArcheryUnnockAction.lua")),
    ("un-nock serverStart no longer reads the constant",
     lambda root: _set_lua(root, "RadArchery.BowActionEndMs", "2300",
                           action="RadArcheryUnnockAction.lua")),
    ("client-side isUnloading clear removed",
     lambda root: _set_lua(root, 'clearVariable("isUnloading")', 'clearVariable("isNotUnloading")',
                           action="RadArcheryUnnockAction.lua")),
]


def _paths(root):
    nodes = tuple((label, root / label) for label, _ in NODES)
    actions = {filename: root / filename for filename, _, _, _, _, _ in ACTIONS}
    return (nodes, root / "anims", root / "registry.lua", actions)


def _set_node_field(root, node_file, tag, value):
    path = root / node_file
    text = path.read_text(encoding="utf-8")
    text = re.sub(r"<%s>[^<]*</%s>" % (tag, tag), "<%s>%s</%s>" % (tag, value, tag), text)
    path.write_text(text, encoding="utf-8")


def _set_clip_duration(root, seconds):
    """Rewrite the fixture .glb's accessor max so the clip reads as a different length."""
    anim_name, _ = node_fields(root / "LoadBow.xml")
    path = root / "anims" / (anim_name + ".glb")
    data = path.read_bytes()
    length = struct.unpack("<I", data[12:16])[0]
    gltf = json.loads(data[20:20 + length].decode("utf-8"))
    for accessor in gltf["accessors"]:
        if accessor.get("max"):
            accessor["max"] = [seconds]
    _write_glb(path, gltf)


def _set_lua(root, old, new, action=None):
    path = root / (action or "registry.lua")
    path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _write_glb(path, gltf):
    payload = json.dumps(gltf).encode("utf-8")
    payload += b" " * (-len(payload) % 4)
    header = b"glTF" + struct.pack("<II", 2, 12 + 8 + len(payload))
    path.write_bytes(header + struct.pack("<I", len(payload)) + b"JSON" + payload)


def _fixture():
    """A copy of the real nodes, clips and Lua, broken one way per case."""
    root = Path(tempfile.mkdtemp(prefix="radarchery-timing-"))
    (root / "anims").mkdir()
    for label, node_path in NODES:
        shutil.copy(node_path, root / label)
        anim_name, _ = node_fields(node_path)
        clip = ANIMS / (anim_name + ".glb")
        if clip.exists():
            shutil.copy(clip, root / "anims" / clip.name)
    shutil.copy(REGISTRY, root / "registry.lua")
    shutil.copy(ACTION, root / "RadArcheryNockAction.lua")
    shutil.copy(UNLOAD_ACTION, root / "RadArcheryUnnockAction.lua")
    return root


def negative_tests():
    """Every case must be DETECTED. A guard that cannot fail is not a guard."""
    print("negative tests (each must be detected):")
    all_ok = True
    for label, break_it in CASES:
        root = _fixture()
        try:
            if audit(*_paths(root)):
                print("  {:<48} *** fixture already dirty ***".format(label))
                all_ok = False
                continue
            break_it(root)
            detected = bool(audit(*_paths(root)))
            print("  {:<48} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
        finally:
            shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    defects = audit(NODES, ANIMS, REGISTRY,
                    {"RadArcheryNockAction.lua": ACTION,
                     "RadArcheryUnnockAction.lua": UNLOAD_ACTION})
    for defect in defects:
        print(defect)

    negatives_ok = negative_tests()

    print("")
    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    if not negatives_ok:
        print("FAIL the audit failed to detect a defect it is supposed to catch")
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
