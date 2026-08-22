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
# lua/SERVER, deliberately. Vanilla lua/server/Items/AcceptItemFunction.lua opens with
# `AcceptItemFunction = {}`, which replaces the global table; LoadDirBase runs "shared"
# at boot and "server" at world load, vanilla ahead of mods in each pass, so a
# definition made from lua/shared is wiped before the world exists. check_accept_file
# below fails if this file moves back.
ACCEPT_FILE = MEDIA / "lua" / "server" / "RadArcheryQuiver.lua"

# lua/SHARED, deliberately, and for the mirror image of the reason ACCEPT_FILE is lua/server.
# Both callers place the arrow inside `if not isClient()` -- the SP host and the MP SERVER --
# and a dedicated server loads lua/client with onlyChecksum = true (GameServer.java:1453), so a
# lua/client home would make un-nocking into the quiver a no-op on every server with nothing in
# console.txt. check_stow() below fails if the file moves.
STOW_FILE = MEDIA / "lua" / "shared" / "RadArcheryQuiverStow.lua"

# The two -- and only two -- ways one arrow comes back out of one bow. Both must route through
# RadArchery.stowArrow and neither may place the arrow itself; see check_stow().
STOW_CALLERS = (
    MEDIA / "lua" / "shared" / "TimedActions" / "RadArcheryUnnockAction.lua",
    MEDIA / "lua" / "shared" / "RadArcheryRack.lua",
)

QUIVER_SCRIPT = MEDIA / "scripts" / "quivers" / "LeatherQuiver.txt"
CLOTHING_DIR = MEDIA / "clothing" / "clothingItems"
MODELS_DIR = MEDIA / "models_x"
TEXTURES_DIR = MEDIA / "textures"
GUID_TABLE = MEDIA / "fileGuidTable.xml"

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

# The bone every quiver mesh hangs off. Bip01_Pelvis is where the quiver sits as of
# 2026-08-20 -- hip-carried rather than on the back, and the same bone vanilla's own
# belt_left_upside attachment point hangs from (models_characters.txt: offset
# 0.057 0.087 -0.022, rotate 144 3 109, bone Bip01_Pelvis).
#
# THE CLOTHING PATH CANNOT REPRODUCE THAT offset/rotate. ClothingItemXML has 18 elements and
# none of them is a transform, so a clothing model lands at its bone's origin and every bit
# of placement is baked into the mesh. Vanilla's numbers above are therefore a reference for
# where the artist should put the mesh origin, NOT something that can be written down here.
# The attachment system (AttachmentType -> ISHotbarAttachDefinition -> AttachedLocations)
# is the subsystem that owns offset/rotate/scale; see the note in models-and-icons.md before
# proposing a move to it, because it is a hotbar slot and not a worn slot.
#
# Both halves of the display -- the quiver body and whichever arrow bundle is showing -- must
# name the SAME bone, or the arrows drift off the quiver as the character moves.
# check_guid_table's sibling check below enforces that; do not relax it to "any valid bone".
QUIVER_ATTACH_BONE = "Bip01_Pelvis"

