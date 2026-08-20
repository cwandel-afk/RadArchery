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


def main():
    defects = []
    check_body_location(defects)
    check_accept_function(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
