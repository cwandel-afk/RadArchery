#!/usr/bin/env python3
"""Offline audit: the bow muscle-strain feature must be wired end to end.

Muscle strain is invisible for about fifteen shots, and every way it can break breaks
QUIETLY. That is the whole reason this file exists -- none of the defects below throws,
logs, or looks any different in game from a mechanic that is simply subtle:

  * A BOW MISSING `StrainModifier = 0` keeps the ENGINE's strain instead of ours. It still
    strains -- so play-testing shows arm stiffness and everything looks fine -- but it scales
    off Aiming, the one skill this mod removed from bows, and off RecoilDelay, whose curve
    descends with bow quality. See the block comment on any bow script.
  * A BOW MISSING FROM `RadArchery.BowStrain` strains NOTHING AT ALL, because strainPerShot
    returns 0 for an unknown type by design (an inert failure being better than straining the
    player on every axe swing). With 19 bows, forgetting one is the likely mistake.
  * THE COMMAND MODULE OR NAME DIVERGING between the client and server halves means no strain
    on any multiplayer server, ever, with nothing in console.txt. This is why both halves
    reference RadArchery.StrainCommandModule / .StrainCommandName instead of spelling the
    strings out, and why this tool fails on a literal.
  * A TYPO IN `RadArchery.StrainParts` does not throw. BodyPartType.FromString returns the
    `MAX` sentinel for an unknown name (BodyPartType.java:254-256), never nil, so the mistake
    is only visible as strain landing nowhere.
  * A DROPPED SANDBOX OPTION is indistinguishable from a slider that does nothing:
    CustomIntegerSandboxOption.parse returns null unless min, max AND default are all present,
    and the option is discarded with a debug-log warning.

The numbers themselves are not checked here -- `luajit tools/bow-strain-test.lua` owns the
formula and the calibration. This tool owns the wiring.

Usage:  python RadArchery/tools/bow-strain-audit.py
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"

BOWS_DIR = MEDIA / "scripts" / "bows"
SANDBOX_FILE = MEDIA / "sandbox-options.txt"
SANDBOX_JSON = MEDIA / "lua" / "shared" / "Translate" / "EN" / "Sandbox.json"
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"
SHARED_FILE = MEDIA / "lua" / "shared" / "RadArcheryStrain.lua"
CLIENT_FILE = MEDIA / "lua" / "client" / "RadArcheryStrainShot.lua"
SERVER_FILE = MEDIA / "lua" / "server" / "RadArcheryStrainCommand.lua"

SANDBOX_OPTION = "RadArchery.BowStrainFactor"
SANDBOX_SHORT = "BowStrainFactor"

# Every BodyPartType constant in Build 42, verbatim from the enum
# (zombie/characters/BodyDamage/BodyPartType.java). RadArchery.StrainParts is matched against
# this because FromString silently degrades a typo to the MAX sentinel rather than failing.
# MAX is deliberately NOT in this set -- it is the sentinel, not a body part.
BODY_PART_TYPES = {
    "Hand_L", "Hand_R", "ForeArm_L", "ForeArm_R", "UpperArm_L", "UpperArm_R",
    "Torso_Upper", "Torso_Lower", "Head", "Neck", "Groin",
    "UpperLeg_L", "UpperLeg_R", "LowerLeg_L", "LowerLeg_R", "Foot_L", "Foot_R",
}

# Bows whose strain base must be identical, because the members of each group differ only by
# texture. Same rule tools/archery-skill-audit.py applies to BowArcheryScaling.
COLOUR_TIERS = {
    "CompoundBow": ["Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink"],
    "CompoundBowHeavy": ["Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink"],
}


def strip_comments(text):
    """Remove /* ... */ blocks. Only well-formed pairs, non-greedily."""
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def lua_code(text):
    """Lua source with its comments removed.

    Every check on a handler runs against this rather than the raw file, in BOTH directions,
    and both directions matter. A "must not appear" check reading raw text fails the moment a
    comment explains why that call is wrong -- which the files here do at length. A "must
    appear" check reading raw text is worse: it would pass on a handler that merely mentions
    sendClientCommand in prose and never calls it.

    Block comments first, so the --[[ ... ]] opener is not mistaken for a line comment.
    """
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    return re.sub(r"--[^\n]*", "", text)


def read(path, defects):
    if not path.exists():
        defects.append("{} is missing.".format(path))
        return None
    return path.read_text(encoding="utf-8")


def check_bow_scripts(defects):
    """Every bow must hand its strain to us by declaring StrainModifier = 0."""
    scripts = sorted(BOWS_DIR.glob("*.txt"))
    if not scripts:
        defects.append("{} contains no bow scripts.".format(BOWS_DIR))
        return set()

    names = set()
    for path in scripts:
        text = strip_comments(path.read_text(encoding="utf-8"))
        for name in re.findall(r"^\s*item\s+(\w+)", text, flags=re.M):
            names.add(name)

        found = re.findall(r"^\s*StrainModifier\s*=\s*([-\d.]+)\s*,", text, flags=re.M)
        if not found:
            defects.append(
                "{} does not declare StrainModifier. Without it the bow keeps the ENGINE's "
                "arm strain (IsoGameCharacter.java:16987-17002), which scales off Aiming -- "
                "the skill this mod removed from bows -- and off RecoilDelay, whose curve "
                "descends with bow quality. It still strains, so this does not look broken "
                "in game.".format(path.name))
        elif len(found) > 1:
            defects.append(
                "{} declares StrainModifier {} times. The last one wins at parse time, which "
                "makes the effective value unobvious.".format(path.name, len(found)))
        elif float(found[0]) != 0.0:
            defects.append(
                "{} has StrainModifier = {}, but 0 is the only correct value. muscleStrainMod "
                "ends in `* getStrainModifier()` (HandWeapon.java:824) and the firearm branch "
                "skips its application only when the product is exactly 0 (:16997) -- any "
                "other value leaves the engine straining the arm ALONGSIDE "
                "lua/client/RadArcheryStrainShot.lua.".format(path.name, found[0]))

    return names


def registry_bows(text):
    match = re.search(r"RadArchery\.Bows\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    if not match:
        return set()
    return set(re.findall(r"(\w+)\s*=\s*true", match.group(1)))


def registry_strain(text):
    match = re.search(r"RadArchery\.BowStrain\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    if not match:
        return None
    return {name: float(value)
            for name, value in re.findall(r"(\w+)\s*=\s*([-\d.]+)\s*,", match.group(1))}


def check_registry(defects, script_bows):
    text = read(REGISTRY_FILE, defects)
    if text is None:
        return

    bows = registry_bows(text)
    strain = registry_strain(text)

    if strain is None:
        defects.append(
            "{} has no RadArchery.BowStrain table. Every bow would strain nothing, silently: "
            "strainPerShot returns 0 for a type it does not know."
            .format(REGISTRY_FILE.name))
        return

    for bow in sorted(bows):
        if bow not in strain:
            defects.append(
                "{} is in RadArchery.Bows but not RadArchery.BowStrain, so it strains NOTHING "
                "-- silently, and indistinguishably from strain simply being subtle."
                .format(bow))
    for bow in sorted(strain):
        if bow not in bows:
            defects.append(
                "RadArchery.BowStrain has an entry for {!r}, which is not in RadArchery.Bows. "
                "The shot handler gates on Bows, so this row is dead.".format(bow))
        if strain[bow] <= 0:
            defects.append(
                "RadArchery.BowStrain.{} is {}. A bow that never strains is indistinguishable "
                "from one this table forgot -- set a positive base, or remove the bow."
                .format(bow, strain[bow]))

    # The scripts are the source of truth for which bows exist at all.
    for bow in sorted(script_bows - bows):
        if bow in strain or bow.endswith("Bow") or "Bow" in bow:
            defects.append(
                "{} is defined in scripts/bows but is not in RadArchery.Bows, so no bow "
                "handler in the mod recognises it.".format(bow))

    for prefix, colours in COLOUR_TIERS.items():
        values = {}
        for colour in colours:
            name = prefix + colour
            if name in strain:
                values.setdefault(strain[name], []).append(name)
        if len(values) > 1:
            defects.append(
                "{}* colour variants disagree on their strain base ({}). The colours differ "
                "only by texture, so retuning one is a bug -- change the whole tier."
                .format(prefix, "; ".join("{} -> {}".format(v, ", ".join(sorted(n)))
                                          for v, n in sorted(values.items()))))

    for table, expected in (("StrainParts", {"Hand_R", "ForeArm_R", "UpperArm_R"}),
                            ("StrainPartsOffHand", {"Hand_L", "ForeArm_L"})):
        match = re.search(r"RadArchery\." + table + r"\s*=\s*\{([^}]*)\}", text)
        if not match:
            defects.append("{} has no RadArchery.{} table.".format(REGISTRY_FILE.name, table))
            continue
        parts = re.findall(r'"([^"]+)"', match.group(1))
        for part in parts:
            if part not in BODY_PART_TYPES:
                defects.append(
                    "RadArchery.{} names {!r}, which is not a BodyPartType constant. This does "
                    "NOT throw at runtime -- BodyPartType.FromString returns the MAX sentinel "
                    "for an unknown name (BodyPartType.java:254-256), so the strain would just "
                    "land nowhere.".format(table, part))
        if set(parts) != expected:
            defects.append(
                "RadArchery.{} is {} but must be {}. These mirror the engine's own firearm "
                "branch (IsoGameCharacter.java:16998-17002); we REPLACE that branch rather "
                "than adding beside it, so a bow that strained a different arm than every gun "
                "in the game would read as a bug."
                .format(table, sorted(parts), sorted(expected)))

    for name in ("StrainOffHandRatio", "StrainArcheryPerLevel", "BowStrainFactorDefault"):
        if not re.search(r"RadArchery\." + name + r"\s*=\s*[-\d.]+", text):
            defects.append(
                "{} does not define RadArchery.{}.".format(REGISTRY_FILE.name, name))

    for fn in ("strainPerShot", "getBowStrainFactor"):
        if not re.search(r"function\s+RadArchery\." + fn + r"\s*\(", text):
            defects.append(
                "{} does not define RadArchery.{}().".format(REGISTRY_FILE.name, fn))

    # Vanilla's own switch must be honoured, or bows are the one weapon still straining on a
    # server whose owner turned muscle strain off.
    if "MuscleStrainFactor" not in text:
        defects.append(
            "RadArchery.strainPerShot never reads SandboxVars.MuscleStrainFactor. Every strain "
            "site in the engine is gated on that option (IsoGameCharacter.java:16996, :17057, "
            ":17067, :17084), so ignoring it makes bows the only weapon that still tires the "
            "player on a no-strain server.")

    return text


def check_sandbox(defects, registry_text):
    text = read(SANDBOX_FILE, defects)
    if text is None:
        return
    body = strip_comments(text)

    match = re.search(re.escape("option " + SANDBOX_OPTION) + r"\s*\{(.*?)\}", body, flags=re.S)
    if not match:
        defects.append(
            "{} has no `option {}` block, so RadArchery.getBowStrainFactor always falls back "
            "to its registry default and the slider does not exist."
            .format(SANDBOX_FILE.name, SANDBOX_OPTION))
        return

    values = dict(re.findall(r"(\w+)\s*=\s*([\w.]+)\s*,?", match.group(1)))

    for field in ("type", "min", "max", "default", "page"):
        if field not in values:
            defects.append(
                "{} is missing {!r}. min, max and default are ALL mandatory -- "
                "CustomIntegerSandboxOption.parse returns null without them and the option is "
                "dropped with only a debug-log warning, which in game is indistinguishable "
                "from a slider that does nothing. Without `page` the option registers but "
                "renders nowhere (ServerSettingsScreen.lua:5135)."
                .format(SANDBOX_OPTION, field))

    if values.get("page") != "RadArchery":
        defects.append(
            "{} has page = {!r}, expected 'RadArchery' so it joins the mod's own settings tab "
            "beside the arrow recovery sliders."
            .format(SANDBOX_OPTION, values.get("page")))

    if registry_text:
        registry_default = re.search(r"RadArchery\.BowStrainFactorDefault\s*=\s*([-\d.]+)",
                                     registry_text)
        if registry_default and values.get("default") is not None:
            if float(values["default"]) != float(registry_default.group(1)):
                defects.append(
                    "{} default is {} but RadArchery.BowStrainFactorDefault is {}. They must "
                    "match: the registry value is the fallback used whenever the option is "
                    "unreadable, so drift means a fresh game and a fallback game strain at "
                    "different rates."
                    .format(SANDBOX_OPTION, values["default"], registry_default.group(1)))


def check_translations(defects):
    text = read(SANDBOX_JSON, defects)
    if text is None:
        return
    try:
        keys = json.loads(text)
    except ValueError as exc:
        defects.append("{} is not valid JSON: {}".format(SANDBOX_JSON, exc))
        return

    for suffix in ("", "_tooltip"):
        key = "Sandbox_{}{}".format(SANDBOX_SHORT, suffix)
        if key not in keys:
            defects.append(
                "{} has no {!r} key -- that settings row would render the raw key string. The "
                "label comes from Translator.getText('Sandbox_' + shortName) where shortName "
                "is the segment after the dot (SandboxOptions.java:1341-1342, :1367)."
                .format(SANDBOX_JSON.name, key))

    tooltip = keys.get("Sandbox_{}_tooltip".format(SANDBOX_SHORT), "")
    if re.search(r"\b(min|max|default)\b", tooltip, flags=re.I):
        defects.append(
            "Sandbox_{}_tooltip restates the range. getTooltip() already appends "
            "Sandbox_MinMaxDefault with min, max and default filled in, so this would appear "
            "twice.".format(SANDBOX_SHORT))


def check_handlers(defects):
    """The two halves must agree on the command, and each must run where it belongs."""
    shared = read(SHARED_FILE, defects)
    client = read(CLIENT_FILE, defects)
    server = read(SERVER_FILE, defects)
    if shared is None or client is None or server is None:
        return

    shared, client, server = lua_code(shared), lua_code(client), lua_code(server)

    for name in ("StrainCommandModule", "StrainCommandName"):
        if not re.search(r"RadArchery\." + name + r'\s*=\s*"', shared):
            defects.append(
                "{} does not define RadArchery.{}. Both halves must read the command out of "
                "one place -- a client sending 'bowStrain' to a server listening for "
                "'bowstrain' fails with no error and no console line, on every server, "
                "forever.".format(SHARED_FILE.name, name))

    if not re.search(r"function\s+RadArchery\.applyBowStrain\s*\(", shared):
        defects.append("{} does not define RadArchery.applyBowStrain().".format(SHARED_FILE.name))

    if "BodyPartType.MAX" not in shared:
        defects.append(
            "{} does not compare the resolved part against BodyPartType.MAX. FromString "
            "returns that sentinel for an unknown name rather than nil "
            "(BodyPartType.java:254-256), so a typo in RadArchery.StrainParts would write "
            "stiffness nowhere, silently.".format(SHARED_FILE.name))

    if "addArmMuscleStrain" in shared:
        defects.append(
            "{} calls addArmMuscleStrain. Use the raw addStiffness, as the engine's firearm "
            "branch does (IsoGameCharacter.java:16998-17002): addArmMuscleStrain multiplies by "
            "2.5 and re-applies MuscleStrainFactor (:17083-17090), which would both "
            "double-count the sandbox factor and inflate every RadArchery.BowStrain base by "
            "2.5x.".format(SHARED_FILE.name))

    for path, text in ((CLIENT_FILE, client), (SERVER_FILE, server)):
        if not re.search(r'require\s+"RadArcheryStrain"', text):
            defects.append('{} does not require "RadArcheryStrain", so the command constants '
                           "and applyBowStrain may be nil.".format(path.name))
        for name in ("StrainCommandModule", "StrainCommandName"):
            if "RadArchery." + name not in text:
                defects.append(
                    "{} does not reference RadArchery.{} -- it must not spell the command out "
                    "as a literal, or the two halves can drift apart silently."
                    .format(path.name, name))
        if re.search(r'"bowStrain"', text):
            defects.append(
                "{} contains the literal command string. Reference "
                "RadArchery.StrainCommandName instead so the two halves cannot disagree."
                .format(path.name))

    if "Events.OnPlayerUpdate.Add" not in client:
        defects.append(
            "{} does not register on OnPlayerUpdate, so no shot is ever detected."
            .format(CLIENT_FILE.name))
    for var in ("RadArcheryFiring", "RadArcheryBowShot"):
        if var not in client:
            defects.append(
                "{} does not read the {} anim variable. Both are needed for the rising edge: "
                "without the firing gate a stale shot flag re-triggers between shots."
                .format(CLIENT_FILE.name, var))
    if "isClient()" not in client:
        defects.append(
            "{} has no isClient() branch. Single player must apply locally and send nothing, "
            "while a multiplayer client must do both -- sending in single player would "
            "double-strain, because sendClientCommand loops back through SinglePlayerServer "
            "(SinglePlayerServer.java:198).".format(CLIENT_FILE.name))
    if "sendClientCommand" not in client:
        defects.append(
            "{} never calls sendClientCommand, so multiplayer servers receive no shots and "
            "strain never persists past a relog.".format(CLIENT_FILE.name))

    if "Events.OnClientCommand.Add" not in server:
        defects.append(
            "{} does not register on OnClientCommand, so reported shots are ignored."
            .format(SERVER_FILE.name))
    # Match the GUARD's shape, not merely the presence of isServer() anywhere in the file --
    # this file also logs its install line under `if isServer() then`, and a bare substring
    # test is satisfied by that alone. Deleting the real guard then passed the audit, which is
    # how this check earned its own negative test.
    if not re.search(r"not\s+isServer\s*\(\s*\)\s*then\s+return", server):
        defects.append(
            "{} has no `if not isServer() then return end` guard in its OnClientCommand "
            "handler. sendClientCommand LOOPS BACK in single player -- the player-aware "
            "overload routes through SinglePlayerClient to SinglePlayerServer, which triggers "
            "OnClientCommand locally (SinglePlayerServer.java:198) -- so without it a "
            "single-player shot could be applied twice to the one BodyDamage that exists "
            "there.".format(SERVER_FILE.name))
    if "RadArchery.Bows[" not in server:
        defects.append(
            "{} does not validate the bow type from the wire against RadArchery.Bows."
            .format(SERVER_FILE.name))
    if "Events.OnClientCommand.Remove" not in server:
        defects.append(
            "{} does not remove its previous listener before registering. /reloadlua would "
            "then leave the old closure registered alongside the new one and strain twice per "
            "shot -- server-side only, so single-player testing would never show it."
            .format(SERVER_FILE.name))


def main():
    defects = []
    script_bows = check_bow_scripts(defects)
    registry_text = check_registry(defects, script_bows)
    check_sandbox(defects, registry_text)
    check_translations(defects)
    check_handlers(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