# The character skeleton, verbatim from SkeletonBone.java. A bone name that is not in this
# enum does not raise: SkeletonBone.getBoneOrdinal falls back to `None` via tryParseEnum,
# so a typo attaches the model to nothing at all, silently. The three non-bone sentinels at
# the end of the enum (Translation_Data, BONE_COUNT, None) are deliberately excluded.
SKELETON_BONES = {
    "Dummy01", "Bip01", "Bip01_Pelvis", "Bip01_Spine", "Bip01_Spine1", "Bip01_Neck",
    "Bip01_Head", "Bip01_L_Clavicle", "Bip01_L_UpperArm", "Bip01_L_Forearm", "Bip01_L_Hand",
    "Bip01_L_Finger0", "Bip01_L_Finger1", "Bip01_R_Clavicle", "Bip01_R_UpperArm",
    "Bip01_R_Forearm", "Bip01_R_Hand", "Bip01_R_Finger0", "Bip01_R_Finger1",
    "Bip01_BackPack", "Bip01_L_Thigh", "Bip01_L_Calf", "Bip01_L_Foot", "Bip01_L_Toe0",
    "Bip01_R_Thigh", "Bip01_R_Calf", "Bip01_R_Foot", "Bip01_R_Toe0", "Bip01_DressFront",
    "Bip01_DressFront02", "Bip01_DressBack", "Bip01_DressBack02", "Bip01_Prop1",
    "Bip01_Prop2",
}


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
    hypothetical: LeatherQuiver.txt's own top-of-file comment says "AcceptItemFunction
    .RadArchery_Quiver still governs WHAT goes in", and check_quiver_item's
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

    # THE DIRECTION OF THIS CHECK WAS BACKWARDS AND IT SHIPPED THE BUG. It used to insist
    # the accept function live in lua/shared, reasoning that lua/server does not run on a
    # dedicated-server client. That premise is simply false -- LoadDirBase("server") is
    # called from GameLoadingState.java:150, which is the loading state for single player
    # AND the multiplayer client, as well as from GameServer.java:1454. lua/CLIENT is the
    # directory a dedicated server skips, not lua/server.
    #
    # Meanwhile lua/shared is the one place this definition CANNOT survive: vanilla
    # media/lua/server/Items/AcceptItemFunction.lua opens with `AcceptItemFunction = {}`,
    # replacing the table wholesale, and the "server" pass runs after the "shared" pass with
    # vanilla files ordered ahead of mod files (LuaManager.java:1180-1182, :1232). The key
    # was defined at boot and gone by the time a world existed, so every transfer logged
    # `no such function "AcceptItemFunction.RadArchery_Quiver"` and the container fell back
    # to accepting anything.
    stray = MEDIA / "lua" / "shared" / "RadArcheryQuiver.lua"
    if stray.is_file():
        defects.append(
            "the accept function is in lua/shared. It must be in lua/server: vanilla's "
            "lua/server/Items/AcceptItemFunction.lua assigns `AcceptItemFunction = {}`, "
            "and the server pass runs after the shared pass with vanilla ahead of mods, so "
            "a definition made from lua/shared is wiped before the world loads.")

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

    # THIS CHECK WAS INVERTED ON 2026-08-21, AND THE INVERSION IS THE POINT. It used to
    # REQUIRE a count cap here, read from RadArchery.Quivers. That cap was removed because a
    # Lua-side count rule cannot be enforced in multiplayer and its half-enforcement was
    # itself a shipped bug:
    #
    #   ISInventoryTransferAction:isValid() opens its MP branch with `if isClient()` and
    #   RETURNS TRUE at :75 -- ahead of the hasRoomFor call at :110 and the isItemAllowed
    #   call at :117. A drag on an MP client therefore never runs this function, and a real
    #   session put 20 arrows into a 15-arrow quiver.
    #
    #   RadArchery.stowArrow runs under `if not isClient()` and DOES run it. So the drag
    #   ignored the cap while un-nocking obeyed it, and every arrow returned to an
    #   overfilled quiver went to the main inventory instead -- the exact behaviour the
    #   quiver exists to prevent.
    #
    # How many arrows fit is now the item script's `Capacity =` weight budget, applied by
    # the engine on every path that applies any limit at all. Reinstating a count rule here
    # would re-create a limit that one path obeys and another cannot see, so the audit
    # refuses it rather than merely preferring the registry.
    #
    # Matched on the count expression itself and on magnitude comparisons against a bare
    # number (`< 15`, `>= 15`). `==`/`~=` are excluded deliberately: they guard against nil
    # (`item == nil`) and are not capacity tests. read_lua_source() has already stripped
    # comments, so the prose above cannot trip this.
    if re.search(r"getItems\(\)\s*:\s*size\(\)", text):
        defects.append(
            "{} counts the container's items. A count cap here is unenforceable in "
            "multiplayer -- ISInventoryTransferAction:isValid returns true at :75 for an "
            "MP client and never reaches its isItemAllowed call at :117, so a drag "
            "bypasses this function entirely while stowArrow obeys it. Let the item "
            "script's Capacity weight budget be the limit.".format(ACCEPT_FILE.name))

    literal_cap = re.search(r"[<>]=?\s*(\d+)", text)
    if literal_cap:
        defects.append(
            "{} compares against the literal {}. The quiver's limit is the item script's "
            "`Capacity =` weight budget, not a number in Lua -- a Lua-side cap is invisible "
            "to the MP drag path (ISInventoryTransferAction.lua:75) and so would be "
            "enforced against un-nocking only.".format(ACCEPT_FILE.name, literal_cap.group(1)))


