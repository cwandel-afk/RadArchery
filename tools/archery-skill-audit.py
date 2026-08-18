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
SANDBOX_JSON = MEDIA / "lua" / "shared" / "Translate" / "EN" / "Sandbox.json"
BOWS_DIR = MEDIA / "scripts" / "bows"
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"
XP_FILE = MEDIA / "lua" / "server" / "RadArcheryXP.lua"

# Registry key -> the bow script field it must mirror.
SCALING_FIELDS = {
    "hitChance": "HitChance",
    "hitChancePerLevel": "AimingPerkHitChanceModifier",
    "crit": "CriticalChance",
    "critPerLevel": "AimingPerkCritModifier",
    "maxRange": "MaxRange",
    "rangePerLevel": "AimingPerkRangeModifier",
}

# Verbatim from Aiming's AddPerk call, PerkFactory.java:108. PerkFactory.AddPerk
# multiplies each by 1.5 internally (:79-88) -- these are the pre-multiplier values.
EXPECTED_XP = [50, 100, 200, 500, 1000, 2000, 3000, 4000, 5000, 6000]


def check_unterminated_block_comment(path, defects):
    r"""An unterminated '/*' does not corrupt one comment -- it drops the WHOLE file.

    ScriptParser.stripComments (ScriptParser.java:52-87) does not scan forward for a
    matching '*/'; it starts from `stringBuilder.lastIndexOf("*/")` (:55) and works
    backwards pairing '/*'/'*/' spans. With no '*/' anywhere in the file, that
    lastIndexOf returns -1, the while loop at :57 never executes once, and the method
    returns the text completely UNCHANGED -- not partially stripped, not erroring,
    just untouched. The raw comment text (block header, braces and all) then reaches
    CustomPerks.parse / CustomSandboxOptions.parse as if it were live script, that
    throws on the garbled input, and the ENTIRE FILE is dropped -- exactly as if it
    did not exist. Perks.Archery (or MultiplierConfig.Archery) ends up nil and the
    skill is silently absent, with no error visible anywhere in this tool's other
    checks, because they all operate on `strip_comments()` output that -- for THIS
    tool's own lenient regex -- looks like the comment was simply very large.

    strip_comments()'s own `re.sub(r"/\*.*?\*/", "", text, flags=re.S)` only ever
    removes well-formed, already-closed '/* ... */' pairs, non-greedily. So any '/*'
    still present in its output can only be one that was never closed.
    """
    text = path.read_text(encoding="utf-8")
    remainder = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    index = remainder.find("/*")
    if index != -1:
        line = remainder[:index].count("\n") + 1
        defects.append(
            "{}:{} has an unterminated '/*' with no matching '*/'. "
            "ScriptParser.stripComments (ScriptParser.java:52-87) starts from "
            "lastIndexOf(\"*/\") (:55); finding none, it strips NOTHING and returns "
            "the file unchanged, so this comment's raw text -- including any '{{' / "
            "'}}' inside it -- is parsed as script. CustomPerks.parse / "
            "CustomSandboxOptions.parse then throws and the WHOLE FILE is dropped, "
            "silently: Perks.Archery (or MultiplierConfig.Archery) becomes nil and "
            "the skill is silently absent, just like a missing file.".format(path.name, line)
        )


