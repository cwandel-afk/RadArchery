#!/usr/bin/env python3
"""Offline audit: the aim-hold bow-strain wiring is intact.

RESTORED 2026-09-02 by explicit user decision, alongside tools/bow-strain-test.lua. The pair
was retired on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools, on the
grounds that muscle strain is flavour. The aim-hold retune changed that: the hold drain trusts
a client-reported elapsed time, and RadArchery.strainHoldAmount's clamp is the only thing
between that and a stiffness value driven NEGATIVE across the wire -- addStiffness subtracts a
negative delta (BodyPart.java:1942-1944), so an unclamped report heals arm pain on demand,
faster than rest. check_elapsed_clamp below is that guard, and it is what earned this file its
place back.

THE OTHER FAILURE THIS EXISTS TO PREVENT is a bow left out of RadArchery.BowStrain, or one
whose script stops declaring StrainModifier = 0. The first strains nothing at all, silently;
the second hands the bow back to the engine's own firearm strain branch, which scales off
Aiming (the one skill this mod removed from bows) and runs its ladder backwards. Neither logs
anything and there are 19 bows on the roster.

The numbers themselves are tools/bow-strain-test.lua's job. This file only checks wiring.

Usage:  python RadArchery/tools/bow-strain-audit.py
"""

import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"

BOWS_DIR = MEDIA / "scripts" / "bows"
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"
STRAIN_FILE = MEDIA / "lua" / "shared" / "RadArcheryStrain.lua"
DRAW_FILE = MEDIA / "lua" / "client" / "RadArcheryStrainDraw.lua"
COMMAND_FILE = MEDIA / "lua" / "server" / "RadArcheryStrainCommand.lua"
SANDBOX_FILE = MEDIA / "sandbox-options.txt"
TRANSLATE_FILE = MEDIA / "lua" / "shared" / "Translate" / "EN" / "Sandbox.json"

# Bows whose strain must be identical, because the members of each group differ only by
# texture. Copied from tools/bow-reload-audit.py rather than imported: the tools are
# deliberately standalone, and a shared import would make one audit's edit break the other's.
COLOUR_TIERS = {
    "CompoundBow": ["Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink"],
    "CompoundBowHeavy": ["Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink"],
}

# Every constant the aim-hold formulas consume, with the value it must hold. Pinned to the
# EXACT value rather than merely "declared and positive" because these are the design: the
# seconds-to-Pain corners in tools/bow-strain-test.lua are derived from them, so a constant
# edited here without the test's corners moving with it is a silent retune.
REQUIRED_CONSTANTS = {
    "StrainImpulseScale": 0.4615,
    "StrainHoldScale": 3.5587,
    "StrainCompoundLetOff": 0.30,
    "StrainMultiplierPerSecond": 48,
    "StrainHoldReportMs": 1000,
    "StrainHoldMaxReportMs": 3000,
    "PainMoodleThresholdStiffness": 19.34,
    "EngineStiffnessDecayPerSecond": 0.096,
    "BowStrainFactorDefault": 100,
    "StrainArcheryPerLevel": 0.05,
}

# The let-off set, exactly. A carved stem appearing here would give the whole carved line a
# 70% discount on held aim and invert the design; a compound stem missing would make the
# compound the WORST bow to wait with, which is the opposite of the feature.
LETOFF_FAMILIES = {"CompoundBow", "CompoundBowHeavy"}

# Pinned byte-for-byte. This feature explicitly does not change which parts are strained or
# the off-hand ratio -- they are copied from the engine's firearm branch
# (IsoGameCharacter.java:16998-17002) so a bow strains the same arm every gun in the game does.
STRAIN_PARTS = ["Hand_R", "ForeArm_R", "UpperArm_R"]
STRAIN_PARTS_OFFHAND = ["Hand_L", "ForeArm_L"]


def strip_comments(text):
    """Remove /* ... */ blocks. Only well-formed pairs, non-greedily."""
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def lua_code(text):
    """Lua source with comments removed. Block comments first, so a --[[ opener is not
    mistaken for a line comment. Every check runs against this: a 'must appear' check on raw
    text would pass on a file that merely mentions the name in prose -- and this mod's comments
    name every one of these symbols."""
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    return re.sub(r"--[^\n]*", "", text)