def guid_table():
    r"""{clothing item name: guid} declared in the mod's fileGuidTable.xml, or None if the
    file is absent.

    THE GATE EVERY MOD-ADDED CLOTHING ITEM MUST PASS, AND THE ONE NOTHING TELLS YOU ABOUT.
    A `ClothingItem = Foo` field is NOT resolved by looking for Foo.xml. OutfitManager
    .java:423-428 turns the name into the path "media/clothing/clothingItems/Foo.xml", asks
    ZomboidFileSystem.getGuidFromFilePath for that path's GUID, and -- crucially --

        if (guid != null) { ... scriptItem.setClothingItemAsset(...); }

    simply SKIPS the assignment when the lookup misses. That map is built only from
    fileGuidTable.xml files: the game's own, plus each mod's, read from
    <mod>/media/fileGuidTable.xml and <mod>/<version>/media/fileGuidTable.xml
    (ZomboidFileSystem.java:1063-1084). A mod that ships none contributes no entries, and
    the FileNotFoundException raised for the missing file is caught and DISCARDED at :1071
    with no log line.

    Downstream, Item.clothingItemAsset stays null, InventoryItem.getVisual() returns null
    (InventoryItem.java:2314-2317), and WornItems.getItemVisuals:162 skips any worn item
    whose visual is null. The character wears the item, the inventory shows it equipped, the
    tooltip is right -- and nothing renders, with an empty console.

    This audit previously checked that each clothing XML existed and named a model and a
    texture, all of which was true, while the item was unreachable. Existence is not
    reachability.
    """
    text = read(GUID_TABLE)
    if text is None:
        return None
    out = {}
    for block in re.findall(r"<files>(.*?)</files>", text, re.S):
        path = re.search(r"<path>([^<]+)</path>", block)
        guid = re.search(r"<guid>([^<]+)</guid>", block)
        if path and guid:
            stem = path.group(1).strip().replace("\\", "/").rsplit("/", 1)[-1]
            if stem.lower().endswith(".xml"):
                stem = stem[:-4]
            out[stem] = guid.group(1).strip()
    return out