def strip_comments(text):
    """Strip comments for THIS TOOL's own regex checks -- deliberately more
    lenient than the engine, not a port of it.

    ScriptParser.stripComments (ScriptParser.java:52-87) only ever looks for
    '/*' / '*/' pairs; it has no '//' handling at all, so it is not correct to
    call this function an equivalent of it. The '//' stripping below exists
    purely so that check_perks/check_sandbox's own VERSION/block_body/
    block_values regexes don't get confused by stray '//' text sitting in the
    file (e.g. a trailing "// note" after a value). It has no bearing on what
    the real engine does with that text -- check_no_line_comments is what
    actually enforces the engine-accurate rule and is what makes a stray '//'
    a hard defect regardless of what this function does with it.
    """
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def check_no_line_comments(path, defects):
    """A '//' comment corrupts these files, so reject them outright.

    ScriptParser.stripComments (ScriptParser.java:52-87) recognizes ONLY
    '/* ... */' pairs -- there is no '//' form in the engine at all. A stray
    '//' outside a block comment is therefore never treated as a comment: it
    is not stripped, and it does not stop parsing. It survives as literal
    text inside whichever token it lands in.

    Concretely, ScriptParser.Block.getValue/Value.getValue (ScriptParser.java
    ~218-302) locate a value's key/value split on the first '=' in
    Value.string, where Value.string is just the raw substring between the
    surrounding ',' / '{' / '}' delimiters (ScriptParser.readBlock,
    ScriptParser.java:12-42). A stray '//' does not introduce one of those
    delimiters, so it is absorbed into the current value or block-header
    text verbatim -- e.g. "xp1 = 50 // fifty" parses as the single value
    " 50 // fifty", which fails int parsing and silently corrupts that one
    field, rather than "swallowing" anything past it. CustomPerks.readFile /
    CustomSandboxOptions.readFile concatenating lines without a newline
    separator (CustomPerks.java:84-86, CustomSandboxOptions.java:62-64) is
    irrelevant to this failure mode -- it only matters for where a '/*'
    block comment is allowed to start and end, not for '//'.

    A '//' that already sits inside a well-formed /* ... */ block is
    harmless -- the whole block is one comment either way, stripped as a
    unit by stripComments -- so block-comment bodies are masked to blank
    space (keeping line numbers intact) before scanning for stray '//'
    outside them.
    """
    text = path.read_text(encoding="utf-8")
    masked = re.sub(r"/\*.*?\*/",
                    lambda m: re.sub(r"[^\n]", " ", m.group(0)),
                    text, flags=re.S)
    for number, line in enumerate(masked.splitlines(), start=1):
        if "//" in line:
            defects.append("{}:{} uses a '//' comment. ScriptParser.stripComments "
                           "(ScriptParser.java:52-87) has no '//' handling, so this text is "
                           "never recognized as a comment -- it survives as literal text "
                           "inside whichever value or block header it lands in (e.g. "
                           "'xp1 = 50 // fifty' parses as value ' 50 // fifty', silently "
                           "failing int parsing), corrupting that one field. It does not "
                           "get skipped or stripped. Use /* ... */ instead.".format(path.name, number))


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
    check_unterminated_block_comment(PERKS_FILE, defects)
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
    check_unterminated_block_comment(SANDBOX_FILE, defects)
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

    # Registration and rendering are separate failures. Without 'page' the option still
    # registers -- so the AddXP NPE stays closed and nothing crashes -- but
    # ServerSettingsScreen.lua:5135 skips any custom option whose getPageName() is nil,
    # so no slider is drawn and the miss is invisible until someone opens sandbox settings.
    if values.get("page") != "Character":
        defects.append("MultiplierConfig.Archery has page={!r}, expected 'Character'. "
                       "ServerSettingsScreen.lua:5135 only adds a custom option to the "
                       "settings UI when getPageName() is non-nil, and 'Character' is the "
                       "vanilla page holding the XP multipliers "
                       "(ServerSettingsScreen.lua:4966-5036)."
                       .format(values.get("page")))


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

    # The skill-bar tooltip is a SECOND key, and it is not optional the way the
    # per-level ones are. ISSkillProgressBar:updateTooltip appends
    # getText("IGUI_perks_" .. perk:getName() .. "_Description") unconditionally
    # (ISSkillProgressBar.lua:78) -- getText, not getTextOrNull, so a missing key
    # renders the literal key string in the character screen. The optional
    # per-level lines on the next line DO use getTextOrNull, so
    # "..._Description1".."10" may be absent without harm.
    #
    # Note the key is built from getName(), not from the perk's `translation`
    # field: AddPerk sets name = Translator.getText("IGUI_perks_" + translation)
    # (PerkFactory.java:78, :237-239), i.e. the already-TRANSLATED display name.
    # It only lands on "IGUI_perks_Archery_Description" because IGUI_perks_Archery
    # is "Archery" in EN. A localisation that renames the skill must add a
    # description key spelled with the translated name.
    if "IGUI_perks_Archery_Description" not in data:
        defects.append("{} has no 'IGUI_perks_Archery_Description' key -- hovering the "
                       "Archery skill bar would show the raw string "
                       "'IGUI_perks_Archery_Description' (ISSkillProgressBar.lua:78 uses "
                       "getText, which falls back to the key).".format(IGUI_FILE))
    if not any(key.startswith("HEADER_IG_UI_EN_") for key in data):
        defects.append("{} has no 'HEADER_IG_UI_EN_<modid>' marker key; B42 merges "
                       "translation categories across mods and expects one.".format(IGUI_FILE))