def read(path, defects):
    if not path.exists():
        defects.append("{} is missing.".format(path.name))
        return None
    return path.read_text(encoding="utf-8")


def script_bows(bows_dir):
    """Every item name declared by a bow script."""
    names = set()
    for path in sorted(bows_dir.glob("*.txt")):
        text = strip_comments(path.read_text(encoding="utf-8"))
        names.update(re.findall(r"^\s*item\s+(\w+)", text, flags=re.M))
    return names


def lua_table(text, name):
    match = re.search(r"RadArchery\.%s\s*=\s*\{(.*?)\n\}" % re.escape(name), text, flags=re.S)
    if not match:
        return None
    return {k: float(v)
            for k, v in re.findall(r"(\w+)\s*=\s*([-\d.]+)\s*,", match.group(1))}


def lua_number(text, name):
    match = re.search(r"^\s*RadArchery\.%s\s*=\s*([-\d.]+)" % re.escape(name),
                      text, flags=re.M)
    return float(match.group(1)) if match else None


def lua_string_list(text, name):
    """The ordered string literals of a RadArchery.<name> = { ... } table, single line or not."""
    match = re.search(r"RadArchery\.%s\s*=\s*\{(.*?)\}" % re.escape(name), text, flags=re.S)
    if match is None:
        return None
    return re.findall(r'"([^"]+)"', match.group(1))


def lua_key_set(text, name):
    """The bare keys of a RadArchery.<name> = { Key = true, ... } table."""
    match = re.search(r"RadArchery\.%s\s*=\s*\{(.*?)\}" % re.escape(name), text, flags=re.S)
    if match is None:
        return None
    return set(re.findall(r"(\w+)\s*=\s*true", match.group(1)))


def lua_function_body(text, name):
    """The source of `function RadArchery.<name>(...)` up to its matching top-level `end`.

    Matched by scanning for the `end` at column zero, the same way bow-reload-audit.py's
    section E bounds RadArchery.bowNockMs. Crude, and adequate: every function in this mod is
    declared at file scope with four-space indented bodies.
    """
    match = re.search(r"^function RadArchery\.%s\b" % re.escape(name), text, flags=re.M)
    if match is None:
        return None
    rest = text[match.start():]
    close = re.search(r"^end$", rest, flags=re.M)
    return rest[:close.end()] if close else rest


def local_function_body(text, name):
    """The source of `local function <name>(...)` up to its matching top-level `end`."""
    match = re.search(r"^local function %s\b" % re.escape(name), text, flags=re.M)
    if match is None:
        return None
    rest = text[match.start():]
    close = re.search(r"^end$", rest, flags=re.M)
    return rest[:close.end()] if close else rest


def resolve_family(bow, stems):
    """The registry's own longest-first prefix scan, re-implemented in Python.

    Deliberately NOT shelled out to luajit: every other tool in this directory reads Lua as
    text, and running the code under test to check the code under test proves less. Re-stating
    the loop here means a reordered StrainBowFamilyStems is caught by disagreement rather than
    reproduced faithfully into a pass.
    """
    for stem in stems:
        if bow.startswith(stem):
            return stem
    return None


# ---- CHECKS --------------------------------------------------------------
#
# Each takes the parsed sources and appends to `defects`. Every one has at least one negative
# test in CASES below, and negative_tests() fails the run if any case is not detected -- a
# guard that cannot fail is not a guard.