def resolve_clothing_model(raw):
    r"""The file a ClothingItem's m_MaleModel/m_FemaleModel actually loads, or None.

    MIRRORS THE ENGINE, WHICH DOES NOT TREAT THIS PATH AS media-RELATIVE. This check used
    to join the raw value onto 42/media/ and call it resolved. That is wrong, and it is why
    `models_x\LeatherQuiver.fbx` -- which exists at 42/media/models_x/LeatherQuiver.fbx and
    so passed -- rendered nothing on a worn quiver while the ground model was fine. The real
    sequence is:

      PopTemplateManager.processModelFileName  backslashes -> slashes, then lowercase.
      FileTask_AbstractLoadModel.checkExtensionType:67-73  if the name contains "." or
        "media/", use it as-is; if it does NOT contain "media/", PREPEND "media/models_x/".
      :90-105  otherwise try "media/models_x/<name>" with .fbx, .glb and .x appended.

    So the value is rooted at media/models_x ALREADY, and writing the directory out again
    yields media/models_x/models_x/... -- which does not exist, loads nothing, and logs
    nothing. Bare "LeatherQuiver" and "LeatherQuiver.fbx" both work; "models_x/..." never
    does. Vanilla writes the full "media\models_X\..." form, which also works via the
    contains("media/") branch, but no mod needs it.

    The ground model is a completely separate path -- WorldStaticModel resolves through the
    item script's own `model` block -- which is exactly why the ground item looked correct
    while the worn item was invisible. Never infer one from the other.

    Case is not consulted: the engine lowercases the name and then resolves it through
    ZomboidFileSystem, which is case-insensitive. Extension case is normalized here for the
    same reason.
    """
    name = raw.strip().replace("\\", "/").lower()
    if not name:
        return None
    if "media/" in name:
        # Absolute-from-root form. Only vanilla uses it; resolve against the mod tree.
        candidate = ROOT / "42" / name[name.index("media/"):]
        return candidate if candidate.is_file() else None
    if "." in name:
        candidate = MODELS_DIR / name
        return candidate if candidate.is_file() else None
    for ext in (".fbx", ".glb", ".x"):
        candidate = MODELS_DIR / (name + ext)
        if candidate.is_file():
            return candidate
    return None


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

    # Reachability, checked before anything about the XML's contents: an item the engine
    # never loads cannot be fixed by correcting the model path inside it.
    table = guid_table()
    if table is None:
        # check_guid_table() reports the missing table once. Repeating it per clothing item
        # would bury the six other defects behind six copies of the same sentence.
        pass
    elif clothing_name not in table:
        defects.append(
            "{} is not listed in {}. OutfitManager.java:423-428 looks up "
            "'media/clothing/clothingItems/{}.xml' in the file-GUID map and skips the "
            "item entirely when it misses -- {} would wear nothing, silently."
            .format(clothing_name, GUID_TABLE.name, clothing_name, owner))
    else:
        declared = re.search(r"<m_GUID>([^<]+)</m_GUID>", xml or "")
        if declared and declared.group(1).strip() != table[clothing_name]:
            defects.append(
                "{} declares m_GUID {} but {} maps its path to {}. The engine keys the "
                "loaded asset by the TABLE's guid, so the two disagreeing is not fatal "
                "today -- but outfit references and any future lookup by m_GUID resolve to "
                "different things. Keep them identical."
                .format(xml_path.name, declared.group(1).strip(), GUID_TABLE.name,
                        table[clothing_name]))

    for field in ("m_MaleModel", "m_FemaleModel"):
        model = re.search(r"<{0}>([^<]*)</{0}>".format(field), xml or "")
        if not model or not model.group(1).strip():
            defects.append("{} has no {}.".format(xml_path.name, field))
            continue
        raw = model.group(1).strip()
        if raw.replace("\\", "/").lower().startswith("models_x/"):
            defects.append(
                "{} {} is '{}'. Clothing model paths are ALREADY rooted at media/models_x "
                "(FileTask_AbstractLoadModel.checkExtensionType:67-73), so naming the "
                "directory again resolves to media/models_x/models_x/... -- nothing loads, "
                "nothing is logged, and the item is invisible when worn while its "
                "WorldStaticModel keeps rendering fine on the ground. Write '{}'."
                .format(xml_path.name, field, raw, raw.replace("\\", "/").split("/", 1)[1]))
            continue
        # A DEFECT, NOT A WARNING. This was a warning while the meshes were still being
        # authored; the art landed 2026-08-20 and the grace period is over. A clothing
        # model that resolves to nothing produces no console line of any kind -- the
        # character simply wears nothing -- so a warning that still exits 0 is precisely
        # the silent-no-op-reporting-success failure this repo bans. If a future quiver is
        # added ahead of its mesh, add the mesh as an empty placeholder rather than
        # softening this back to a warning.
        if resolve_clothing_model(raw) is None:
            defects.append(
                "{} {} names '{}', which resolves to no file under {}. The engine logs "
                "nothing for this -- the item is simply invisible when worn."
                .format(xml_path.name, field, raw, MODELS_DIR))

    # These meshes are STATIC props, not meshes skinned to the character skeleton. With an
    # empty m_AttachBone the engine takes the skinned path -- PopTemplateManager
    # .addClothingItem:88-93 calls newAdditionalModelInstance, which binds to the character's
    # animPlayer -- and an unrigged mesh has nothing to bind to, so it renders nowhere. A
    # non-empty bone routes to newStaticInstance instead, which is the rigid-prop path.
    # Vanilla's own bags CAN leave this blank because their meshes live under
    # models_X/Skinned/ and are rigged; ours are not.
    bone = re.search(r"<m_AttachBone>([^<]*)</m_AttachBone>", xml or "")
    if not bone or not bone.group(1).strip():
        defects.append(
            "{} has an empty m_AttachBone. This mod's clothing meshes are unrigged static "
            "props, so an empty bone sends them down the skinned path "
            "(PopTemplateManager.addClothingItem:88-93) and they render nowhere. Name a "
            "skeleton bone -- this mod uses {}.".format(
                xml_path.name, QUIVER_ATTACH_BONE))
    elif bone.group(1).strip() not in SKELETON_BONES:
        defects.append(
            "{} attaches to '{}', which is not a bone in the character skeleton "
            "(SkeletonBone.java). An unknown bone attaches the model to nothing."
            .format(xml_path.name, bone.group(1).strip()))

    tex = re.search(r"<textureChoices>([^<]+)</textureChoices>", xml or "")
    if not tex or not tex.group(1).strip():
        defects.append("{} has no textureChoices.".format(xml_path.name))
    else:
        # Rooted at media/textures with .png appended -- Model.java:92 builds exactly
        # "media/textures/" + name + ".png". Same promotion from warning to defect as the
        # mesh check above, for the same reason: a missing texture is silent.
        art = TEXTURES_DIR / (tex.group(1).strip().replace("\\", "/") + ".png")
        if not art.is_file():
            defects.append(
                "{} names textureChoices '{}', but {} does not exist. Model.java:92 "
                "resolves this as media/textures/<name>.png.".format(
                    xml_path.name, tex.group(1).strip(), art))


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

    # ONE wornQuiver, in lua/shared. This file carried a byte-identical private copy until
    # 2026-08-22, and a copy is not a harmless duplicate here: the slot it reads
    # (ItemBodyLocation.SATCHEL) is a fact about the ITEM, so shipping a quiver on another
    # slot means finding every lookup. Missing this one is silent in the worst way -- the
    # quiver is worn, visible and stows arrows correctly, and simply never shows them.
    #
    # Checked as a DEFINITION, not as an absence of the word: the call below is spelled
    # `RadArchery.wornQuiver`, so a check for "wornQuiver" not appearing would be vacuous.
    if re.search(r"local\s+function\s+wornQuiver\s*\(", text):
        defects.append(
            "{} defines its own local wornQuiver. There is one, RadArchery.wornQuiver in "
            "{} -- a second copy drifts from it the first time a quiver ships on a slot "
            "other than base:satchel, and the symptom is a worn quiver that never displays "
            "its arrows.".format(DISPLAY_FILE.name, STOW_FILE.name))

    if "RadArchery.wornQuiver" not in text:
        defects.append(
            "{} does not use RadArchery.wornQuiver to find the quiver.".format(
                DISPLAY_FILE.name))
    elif 'require "RadArcheryQuiverStow"' not in text:
        defects.append(
            '{} calls RadArchery.wornQuiver without requiring "RadArcheryQuiverStow". Load '
            "order would decide whether the function exists.".format(DISPLAY_FILE.name))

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


