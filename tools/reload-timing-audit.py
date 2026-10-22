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

RadArcheryNockAction closes the replay from both ends: animEvent clears isLoading on the client
so the node cannot be re-entered at all, and serverStart supplies the duration itself.

WHAT CHANGED 2026-08-27, and why this audit's central check INVERTED. serverStart used to pass
RadArchery.BowActionEndMs through ISReloadWeaponAction.getReloadTime, which divides by
ReloadSpeed (:69-72). That is not the engine's formula. AnimationTrack fires the end event at
clipMs/speed - blendMs, because earlyBlendOutAtTime = endDuration - earlyBlendOutTime *
speedDelta is computed in TRACK time (:425-431) and the blend is therefore constant in REAL
time. (clip - blend)/speed and clip/speed - blend agree only at speed 1.0 and drift in OPPOSITE
directions either side of it -- so single player and multiplayer disagreed at every Reloading
level, by up to 88 ms, in both directions.

RadArchery.bowNockMs now returns the real duration directly and serverStart emulates at that
figure. So this audit no longer requires a constant to be USED; it requires getReloadTime NOT
to be called, because calling it would divide a second time and halve every nock.

THE CROSSBOW (2026-10-18) gets the same guarantee by a different construction. It plays at
vanilla's own ReloadSpeed, and RadArchery.crossbowStepMs(clipMs, speed) computes the client's
end instant, clipMs/speed - blendMs, ONCE, in each action's initVars. So: CrossbowCockClipMs and
CrossbowLoadClipMs are re-derived from the named action in each .glb (the files also carry
stray "[Action Stash]" actions, which never count), CrossbowBlendOutMs from the three crossbow
nodes, the unload node must play the load clip, every crossbow initVars must call
crossbowStepMs with the BARE clip constant (an already-divided value divides twice), every
serverStart must emulate ONCE (emulateAnimEvent repeats) at self.stepMs, and no crossbow action
may call getReloadTime.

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
ACTIONS_DIR = MEDIA / "lua" / "shared" / "TimedActions"
NODES_DIR = MEDIA / "AnimSets" / "player" / "actions"

# The crossbow's three nodes: (file, the registry clip constant its clip must equal).
CROSSBOW_NODES = (("CockCrossbow.xml", "CrossbowCockClipMs"),
                  ("LoadCrossbow.xml", "CrossbowLoadClipMs"),
                  ("UnloadCrossbow.xml", "CrossbowLoadClipMs"))

# The crossbow's three actions: (file, class, the clip constant its initVars steps from,
# the event(s) its serverStart must emulate ONCE at self.stepMs).
CROSSBOW_ACTIONS = (
    ("RadArcheryCrossbowCockAction.lua", "RadArcheryCrossbowCockAction",
     "CrossbowCockClipMs", ("cockFinished",)),
    ("RadArcheryCrossbowLoadAction.lua", "RadArcheryCrossbowLoadAction",
     "CrossbowLoadClipMs", ("loadFinished",)),
    ("RadArcheryCrossbowUnloadAction.lua", "RadArcheryCrossbowUnloadAction",
     "CrossbowLoadClipMs", ("unloadFinished",)),
)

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
    which is the same field the retired anim-audit.py read; kept as a local copy so the two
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


def lua_number_text(text, name):
    """Read `RadArchery.<name> = <number>` out of Lua source already in memory."""
    match = re.search(r"^\s*RadArchery\.%s\s*=\s*([-\d.]+)" % re.escape(name),
                      text, re.MULTILINE)
    return float(match.group(1)) if match else None


# Each action: (file, what, class, the anim variable its animEvent must clear on the client,
# the vanilla duration it is overriding, and where that hardcode lives).
def strip_lua_comments(text):
    """Lua source with -- comments removed, so no check can pass on its own explanation."""
    return re.sub("--[^" + chr(10) + "]*", "", text)


# The vanilla base each action derives from is carried here because the watchdog's update()
# override has to hand the tick back to it FIRST -- the two bases are not symmetric
# (ISReloadWeaponAction.lua:12-15 and ISUnloadBulletsFromFirearm.lua:23 define different
# bodies), and skipping either one silently disables the real reload's own progress.
ACTIONS = (
    ("RadArcheryNockAction.lua", "nock", "RadArcheryNockAction", "isLoading",
     "1000 ms", "ISReloadWeaponAction.lua:180", "ISReloadWeaponAction"),
    ("RadArcheryUnnockAction.lua", "un-nock", "RadArcheryUnnockAction", "isUnloading",
     "2300 ms", "ISUnloadBulletsFromFirearm.lua:40", "ISUnloadBulletsFromFirearm"),
)