def check_roster(src, defects):
    """Every bow script declares StrainModifier = 0, and BowStrain covers the same roster."""
    names = script_bows(src["bows_dir"])
    strain = src["strain_table"]

    for bow in sorted(names - set(strain)):
        defects.append(
            "{} is not in RadArchery.BowStrain. Drawing it strains nothing at all, "
            "silently.".format(bow))
    for bow in sorted(set(strain) - names):
        defects.append(
            "RadArchery.BowStrain holds {}, which no bow script declares.".format(bow))

    for path in sorted(src["bows_dir"].glob("*.txt")):
        text = strip_comments(path.read_text(encoding="utf-8"))
        found = re.findall(r"^\s*StrainModifier\s*=\s*([-\d.]+)\s*,", text, flags=re.M)
        if not found:
            defects.append(
                "{}: no StrainModifier line. The engine's own firearm strain branch runs "
                "again for this bow -- scaled off Aiming, with its ladder inverted."
                .format(path.name))
            continue
        for value in found:
            if float(value) != 0:
                defects.append(
                    "{}: StrainModifier = {}, must be exactly 0. Anything else re-enables "
                    "the engine's own arm-strain contribution on top of this mod's."
                    .format(path.name, value))


def check_colour_tiers(src, defects):
    """Every colour of a tier carries the same BowStrain value."""
    strain = src["strain_table"]
    for stem, colours in sorted(COLOUR_TIERS.items()):
        values = {}
        for colour in colours:
            bow = stem + colour
            if bow in strain:
                values.setdefault(strain[bow], []).append(colour)
        if len(values) > 1:
            defects.append(
                "{}* colours disagree on RadArchery.BowStrain: {}. The colours differ only by "
                "texture, so a single-colour retune is a bug.".format(
                    stem, dict(sorted(values.items()))))


def check_constants(src, defects):
    """Every aim-hold constant is declared with the exact value the design is calibrated on."""
    code = src["registry_code"]
    for name, want in sorted(REQUIRED_CONSTANTS.items()):
        got = lua_number(code, name)
        if got is None:
            defects.append(
                "RadArcheryRegistry.lua: RadArchery.{} is not declared.".format(name))
        elif abs(got - want) > 1e-9:
            defects.append(
                "RadArcheryRegistry.lua: RadArchery.{} is {}, expected {}. The "
                "seconds-to-Pain corners in tools/bow-strain-test.lua are derived from it."
                .format(name, got, want))

    families = lua_key_set(code, "StrainLetOffFamilies")
    if families is None:
        defects.append(
            "RadArcheryRegistry.lua: RadArchery.StrainLetOffFamilies is not declared.")
    elif families != LETOFF_FAMILIES:
        defects.append(
            "RadArchery.StrainLetOffFamilies is {}, must be exactly {}. A carved stem here "
            "gives the whole carved line the compound's let-off.".format(
                sorted(families), sorted(LETOFF_FAMILIES)))

    stems = src["stems"]
    if stems is None:
        defects.append(
            "RadArcheryRegistry.lua: RadArchery.StrainBowFamilyStems is not declared.")
    else:
        for i, stem in enumerate(stems):
            for longer in stems[i + 1:]:
                if longer.startswith(stem):
                    defects.append(
                        "RadArchery.StrainBowFamilyStems lists {!r} before {!r}, which it is "
                        "a prefix of. The scan is longest-first for exactly this reason: "
                        "every {} would resolve to {!r} and get the wrong hold rate."
                        .format(stem, longer, longer, stem))

    for name in ("StrainCommandModule", "StrainCommandName", "StrainHoldCommandName"):
        if not re.search(r"^RadArchery\.%s\s*=\s*\"" % name, src["strain_code"], flags=re.M):
            defects.append(
                "RadArcheryStrain.lua: RadArchery.{} is not declared. The command strings "
                "live there once, so the two handlers cannot spell them differently."
                .format(name))


def check_letoff_families(src, defects):
    """Every compound bow resolves into the let-off set, and no carved bow does."""
    stems = src["stems"]
    families = lua_key_set(src["registry_code"], "StrainLetOffFamilies")
    if stems is None or families is None:
        return

    for bow in sorted(src["strain_table"]):
        family = resolve_family(bow, stems)
        if family is None:
            defects.append(
                "{} resolves to no family in RadArchery.StrainBowFamilyStems, so "
                "strainBowFamily returns nil and it can never receive a let-off."
                .format(bow))
            continue
        wants_letoff = bow.startswith("CompoundBow")
        if wants_letoff and family not in families:
            defects.append(
                "{} resolves to family {!r}, which is not in StrainLetOffFamilies -- a "
                "compound with no let-off is the worst bow to hold aim with, the opposite "
                "of the design.".format(bow, family))
        if not wants_letoff and family in families:
            defects.append(
                "{} is a carved bow but resolves to let-off family {!r}.".format(bow, family))