def check_guid_table(defects):
    """The file-GUID table itself: complete, unambiguous and free of dead rows.

    clothing_asset_check() proves each item this feature needs is listed. This proves the
    table as a whole is sane, which the per-item check cannot see:

      * a clothing XML in the tree that NOBODY listed is unreachable the moment some item
        script names it -- cheaper to fail now than to rediscover the invisible-item
        symptom once per new quiver;
      * two paths sharing one guid collapse in FileGuidTable.guidToPath (FileGuidTable
        .java:32, a plain map put), so one of the two items silently loads the OTHER's mesh
        -- a wrong model, not a missing one, which is much harder to read as a wiring bug;
      * a row pointing at a file that no longer exists resolves to a GUID whose path load
        then throws inside OutfitManager.getClothingItem's try block, which logs "Failed to
        load ClothingItem" and returns null.
    """
    table = guid_table()
    if table is None:
        defects.append(
            "{} does not exist. Without it NO clothing item this mod ships is reachable -- "
            "OutfitManager.java:423-428 resolves `ClothingItem =` through the file-GUID "
            "map and silently skips the item when the path is absent, and "
            "ZomboidFileSystem.java:1071 discards the FileNotFoundException for a missing "
            "table. Every worn item renders nothing, with an empty console."
            .format(GUID_TABLE))
        return

    on_disk = {p.stem for p in CLOTHING_DIR.glob("*.xml")}

    for name in sorted(on_disk - set(table)):
        defects.append(
            "{}.xml exists but is not listed in {}. An unlisted clothing item is "
            "unreachable -- any item script naming it wears nothing, silently."
            .format(name, GUID_TABLE.name))

    for name in sorted(set(table) - on_disk):
        defects.append(
            "{} lists '{}.xml', which does not exist in {}. Drop the row."
            .format(GUID_TABLE.name, name, CLOTHING_DIR))

    seen = {}
    for name, guid in sorted(table.items()):
        if guid in seen:
            defects.append(
                "{} gives '{}' and '{}' the same guid {}. FileGuidTable.java:32 keeps only "
                "the last path per guid, so one of them silently loads the other's model."
                .format(GUID_TABLE.name, seen[guid], name, guid))
        seen[guid] = name