def clip_and_blend(label, node_path, anims_dir):
    """(clip ms, blend-out ms, defect) for one node. defect is None on success."""
    anim_name, blend_s = node_fields(node_path)
    if not anim_name:
        return None, None, "{}: no m_AnimName -- cannot derive its duration".format(label)

    animations = glb_animations(anims_dir / (anim_name + ".glb"))
    if animations is None:
        return None, None, "{}.glb: missing or unreadable".format(anim_name)
    if anim_name not in animations:
        return None, None, "{}.glb: holds no clip named {}".format(anim_name, anim_name)

    clip_ms = animations[anim_name] * 1000.0
    if clip_ms <= 0.0:
        return None, None, "{}: zero-duration clip".format(anim_name)

    return clip_ms, blend_s * 1000.0, None


def min_nock_ms(registry_text):
    """The shortest duration the curve can produce -- fastest bow, Archery 10, quiver, calm.

    Recomputed here rather than read from a constant, so UnnockReturnMs is checked against what
    the table ACTUALLY produces after a retune.
    """
    match = re.search(r"RadArchery\.BowNockMs\s*=\s*\{(.*?)\n\}", registry_text, flags=re.S)
    if not match:
        return None
    values = [float(v) for _, v in re.findall(r"(\w+)\s*=\s*([\d.]+)\s*,", match.group(1))]
    if not values:
        return None

    per = lua_number_text(registry_text, "NockArcheryPerLevel")
    quiver = lua_number_text(registry_text, "NockQuiverBonus")
    if per is None or quiver is None:
        return None
    return min(values) / ((1 + 10 * per) * quiver)