def check_body_parts(src, defects):
    """The strained body parts and the off-hand ratio are pinned, not merely non-empty."""
    code = src["registry_code"]
    for name, want in (("StrainParts", STRAIN_PARTS),
                       ("StrainPartsOffHand", STRAIN_PARTS_OFFHAND)):
        got = lua_string_list(code, name)
        if got != want:
            defects.append(
                "RadArchery.{} is {}, must be exactly {}. These are copied from the engine's "
                "firearm branch (IsoGameCharacter.java:16998-17002) so a bow strains the same "
                "arm every gun in the game does.".format(name, got, want))

    ratio = lua_number(code, "StrainOffHandRatio")
    if ratio != 0.1:
        defects.append(
            "RadArchery.StrainOffHandRatio is {}, expected 0.1 -- the engine's own off-hand "
            "share.".format(ratio))


def check_max_sentinel_guard(src, defects):
    """The body-part loop still catches BodyPartType.FromString's MAX sentinel.

    FromString returns MAX for an unknown name, never nil (BodyPartType.java:254-256), so a
    typo in StrainParts does not throw -- the strain just lands nowhere.
    """
    body = lua_function_body(src["strain_code"], "applyBowStrainAmount")
    if body is None:
        defects.append(
            "RadArcheryStrain.lua: RadArchery.applyBowStrainAmount is not declared -- the "
            "body-part loop both the draw impulse and the hold drain route through.")
        return
    if "BodyPartType.FromString" not in body:
        defects.append(
            "applyBowStrainAmount no longer calls BodyPartType.FromString.")
    if "BodyPartType.MAX" not in body:
        defects.append(
            "applyBowStrainAmount no longer compares against BodyPartType.MAX. An unknown "
            "part name then resolves to the MAX sentinel and the strain lands nowhere, "
            "silently.")


def check_muscle_strain_factor(src, defects):
    """Vanilla's MuscleStrainFactor is read by the shared scale, and falls back to 1.0.

    A fallback of 0 would silently degrade to "no strain ever", which looks exactly like the
    feature failing to install.
    """
    body = local_function_body(src["registry_code"], "strainScale")
    if body is None:
        defects.append(
            "RadArcheryRegistry.lua: the shared local function strainScale is gone. Both "
            "formulas must scale identically, and two copies is how they come to disagree.")
        return
    if "SandboxVars.MuscleStrainFactor" not in body:
        defects.append(
            "strainScale no longer reads SandboxVars.MuscleStrainFactor. Every strain site "
            "in the engine is gated on it (IsoGameCharacter.java:16996, :17057, :17067, "
            ":17084), so bows would be the one weapon still tiring on a no-strain server.")
        return
    if not re.search(r"muscleStrainFactor\s*=\s*1\.0", body):
        defects.append(
            "strainScale's MuscleStrainFactor fallback is not 1.0. A fallback of 0 is a "
            "silent degrade to no strain ever, indistinguishable from a broken install.")


def check_sandbox_option(src, defects):
    """The BowStrainFactor option is well-formed and its default matches the registry.

    min, max AND default are all mandatory -- CustomIntegerSandboxOption.parse returns null
    without all three and the option is dropped with only a debug-log warning, which in game
    is indistinguishable from a slider that does nothing.
    """
    text = strip_comments(src["sandbox"])
    match = re.search(r"option\s+RadArchery\.BowStrainFactor\s*\{(.*?)\}", text, flags=re.S)
    if match is None:
        defects.append(
            "sandbox-options.txt: no `option RadArchery.BowStrainFactor` block.")
        return

    block = match.group(1)
    fields = dict(re.findall(r"(\w+)\s*=\s*([\w.]+)\s*,", block))
    for field in ("min", "max", "default"):
        if field not in fields:
            defects.append(
                "sandbox-options.txt: RadArchery.BowStrainFactor has no `{}`. All three of "
                "min/max/default are mandatory or the option is dropped at parse time."
                .format(field))

    default = fields.get("default")
    registry_default = lua_number(src["registry_code"], "BowStrainFactorDefault")
    if default is not None and registry_default is not None:
        if float(default) != registry_default:
            defects.append(
                "sandbox-options.txt default {} disagrees with "
                "RadArchery.BowStrainFactorDefault {}. The registry value is the fallback "
                "used when the option cannot be read, so a drift means two different "
                "answers to one question.".format(default, registry_default))