def check_attach_bones_agree(defects):
    """Every clothing item this mod ships must name the SAME attach bone.

    The quiver body and the seven arrow bundles are separate worn items drawn independently;
    they only look like one object because they hang off one bone and their mesh origins
    agree. Move the quiver and leave a bundle behind -- or update six bundles out of seven --
    and the arrows detach from the quiver at exactly the arrow counts you did not re-test.
    That is a partial, count-dependent breakage that reads as an art bug rather than a
    config one, which is why it is worth a check rather than a convention.
    """
    bones = {}
    for xml_path in sorted(CLOTHING_DIR.glob("*.xml")):
        m = re.search(r"<m_AttachBone>([^<]*)</m_AttachBone>", read(xml_path) or "")
        if m and m.group(1).strip():
            bones.setdefault(m.group(1).strip(), []).append(xml_path.name)

    if len(bones) > 1:
        detail = "; ".join("%s: %s" % (b, ", ".join(f)) for b, f in sorted(bones.items()))
        defects.append(
            "the clothing items disagree on m_AttachBone ({}). The quiver body and every "
            "arrow bundle must hang off one bone or the arrows detach from the quiver at "
            "some arrow counts and not others.".format(detail))
    elif bones and QUIVER_ATTACH_BONE not in bones:
        defects.append(
            "the clothing items all attach to '{}', but QUIVER_ATTACH_BONE in this audit "
            "says '{}'. One of the two is stale -- decide which, and update it here with "
            "the reason.".format(next(iter(bones)), QUIVER_ATTACH_BONE))