def audit_crossbow(xnode_paths, anims_dir, registry_text, xaction_paths):
    """The crossbow's timing contract. Every argument is required: a skipped check is a pass."""
    defects = []

    clips, blends = {}, {}
    for label, node_path in xnode_paths:
        clip_ms, blend_ms, defect = clip_and_blend(label, node_path, anims_dir)
        if defect:
            defects.append(defect)
        else:
            clips[label], blends[label] = clip_ms, blend_ms

    constants = dict(CROSSBOW_NODES)
    for label, clip_ms in sorted(clips.items()):
        name = constants.get(label)
        declared = lua_number_text(registry_text, name) if name else None
        if declared is None:
            defects.append("RadArcheryRegistry.lua: RadArchery.{} is not declared".format(name))
        elif abs(declared - clip_ms) > TOLERANCE_MS:
            defects.append(
                "RadArchery.{} is {:.0f} but {}'s clip is {:.0f} ms -- the server would end "
                "the step at a different instant from the client".format(
                    name, declared, label, clip_ms))

    if len(set(round(v) for v in blends.values())) > 1:
        defects.append(
            "the crossbow nodes no longer blend out together ({}) -- one shared "
            "RadArchery.CrossbowBlendOutMs cannot match all three".format(
                ", ".join("{} at {:.0f} ms".format(k, v) for k, v in sorted(blends.items()))))
    elif blends:
        declared = lua_number_text(registry_text, "CrossbowBlendOutMs")
        derived = list(blends.values())[0]
        if declared is None:
            defects.append("RadArcheryRegistry.lua: RadArchery.CrossbowBlendOutMs is not declared")
        elif abs(declared - derived) > TOLERANCE_MS:
            defects.append(
                "RadArchery.CrossbowBlendOutMs is {:.0f} but the crossbow nodes say {:.0f} ms "
                "-- the end event fires one blend-out early, so this term sets when the step "
                "ends".format(declared, derived))

    step_floor = lua_number_text(registry_text, "CrossbowStepFloorMs")
    if step_floor is None or step_floor <= 0:
        defects.append(
            "RadArchery.CrossbowStepFloorMs is {} -- a non-positive emulated delay fires every "
            "server tick, not once".format(step_floor))

    for filename, cls, clip_const, events in CROSSBOW_ACTIONS:
        try:
            text = xaction_paths[filename].read_text(encoding="utf-8")
        except (OSError, KeyError):
            defects.append("{}: missing or unreadable".format(filename))
            continue
        code = strip_lua_comments(text)

        if "getReloadTime" in code:
            defects.append(
                "{}: calls ISReloadWeaponAction.getReloadTime. crossbowStepMs already divides "
                "by ReloadSpeed; getReloadTime would divide again.".format(filename))

        # Anchored on the "(" so a renamed initVarsDISABLED cannot satisfy the check.
        init = re.search(r"function %s:initVars\s*\((.*?)^end" % cls, code, re.S | re.M)
        if init is None:
            defects.append(
                "{}: no initVars override, so the step is never computed and the server "
                "emulates at nil".format(filename))
        else:
            call = re.search(r"RadArchery\.crossbowStepMs\(\s*([^,]*),", init.group(0))
            if call is None:
                defects.append(
                    "{}: initVars does not compute self.stepMs with RadArchery.crossbowStepMs"
                    .format(filename))
            elif call.group(1).strip() != "RadArchery." + clip_const:
                defects.append(
                    "{}: initVars passes crossbowStepMs `{}` instead of the bare "
                    "RadArchery.{} -- an already-divided or wrong clip shifts the server's end"
                    .format(filename, call.group(1).strip(), clip_const))

        # The field guide multiplies the RACKING speed only, and only between the reset and the
        # step read: before setReloadSpeed it is overwritten, after crossbowStepMs the server's
        # timer and the clip disagree. Load and unload must never carry it.
        boost = "RadArchery.applyCrossbowCockMagazine("
        if cls == "RadArcheryCrossbowCockAction":
            if init is not None:
                init_body = init.group(0)
                boost_at = init_body.find(boost)
                speed_at = init_body.find("setReloadSpeed(")
                step_at = init_body.find("RadArchery.crossbowStepMs(")
                if init_body.count(boost) != 1:
                    defects.append(
                        "{}: initVars calls {}) {} time(s), not exactly once -- the field guide "
                        "no longer shortens the cock, or applies twice".format(
                            filename, boost, init_body.count(boost)))
                elif not (0 <= speed_at < boost_at < step_at):
                    defects.append(
                        "{}: {}) is not between setReloadSpeed( and RadArchery.crossbowStepMs( "
                        "in initVars -- the boost is reset, or the step ignores it".format(
                            filename, boost))
        elif "applyCrossbowCockMagazine" in code:
            defects.append(
                "{}: calls applyCrossbowCockMagazine -- the field guide is a COCK-only speed-up"
                .format(filename))

        start = re.search(r"function %s:serverStart\s*\((.*?)^end" % cls, code, re.S | re.M)

        if start is None:
            defects.append(
                "{}: no serverStart override -- the server would fall back to vanilla's "
                "hardcoded timers".format(filename))
            continue
        body = start.group(0)
        if "self:initVars()" not in body:
            defects.append("{}: serverStart does not call self:initVars()".format(filename))
        if re.search(r"\bemulateAnimEvent\s*\(", body):
            defects.append(
                "{}: serverStart calls emulateAnimEvent, which REPEATS every duration until the "
                "action ends -- use emulateAnimEventOnce".format(filename))
        for event in events:
            if not re.search(r'emulateAnimEventOnce\(\s*self\.netAction\s*,\s*self\.stepMs\s*,'
                             r'\s*"%s"' % re.escape(event), body):
                defects.append(
                    "{}: serverStart does not emulate \"{}\" once at self.stepMs".format(
                        filename, event))

    return defects