def check_translations(src, defects):
    """The option's label and tooltip keys exist. Wording is deliberately not pinned."""
    try:
        keys = json.loads(src["translate"])
    except ValueError as exc:
        defects.append("Translate/EN/Sandbox.json is not valid JSON: {}".format(exc))
        return
    for key in ("Sandbox_BowStrainFactor", "Sandbox_BowStrainFactor_tooltip"):
        if key not in keys:
            defects.append(
                "Translate/EN/Sandbox.json is missing {}. The row renders as the raw key."
                .format(key))


def check_command_constants(src, defects):
    """Neither handler spells a command string as a literal.

    A client sending "bowStrain" to a server listening for "bowstrain" fails on every server
    forever with nothing in console.txt. The cheapest defence is one spelling, referenced.
    """
    for label, code in (("RadArcheryStrainDraw.lua", src["draw_code"]),
                        ("RadArcheryStrainCommand.lua", src["command_code"])):
        for literal in ('"bowStrain"', "'bowStrain'",
                        '"bowStrainHold"', "'bowStrainHold'",
                        '"RadArchery"', "'RadArchery'"):
            if literal in code:
                defects.append(
                    "{} spells {} as a literal. Reference "
                    "RadArchery.StrainCommandName / .StrainHoldCommandName / "
                    ".StrainCommandModule instead -- a mismatched spelling fails silently on "
                    "every server, forever.".format(label, literal))


def check_server_guard(src, defects):
    """lua/server runs in ALL THREE deployments, so the handler must refuse to act elsewhere.

    GameLoadingState.java:150 loads lua/server unconditionally, MP clients included. Without
    the guard an MP client would strain twice, since sendClientCommand loops back in single
    player too (SinglePlayerServer.java:198).
    """
    if not re.search(r"if\s+not\s+isServer\(\)\s+then\s+return\s+end", src["command_code"]):
        defects.append(
            "RadArcheryStrainCommand.lua no longer carries `if not isServer() then return end`. "
            "lua/server executes on MP clients and in single player too, where this handler "
            "must do nothing.")


def check_listener_removal(src, defects):
    """Removal by stored reference comes BEFORE the add, not merely somewhere in the file.

    /reloadlua re-runs the file; without the removal the previous closure stays registered
    alongside the new one and every draw strains twice, on the server only.
    """
    code = src["command_code"]
    remove = code.find("Events.OnClientCommand.Remove")
    add = code.find("Events.OnClientCommand.Add")
    if remove < 0:
        defects.append(
            "RadArcheryStrainCommand.lua never calls Events.OnClientCommand.Remove. A "
            "/reloadlua then stacks a second listener and every draw strains twice.")
    elif add < 0:
        defects.append("RadArcheryStrainCommand.lua never calls Events.OnClientCommand.Add.")
    elif remove > add:
        defects.append(
            "RadArcheryStrainCommand.lua calls Events.OnClientCommand.Add before .Remove, so "
            "the reload guard removes the listener it just installed.")