def check_sandbox_translation(defects):
    """The sandbox slider's label.

    SandboxOptions.java:1367 resolves it as Translator.getText("Sandbox_" + shortName),
    and shortName is the segment after the dot (:1341-1342) -- "Archery". A missing key
    renders the literal "Sandbox_Archery" in the settings screen.
    """
    if not SANDBOX_JSON.exists():
        defects.append("MISSING {} -- the sandbox settings screen would label the Archery "
                       "XP multiplier with the raw key 'Sandbox_Archery'.".format(SANDBOX_JSON))
        return
    try:
        data = json.loads(SANDBOX_JSON.read_text(encoding="utf-8"))
    except ValueError as error:
        defects.append("{} is not valid JSON: {}".format(SANDBOX_JSON, error))
        return

    if "Sandbox_Archery" not in data:
        defects.append("{} has no 'Sandbox_Archery' key.".format(SANDBOX_JSON))
    if not any(key.startswith("HEADER_Sandbox_EN_") for key in data):
        defects.append("{} has no 'HEADER_Sandbox_EN_<modid>' marker key; B42 merges "
                       "translation categories across mods and expects one."
                       .format(SANDBOX_JSON))


def lua_table_rows(text, table_name):
    """{ Key = { a = 1, b = 2 }, ... } -> {"Key": {"a": "1", "b": "2"}}."""
    match = re.search(re.escape(table_name) + r"\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    if match is None:
        return None
    rows = {}
    for name, body in re.findall(r"(\w+)\s*=\s*\{([^}]*)\}", match.group(1)):
        rows[name] = dict(re.findall(r"(\w+)\s*=\s*([-\d.]+)", body))
    return rows


def bow_arrow_rows(text):
    """RadArchery.BowArrows -> {"carved": {"recoverChance": "15", "sandboxKey": "..."}, ...}.

    lua_table_rows() captures numeric values only ([-\\d.]+), so it silently drops
    sandboxKey, ammoType and item. This variant captures quoted strings as well.
    """
    match = re.search(r"RadArchery\.BowArrows\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    if match is None:
        return None
    rows = {}
    for name, body in re.findall(r"(\w+)\s*=\s*\{([^}]*)\}", match.group(1)):
        row = dict(re.findall(r"(\w+)\s*=\s*([-\d.]+)", body))
        row.update(dict(re.findall(r'(\w+)\s*=\s*"([^"]*)"', body)))
        rows[name] = row
    return rows


def script_fields(path):
    text = strip_comments(path.read_text(encoding="utf-8"))
    return dict(re.findall(r"^\s*(\w+)\s*=\s*([-\d.]+)\s*,", text, flags=re.M))


def nocked_display_types(text):
    """Bare getType() names of every RadArchery.BowArrows[*].nockedDisplay entry.

    ("Base.NockedArrowCarved" -> "NockedArrowCarved"; RadArchery.Bows and
    RadArchery.BowArcheryScaling both key on the bare type name, with no module prefix.)
    """
    match = re.search(r"RadArchery\.BowArrows\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    if match is None:
        return set()
    return {full_key.rsplit(".", 1)[-1]
            for full_key in re.findall(r'nockedDisplay\s*=\s*"([^"]+)"', match.group(1))}


def check_nocked_arrows_not_bows(text, bow_names, scaling, defects):
    """A nocked-arrow display item must never be treated as a bow.

    NockedArrowCarved / NockedArrowHunting (42/media/scripts/ammo/RadArcheryNockedArrows.txt)
    are `Type = Weapon` items, same as a real bow. RadArcheryXP.lua's isBow() test is exactly
    `RadArchery.Bows[weapon:getType()] ~= nil` -- it has no other way to distinguish a bow from
    any other Weapon-type item -- so a stray entry in RadArchery.Bows would make a hit with the
    nocked arrow displayed in the off-hand award Archery XP as if it were a bow shot. A stray
    entry in RadArchery.BowArcheryScaling is the same mistake one step removed: it would give
    RadArcheryAiming.lua's scaleBow() something to match on getType() and start rewriting the
    display item's HitChance/CriticalChance/MaxRange fields every tick.
    """
    nocked_types = nocked_display_types(text)
    for name in sorted(nocked_types & bow_names):
        defects.append("{!r} is a nocked-arrow display item's getType() (see "
                       "RadArcheryNockedArrows.txt) but is ALSO in RadArchery.Bows. It is "
                       "Type = Weapon, so RadArcheryXP.lua's isBow() check would treat a hit "
                       "with it in the off-hand as a bow hit and award Archery XP for "
                       "it.".format(name))
    for name in sorted(nocked_types & set(scaling)):
        defects.append("{!r} is a nocked-arrow display item's getType() (see "
                       "RadArcheryNockedArrows.txt) but is ALSO in "
                       "RadArchery.BowArcheryScaling.".format(name))


def check_scaling(defects):
    if not REGISTRY_FILE.exists():
        defects.append("MISSING {}".format(REGISTRY_FILE))
        return
    text = REGISTRY_FILE.read_text(encoding="utf-8")

    scaling = lua_table_rows(text, "RadArchery.BowArcheryScaling")
    if scaling is None:
        defects.append("RadArcheryRegistry.lua has no RadArchery.BowArcheryScaling table.")
        return

    # RadArchery.Bows rows are `Name = true`, not sub-tables, so read the names directly.
    match = re.search(r"RadArchery\.Bows\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    bow_names = set(re.findall(r"(\w+)\s*=\s*true", match.group(1))) if match else set()

    check_nocked_arrows_not_bows(text, bow_names, scaling, defects)

    for name in sorted(bow_names - set(scaling)):
        defects.append("Bow {!r} is in RadArchery.Bows but has no BowArcheryScaling row, so "
                       "it silently gets no Archery benefit at all.".format(name))
    for name in sorted(set(scaling) - bow_names):
        defects.append("BowArcheryScaling has a row for {!r}, which is not in "
                       "RadArchery.Bows.".format(name))

    # The two checks above only ever look INSIDE RadArchery.Bows / BowArcheryScaling, so a
    # bow script that was added on disk but never registered in either table is invisible
    # to both -- it silently trains Aiming forever (RadArcheryXP.lua's isBow() is keyed off
    # RadArchery.Bows) with no Archery scaling at all, and nothing above would ever flag it.
    # Enumerate the scripts directory itself to catch that direction of drift too.
    if BOWS_DIR.exists():
        for script_path in sorted(BOWS_DIR.glob("*.txt")):
            stem = script_path.stem
            if stem not in bow_names:
                defects.append("{} exists but {!r} is not in RadArchery.Bows -- this bow is "
                               "invisible to RadArcheryBow.lua, RadArcheryXP.lua's isBow() and "
                               "the Archery scaling, and will always train (or leak) Aiming, "
                               "never Archery.".format(script_path, stem))

    for name in sorted(set(scaling) & bow_names):
        script_path = BOWS_DIR / "{}.txt".format(name)
        if not script_path.exists():
            defects.append("No bow script at {}".format(script_path))
            continue
        fields = script_fields(script_path)
        for registry_key, script_key in SCALING_FIELDS.items():
            registry_value = scaling[name].get(registry_key)
            script_value = fields.get(script_key)
            if registry_value is None:
                defects.append("{} scaling row is missing {!r}.".format(name, registry_key))
            elif script_value is None:
                defects.append("{}.txt has no {} field.".format(name, script_key))
            elif float(registry_value) != float(script_value):
                defects.append("{} DRIFT: registry {}={} but {}.txt {}={}. The Archery curve "
                               "no longer matches the bow's own script."
                               .format(name, registry_key, registry_value,
                                       name, script_key, script_value))


def check_xp_hook(defects):
    """The Archery award must sit on OnHitZombie and must not use the ambiguous static.

    Both of these are regressions that are SILENT in game, which is why they are checked
    statically rather than left to play-testing:

      * OnWeaponHitCharacter fires from inside IsoGameCharacter.Hit (:6784), i.e. only
        for hits that actually resolve damage. OnHitZombie fires at the top of
        IsoZombie.Hit (:1363), before super.Hit and before avoidDamage / noDamage / the
        WeaponHitCharacter hook can zero the hit. Only the latter means "connected".
      * IsoPlayer.isLocalPlayer is overloaded at the same arity on (IsoGameCharacter)
        (IsoPlayer.java:6552) and (Object) (:6556). That is the same Kahlua overload
        shape that made ItemContainer.AddItem silently add nothing here -- no exception,
        no console output. The instance isLocalPlayer() (:6538) is arity-0 with one
        declaration and is absent from IsoGameCharacter, so it cannot be mis-dispatched.
    """
    if not XP_FILE.exists():
        defects.append("MISSING {} -- bow hits would train Aiming instead of Archery, "
                       "and no Archery XP would ever be awarded.".format(XP_FILE))
        return
    # Check the CODE, not the prose documenting it. RadArcheryXP.lua deliberately NAMES
    # the static IsoPlayer.isLocalPlayer(x) in a comment in order to warn against it, so a
    # raw substring search over the whole file would match that warning and fail forever.
    # Lua line comments run from '--' to end of line, and this file uses no --[[ ]] blocks.
    # A '--' inside a string literal would be stripped too; there is none here, and that
    # imprecision can only ever cause a false PASS on a pathological string, never a false
    # FAIL that blocks work.
    text = re.sub(r"--[^\n]*", "", XP_FILE.read_text(encoding="utf-8"))

    if "Events.OnHitZombie.Add(" not in text:
        defects.append("RadArcheryXP.lua never calls Events.OnHitZombie.Add(). The award "
                       "must sit on OnHitZombie, which fires at IsoZombie.java:1363 before "
                       "super.Hit and therefore before any damage gating -- that is what "
                       "makes 'the arrow connected' the trigger.")

    if "Events.OnWeaponHitCharacter.Add(" in text:
        defects.append("RadArcheryXP.lua still calls Events.OnWeaponHitCharacter.Add(). "
                       "That event fires only for hits that resolve damage, and sits after "
                       "the avoidDamage check at IsoGameCharacter.java:6786-6790. Registering "
                       "on it alongside OnHitZombie would also double every award.")

    if "IsoPlayer.isLocalPlayer(" in text:
        defects.append("RadArcheryXP.lua calls the STATIC IsoPlayer.isLocalPlayer(x), which "
                       "is overloaded at the same arity on (IsoGameCharacter) and (Object) "
                       "(IsoPlayer.java:6552, :6556). Kahlua overload dispatch across a "
                       "single argument is exactly what silently broke ItemContainer.AddItem "
                       "in this mod. Use the arity-0 instance method: "
                       "wielder.isLocalPlayer and wielder:isLocalPlayer().")

    # The multiplayer half. Both of these shipped broken in v1.0 and were invisible in
    # single player, where isClient() and isServer() are both false and the old
    # isLocalPlayer()-only guard happened to be exactly right.
    #
    #   * addXp() dispatches only under GameServer.server, or under neither client nor
    #     server (LuaManager.java:9893-9899). On a multiplayer CLIENT it returns having
    #     done nothing -- no exception, nothing in console.txt.
    #   * IsoPlayer.isLocalPlayer() returns false unconditionally when GameServer.server
    #     (IsoPlayer.java:6538-6540), so on a dedicated server it can never pass.
    #
    # So an award guarded on isLocalPlayer() alone runs only where addXp is a no-op and is
    # skipped where it works, and multiplayer earns no Archery XP at all. The award must
    # consult both flags.
    if "isClient()" not in text:
        defects.append("RadArcheryXP.lua never calls isClient(). The award MUST NOT run on a "
                       "multiplayer client: addXp() there falls off the end of its if/else "
                       "and does nothing at all (LuaManager.java:9893-9899), so the award "
                       "would be a silent no-op reporting success -- and a double count once "
                       "the server awards too.")

    if "isServer()" not in text:
        defects.append("RadArcheryXP.lua never calls isServer(). Multiplayer XP is "
                       "server-authoritative -- vanilla's own ranged award fires from "
                       "WeaponHit.process gated on GameServer.server (WeaponHit.java:99-101) "
                       "-- and IsoPlayer.isLocalPlayer() is hardcoded false on a server "
                       "(IsoPlayer.java:6538-6540). Without an isServer() branch the wielder "
                       "guard rejects every player and no MP hit ever awards.")

    if "RadArchery._xpHitHook" not in text:
        defects.append("RadArcheryXP.lua does not store its listener as "
                       "RadArchery._xpHitHook. Removal must be by stored reference, never a "
                       "boolean guard: /reloadlua re-runs this file, and a guard that made "
                       "it skip would leave the old closure registered and double the award.")


def check_recovery_options(defects):
    """The per-arrow recovery sandbox options. Every failure here is silent in game.

      * CustomIntegerSandboxOption.parse returns null unless min, max AND default are all
        present, and the option is then dropped with only a debug-log warning. Lua reads
        nil, RadArchery.getRecoverChance falls back to the registry, and the slider
        appears to do nothing.
      * Without page = RadArchery the option still registers, but
        ServerSettingsScreen.lua:5135 skips any custom option whose getPageName() is nil,
        so no row is drawn at all.
      * A default that has drifted from the registry's recoverChance means a fresh game
        silently plays at a different rate than the fallback path documents.
    """
    if not REGISTRY_FILE.exists() or not SANDBOX_FILE.exists():
        return                      # already reported by check_sandbox / check_scaling

    rows = bow_arrow_rows(REGISTRY_FILE.read_text(encoding="utf-8"))
    if rows is None:
        defects.append("RadArcheryRegistry.lua has no 'RadArchery.BowArrows = { ... }' table.")
        return

    sandbox = strip_comments(SANDBOX_FILE.read_text(encoding="utf-8"))
    try:
        translations = json.loads(SANDBOX_JSON.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        translations = {}           # already reported by check_sandbox_translation

    if "Sandbox_RadArchery" not in translations:
        defects.append("{} has no 'Sandbox_RadArchery' key -- the new sandbox page's TAB "
                       "would render that raw key, because ServerSettingsScreen.lua:5148 "
                       "resolves a page title with getText(\"Sandbox_\" .. page.name)."
                       .format(SANDBOX_JSON))

    for arrow, row in sorted(rows.items()):
        key = row.get("sandboxKey")
        if not key:
            defects.append("RadArchery.BowArrows.{} has no sandboxKey, so "
                           "RadArchery.getRecoverChance can only ever return the registry "
                           "default for it and its slider would do nothing.".format(arrow))
            continue

        option = "option RadArchery.{}".format(key)
        body = block_body(sandbox, option)
        if body is None:
            defects.append("sandbox-options.txt has no '{}' block, so "
                           "SandboxVars.RadArchery.{} is nil.".format(option, key))
            continue

        values = block_values(body)
        if values.get("type") != "integer":
            defects.append("{} type is {!r}, expected 'integer'."
                           .format(option, values.get("type")))
        for field_name in ("min", "max", "default"):
            if field_name not in values:
                defects.append("{} is missing {!r}. CustomIntegerSandboxOption.parse "
                               "returns null unless min, max and default are ALL present, "
                               "and the option is then dropped with only a debug-log "
                               "warning.".format(option, field_name))
        if values.get("page") != "RadArchery":
            defects.append("{} has page={!r}, expected 'RadArchery'. "
                           "ServerSettingsScreen.lua:5135 only adds a custom option to the "
                           "settings screen when getPageName() is non-nil."
                           .format(option, values.get("page")))
        if values.get("min") != "0" or values.get("max") != "100":
            defects.append("{} is min={!r} max={!r}, expected 0 and 100 -- the value is "
                           "rolled against ZombRand(100) in RadArcheryRecovery.lua."
                           .format(option, values.get("min"), values.get("max")))

        expected = row.get("recoverChance")
        if values.get("default") != expected:
            defects.append("{} default is {!r} but RadArchery.BowArrows.{}.recoverChance "
                           "is {!r}. They must match: recoverChance is the fallback used "
                           "whenever the option is unreadable, so drift means a fresh game "
                           "and a fallback game play at different rates."
                           .format(option, values.get("default"), arrow, expected))

        for suffix in ("", "_tooltip"):
            tkey = "Sandbox_{}{}".format(key, suffix)
            if tkey not in translations:
                defects.append("{} has no {!r} key -- that settings row would render the "
                               "raw key string.".format(SANDBOX_JSON, tkey))


def main():
    defects = []
    check_perks(defects)
    check_sandbox(defects)
    check_translation(defects)
    check_sandbox_translation(defects)
    check_xp_hook(defects)
    check_recovery_options(defects)
    check_scaling(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
