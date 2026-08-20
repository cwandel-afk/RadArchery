#!/usr/bin/env python3
"""Offline audit: the Leather Quiver must be wired end to end.

Every way this feature breaks, breaks QUIETLY:

  * AN UNREGISTERED BODY LOCATION is not an error. A bare or misspelled name in a
    `BodyLocation =` field resolves through ResourceLocation to the `base` namespace,
    which holds nothing, and the item simply never renders where it should.
  * A PROP WITH AN UNRESOLVABLE ClothingItem does not render wrong -- it CRASHES every
    remote client that sees the wearer. SyncClothingPacket.java:202-205 dereferences
    itemForAdd.getVisual() with no null check, and InventoryItem.getVisual() returns null
    whenever the ClothingItem is missing or not ready (InventoryItem.java:2314-2328).
  * A GAP IN THE BUCKET LADDER shows an empty quiver at exactly one arrow count and is
    invisible at every other count.
  * A SECOND COPY OF THE CAPACITY silently disagrees with the first. Capacity is written
    once, per quiver, in RadArchery.Quivers.

The bucket boundaries themselves are not checked here -- `luajit tools/quiver-prop-test.lua`
owns those. This tool owns the wiring.

Usage:  python RadArchery/tools/quiver-audit.py
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"

REGISTRIES_FILE = MEDIA / "registries.lua"
LOCATION_FILE = MEDIA / "lua" / "shared" / "RadArcheryQuiverLocation.lua"
ACCEPT_FILE = MEDIA / "lua" / "shared" / "RadArcheryQuiver.lua"

QUIVER_SCRIPT = MEDIA / "scripts" / "quivers" / "LeatherQuiver.txt"
CLOTHING_DIR = MEDIA / "clothing" / "clothingItems"
MODELS_DIR = MEDIA / "models_x"
TEXTURES_DIR = MEDIA / "textures"

LOOT_FILE = MEDIA / "lua" / "server" / "item" / "RadArcheryLoot.lua"

PROPS_SCRIPT = MEDIA / "scripts" / "quivers" / "RadArcheryQuiverArrows.txt"
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"
DISPLAY_FILE = MEDIA / "lua" / "client" / "RadArcheryQuiverDisplay.lua"

QUIVER_ITEM = "LeatherQuiver"
SATCHEL_LOCATION = "base:satchel"

warnings = []

BODY_LOCATION_ID = "radarchery:quiverarrows"
# The tag's NAME, used only to assert the literal string is ABSENT from the accept function.
# hasTag() takes the ItemTag OBJECT registries.lua keeps on RadArchery.ArrowTag
# (InventoryItem.java:3180,3184 -- both overloads take ItemTag, neither takes a String), so
# RadArcheryQuiver.lua must never hold this string at all. Task 5 may reuse this constant for
# its own checks; do not repurpose it into a "must contain" assertion here.
ARROW_TAG = "radarchery:arrow"


def read(path):
    return path.read_text(encoding="utf-8") if path.is_file() else None


def read_lua_source(path):
    """Read a Lua file with whole-line comments stripped, or None if missing.

    Every check in this file that searches LUA source must go through this, never through
    read() directly. A bare regex over raw text cannot tell an ACTIVE `Foo.register(...)`
    call from one sitting inside a `-- Foo.register(...)` comment, so a commented-out (or
    since-deleted-but-still-matched-in-a-comment) registration would search exactly like
    live code while at runtime it registers nothing -- the audit reports OK and the feature
    silently does nothing. That is the worst failure mode CLAUDE.md names for this codebase:
    a silent no-op that reports success. tools/item-tag-audit.py's registered_tags() already
    guards ItemTag.register the same way, by skipping lines whose stripped form starts with
    "--"; this generalizes that rule so every later check added to this file inherits it for
    free instead of reintroducing the same hole once per check.

    Only whole-line comments are handled (a stripped line starting with "--" is dropped
    entirely) -- matching item-tag-audit.py's precedent and every comment style this mod's
    Lua actually uses. No block comments, long-bracket strings, or trailing `code -- comment`
    stripping; none of those appear in this codebase's registries or shared Lua.

    Out of scope on purpose: item scripts (.txt) and JSON are not Lua and are not run
    through this -- a future check over those file types should not reach for this helper.
    """
    text = read(path)
    if text is None:
        return None
    return "\n".join(
        "" if line.strip().startswith("--") else line
        for line in text.splitlines()
    )


def read_script_source(path):
    """Read an item script (.txt) with its C-style /* ... */ block comments stripped, or
    None if missing.

    Every check in this file that searches item-script source must go through this, never
    through read() directly -- the .txt analogue of read_lua_source() above, closing the same
    hole for a different comment syntax. Item scripts do not use Lua's `--`; they use C-style
    block comments, and this mod's own item scripts open with a long `/* ... */` docstring
    that is prone to naming the very field a check is looking for, in prose. That is not
    hypothetical: LeatherQuiver.txt's own top-of-file comment says "the fifteen-arrow limit is
    enforced entirely by AcceptItemFunction.RadArchery_Quiver", and check_quiver_item's
    accept-function check searched raw, uncommented text -- so deleting the real
    `AcceptItemFunction = AcceptItemFunction.RadArchery_Quiver` field still left that exact
    substring sitting in the docstring above it, and the audit reported OK with the wiring
    gone. Found by task 10's negative test N8, the same failure class read_lua_source()
    exists to close for Lua.

    Regex, not a state machine: this codebase's item scripts have no string literal
    containing `/*`, so a DOTALL non-greedy match is sufficient and matches how the rest of
    this file already parses script grammar (call_arguments, extract_brace_block).
    """
    text = read(path)
    if text is None:
        return None
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def call_arguments(text, open_paren_index):
    """Top-level, comma-split arguments of the call whose '(' sits at open_paren_index in
    text -- (list_of_args, index_just_past_close_paren), or (None, None) if the parentheses
    never balance (e.g. a file truncated mid-edit).

    PAREN-BALANCED ON PURPOSE, not a `[^)]*` regex capture. That capture stops at the FIRST
    close-paren, so a nested call inside an argument -- setWornItem(a, f(b, c)) -- truncates
    the capture and desyncs the comma count in BOTH directions: a real 3-argument call can
    read as 2 (a false failure, merely annoying), and a real 2-argument call can read as 3
    because the nested call's OWN comma gets counted -- a false PASS, the dangerous
    direction, since the call this is used to guard leaves no trace in console.txt. A guard
    with a false-pass hole is worse than no guard: it reads as protection that is not there.

    A free-standing helper rather than inlined into one check: more checks are coming to
    this file, and "top-level arguments of a Lua call" is generic enough to be wanted again.
    """
    assert text[open_paren_index] == "("
    depth = 0
    current = []
    args = []
    for i in range(open_paren_index, len(text)):
        ch = text[i]
        if ch == "(":
            depth += 1
            if depth > 1:
                current.append(ch)
        elif ch == ")":
            depth -= 1
            if depth == 0:
                args.append("".join(current).strip())
                # foo() must read as zero arguments, not one empty one.
                return ([] if args == [""] else args), i + 1
            current.append(ch)
        elif ch == "," and depth == 1:
            args.append("".join(current).strip())
            current = []
        else:
            current.append(ch)
    return None, None  # never closed -- unbalanced, e.g. a truncated file mid-edit


def check_body_location(defects):
    text = read_lua_source(REGISTRIES_FILE)
    if text is None:
        defects.append("MISSING {}".format(REGISTRIES_FILE))
        return

    call = re.search(r'ItemBodyLocation\.register\(\s*"([^"]+)"\s*\)', text)
    if not call:
        defects.append(
            "registries.lua does not call ItemBodyLocation.register with a literal id. "
            "This is the ONLY place it may be called: Registry.register throws "
            "IllegalArgumentException on a duplicate (Registry.java:36-40).")
    elif call.group(1) != BODY_LOCATION_ID:
        defects.append(
            "registries.lua registers '{}', expected '{}'.".format(
                call.group(1), BODY_LOCATION_ID))

    if call and ":" not in call.group(1):
        defects.append(
            "the body location id is not namespaced. ResourceLocation defaults a bare "
            "name to the base namespace, which is refused for mods and resolves to nothing.")

    if re.search(r'if\s+ItemBodyLocation\s+then', text):
        defects.append(
            "the ItemBodyLocation registration is GUARDED. A guard turns a missing engine "
            "method into a silent no-op that reports success -- it must fail loudly.")

    if "RadArchery.QuiverBodyLocation" not in text:
        defects.append(
            "registries.lua does not store the registered object on "
            "RadArchery.QuiverBodyLocation. Every consumer API takes an ItemBodyLocation "
            "object, not a string, and there is no string lookup from Lua.")

    loc = read_lua_source(LOCATION_FILE)
    if loc is None:
        defects.append(
            "MISSING {} -- registering the location is not enough; it must also be added "
            "to the Human body-location group or nothing can be worn there.".format(
                LOCATION_FILE))
        return

    if "getOrCreateLocation" not in loc:
        defects.append(
            "{} does not call getOrCreateLocation -- the location is registered but not "
            "in the Human group.".format(LOCATION_FILE.name))

    if "ItemBodyLocation.register" in loc:
        defects.append(
            "{} calls ItemBodyLocation.register. Registration belongs in registries.lua "
            "ONLY; a second call throws IllegalArgumentException (Registry.java:36-40)."
            .format(LOCATION_FILE.name))

    if BODY_LOCATION_ID in loc:
        defects.append(
            "{} spells the body location id as a literal. It must read "
            "RadArchery.QuiverBodyLocation so the name lives in exactly one place."
            .format(LOCATION_FILE.name))


def check_accept_function(defects):
    text = read_lua_source(ACCEPT_FILE)
    if text is None:
        defects.append("MISSING {}".format(ACCEPT_FILE))
        return

    # lua/server never executes on a dedicated-server client, and the accept function is
    # called wherever the transfer runs -- which includes the client UI.
    stray = MEDIA / "lua" / "server" / "RadArcheryQuiver.lua"
    if stray.is_file():
        defects.append(
            "the accept function is in lua/server. It must be in lua/shared: it runs on "
            "whichever host performs the transfer, and lua/server never executes on a "
            "dedicated-server client.")

    if "AcceptItemFunction.RadArchery_Quiver" not in text:
        defects.append(
            "{} does not define AcceptItemFunction.RadArchery_Quiver -- the item script "
            "names that exact function.".format(ACCEPT_FILE.name))

    # hasTag() takes an ItemTag OBJECT, never a String -- InventoryItem.hasTag has only
    # hasTag(ItemTag...) and hasTag(ItemTag) (InventoryItem.java:3180,3184), and no vanilla
    # Lua call site passes a bare tag name. A literal "radarchery:arrow" here would compile
    # and match nothing at runtime: hasTag(String) does not exist, so Kahlua either errors
    # or -- if some overload absorbs it -- silently returns false forever, and the quiver
    # refuses every arrow with nothing in console.txt. RadArchery.ArrowTag is the only
    # correct handle, so require it and refuse the literal outright.
    if "RadArchery.ArrowTag" not in text:
        defects.append(
            "{} does not read RadArchery.ArrowTag. hasTag() takes the ItemTag OBJECT "
            "(InventoryItem.java:3180,3184), not the tag's name -- there is no string "
            "overload to fall back to.".format(ACCEPT_FILE.name))

    if ARROW_TAG in text:
        defects.append(
            "{} spells the tag id '{}' as a literal string. hasTag() has no String "
            "overload -- pass RadArchery.ArrowTag instead, the object registries.lua "
            "already keeps for exactly this call.".format(ACCEPT_FILE.name, ARROW_TAG))

    if "RadArchery.Quivers" not in text:
        defects.append(
            "{} does not read its cap from RadArchery.Quivers. Capacity is written once, "
            "per quiver, in the registry.".format(ACCEPT_FILE.name))

    # A literal cap here would be a second copy of a number the registry already owns.
    # Matches a magnitude comparison against a bare number: `< 15`, `>= 15`. Deliberately
    # narrower than a general number match: `==`/`~=` guard against nil (`quiver == nil`)
    # and are not capacity comparisons, and a bare digit inside a comment or a string like
    # "radarchery:arrow" must not trip this -- read_lua_source() already strips comments,
    # and no digit appears in the tag id, but the operator restriction is what keeps this
    # from firing on unrelated equality checks anywhere else in the file.
    literal_cap = re.search(r'[<>]=?\s*(\d+)', text)
    if literal_cap:
        defects.append(
            "{} compares against the literal {}. Read the capacity from "
            "RadArchery.Quivers instead -- a second copy of the limit is drift waiting "
            "to happen.".format(ACCEPT_FILE.name, literal_cap.group(1)))


def clothing_asset_check(defects, clothing_name, owner):
    """The ClothingItem must exist and name a model + texture. Missing ART is a warning;
    a missing or malformed XML is a defect.

    This is the remote-client NPE guard. SyncClothingPacket.java:202-205 dereferences
    itemForAdd.getVisual() with NO null check, and InventoryItem.getVisual() returns null
    whenever the ClothingItem is missing or not ready (InventoryItem.java:2314-2328). A
    prop whose XML does not load therefore crashes every remote client that sees the
    wearer -- it does not merely render wrong.
    """
    xml_path = CLOTHING_DIR / (clothing_name + ".xml")
    if not xml_path.is_file():
        defects.append(
            "{} names ClothingItem '{}' but {} does not exist. getVisual() returns null "
            "for an unresolvable ClothingItem and SyncClothingPacket.java:202-205 "
            "dereferences it unchecked -- this CRASHES every remote client that sees the "
            "wearer.".format(owner, clothing_name, xml_path))
        return

    xml = read(xml_path)

    model = re.search(r"<m_MaleModel>([^<]+)</m_MaleModel>", xml or "")
    if not model or not model.group(1).strip():
        defects.append("{} has no m_MaleModel.".format(xml_path.name))
    else:
        art = MEDIA / model.group(1).strip().replace("\\", "/")
        if not art.is_file():
            warnings.append(
                "ART NOT YET PRESENT: {} referenced by {}".format(art, xml_path.name))

    tex = re.search(r"<textureChoices>([^<]+)</textureChoices>", xml or "")
    if not tex or not tex.group(1).strip():
        defects.append("{} has no textureChoices.".format(xml_path.name))
    else:
        art = TEXTURES_DIR / (tex.group(1).strip().replace("\\", "/") + ".png")
        if not art.is_file():
            warnings.append(
                "ART NOT YET PRESENT: {} referenced by {}".format(art, xml_path.name))


def tier_props():
    """Prop item names in RadArchery.QuiverArrowTiers, in file order."""
    registry = read(REGISTRY_FILE) or ""
    block = re.search(r"RadArchery\.QuiverArrowTiers\s*=\s*\{(.*?)\n\}",
                      registry, re.S)
    if not block:
        return []
    return re.findall(r'prop\s*=\s*"([^"]+)"', block.group(1))


def check_props(defects):
    props = tier_props()
    if not props:
        defects.append(
            "could not read RadArchery.QuiverArrowTiers out of {} -- every prop check "
            "below depends on it.".format(REGISTRY_FILE.name))
        return

    text = read(PROPS_SCRIPT)
    if text is None:
        defects.append("MISSING {}".format(PROPS_SCRIPT))
        return

    declared = set(re.findall(r"^\s*item\s+(RadArcheryQuiverArrows_\w+)",
                              text, re.M))

    # Both directions. A tier naming a nonexistent item renders nothing at that count; an
    # item no tier names is dead weight that will drift.
    for prop in props:
        if prop not in declared:
            defects.append(
                "RadArchery.QuiverArrowTiers names '{}' but no such item is declared in "
                "{}. That bucket renders an EMPTY quiver.".format(prop, PROPS_SCRIPT.name))
    for item in sorted(declared - set(props)):
        defects.append(
            "{} declares '{}' but no tier references it -- dead item.".format(
                PROPS_SCRIPT.name, item))

    location_id = BODY_LOCATION_ID
    for prop in props:
        block = re.search(
            r"item\s+" + re.escape(prop) + r"\s*\{(.*?)\n\s*\}", text, re.S)
        if not block:
            continue
        body = block.group(1)

        m = re.search(r"\bBodyLocation\s*=\s*([^,\n]+)", body)
        if not m or m.group(1).strip() != location_id:
            defects.append(
                "{} must set BodyLocation = {}.".format(prop, location_id))

        m = re.search(r"\bClothingItem\s*=\s*([^,\n]+)", body)
        if not m:
            defects.append(
                "{} has no ClothingItem. getVisual() returns null without one and "
                "SyncClothingPacket.java:202-205 dereferences it unchecked -- this CRASHES "
                "every remote client that sees the wearer.".format(prop))
        else:
            clothing_asset_check(defects, m.group(1).strip(), prop)

        # The props are engine-managed and must never reach a recipe or a loot table.
        if re.search(r"\bTags\s*=", body):
            defects.append(
                "{} carries Tags. The display props must never be offered to any recipe; "
                "in particular they must NOT carry {}.".format(prop, ARROW_TAG))

    loot = read(MEDIA / "lua" / "server" / "item" / "RadArcheryLoot.lua") or ""
    for prop in props:
        if prop in loot:
            defects.append(
                "{} appears in RadArcheryLoot.lua. The display props are engine-managed "
                "and must never spawn as loot.".format(prop))


def check_display_handler(defects):
    text = read_lua_source(DISPLAY_FILE)
    if text is None:
        defects.append("MISSING {}".format(DISPLAY_FILE))
        return

    if BODY_LOCATION_ID in text:
        defects.append(
            "{} spells the body location id as a literal. Read "
            "RadArchery.QuiverBodyLocation instead -- a setter and a registration that "
            "disagree by one character desync forever with nothing in console.txt."
            .format(DISPLAY_FILE.name))

    if "RadArchery.quiverProp" not in text:
        defects.append(
            "{} does not call RadArchery.quiverProp. The bucket ladder is asserted offline "
            "only while it stays in the registry.".format(DISPLAY_FILE.name))

    # The arity-0 instance method. The static IsoPlayer.isLocalPlayer(x) is overloaded at
    # the same arity and Kahlua has picked the wrong one twice in this mod's history.
    if not re.search(r"player[\w]*[:.]isLocalPlayer\s*\(\s*\)", text):
        defects.append(
            "{} does not gate on the arity-0 player:isLocalPlayer(). OnPlayerUpdate never "
            "fires for remote players (IsoPlayer.java:2238-2287), and the static overload "
            "is a Kahlua dispatch hazard.".format(DISPLAY_FILE.name))

    if re.search(r"==\s*getPlayer\s*\(\s*\)", text):
        defects.append(
            "{} compares against getPlayer(), which only ever returns player 0 and would "
            "silently exclude split-screen player 2.".format(DISPLAY_FILE.name))

    # Compare-then-set. setWornItem resets the model AND sends a packet.
    if not re.search(r"getWornItem", text):
        defects.append(
            "{} never reads the current worn prop, so it cannot be comparing before it "
            "writes. setWornItem calls resetModelNextFrame and sends SyncClothing; an "
            "unconditional per-tick write does both every frame."
            .format(DISPLAY_FILE.name))

    if "Events.OnPlayerUpdate.Remove" not in text:
        defects.append(
            "{} does not remove its listener before adding it. A reload would leave the "
            "old closure registered alongside the new one.".format(DISPLAY_FILE.name))

    # setWornItem's arity-2 form delegates to the arity-3 form with forceDropTooHeavy = true
    # (IsoGameCharacter.java:3770-3771), which at :3791 REMOVEs the outgoing prop and
    # AddWorldInventoryItems it onto the square whenever the player is over capacity --
    # hasRoomFor's floatingPointCorrection(capacityWeight) + weightVal <= effectiveCapacity
    # (ItemContainer.java:267) already fails before the Weight = 0.0 prop is even added.
    # Being overweight is routine, not an edge case, so a two-argument call here litters the
    # ground with a stray "Quiver Arrows" item on every bucket crossing. The failure is
    # cosmetic-but-silent -- nothing in console.txt -- so it needs this guard, not a human
    # remembering. Every setWornItem( call in this file must carry a third argument.
    #
    # Extracted via call_arguments(), NOT a `[^)]*` regex capture -- that stops at the first
    # ')', so a nested call in an argument (setWornItem(location, instanceItem(want), false))
    # would desync the comma count and could pass a genuinely broken two-argument call. See
    # call_arguments' own docstring for why that direction of the bug is the dangerous one.
    for call in re.finditer(r"setWornItem\s*(\()", text):
        args, _ = call_arguments(text, call.start(1))
        if args is None:
            defects.append(
                "{} has a setWornItem( call whose parentheses never close (starting at "
                "text offset {}). Cannot verify it carries a third argument."
                .format(DISPLAY_FILE.name, call.start()))
        elif len(args) < 3:
            defects.append(
                "{} calls setWornItem with only {} argument(s): 'setWornItem({})'. The "
                "two-argument form defaults forceDropTooHeavy to true "
                "(IsoGameCharacter.java:3770-3771) and will drop the outgoing prop on the "
                "ground the moment the player is overweight. Pass false explicitly."
                .format(DISPLAY_FILE.name, len(args), ", ".join(args)))

    # hasTag() takes an ItemTag OBJECT, never a String -- same trap and same fix as the
    # accept function's check_accept_function above. Require the object, and refuse the
    # literal tag id outright so a typo or a "simplification" back to a string cannot pass.
    if "RadArchery.ArrowTag" not in text:
        defects.append(
            "{} does not read RadArchery.ArrowTag. hasTag() takes the ItemTag OBJECT "
            "(InventoryItem.java:3180,3184), not the tag's name -- there is no string "
            "overload to fall back to.".format(DISPLAY_FILE.name))

    if ARROW_TAG in text:
        defects.append(
            "{} spells the tag id '{}' as a literal string. hasTag() has no String "
            "overload -- pass RadArchery.ArrowTag instead, the object registries.lua "
            "already keeps for exactly this call.".format(DISPLAY_FILE.name, ARROW_TAG))


def check_quiver_item(defects):
    text = read_script_source(QUIVER_SCRIPT)
    if text is None:
        defects.append("MISSING {}".format(QUIVER_SCRIPT))
        return

    if "module Base" not in text:
        defects.append("{} must declare its item in module Base.".format(
            QUIVER_SCRIPT.name))

    for field, want in (("BodyLocation", SATCHEL_LOCATION),
                        ("CanBeEquipped", SATCHEL_LOCATION)):
        m = re.search(r"\b" + field + r"\s*=\s*([^,\n]+)", text)
        if not m:
            defects.append("{} has no {}.".format(QUIVER_SCRIPT.name, field))
        elif m.group(1).strip() != want:
            defects.append("{} sets {} = {}, expected {}.".format(
                QUIVER_SCRIPT.name, field, m.group(1).strip(), want))

    if "AcceptItemFunction.RadArchery_Quiver" not in text:
        defects.append(
            "{} does not set AcceptItemFunction = AcceptItemFunction.RadArchery_Quiver -- "
            "without it the quiver accepts any item at all.".format(QUIVER_SCRIPT.name))

    m = re.search(r"\bClothingItem\s*=\s*([^,\n]+)", text)
    if not m:
        defects.append(
            "{} has no ClothingItem, so the quiver would be invisible when worn."
            .format(QUIVER_SCRIPT.name))
    else:
        clothing_asset_check(defects, m.group(1).strip(), QUIVER_SCRIPT.name)


def check_registry_covers_items(defects):
    registry = read(MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua")
    if registry and QUIVER_ITEM not in registry:
        defects.append(
            "{} ships as an item but has no RadArchery.Quivers entry, so the accept "
            "function refuses everything put into it.".format(QUIVER_ITEM))


RECIPE_FILE = MEDIA / "scripts" / "crafting" / "RadArcheryQuiverRecipes.txt"
RECIPE_NAME = "SewLeatherQuiver"


def extract_brace_block(text, header_pattern):
    """First balanced {...} block whose opening brace follows a match of `header_pattern`,
    or None if the header is absent or the braces never close.

    Brace-balanced (like call_arguments()), not a `[^}]*` regex capture -- a nested block
    (an `inputs{}` or `outputs{}` inside a `craftRecipe{}`) would close the capture at the
    FIRST '}', truncating the block. Shared by every per-block check in this file: a
    craftRecipe block, and the inputs/outputs blocks nested inside one.
    """
    m = re.search(header_pattern, text)
    if not m:
        return None
    brace_start = text.find("{", m.start())
    if brace_start == -1:
        return None
    depth = 0
    for i in range(brace_start, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[brace_start:i + 1]
    return None  # unbalanced braces -- e.g. a file truncated mid-edit


def extract_recipe_block(text, recipe_name):
    """Extract the named craftRecipe block from text, or None if not found.

    Brace-balanced extraction to avoid false matches on comments or strings.
    Later checks can safely parse a single recipe independently without interference
    from other recipes in the same file. This enables per-recipe SkillRequired and
    output validation as more recipes are added.
    """
    return extract_brace_block(
        text, r"craftRecipe\s+" + re.escape(recipe_name) + r"\s*\{")


def quiver_registry_keys():
    """Item ids (without the 'Base.' prefix) that RadArchery.Quivers in RadArcheryRegistry.lua
    declares as known quivers, e.g. ["LeatherQuiver"].

    check_recipe() uses this to generalise the output check to every craftRecipe block in
    this file: RadArchery.Quivers is the single registry of what a quiver IS (capacity is
    written once, per quiver, there -- see the module docstring), so a recipe here that
    outputs anything else is either a mistake or a file that has outgrown its name.
    """
    registry = read_lua_source(REGISTRY_FILE) or ""
    block = re.search(r"RadArchery\.Quivers\s*=\s*\{(.*?)\n\}", registry, re.S)
    if not block:
        return []
    return re.findall(r"^\s*(\w+)\s*=\s*\{", block.group(1), re.M)


def check_recipe(defects):
    text = read(RECIPE_FILE)
    if text is None:
        defects.append("MISSING {}".format(RECIPE_FILE))
        return

    if extract_recipe_block(text, RECIPE_NAME) is None:
        defects.append("{} does not declare craftRecipe {}.".format(
            RECIPE_FILE.name, RECIPE_NAME))
        return

    quiver_keys = quiver_registry_keys()
    if not quiver_keys:
        defects.append(
            "could not read RadArchery.Quivers out of {} -- the recipe output check "
            "below depends on it.".format(REGISTRY_FILE.name))

    # Every craftRecipe block in this file is checked, not just RECIPE_NAME -- a recipe
    # added here later must be checked as strictly as this one, or loudly unrecognised,
    # never silently skipped because it wasn't the recipe this file shipped with.
    for recipe_match in re.finditer(r"craftRecipe\s+(\w+)\s*\{", text):
        recipe_name = recipe_match.group(1)
        block = extract_recipe_block(text, recipe_name)
        if block is None:
            defects.append(
                "{} recipe {} has braces that never balance.".format(
                    RECIPE_FILE.name, recipe_name))
            continue

        m = re.search(r"\bSkillRequired\s*=\s*([^,\n]+)", block)
        if not m:
            defects.append("{} recipe {} has no SkillRequired.".format(
                RECIPE_FILE.name, recipe_name))
        elif m.group(1).strip() != "Tailoring:2":
            defects.append("{} recipe {} sets SkillRequired = {}, expected Tailoring:2.".format(
                RECIPE_FILE.name, recipe_name, m.group(1).strip()))

        # Output: must land on a known quiver, i.e. a key in RadArchery.Quivers. Only actual
        # 'item N Base.X' lines count -- read() does not strip comments, so a name that
        # merely appears in a comment must not satisfy this.
        outputs_block = extract_brace_block(block, r"outputs\s*\{")
        if outputs_block is None:
            defects.append("{} recipe {} has no outputs block.".format(
                RECIPE_FILE.name, recipe_name))
        else:
            output_item = None
            for line in outputs_block.splitlines():
                code = line.split("#")[0].split("//")[0].split("--")[0]
                m2 = re.search(r"\bitem\s+\d+\s+\[?Base\.(\w+)", code)
                if m2:
                    output_item = m2.group(1)
                    break

            if output_item is None:
                defects.append(
                    "{} recipe {} declares an outputs block with no recognisable "
                    "'item N Base.X' line.".format(RECIPE_FILE.name, recipe_name))
            elif quiver_keys and output_item not in quiver_keys:
                defects.append(
                    "{} recipe {} outputs Base.{}, which is not a key in "
                    "RadArchery.Quivers -- this file makes quivers; either the output or "
                    "the recipe is in the wrong place.".format(
                        RECIPE_FILE.name, recipe_name, output_item))

            # RECIPE_NAME specifically must output QUIVER_ITEM exactly -- the generic
            # "is it A quiver" check above is not enough for the one recipe this task
            # actually specifies.
            if recipe_name == RECIPE_NAME and output_item != QUIVER_ITEM:
                defects.append("{} recipe {} does not output Base.{}.".format(
                    RECIPE_FILE.name, RECIPE_NAME, QUIVER_ITEM))

        # heavythread is a drainable. Destroying one to spend two units is the exact defect
        # recipe-consumption-audit.py exists to catch; vanilla's own satchel recipe omits the
        # flag. Checked in EVERY recipe in this file, not just the first one it shipped with.
        inputs_block = extract_brace_block(block, r"inputs\s*\{")
        if inputs_block:
            for line in inputs_block.splitlines():
                if "heavythread" in line and "mode:destroy" in line:
                    defects.append(
                        "{} recipe {} destroys a whole heavythread drainable to spend a "
                        "few units of it. Drop mode:destroy, as vanilla SewHideSatchel does."
                        .format(RECIPE_FILE.name, recipe_name))


EN_DIR = MEDIA / "lua" / "shared" / "Translate" / "EN"


def check_translations(defects):
    item_names = read(EN_DIR / "ItemName.json") or ""
    recipes = read(EN_DIR / "Recipes.json") or ""
    tooltips = read(EN_DIR / "Tooltip.json") or ""

    if '"Base.{}"'.format(QUIVER_ITEM) not in item_names:
        defects.append("EN/ItemName.json has no Base.{} entry.".format(QUIVER_ITEM))

    for prop in tier_props():
        if '"Base.{}"'.format(prop) not in item_names:
            defects.append(
                "EN/ItemName.json has no Base.{} entry. The props should never surface, "
                "but an unnamed one would show a raw item id if they ever did."
                .format(prop))

    if '"{}"'.format(RECIPE_NAME) not in recipes:
        defects.append("EN/Recipes.json has no {} entry.".format(RECIPE_NAME))

    if '"Tooltip_{}"'.format(QUIVER_ITEM) not in tooltips:
        defects.append("EN/Tooltip.json has no Tooltip_{} entry, which the item script "
                       "references.".format(QUIVER_ITEM))


def check_loot(defects):
    text = read_lua_source(LOOT_FILE)
    if text is None:
        defects.append("MISSING {}".format(LOOT_FILE))
        return

    if "QUIVER_LISTS" not in text:
        defects.append(
            "{} has no QUIVER_LISTS. The quiver is specified as lootable, not craft-only."
            .format(LOOT_FILE.name))
        return

    if not re.search(r'addFlat\(\s*"' + QUIVER_ITEM + r'"\s*,\s*QUIVER_LISTS\s*\)', text):
        defects.append(
            "{} defines QUIVER_LISTS but never injects it -- a table nothing reads spawns "
            "nothing, with no error.".format(LOOT_FILE.name))


def main():
    defects = []
    check_body_location(defects)
    check_accept_function(defects)
    check_display_handler(defects)
    check_quiver_item(defects)
    check_registry_covers_items(defects)
    check_props(defects)
    check_recipe(defects)
    check_loot(defects)
    check_translations(defects)

    for warning in warnings:
        print(warning)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