def audit(node_paths, anims_dir, registry_path, action_paths, xnode_paths, xaction_paths):
    defects = []

    clips, blends = {}, {}
    for label, node_path in node_paths:
        clip_ms, blend_ms, defect = clip_and_blend(label, node_path, anims_dir)
        if defect:
            defects.append(defect)
        else:
            clips[label], blends[label] = clip_ms, blend_ms
    if not clips:
        return defects

    # One pair of constants covers both actions, so nodes that disagree invalidate them.
    if len(set(round(v) for v in clips.values())) > 1:
        defects.append(
            "the bow action nodes no longer play the same clip ({}) -- one shared "
            "RadArchery.NockClipMs cannot match both".format(
                ", ".join("{} at {:.0f} ms".format(k, v) for k, v in sorted(clips.items()))))
    if len(set(round(v) for v in blends.values())) > 1:
        defects.append(
            "the bow action nodes no longer blend out together ({}) -- one shared "
            "RadArchery.NockBlendOutMs cannot match both".format(
                ", ".join("{} at {:.0f} ms".format(k, v) for k, v in sorted(blends.items()))))

    try:
        registry_text = registry_path.read_text(encoding="utf-8")
    except OSError:
        defects.append("{}: unreadable".format(registry_path))
        return defects

    defects.extend(audit_crossbow(xnode_paths, anims_dir, registry_text, xaction_paths))

    for name, derived, why in (
            ("NockClipMs", list(clips.values())[0],
             "the animation would play for a different span than the action lasts"),
            ("NockBlendOutMs", list(blends.values())[0],
             "the end event fires one blend-out early, so this term sets when the action ends")):
        declared = lua_number_text(registry_text, name)
        if declared is None:
            defects.append(
                "RadArcheryRegistry.lua: RadArchery.{} is not declared".format(name))
        elif abs(declared - derived) > TOLERANCE_MS:
            defects.append(
                "RadArchery.{} is {:.0f} but the files say {:.0f} ms -- {}".format(
                    name, declared, derived, why))

    if lua_number_text(registry_text, "BowActionEndMs") is not None:
        defects.append(
            "RadArchery.BowActionEndMs still exists. It pre-subtracted the blend into one "
            "number, which is exactly what hid the SP/MP divergence; NockClipMs and "
            "NockBlendOutMs replace it as two independently derivable facts.")

    ret = lua_number_text(registry_text, "UnnockReturnMs")
    floor = min_nock_ms(registry_text)
    if ret is None:
        defects.append("RadArcheryRegistry.lua: RadArchery.UnnockReturnMs is not declared")
    elif ret <= 0:
        defects.append(
            "RadArchery.UnnockReturnMs is {:.0f}: an emulated event repeats every duration "
            "(AnimEventEmulator.update), so 0 fires it every server tick".format(ret))
    elif floor is not None and ret >= floor:
        defects.append(
            "RadArchery.UnnockReturnMs ({:.0f}) must be less than the SHORTEST nock the curve "
            "can produce ({:.0f} ms) -- the arrow has to be returned before unloadFinished is "
            "emulated, at every skill level".format(ret, floor))

    for filename, what, cls, variable, vanilla_ms, vanilla_ref, base in ACTIONS:
        try:
            text = action_paths[filename].read_text(encoding="utf-8")
        except (OSError, KeyError):
            text = ""

        if not re.search(r"function\s+%s:serverStart\b\s*\(" % cls, text):
            defects.append(
                "{}: no serverStart override -- the server would fall back to vanilla's "
                "hardcoded {} ({})".format(filename, vanilla_ms, vanilla_ref))
        else:
            # SCOPED TWICE OVER, and both scopings earned their place by failing first.
            #
            # To serverStart's OWN BODY, because initVars assigns self.nockMs -- a
            # whole-file search would still find it after serverStart stopped reading it,
            # and the check would pass while the server emulated at a hardcoded figure.
            #
            # And to CODE, because the comment above that emulateAnimEvent call explains
            # why the value is reused and so names self.nockMs in prose. Without stripping
            # comments the negative test below was MISSED: the mutation removed the only
            # real read, and the explanation of it kept the check green. Same trap as the
            # getReloadTime ban below, which must name in a comment the thing it bans.
            #
            # The regex carries no backslash escapes on purpose: MULTILINE ^end anchors the
            # function's own closing end, which this codebase writes unindented while every
            # nested end is indented.
            body = re.search("function %s:serverStart(.*?)^end" % cls,
                             strip_lua_comments(text), re.S | re.M)
            if body is None or "self.nockMs" not in body.group(0):
                defects.append(
                    "{}: serverStart does not emulate at the curve's duration. initVars stores "
                    "it on self.nockMs; re-deriving it inside serverStart would bypass "
                    "setBowNockSpeed's nil-perk guard and duplicate the derivation."
                    .format(filename))

        # THE INVERTED CHECK. bowNockMs already returns the real duration, so passing it
        # through getReloadTime divides by ReloadSpeed a second time and halves every nock.
        # Restoring that call is the natural edit for someone matching vanilla's shape.
        if "getReloadTime" in strip_lua_comments(text):
            defects.append(
                "{}: still calls ISReloadWeaponAction.getReloadTime. bowNockMs returns the "
                "REAL duration; getReloadTime would divide it by ReloadSpeed again."
                .format(filename))

        # The speed has to be written before the node's track starts, and initVars is the only
        # hook that runs on BOTH sides (start() on the client, serverStart() on the server).
        if not re.search(r"function\s+%s:initVars\b\s*\(" % cls, text):
            defects.append(
                "{}: no initVars override, so it inherits vanilla's setReloadSpeed and nocks "
                "at the Reloading FIREARMS perk's speed. Nothing is logged.".format(filename))
        elif "RadArchery.setBowNockSpeed" not in text:
            defects.append(
                "{}: initVars does not call RadArchery.setBowNockSpeed".format(filename))

        if 'clearVariable("%s")' % variable not in text:
            defects.append(
                "{}: animEvent does not clear {} on the client, so the node can be re-entered "
                "and the {} plays twice on a server".format(filename, variable, what))

        # THE WATCHDOG. Without it, a nock whose clip never registered leaves the character in
        # characterActions[0] forever: getDuration() is -1, so BaseAction.finished() can never
        # become true on its own and only the loadFinished/unloadFinished event -- which needs
        # an AnimationTrack that was never created -- would have ended it. Nothing in the engine
        # time-bounds a single-player client for that, and the MP ceiling is 30 minutes
        # (AnimEventEmulator.getDurationMax). See
        # 2026-09-04-bow-nock-freeze-watchdog-plan.md.
        #
        # Read from COMMENT-STRIPPED source for the same reason serverStart is above: this
        # file's own explanation of the watchdog names every symbol the checks look for, so an
        # override that was deleted but still described would pass.
        stripped = strip_lua_comments(text)
        if not re.search(r"function\s+%s:update\b\s*\(" % cls, stripped):
            defects.append(
                "{}: no update() override, so nothing bounds a {} whose {} event never "
                "arrives -- the character stays stuck in the action for the session."
                .format(filename, what, variable))
        else:
            # Scoped to update()'s OWN BODY. MULTILINE ^end anchors the function's unindented
            # closing end, exactly as the serverStart check above does.
            body = re.search("function %s:update(.*?)^end" % cls, stripped, re.S | re.M)
            body = body.group(0) if body else ""

            if "%s.update(self)" % base not in body:
                defects.append(
                    "{}: update() does not hand the tick to {}.update(self) first. The "
                    "watchdog is an ADDITION to the vanilla update, not a replacement for it."
                    .format(filename, base))

            if "RadArchery.nockWatchdogExpired(" not in body:
                defects.append(
                    "{}: update() does not call RadArchery.nockWatchdogExpired -- the expiry "
                    "arithmetic lives once, in the registry, so bow-reload-test.lua can assert "
                    "its corners offline.".format(filename))

            if "RadArchery.NockWatchdogMarginMs" not in body:
                defects.append(
                    "{}: update() does not reference RadArchery.NockWatchdogMarginMs"
                    .format(filename))

            # A re-spelled literal is the failure this pair of checks exists for: the margin
            # would then be tuned in the registry and silently ignored here.
            margin = lua_number_text(registry_text, "NockWatchdogMarginMs")
            if margin is None:
                defects.append(
                    "RadArcheryRegistry.lua: RadArchery.NockWatchdogMarginMs is not declared, "
                    "so {}'s watchdog budget evaluates to nil".format(filename))
            elif re.search(r"(?<![\w.]){:.0f}(?![\d.])".format(margin), body):
                defects.append(
                    "{}: update() spells the watchdog margin as the literal {:.0f} instead of "
                    "RadArchery.NockWatchdogMarginMs. Retuning the registry constant would "
                    "then not reach this file.".format(filename, margin))

            # forceStop, never forceComplete: the nock FAILED, and forceComplete would read to
            # the player as a successful load that consumed nothing.
            if "self:forceStop()" not in body:
                defects.append(
                    "{}: update()'s watchdog does not call self:forceStop()".format(filename))
            if "self:forceComplete()" in body:
                defects.append(
                    "{}: update()'s watchdog calls self:forceComplete(). The action did not "
                    "succeed -- forceStop is the honest ending.".format(filename))

        start_body = re.search("function %s:start(.*?)^end" % cls, stripped, re.S | re.M)
        if "self._radArcheryWatchdogStart" not in (start_body.group(0) if start_body else ""):
            defects.append(
                "{}: start() does not record self._radArcheryWatchdogStart, so update()'s "
                "watchdog has no origin timestamp and can never fire.".format(filename))

    return defects