def check_stow(defects):
    """An arrow leaving a bow must go into the worn quiver, through ONE shared decision.

    Every defect here is invisible in play. A quiver that is never stowed into looks exactly
    like a quiver the player forgot to fill; the arrow does come back either way, just to the
    wrong container, so there is no error, no missing item and nothing in console.txt. The
    only way to notice by playing is to count arrows across a reload cycle.

    Note the file this does NOT check: RadArcheryArrowSelect.lua takes arrows OUT via
    transferBullets, which searches the whole inventory including bag contents, so the quiver
    needs no special handling on the way in. This is the return trip only.
    """
    source = read_lua_source(STOW_FILE)
    if source is None:
        defects.append(
            "MISSING {} -- the shared un-nock destination. Without it both callers fall back "
            "to whatever they do inline, which is how they drifted apart before."
            .format(STOW_FILE))
        return

    for name in ("RadArchery.wornQuiver", "RadArchery.stowArrow"):
        if "function {}(".format(name) not in source:
            defects.append("{} does not define {}.".format(STOW_FILE.name, name))

    # TWO GATES, ASKING TWO DIFFERENT QUESTIONS. Both are required.
    #
    # isItemAllowed runs the container's AcceptItemFunction (ItemContainer.java:300-309) --
    # for a quiver, the radarchery:arrow tag and nothing else. It answers "what kind of thing
    # is this", and contains no capacity branch of any sort.
    if "isItemAllowed" not in source:
        defects.append(
            "{} does not gate the quiver add on isItemAllowed, so un-nocking can put "
            "anything the accept function would have refused into a quiver."
            .format(STOW_FILE.name))

    # hasRoomFor answers "does it fit", and since the count cap was removed on 2026-08-21 it
    # is the quiver's ONLY limit on this path. isItemAllowed does not check weight, so
    # without this un-nocking could pile arrows into a quiver indefinitely.
    #
    # THE ARITY IS THE CHECK. hasRoomFor(IsoGameCharacter, InventoryItem) at :210 and
    # hasRoomFor(IsoGameCharacter, float) at :233 have the SAME ARITY, and Kahlua has picked
    # the wrong same-arity overload in this mod twice. Only the (chr, float, float) form at
    # :237 is unambiguous. The item form must not be used for a second reason as well: its
    # branch at :216-224 decides a worn container's room from the WEARER's total carry
    # weight whenever the item is not already in their inventory -- and a freshly
    # instanceItem'd arrow never is -- so an over-encumbered archer, routine in this game,
    # would stop stowing to the quiver entirely. That is the behaviour the feature replaced.
    #
    # Counts arguments at the top level of the call so a nested call in an argument cannot
    # be miscounted.
    room_calls = re.findall(r"hasRoomFor\s*\(([^()]*(?:\([^()]*\)[^()]*)*)\)", source)
    if not room_calls:
        defects.append(
            "{} does not call hasRoomFor. The item script's `Capacity =` weight budget is "
            "the quiver's only limit since the count cap was removed, and isItemAllowed "
            "does not check weight -- without this, un-nocking fills a quiver forever."
            .format(STOW_FILE.name))
    for args in room_calls:
        if args.count(",") != 2:
            defects.append(
                "{} calls hasRoomFor with {} arguments. Use the three-argument "
                "(chr, weight, weight) form: it is the only arity Kahlua cannot confuse "
                "with another overload, and the two-argument item form gates the quiver on "
                "the WEARER's carry weight (ItemContainer.java:216-224) so an encumbered "
                "archer stops stowing to it.".format(STOW_FILE.name, args.count(",") + 1))

    # CONFIRM THE ADD BY COUNTING, not by AddItem's return value -- ItemContainer.AddItem is
    # overloaded on InventoryItem and String at the same arity and Kahlua has picked the wrong
    # one in this mod before, adding nothing while returning non-nil. A trusted return makes
    # the inventory fallback unreachable and loses the arrow.
    if len(re.findall(r"getItems\(\)\s*:\s*size\(\)", source)) < 2:
        defects.append(
            "{} does not read getItems():size() on both sides of the quiver AddItem, so it "
            "is trusting AddItem's return value to prove the add landed.".format(
                STOW_FILE.name))

    # BOTH destinations must sync. An add on the server that never sends leaves the client's
    # copy of the container short by one arrow until something else resyncs it -- and the
    # arrow-count display prop is driven off that client-side count.
    if len(re.findall(r"sendAddItemToContainer\s*\(", source)) < 2:
        defects.append(
            "{} does not call sendAddItemToContainer for both the quiver and the inventory "
            "fallback; the unsynced branch leaves an MP client an arrow short."
            .format(STOW_FILE.name))

    if "getInventory()" not in source:
        defects.append(
            "{} has no main-inventory fallback, so an arrow leaving a bow with no quiver "
            "worn (or a full one) is destroyed.".format(STOW_FILE.name))

    # The slot wornQuiver() looks in. check_quiver_item() already pins LeatherQuiver's
    # BodyLocation to base:satchel; this pins the LOOKUP to the same constant so the two
    # cannot drift into a quiver that is worn, visible, and never stowed into.
    if "ItemBodyLocation.SATCHEL" not in source:
        defects.append(
            "{} does not look the quiver up on ItemBodyLocation.SATCHEL, which is the slot "
            "{} declares.".format(STOW_FILE.name, QUIVER_SCRIPT.name))

    for caller in STOW_CALLERS:
        text = read_lua_source(caller)
        if text is None:
            defects.append("MISSING {}".format(caller))
            continue

        if "RadArchery.stowArrow" not in text:
            defects.append(
                "{} returns an arrow to the player without going through "
                "RadArchery.stowArrow, so that door ignores the quiver."
                .format(caller.name))

        # A leftover inline add is worse than a missing one: it would put the arrow in the
        # main inventory IN ADDITION to the quiver copy stowArrow made, duplicating it.
        if re.search(r"getInventory\(\)\s*:\s*AddItem\s*\(", text):
            defects.append(
                "{} still adds the returned arrow to the main inventory itself. stowArrow "
                "owns the add; a second one duplicates the arrow.".format(caller.name))

        if 'require "RadArcheryQuiverStow"' not in text:
            defects.append(
                '{} does not require "RadArcheryQuiverStow". Load order would decide whether '
                "RadArchery.stowArrow exists when the arrow comes back.".format(caller.name))


def main():
    defects = []
    check_guid_table(defects)
    check_attach_bones_agree(defects)
    check_body_location(defects)
    check_accept_function(defects)
    check_stow(defects)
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