def check_elapsed_clamp(src, defects):
    """The client-reported hold duration is clamped at BOTH ends, in the pure formula.

    THIS IS THE SECURITY CHECK. A dedicated server never runs lua/client
    (GameServer.java:1453) so it cannot observe aiming and must trust the reported elapsed
    time. A negative report makes strainHoldAmount return a negative amount, addStiffness
    accepts and SUBTRACTS it (BodyPart.java:1942-1944), and the archer heals arm pain on
    demand. A defect here is an exploit, not a balance slip.
    """
    body = lua_function_body(src["registry_code"], "strainHoldAmount")
    if body is None:
        defects.append(
            "RadArcheryRegistry.lua: RadArchery.strainHoldAmount is not declared -- the pure "
            "formula that owns the elapsed-ms clamp.")
        return
    if not re.search(r"elapsedMs\s*<=?\s*0", body):
        defects.append(
            "strainHoldAmount does not reject a non-positive elapsedMs. A client reporting a "
            "negative hold would SUBTRACT stiffness (BodyPart.java:1942-1944) and heal arm "
            "pain on demand, faster than rest.")
    if "RadArchery.StrainHoldMaxReportMs" not in body:
        defects.append(
            "strainHoldAmount does not clamp elapsedMs against "
            "RadArchery.StrainHoldMaxReportMs. A lagging or hostile client could report an "
            "arbitrarily long hold.")

    # The clamp must live ONCE. A second copy in the command handler is how the two bounds
    # come to disagree after one of them is retuned.
    if "StrainHoldMaxReportMs" in src["command_code"]:
        defects.append(
            "RadArcheryStrainCommand.lua re-clamps against StrainHoldMaxReportMs. The bound "
            "lives once, in RadArchery.strainHoldAmount, so no two callers can disagree.")


def check_no_packet_per_frame(src, defects):
    """The hold report is throttled, not sent every render frame.

    OnPlayerUpdate fires once per RENDER FRAME (IsoPlayer.java:2312). An unthrottled send is a
    packet per frame per aiming player, which on a populated server is a flood -- and one that
    single-player testing can never surface.
    """
    code = src["draw_code"]
    if "RadArchery.StrainHoldCommandName" not in code:
        defects.append(
            "RadArcheryStrainDraw.lua never sends RadArchery.StrainHoldCommandName, so the "
            "server half of the hold drain is dead code and held aim never persists.")
        return

    body = local_function_body(code, "onPlayerUpdate")
    if body is None:
        defects.append(
            "RadArcheryStrainDraw.lua: no `local function onPlayerUpdate` to check the hold "
            "report's throttle in.")
        return
    if "getTimestampMs" not in body or "RadArchery.StrainHoldReportMs" not in body:
        defects.append(
            "RadArcheryStrainDraw.lua's onPlayerUpdate does not gate the hold report on "
            "getTimestampMs against RadArchery.StrainHoldReportMs. The send is then "
            "unconditional -- a packet every render frame while any player aims a bow.")


CHECKS = (
    check_roster,
    check_colour_tiers,
    check_constants,
    check_letoff_families,
    check_body_parts,
    check_max_sentinel_guard,
    check_muscle_strain_factor,
    check_sandbox_option,
    check_translations,
    check_command_constants,
    check_server_guard,
    check_listener_removal,
    check_elapsed_clamp,
    check_no_packet_per_frame,
)


def audit(paths):
    defects = []

    registry = read(paths["registry"], defects)
    strain = read(paths["strain"], defects)
    draw = read(paths["draw"], defects)
    command = read(paths["command"], defects)
    sandbox = read(paths["sandbox"], defects)
    translate = read(paths["translate"], defects)
    if None in (registry, strain, draw, command, sandbox, translate):
        return defects

    registry_code = lua_code(registry)
    src = {
        "bows_dir": paths["bows_dir"],
        "registry_code": registry_code,
        "strain_code": lua_code(strain),
        "draw_code": lua_code(draw),
        "command_code": lua_code(command),
        "sandbox": sandbox,
        "translate": translate,
        "strain_table": lua_table(registry_code, "BowStrain") or {},
        "stems": lua_string_list(registry_code, "StrainBowFamilyStems"),
    }

    if not src["strain_table"]:
        defects.append(
            "RadArcheryRegistry.lua: RadArchery.BowStrain is not declared or is empty. "
            "No bow strains anything.")
        return defects

    for check in CHECKS:
        check(src, defects)
    return defects