CASES = [
    ("clip re-exported longer, constant left behind",
     lambda root: _set_clip_duration(root, 1.2)),
    ("m_BlendTime raised without updating the constant",
     lambda root: _set_node_field(root, "LoadBow.xml", "m_BlendTime", "0.40")),
    ("un-nock node given its own blend, breaking the shared constant",
     lambda root: _set_node_field(root, "UnloadBow.xml", "m_BlendTime", "0.05")),
    ("BowActionEndMs resurrected",
     lambda root: _set_lua(root, "RadArchery.NockClipMs = 1133",
                           "RadArchery.NockClipMs = 1133\nRadArchery.BowActionEndMs = 467")),
    ("arrow return moved after the shortest possible nock",
     lambda root: _set_lua(root, "RadArchery.UnnockReturnMs = 100",
                           "RadArchery.UnnockReturnMs = 2000")),
    ("arrow return set to 0, firing every server tick",
     lambda root: _set_lua(root, "RadArchery.UnnockReturnMs = 100",
                           "RadArchery.UnnockReturnMs = 0")),
    ("nock serverStart override deleted",
     lambda root: _set_lua(root, "function RadArcheryNockAction:serverStart",
                           "function RadArcheryNockAction:serverStartDISABLED",
                           action="RadArcheryNockAction.lua")),
    ("nock serverStart no longer reads the curve",
     lambda root: _set_lua(root, "self.nockMs or 1000", "1000",
                           action="RadArcheryNockAction.lua")),
    ("nock serverStart puts getReloadTime back",
     lambda root: _set_lua(root, "emulateAnimEvent(self.netAction,",
                           "emulateAnimEvent(self.netAction, ISReloadWeaponAction.getReloadTime",
                           action="RadArcheryNockAction.lua")),
    ("nock initVars override deleted",
     lambda root: _set_lua(root, "function RadArcheryNockAction:initVars",
                           "function RadArcheryNockAction:initVarsDISABLED",
                           action="RadArcheryNockAction.lua")),
    ("client-side isLoading clear removed",
     lambda root: _set_lua(root, 'clearVariable("isLoading")', 'clearVariable("isNotLoading")',
                           action="RadArcheryNockAction.lua")),
    ("un-nock serverStart override deleted",
     lambda root: _set_lua(root, "function RadArcheryUnnockAction:serverStart",
                           "function RadArcheryUnnockAction:serverStartDISABLED",
                           action="RadArcheryUnnockAction.lua")),
    ("un-nock initVars override deleted -- the silent one",
     lambda root: _set_lua(root, "function RadArcheryUnnockAction:initVars",
                           "function RadArcheryUnnockAction:initVarsDISABLED",
                           action="RadArcheryUnnockAction.lua")),
    ("un-nock serverStart no longer reads the curve",
     lambda root: _set_lua(root, "self.nockMs or 2300", "2300",
                           action="RadArcheryUnnockAction.lua")),
    ("client-side isUnloading clear removed",
     lambda root: _set_lua(root, 'clearVariable("isUnloading")', 'clearVariable("isNotUnloading")',
                           action="RadArcheryUnnockAction.lua")),
    ("nock watchdog update() override deleted",
     lambda root: _set_lua(root, "function RadArcheryNockAction:update",
                           "function RadArcheryNockAction:updateDISABLED",
                           action="RadArcheryNockAction.lua")),
    ("nock watchdog no longer chains vanilla's update",
     lambda root: _set_lua(root, "ISReloadWeaponAction.update(self)", "local _skipped = self",
                           action="RadArcheryNockAction.lua")),
    ("nock start() no longer records the watchdog origin",
     lambda root: _set_lua(root, "self._radArcheryWatchdogStart = getTimestampMs()",
                           "local watchdogStart = getTimestampMs()",
                           action="RadArcheryNockAction.lua")),
    ("nock watchdog force-COMPLETES instead of force-stopping",
     lambda root: _set_lua(root, "self:forceStop()", "self:forceComplete()",
                           action="RadArcheryNockAction.lua")),
    ("the watchdog margin re-spelled as a literal",
     lambda root: _set_lua(root, "RadArchery.NockWatchdogMarginMs", "3000",
                           action="RadArcheryNockAction.lua")),
    ("un-nock watchdog update() override deleted",
     lambda root: _set_lua(root, "function RadArcheryUnnockAction:update",
                           "function RadArcheryUnnockAction:updateDISABLED",
                           action="RadArcheryUnnockAction.lua")),
    ("un-nock watchdog no longer chains vanilla's update",
     lambda root: _set_lua(root, "ISUnloadBulletsFromFirearm.update(self)",
                           "local _skipped = self",
                           action="RadArcheryUnnockAction.lua")),
    ("crossbow cock clip re-exported longer, constant left behind",
     lambda root: _set_named_clip_duration(root, "CockCrossbow.xml", 2.5)),
    ("crossbow load clip re-exported shorter, constant left behind",
     lambda root: _set_named_clip_duration(root, "LoadCrossbow.xml", 0.8)),
    ("crossbow m_BlendTime raised on one node",
     lambda root: _set_node_field(root, "CockCrossbow.xml", "m_BlendTime", "0.40")),
    ("crossbow unload node plays a different clip than load",
     lambda root: _set_node_field(root, "UnloadCrossbow.xml", "m_AnimName",
                                  "Bob_RadNock_Crossbow")),
    ("crossbow step floor set to 0",
     lambda root: _set_lua(root, "RadArchery.CrossbowStepFloorMs = 100",
                           "RadArchery.CrossbowStepFloorMs = 0")),
    ("crossbow cock initVars override deleted",
     lambda root: _set_lua(root, "function RadArcheryCrossbowCockAction:initVars",
                           "function RadArcheryCrossbowCockAction:initVarsDISABLED",
                           action="RadArcheryCrossbowCockAction.lua")),
    ("crossbow cock steps from an already-divided clip",
     lambda root: _set_lua(root, "RadArchery.crossbowStepMs(RadArchery.CrossbowCockClipMs,",
                           "RadArchery.crossbowStepMs(RadArchery.CrossbowCockClipMs"
                           " / self.character:getVariableFloat(\"ReloadSpeed\", 1.0),",
                           action="RadArcheryCrossbowCockAction.lua")),
    ("crossbow load steps from the cock clip",
     lambda root: _set_lua(root, "RadArchery.crossbowStepMs(RadArchery.CrossbowLoadClipMs,",
                           "RadArchery.crossbowStepMs(RadArchery.CrossbowCockClipMs,",
                           action="RadArcheryCrossbowLoadAction.lua")),
    ("crossbow load serverStart emulates a REPEATING event",
     lambda root: _set_lua(root, "emulateAnimEventOnce(self.netAction, self.stepMs, \"loadFinished\"",
                           "emulateAnimEvent(self.netAction, self.stepMs, \"loadFinished\"",
                           action="RadArcheryCrossbowLoadAction.lua")),
    ("crossbow cock serverStart emulates at a hardcoded figure",
     lambda root: _set_lua(root, "self.stepMs, \"cockFinished\"", "1200, \"cockFinished\"",
                           action="RadArcheryCrossbowCockAction.lua")),
    ("crossbow load serverStart override deleted",
     lambda root: _set_lua(root, "function RadArcheryCrossbowLoadAction:serverStart",
                           "function RadArcheryCrossbowLoadAction:serverStartDISABLED",
                           action="RadArcheryCrossbowLoadAction.lua")),
    ("crossbow load puts getReloadTime back",
     lambda root: _set_lua(root, "self.stepMs = RadArchery.crossbowStepMs(",
                           "self.stepMs = ISReloadWeaponAction.getReloadTime(self.character, 1)"
                           " or RadArchery.crossbowStepMs(",
                           action="RadArcheryCrossbowLoadAction.lua")),
    ("crossbow unload emulates unloadFinished at a hardcoded figure",
     lambda root: _set_lua(root, "self.stepMs, \"unloadFinished\"", "2300, \"unloadFinished\"",
                           action="RadArcheryCrossbowUnloadAction.lua")),
    ("cock initVars loses the field-guide call",
     lambda root: _set_lua(root, "RadArchery.applyCrossbowCockMagazine(self.character)",
                           "local _ = self.character",
                           action="RadArcheryCrossbowCockAction.lua")),
    ("field-guide call moved after the step is computed",
     lambda root: _set_lua(root,
                           "    RadArchery.applyCrossbowCockMagazine(self.character)\n"
                           "    self.stepMs = RadArchery.crossbowStepMs(RadArchery.CrossbowCockClipMs,\n"
                           "        self.character:getVariableFloat(\"ReloadSpeed\", 1.0))\n",
                           "    self.stepMs = RadArchery.crossbowStepMs(RadArchery.CrossbowCockClipMs,\n"
                           "        self.character:getVariableFloat(\"ReloadSpeed\", 1.0))\n"
                           "    RadArchery.applyCrossbowCockMagazine(self.character)\n",
                           action="RadArcheryCrossbowCockAction.lua")),
    ("field-guide call added to the load action",
     lambda root: _set_lua(root, "setReloadSpeed(self.character, false)",
                           "setReloadSpeed(self.character, false)\n"
                           "    RadArchery.applyCrossbowCockMagazine(self.character)",
                           action="RadArcheryCrossbowLoadAction.lua")),
]


def _paths(root):
    nodes = tuple((label, root / label) for label, _ in NODES)
    actions = {filename: root / filename for filename, _, _, _, _, _, _ in ACTIONS}
    xnodes = tuple((label, root / label) for label, _ in CROSSBOW_NODES)
    xactions = {filename: root / filename for filename, _, _, _ in CROSSBOW_ACTIONS}
    return (nodes, root / "anims", root / "registry.lua", actions, xnodes, xactions)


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


def _set_named_clip_duration(root, node_file, seconds):
    """Rewrite ONLY the named action's accessors, so the stray [Action Stash] ones stay put."""
    anim_name, _ = node_fields(root / node_file)
    path = root / "anims" / (anim_name + ".glb")
    data = path.read_bytes()
    length = struct.unpack("<I", data[12:16])[0]
    gltf = json.loads(data[20:20 + length].decode("utf-8"))
    for anim in gltf.get("animations", []):
        if anim.get("name") == anim_name:
            for sampler in anim.get("samplers", []):
                gltf["accessors"][sampler["input"]]["max"] = [seconds]
    _write_glb(path, gltf)


def _set_lua(root, old, new, action=None):
    """Mutate a fixture, and refuse to silently do nothing.

    Every case below is anchored on a literal, and some of those literals are balance
    numbers that change. When NockClipMs went 667 -> 2033 the resurrection case still
    named 667: str.replace found nothing, the fixture came back UNMUTATED, and the audit
    passed it -- surfacing only as a MISSED detection because the harness checks that
    every case provokes a defect. A mutation matching nothing is a broken test, so name
    it here rather than leaving it to be inferred.
    """
    path = root / (action or "registry.lua")
    text = path.read_text(encoding="utf-8")
    if old not in text:
        raise AssertionError(
            "negative test anchor not found in {}: {!r}. The literal it names has "
            "changed -- update the case.".format(path.name, old))
    path.write_text(text.replace(old, new), encoding="utf-8")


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
    for label, _ in CROSSBOW_NODES:
        shutil.copy(NODES_DIR / label, root / label)
        anim_name, _ = node_fields(NODES_DIR / label)
        clip = ANIMS / (anim_name + ".glb")
        if clip.exists():
            shutil.copy(clip, root / "anims" / clip.name)
    for filename, _, _, _ in CROSSBOW_ACTIONS:
        shutil.copy(ACTIONS_DIR / filename, root / filename)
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
                     "RadArcheryUnnockAction.lua": UNLOAD_ACTION},
                    tuple((label, NODES_DIR / label) for label, _ in CROSSBOW_NODES),
                    {filename: ACTIONS_DIR / filename for filename, _, _, _ in CROSSBOW_ACTIONS})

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