# ---- NEGATIVE TESTS ------------------------------------------------------

CASES = [
    ("check_roster: a bow dropped from BowStrain",
     lambda p: _sub(p["registry"], "    RadHeavyCompoundBowPink   = 1.70,\n", "")),
    ("check_roster: StrainModifier raised off zero",
     lambda p: _sub(p["bows_dir"] / "Bow_Carved.txt",
                    "StrainModifier   = 0,", "StrainModifier   = 1,")),
    ("check_roster: StrainModifier line deleted",
     lambda p: _sub(p["bows_dir"] / "Bow_Carved_Fine.txt",
                    "        StrainModifier   = 0,\n", "")),
    ("check_colour_tiers: one colour retuned on its own",
     lambda p: _sub(p["registry"], "RadCompoundBowBlue        = 1.50,",
                    "RadCompoundBowBlue        = 1.90,")),
    ("check_constants: the impulse scale silently retuned",
     lambda p: _sub(p["registry"], "RadArchery.StrainImpulseScale = 0.4615",
                    "RadArchery.StrainImpulseScale = 0.9000")),
    ("check_constants: a constant deleted",
     lambda p: _sub(p["registry"], "RadArchery.EngineStiffnessDecayPerSecond = 0.096", "")),
    ("check_constants: a carved stem added to the let-off set",
     lambda p: _sub(p["registry"],
                    "RadArchery.StrainLetOffFamilies = { CompoundBow = true, "
                    "CompoundBowHeavy = true }",
                    "RadArchery.StrainLetOffFamilies = { CompoundBow = true, "
                    "CompoundBowHeavy = true, RadCarvedBow = true }")),
    ("check_constants: the family stems reordered shortest-first",
     lambda p: _sub(p["registry"],
                    '    "CompoundBowHeavy",\n    "CompoundBow",\n',
                    '    "CompoundBow",\n    "CompoundBowHeavy",\n')),
    ("check_constants: the hold command name un-declared",
     lambda p: _sub(p["strain"], 'RadArchery.StrainHoldCommandName = "bowStrainHold"', "")),
    ("check_letoff_families: a compound stem dropped from the scan",
     lambda p: _sub(p["registry"], '    "CompoundBowHeavy",\n    "CompoundBow",\n', "")),
    ("check_body_parts: the off-hand list changed",
     lambda p: _sub(p["registry"],
                    'RadArchery.StrainPartsOffHand = { "Hand_L", "ForeArm_L" }',
                    'RadArchery.StrainPartsOffHand = { "Hand_L" }')),
    ("check_max_sentinel_guard: the MAX comparison removed",
     lambda p: _sub(p["strain"],
                    "if part == nil or part == BodyPartType.MAX then",
                    "if part == nil then")),
    ("check_muscle_strain_factor: the fallback flipped to zero",
     lambda p: _sub(p["registry"],
                    "        muscleStrainFactor = 1.0\n",
                    "        muscleStrainFactor = 0\n")),
    ("check_muscle_strain_factor: vanilla's option stops being read",
     lambda p: _sub(p["registry"],
                    "local muscleStrainFactor = SandboxVars and SandboxVars.MuscleStrainFactor",
                    "local muscleStrainFactor = 1.0")),
    ("check_sandbox_option: the option default drifts from the registry",
     lambda p: _sub(p["registry"], "RadArchery.BowStrainFactorDefault = 100",
                    "RadArchery.BowStrainFactorDefault = 80")),
    ("check_translations: the tooltip key removed",
     lambda p: _sub(p["translate"], '"Sandbox_BowStrainFactor_tooltip"',
                    '"Sandbox_BowStrainFactor_tooltipX"')),
    ("check_command_constants: the client inlines the command string",
     lambda p: _sub(p["draw"], "RadArchery.StrainHoldCommandName,\n", '"bowStrainHold",\n')),
    ("check_server_guard: the isServer() guard removed",
     lambda p: _sub(p["command"], "if not isServer() then return end", "")),
    ("check_listener_removal: Add moved before Remove",
     lambda p: _sub(p["command"],
                    "if RadArchery._strainCommandHook then",
                    "Events.OnClientCommand.Add(onClientCommand)\nif "
                    "RadArchery._strainCommandHook then")),
    ("check_elapsed_clamp: the negative-report rejection removed",
     lambda p: _sub(p["registry"],
                    'if type(elapsedMs) ~= "number" or elapsedMs <= 0 then return 0 end',
                    'if type(elapsedMs) ~= "number" then return 0 end')),
    ("check_elapsed_clamp: the ceiling removed",
     lambda p: _sub(p["registry"],
                    "    if elapsedMs > RadArchery.StrainHoldMaxReportMs then\n"
                    "        elapsedMs = RadArchery.StrainHoldMaxReportMs\n"
                    "    end\n", "")),
    ("check_elapsed_clamp: the handler re-clamps, so two bounds can disagree",
     lambda p: _sub(p["command"],
                    "local elapsedMs = args and args.elapsedMs",
                    "local elapsedMs = math.min(args and args.elapsedMs or 0, "
                    "RadArchery.StrainHoldMaxReportMs)")),
    ("check_no_packet_per_frame: the throttle removed from the send",
     lambda p: _sub(p["draw"],
                    "            if elapsed >= RadArchery.StrainHoldReportMs then",
                    "            if true then")),
    ("check_no_packet_per_frame: the hold report never sent at all",
     lambda p: _sub(p["draw"], "RadArchery.StrainHoldCommandName,\n",
                    "RadArchery.StrainCommandName,\n")),
]


def _sub(path, old, new):
    """Mutate a fixture, and refuse to silently do nothing.

    Every case above is anchored on a literal from a shipped file, and several of those
    literals are balance numbers that change. bow-reload-audit.py lost a case exactly this
    way: the anchor moved, str.replace found nothing, the fixture came back UNMUTATED and the
    audit passed it. A mutation that matches nothing is a broken test, so say so here rather
    than leaving it to be inferred from a detection that never fires.
    """
    text = path.read_text(encoding="utf-8")
    if old not in text:
        raise AssertionError(
            "negative test anchor not found in {}: {!r}. The literal it names has "
            "changed -- update the case.".format(path.name, old))
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def _fixture():
    root = Path(tempfile.mkdtemp(prefix="radarchery-strain-"))
    paths = {
        "registry": root / "RadArcheryRegistry.lua",
        "strain": root / "RadArcheryStrain.lua",
        "draw": root / "RadArcheryStrainDraw.lua",
        "command": root / "RadArcheryStrainCommand.lua",
        "sandbox": root / "sandbox-options.txt",
        "translate": root / "Sandbox.json",
        "bows_dir": root / "bows",
        "_root": root,
    }
    for key, source in (("registry", REGISTRY_FILE), ("strain", STRAIN_FILE),
                        ("draw", DRAW_FILE), ("command", COMMAND_FILE),
                        ("sandbox", SANDBOX_FILE), ("translate", TRANSLATE_FILE)):
        shutil.copy(source, paths[key])
    paths["bows_dir"].mkdir()
    for path in sorted(BOWS_DIR.glob("*.txt")):
        shutil.copy(path, paths["bows_dir"] / path.name)
    return paths


def negative_tests():
    """Every case must be DETECTED. A guard that cannot fail is not a guard."""
    print("negative tests (each must be detected):")
    all_ok = True
    for label, break_it in CASES:
        paths = _fixture()
        try:
            if audit(paths):
                print("  {:<62} *** fixture already dirty ***".format(label))
                all_ok = False
                continue
            break_it(paths)
            detected = bool(audit(paths))
            print("  {:<62} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
        finally:
            shutil.rmtree(paths["_root"], ignore_errors=True)
    return all_ok


def main():
    paths = {
        "registry": REGISTRY_FILE,
        "strain": STRAIN_FILE,
        "draw": DRAW_FILE,
        "command": COMMAND_FILE,
        "sandbox": SANDBOX_FILE,
        "translate": TRANSLATE_FILE,
        "bows_dir": BOWS_DIR,
    }
    defects = audit(paths)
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
