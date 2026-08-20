# Leather Quiver Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship an arrows-only wearable container that renders its contents on the character in five count buckets.

**Architecture:** A real container item (`Base.LeatherQuiver`, worn on `base:satchel`) plus a display-only prop item worn in a mod-registered body location (`radarchery:quiverarrows`). A client handler compares the arrow count against a descending threshold table and swaps the prop only when the bucket changes. The quiver item itself is never replaced, so its contents never move.

**Tech Stack:** Project Zomboid Build 42 — item scripts (`.txt`), clothing item XML, Lua 5.1 (Kahlua), Python 3 offline audits, LuaJIT offline unit tests.

**Spec:** `docs/superpowers/specs/2026-08-19-leather-quiver-design.md`

## Global Constraints

- **Item IDs stay in `module Base`.** Every item script in this mod does.
- **Namespaced ids are mandatory for mod registrations.** `RegistryReset.createLocation` throws on the `base` namespace for mods. A bare name in a `BodyLocation =` field silently resolves to `base:<name>`, which is nothing.
- **Never guard an engine call** with `if ItemBodyLocation then`. A missing engine method must fail loudly, not degrade to a silent no-op.
- **Register exactly once.** `Registry.register` throws `IllegalArgumentException` on a duplicate id (`Registry.java:36-40`). `registries.lua` is the only place `ItemBodyLocation.register` may be called.
- **Lua is 5.1 (Kahlua).** Beware same-arity Java overloads; use the arity-0 instance method `player:isLocalPlayer()`, never the static `IsoPlayer.isLocalPlayer(x)`.
- **Directory casing must match on-disk exactly** — this mod ships `42/media/models_x/` (lowercase `x`). A dev box is case-insensitive; a Linux dedicated server is not.
- **Icons must be exactly 32×32 PNG** or `icon-audit.py` fails.
- **No new drainable may be destroyed to spend one use** — `recipe-consumption-audit.py` governs this.
- **Balance numbers live in the registry only.** Offline tests read them from the registry, never hardcode a second copy.
- **`radarchery:arrow` must never be added to the off-hand display arrows.**
- **Commit after every task.** Message bodies explain *why*, per repo convention, and end with the `Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>` trailer.

## File Structure

| File | Responsibility |
|---|---|
| `42/media/registries.lua` | **Modify.** Sole registration of the `radarchery:quiverarrows` body location; stores the returned object on the `RadArchery` global. |
| `42/media/lua/shared/RadArcheryQuiverLocation.lua` | **Create.** Adds the registered location to the Human body-location group. |
| `42/media/lua/shared/RadArcheryRegistry.lua` | **Modify.** `RadArchery.Quivers`, `RadArchery.QuiverArrowTiers`, `RadArchery.quiverProp`. |
| `42/media/lua/shared/RadArcheryQuiver.lua` | **Create.** `AcceptItemFunction.RadArchery_Quiver` — arrows only, capacity capped. |
| `42/media/lua/client/RadArcheryQuiverDisplay.lua` | **Create.** Compares arrow count to the worn prop and swaps when the bucket changes. |
| `42/media/scripts/quivers/LeatherQuiver.txt` | **Create.** The container item and its model block. |
| `42/media/scripts/quivers/RadArcheryQuiverArrows.txt` | **Create.** The five display props. |
| `42/media/clothing/clothingItems/RadArchery_LeatherQuiver.xml` | **Create.** Worn quiver model. |
| `42/media/clothing/clothingItems/RadArchery_QuiverArrows_0N.xml` ×5 | **Create.** Worn bundle models. |
| `42/media/scripts/crafting/RadArcheryQuiverRecipes.txt` | **Create.** `SewLeatherQuiver` at Tailoring 2. |
| `42/media/lua/server/item/RadArcheryLoot.lua` | **Modify.** `QUIVER_LISTS` and its injection. |
| `42/media/lua/shared/Translate/EN/*.json` | **Modify.** Item names, recipe name, tooltip. |
| `tools/quiver-audit.py` | **Create.** Owns the wiring; grown incrementally, one task at a time. |
| `tools/quiver-prop-test.lua` | **Create.** Owns the bucket boundaries. |

**Why the audit grows incrementally:** in this codebase the offline audit *is* the test for script and wiring work — there is no way to unit-test an item script. Each task therefore adds its own checks to `tools/quiver-audit.py` first (red), then adds the content that makes them pass (green). That keeps the red-to-green span to a single task instead of deferring all verification to the end.

---

### Task 1: Register the body location

**Files:**
- Modify: `42/media/registries.lua`
- Create: `42/media/lua/shared/RadArcheryQuiverLocation.lua`
- Create: `tools/quiver-audit.py`

**Interfaces:**
- Consumes: nothing.
- Produces: the global `RadArchery.QuiverBodyLocation` (an `ItemBodyLocation` object) and `RadArchery.QuiverBodyLocationId` (the string `"radarchery:quiverarrows"`). Every later task reads the id from the constant and never spells it as a literal.

**Background the implementer needs:**

`ModRegistries.init()` runs each mod's `media/registries.lua` through `LuaManager.RunLua` — the same Lua state everything else uses — and it runs **before** `ScriptManager.Load()` parses item scripts (`GameWindow.initShared()`, `ModRegistries.init:()V` at 127, `ScriptManager.Load:()V` at 145). So a body location registered there exists by the time a `BodyLocation =` field names it.

`ItemBodyLocation.register(String)` is public (`ItemBodyLocation.java:141`) and **returns the created object**. Keep that object: every consumer API (`BodyLocationGroup.getOrCreateLocation`, `IsoGameCharacter.getWornItem`, `setWornItem`) takes an `ItemBodyLocation`, not a string. There is no convenient string lookup from Lua.

Both `registries.lua` and `RadArcheryRegistry.lua` use `RadArchery = RadArchery or {}`, so **load order between them does not matter** — neither clobbers the other.

`Registry.reset()` drops every non-`base` entry each boot (`Registry.java:58-68`) and `registries.lua` re-adds them next boot. Expected; nothing to do.

- [ ] **Step 1: Write the failing audit**

Create `tools/quiver-audit.py`:

```python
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

BODY_LOCATION_ID = "radarchery:quiverarrows"


def read(path):
    return path.read_text(encoding="utf-8") if path.is_file() else None


def check_body_location(defects):
    text = read(REGISTRIES_FILE)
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

    if ":" not in (call.group(1) if call else ""):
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

    loc = read(LOCATION_FILE)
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


def main():
    defects = []
    check_body_location(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
```

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/quiver-audit.py`
Expected: FAIL, reporting that `registries.lua` does not call `ItemBodyLocation.register` and that `RadArcheryQuiverLocation.lua` is missing.

- [ ] **Step 3: Register the location**

Append to `42/media/registries.lua`:

```lua
-- Custom body location for the quiver's display arrows. Same slot and the same lifecycle
-- as the AmmoType and ItemTag registrations above: ModRegistries.init() runs this file
-- through LuaManager.RunLua before ScriptManager.Load() parses item scripts, so the
-- location exists by the time a `BodyLocation =` field names it.
--
-- THIS IS THE ONLY PLACE THIS MAY BE CALLED. Registry.register throws
-- IllegalArgumentException on a duplicate id (Registry.java:36-40), so a second
-- registration anywhere would be a hard crash at boot rather than a warning.
--
-- The returned OBJECT is kept, not just the string: BodyLocationGroup.getOrCreateLocation,
-- IsoGameCharacter.getWornItem and setWornItem all take an ItemBodyLocation, and there is
-- no string lookup reachable from Lua. RadArcheryRegistry.lua opens with the same
-- `RadArchery = RadArchery or {}`, so load order between the two files does not matter.
--
-- Namespaced for the same reason the tag above is: RegistryReset refuses the base
-- namespace for mods, and a bare name silently becomes base:<name>, which is nothing.
-- Never guarded -- a missing engine method must fail loudly.
RadArchery = RadArchery or {}
RadArchery.QuiverBodyLocationId = "radarchery:quiverarrows"
RadArchery.QuiverBodyLocation = ItemBodyLocation.register("radarchery:quiverarrows")
```

Create `42/media/lua/shared/RadArcheryQuiverLocation.lua`:

```lua
-- Adds the quiver's display-arrow location to the Human body-location group.
--
-- Registering the location (registries.lua) and putting it in the group are two separate
-- steps: the registry makes the id resolvable, the group is what WornItems actually
-- iterates. Without this file the location resolves fine and nothing can ever be worn
-- there -- a silent no-op of exactly the kind this mod audits against.
--
-- lua/shared, not lua/client: a dedicated server builds body-location groups too, and
-- lua/client never executes there.
--
-- Vanilla's BodyLocations.lua opens with "Locations must be declared in render-order".
-- Appending puts ours last, so the bundle renders on top of the quiver -- correct for
-- arrows sitting in it.
--
-- No exclusivity or hide-model rules are declared. The location is ours alone and no
-- vanilla clothing can occupy it, so there is nothing to be exclusive with.

require "NPCs/BodyLocations"

local group = BodyLocations.getGroup("Human")
group:getOrCreateLocation(RadArchery.QuiverBodyLocation)
```

- [ ] **Step 4: Run the audit to verify it passes**

Run: `python tools/quiver-audit.py`
Expected: `OK`

- [ ] **Step 5: Commit**

```bash
git add 42/media/registries.lua 42/media/lua/shared/RadArcheryQuiverLocation.lua tools/quiver-audit.py
git commit -F - <<'EOF'
feat(radarchery): register the quiver display-arrow body location

The visible arrow bundle is a worn prop, so it needs a body location of its
own. ItemBodyLocation.register is public and shares the registries.lua hook
the AmmoType and ItemTag registrations already use, which runs before script
parsing.

The registration keeps the returned OBJECT, not just the id string: every
consumer API takes an ItemBodyLocation and none accepts a name, so the string
alone would be unusable from Lua.

Registration and group membership are separate steps and both are required.
The id resolving is not the same as the location being iterable by WornItems;
without the group entry nothing can be worn there and nothing says so.

tools/quiver-audit.py starts here and grows with each following task. It fails
on a guarded registration, a bare (non-namespaced) id, a second register call
outside registries.lua, and a handler spelling the id as a literal.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 2: The bucket ladder

**Files:**
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (append after the `BowStrain` block)
- Create: `tools/quiver-prop-test.lua`

**Interfaces:**
- Consumes: nothing from Task 1 at runtime.
- Produces:
  - `RadArchery.Quivers` — table keyed by item type, each `{ capacity = <number> }`.
  - `RadArchery.QuiverArrowTiers` — array of `{ min = <number>, prop = <string> }`, descending by `min`.
  - `RadArchery.quiverProp(n)` — takes a number, returns the prop item type string, or `nil` when `n <= 0`.

**Background the implementer needs:**

`quiverProp` must be **pure** — a number in, a string or nil out, no engine objects — so it can be executed by `luajit` with no game running. That purity is the entire reason the ladder lives in the registry rather than inline in the handler: a wrong boundary renders a plausible-looking bundle and is indistinguishable from a right one by playing.

Buckets are 1, 2, 3–4, 5–9, 10+.

- [ ] **Step 1: Write the failing test**

Create `tools/quiver-prop-test.lua`:

```lua
-- Offline unit test for RadArchery.quiverProp.
--
--   luajit tools/quiver-prop-test.lua
--
-- The function is pure Lua with no engine dependency, which is why the bucket ladder lives
-- in the registry rather than inline in the display handler. A wrong boundary renders a
-- perfectly plausible bundle of arrows -- it just renders the wrong one -- so playing the
-- game cannot distinguish a correct ladder from an incorrect one. This file is the only
-- place the boundaries are checked at all.
--
-- THE PROP NAMES ARE READ FROM THE REGISTRY, NEVER HARDCODED HERE, for the same reason
-- tools/bow-strain-test.lua and tools/recover-chance-test.lua state: a second copy of a
-- value is not a second opinion, it is one more thing to forget. What IS asserted here is
-- the SHAPE of the ladder -- which bucket a count falls into -- because that is the
-- design decision, and it is expressed as tier indices rather than names.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryRegistry"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-46s got %s, want %s",
                            label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-46s %s", label, tostring(got)))
    end
end

-- Tier 1 is the largest bucket (10+), tier 5 the smallest (exactly 1). Expressing the
-- expectations as indices means renaming a prop cannot silently rewrite the ladder.
local function propForTier(i)
    return RadArchery.QuiverArrowTiers[i].prop
end

print("Buckets: 1 / 2 / 3-4 / 5-9 / 10+")
print("")

check("0 arrows -> no bundle worn", RadArchery.quiverProp(0), nil)
check("negative count -> no bundle worn", RadArchery.quiverProp(-3), nil)

check("1 arrow", RadArchery.quiverProp(1), propForTier(5))
check("2 arrows", RadArchery.quiverProp(2), propForTier(4))
check("3 arrows (bucket floor)", RadArchery.quiverProp(3), propForTier(3))
check("4 arrows (bucket ceiling)", RadArchery.quiverProp(4), propForTier(3))
check("5 arrows (bucket floor)", RadArchery.quiverProp(5), propForTier(2))
check("9 arrows (bucket ceiling)", RadArchery.quiverProp(9), propForTier(2))
check("10 arrows (bucket floor)", RadArchery.quiverProp(10), propForTier(1))
check("15 arrows (Leather Quiver full)", RadArchery.quiverProp(15), propForTier(1))
check("99 arrows (top tier is open-ended)", RadArchery.quiverProp(99), propForTier(1))

print("")
print("Ladder shape:")

-- Descending, strictly. A tie or an ascending pair makes an earlier tier shadow a later
-- one, which reads as a bucket that can never be selected.
local ok = true
for i = 2, #RadArchery.QuiverArrowTiers do
    if RadArchery.QuiverArrowTiers[i].min >= RadArchery.QuiverArrowTiers[i - 1].min then
        ok = false
    end
end
check("tiers strictly descending by min", ok, true)

check("bottom tier is min = 1",
      RadArchery.QuiverArrowTiers[#RadArchery.QuiverArrowTiers].min, 1)

-- Every count from 1 to the largest capacity the mod ships must resolve. A gap renders an
-- empty quiver at exactly one count and is invisible at every other.
local largest = 0
for _, quiver in pairs(RadArchery.Quivers) do
    if quiver.capacity > largest then largest = quiver.capacity end
end
local gaps = 0
for n = 1, largest do
    if RadArchery.quiverProp(n) == nil then gaps = gaps + 1 end
end
check(string.format("no unmatched count in 1..%d", largest), gaps, 0)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `luajit tools/quiver-prop-test.lua`
Expected: FAIL — an error attempting to index `RadArchery.QuiverArrowTiers` (nil), because the registry does not define it yet.

- [ ] **Step 3: Add the registry data and the function**

Append to `42/media/lua/shared/RadArcheryRegistry.lua`:

```lua
-- Quivers ------------------------------------------------------------------------------
--
-- CAPACITY IS WRITTEN ONCE, HERE, PER QUIVER. The item script's `Capacity =` field is a
-- WEIGHT budget, not a slot count -- an arrow weighs 0.025, so any sane Capacity would
-- admit hundreds. The arrow limit is enforced solely by AcceptItemFunction.RadArchery_Quiver
-- (lua/shared/RadArcheryQuiver.lua), which reads the number from this table. A second copy
-- of the limit anywhere is drift waiting to happen.
RadArchery.Quivers = {
    LeatherQuiver = { capacity = 15 },
}

-- How many arrows the character is SEEN to carry. Descending by `min`; first match wins.
--
-- Buckets: 1 / 2 / 3-4 / 5-9 / 10+. The top tier is deliberately open-ended, so a later
-- quiver with a larger capacity needs no new mesh and no change here.
--
-- These are display buckets, NOT balance numbers -- but they are still checked offline by
-- luajit tools/quiver-prop-test.lua, because a wrong boundary renders a perfectly
-- plausible bundle and cannot be told from a right one by playing.
RadArchery.QuiverArrowTiers = {
    { min = 10, prop = "RadArcheryQuiverArrows_05" },
    { min = 5,  prop = "RadArcheryQuiverArrows_04" },
    { min = 3,  prop = "RadArcheryQuiverArrows_03" },
    { min = 2,  prop = "RadArcheryQuiverArrows_02" },
    { min = 1,  prop = "RadArcheryQuiverArrows_01" },
}

-- The display prop for a given arrow count, or nil when nothing should be worn.
--
-- Pure: a number in, a string or nil out, no engine objects. That is what lets
-- tools/quiver-prop-test.lua assert every boundary with no game running.
function RadArchery.quiverProp(count)
    if type(count) ~= "number" or count <= 0 then return nil end
    for _, tier in ipairs(RadArchery.QuiverArrowTiers) do
        if count >= tier.min then return tier.prop end
    end
    return nil
end
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `luajit tools/quiver-prop-test.lua`
Expected: `OK`, with all 14 assertions listed and none marked `***`.

- [ ] **Step 5: Confirm the earlier audit still passes**

Run: `python tools/quiver-audit.py`
Expected: `OK`

- [ ] **Step 6: Commit**

```bash
git add 42/media/lua/shared/RadArcheryRegistry.lua tools/quiver-prop-test.lua
git commit -F - <<'EOF'
feat(radarchery): add the quiver bucket ladder to the registry

Five display buckets -- 1 / 2 / 3-4 / 5-9 / 10+ -- as a descending threshold
table, first match wins. The top tier is open-ended on purpose: a later quiver
with a larger capacity needs no new mesh and no change here.

quiverProp is pure so luajit can assert every boundary offline. That is the
whole reason the ladder lives in the registry rather than inline in the display
handler -- a wrong boundary renders a perfectly plausible bundle of arrows and
is indistinguishable from a right one by playing.

Capacity is written once, per quiver, in RadArchery.Quivers. The item script's
Capacity field is a weight budget rather than a slot count and cannot enforce
the arrow limit; the accept function reads the real number from here.

The test asserts bucket SHAPE by tier index rather than by prop name, so
renaming a prop cannot silently rewrite the ladder, and it checks the ladder is
strictly descending, bottoms out at 1, and leaves no unmatched count below the
largest capacity shipped.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 3: Restrict the quiver to arrows

**Files:**
- Create: `42/media/lua/shared/RadArcheryQuiver.lua`
- Modify: `tools/quiver-audit.py`

**Interfaces:**
- Consumes: `RadArchery.Quivers` from Task 2.
- Produces: `AcceptItemFunction.RadArchery_Quiver(container, item)` — returns `true` to **accept**. Referenced from the item script in Task 4 as `AcceptItemFunction = AcceptItemFunction.RadArchery_Quiver`.

**Background the implementer needs:**

`AcceptItemFunction` is live in B42: `ItemContainer.java:300` resolves the named Lua function, and vanilla uses it for `Wallet` and `KeyRing`. The convention — see vanilla `media/lua/server/Items/AcceptItemFunction.lua` — is that the function returns **TRUE to ACCEPT**. Getting this backwards produces a quiver that accepts everything except arrows.

**It must live in `lua/shared`, not `lua/server` where vanilla keeps its own.** The function is called on whichever host runs the transfer, which includes the client UI, and `lua/server` never executes on a dedicated-server client.

The container's own item is reachable as `container:getContainingItem()`; its type is `getType()` (unqualified, e.g. `LeatherQuiver`), which is what `RadArchery.Quivers` is keyed by.

- [ ] **Step 1: Add the failing checks to the audit**

In `tools/quiver-audit.py`, add the constant and the function, and call it from `main`:

```python
ACCEPT_FILE = MEDIA / "lua" / "shared" / "RadArcheryQuiver.lua"
ARROW_TAG = "radarchery:arrow"


def check_accept_function(defects):
    text = read(ACCEPT_FILE)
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

    if ARROW_TAG not in text:
        defects.append(
            "{} does not test the {} tag. An item list would silently exclude every arrow "
            "added after today; the tag exists as exactly this seam."
            .format(ACCEPT_FILE.name, ARROW_TAG))

    if "RadArchery.Quivers" not in text:
        defects.append(
            "{} does not read its cap from RadArchery.Quivers. Capacity is written once, "
            "per quiver, in the registry.".format(ACCEPT_FILE.name))

    # A literal cap here would be a second copy of a number the registry already owns.
    # Matches a comparison against a bare number: `< 15`, `>= 15`, `== 15` and so on.
    literal_cap = re.search(r'[<>=~]=?\s*(\d+)', text)
    if literal_cap:
        defects.append(
            "{} compares against the literal {}. Read the capacity from "
            "RadArchery.Quivers instead -- a second copy of the limit is drift waiting "
            "to happen.".format(ACCEPT_FILE.name, literal_cap.group(1)))
```

Add `check_accept_function(defects)` to `main()` immediately after `check_body_location(defects)`.

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/quiver-audit.py`
Expected: FAIL, reporting `MISSING .../RadArcheryQuiver.lua`.

- [ ] **Step 3: Write the accept function**

Create `42/media/lua/shared/RadArcheryQuiver.lua`:

```lua
-- Accept function for the quivers: only this mod's arrows, and only up to the quiver's
-- own capacity.
--
-- PZ accept functions return TRUE to ACCEPT (see vanilla lua/server/Items/AcceptItemFunction.lua).
-- Getting this backwards yields a quiver that takes everything EXCEPT arrows, which reads
-- as a broken container rather than an inverted test. Referenced from the item script as:
--   AcceptItemFunction = AcceptItemFunction.RadArchery_Quiver
--
-- lua/shared, NOT lua/server where vanilla keeps its own. ItemContainer.java:300 resolves
-- and calls this on whichever host performs the transfer, which includes the client UI,
-- and lua/server never executes on a dedicated-server client. The quivers cut on
-- 2026-08-07 had this right.
--
-- MATCHED BY TAG, NOT BY AN ITEM LIST. radarchery:arrow sits on exactly the six items in
-- RadArchery.BowArrows and exists as this interop seam (see .claude/rules/item-tags.md), so
-- an arrow added later is accepted with no change here. The off-hand display arrows must
-- never carry the tag, and do not.
--
-- THE COUNT LIMIT LIVES HERE, NOT IN THE SCRIPT. `Capacity =` is a WEIGHT budget: an arrow
-- weighs 0.025, so any Capacity large enough to be useful admits hundreds. The real number
-- is RadArchery.Quivers[<type>].capacity and is read from the registry, never repeated.

require "RadArcheryRegistry"

AcceptItemFunction = AcceptItemFunction or {}

local ARROW_TAG = "radarchery:arrow"

function AcceptItemFunction.RadArchery_Quiver(container, item)
    if container == nil or item == nil then return false end
    if not item:hasTag(ARROW_TAG) then return false end

    -- Which quiver is this? getContainingItem() is the quiver item itself; getType() is the
    -- unqualified id ("LeatherQuiver"), which is how RadArchery.Quivers is keyed.
    local owner = container:getContainingItem()
    if owner == nil then return false end

    local quiver = RadArchery.Quivers[owner:getType()]
    -- An unknown container carrying this accept function is a wiring mistake, not a player
    -- action. Refuse rather than fall back to unlimited: a quiver that silently ignores its
    -- own limit is the failure this file exists to prevent.
    if quiver == nil then return false end

    return container:getItemCount() < quiver.capacity
end
```

- [ ] **Step 4: Run the audit to verify it passes**

Run: `python tools/quiver-audit.py`
Expected: `OK`

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/shared/RadArcheryQuiver.lua tools/quiver-audit.py
git commit -F - <<'EOF'
feat(radarchery): accept only mod arrows into a quiver, up to its capacity

Matched by the radarchery:arrow tag rather than an item list, so any arrow
added later is accepted with no change here. That tag was created for exactly
this seam; the quivers cut in 2026-08 used a hardcoded three-item whitelist
that would have gone stale twice over since.

The count limit lives in the accept function because it cannot live in the
script: `Capacity =` is a weight budget, and an arrow weighs 0.025, so any
Capacity large enough to be useful would admit hundreds of them.

An unknown container refuses rather than falling back to unlimited. A quiver
that silently ignores its own limit is precisely the failure mode this file
exists to prevent.

lua/shared, not lua/server where vanilla keeps its own: ItemContainer.java:300
calls this on whichever host performs the transfer, including the client UI,
and lua/server never executes on a dedicated-server client.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 4: The quiver item and its worn model

**Files:**
- Create: `42/media/scripts/quivers/LeatherQuiver.txt`
- Create: `42/media/clothing/clothingItems/RadArchery_LeatherQuiver.xml`
- Modify: `tools/quiver-audit.py`

**Interfaces:**
- Consumes: `AcceptItemFunction.RadArchery_Quiver` (Task 3); the body location `base:satchel` (vanilla).
- Produces: item `Base.LeatherQuiver`, matching the `LeatherQuiver` key in `RadArchery.Quivers`.

**Background the implementer needs:**

`base:satchel` is `ItemBodyLocation.SATCHEL`, already in vanilla's Human group and used by ~14 vanilla containers, including `Bag_HideSatchel`. Nothing needs registering for it.

A clothing item XML may point at an FBX — vanilla `Bag_DiceBag` uses `WorldItems\GemBag.fbx` with `m_Static = false` and an empty `m_AttachBone`. Model and texture paths are relative to `media/`; a bare `textureChoices` name resolves under `media/textures/`.

**Art may not exist yet.** That is expected and does not block this task: the audit verifies the XML exists and *names* a model and texture, and separately reports missing art as a WARNING rather than a defect, so the wiring can go green before the FBX lands. The art becomes a hard failure in Task 11's pre-port gate.

- [ ] **Step 1: Add the failing checks to the audit**

In `tools/quiver-audit.py`, add:

```python
QUIVER_SCRIPT = MEDIA / "scripts" / "quivers" / "LeatherQuiver.txt"
CLOTHING_DIR = MEDIA / "clothing" / "clothingItems"
MODELS_DIR = MEDIA / "models_x"
TEXTURES_DIR = MEDIA / "textures"

QUIVER_ITEM = "LeatherQuiver"
SATCHEL_LOCATION = "base:satchel"

warnings = []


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


def check_quiver_item(defects):
    text = read(QUIVER_SCRIPT)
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
```

Add `check_quiver_item(defects)` and `check_registry_covers_items(defects)` to `main()`, and print warnings before the defect list:

```python
    for warning in warnings:
        print(warning)
```

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/quiver-audit.py`
Expected: FAIL, reporting `MISSING .../LeatherQuiver.txt`.

- [ ] **Step 3: Write the item script and clothing XML**

Create `42/media/scripts/quivers/LeatherQuiver.txt`:

```
module Base
{
    /* The Leather Quiver. An arrows-only container worn on base:satchel, the same slot
       vanilla's Bag_HideSatchel uses.

       CAPACITY IS NOT THE ARROW LIMIT. `Capacity` is a WEIGHT budget -- an arrow weighs
       0.025, so even this deliberately small value admits far more than fifteen. The
       fifteen-arrow limit is enforced entirely by AcceptItemFunction.RadArchery_Quiver
       (lua/shared/RadArcheryQuiver.lua), which reads the real number from
       RadArchery.Quivers. Capacity is set low only so nothing ELSE would fit even if the
       accept function were somehow bypassed.

       The visible arrows are NOT part of this item. They are a separate worn prop in
       radarchery:quiverarrows, swapped by lua/client/RadArcheryQuiverDisplay.lua. Swapping
       this item instead would mean moving its contents on every arrow drawn.

       No Tags. Nothing in the mod addresses quivers by tag, and a tag is a promise to
       every recipe in every mod the player has installed -- see .claude/rules/item-tags.md
       and the vanilla GatherGunpowder recipe that ate our arrows. */

    item LeatherQuiver
    {
        DisplayCategory    = Container,
        Type               = Container,
        ItemType           = base:container,
        DisplayName        = Leather Quiver,
        Icon               = LeatherQuiver,
        Tooltip            = Tooltip_LeatherQuiver,
        Weight             = 0.8,
        Capacity           = 1,
        WeightReduction    = 70,
        BodyLocation       = base:satchel,
        CanBeEquipped      = base:satchel,
        ClothingItem       = RadArchery_LeatherQuiver,
        AcceptItemFunction = AcceptItemFunction.RadArchery_Quiver,
        RunSpeedModifier   = 1.0,
        WorldStaticModel   = LeatherQuiver,
    }

    model LeatherQuiver
    {
        mesh    = LeatherQuiver,
        texture = LeatherQuiver,
        scale   = 0.01,

        attachment world
        {
            offset = 0.0000 0.0000 0.0000,
            rotate = 0.0000 0.0000 0.0000,
        }
    }
}
```

Create `42/media/clothing/clothingItems/RadArchery_LeatherQuiver.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<clothingItem>
	<m_GUID>5edbcdd3-bae9-4bde-ae04-f7210ae0f8b9</m_GUID>
	<m_MaleModel>models_x\LeatherQuiver.fbx</m_MaleModel>
	<m_FemaleModel>models_x\LeatherQuiver.fbx</m_FemaleModel>
	<m_AltMaleModel></m_AltMaleModel>
	<m_AltFemaleModel></m_AltFemaleModel>
	<m_Static>false</m_Static>
	<m_AllowRandomHue>false</m_AllowRandomHue>
	<m_AllowRandomTint>false</m_AllowRandomTint>
	<m_AttachBone></m_AttachBone>
	<textureChoices>LeatherQuiver</textureChoices>
</clothingItem>
```

**Note the directory casing:** `models_x` lowercase, matching what this mod actually ships. Vanilla uses `models_X`; copying that casing works on this dev box and fails on a Linux dedicated server.

- [ ] **Step 4: Run the audit to verify it passes**

Run: `python tools/quiver-audit.py`
Expected: `OK`, preceded by two `ART NOT YET PRESENT` warnings for the FBX and PNG. Warnings do not fail the run.

- [ ] **Step 5: Commit**

```bash
git add 42/media/scripts/quivers/LeatherQuiver.txt 42/media/clothing/clothingItems/RadArchery_LeatherQuiver.xml tools/quiver-audit.py
git commit -F - <<'EOF'
feat(radarchery): add the Leather Quiver container item

Worn on base:satchel, the slot vanilla's Bag_HideSatchel uses, so it coexists
with a backpack.

Capacity is set to 1 and is NOT the arrow limit. The field is a weight budget
and an arrow weighs 0.025, so no useful value could cap the count; the limit
lives in the accept function. Capacity is kept small only so nothing else would
fit even if that function were bypassed.

The clothing XML points at an FBX, which vanilla's Bag_DiceBag and
Bag_PencilCase confirm is supported for worn models. Directory casing is
models_x to match what this mod ships -- vanilla's models_X would resolve here
and FileNotFound on a Linux server.

No Tags: nothing addresses quivers by tag, and a tag is a promise to every
recipe in every installed mod.

The audit reports absent art as a warning rather than a defect so the wiring
can be verified before the FBX exists. It becomes a hard failure at the
pre-port gate.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 5: The five display props

**Files:**
- Create: `42/media/scripts/quivers/RadArcheryQuiverArrows.txt`
- Create: `42/media/clothing/clothingItems/RadArchery_QuiverArrows_01.xml` … `_05.xml`
- Modify: `tools/quiver-audit.py`

**Interfaces:**
- Consumes: `RadArchery.QuiverArrowTiers` (Task 2) for the item names; the body location from Task 1.
- Produces: items `Base.RadArcheryQuiverArrows_01` … `_05`, worn on `radarchery:quiverarrows`.

**Background the implementer needs:**

Unlike the off-hand nocked arrows, these props are **not** `Type = Weapon`. That requirement exists because `ModelManager.addEquippedModelInstance` renders a non-weapon in the *hand* only when `overrideHandModels` is set. These are worn clothing, rendered through the `ItemVisuals`/`ClothingItem` path instead, so `Type = Clothing` is correct and `WeaponSprite` is irrelevant.

Every prop needs a resolvable `ClothingItem` — see the NPE note in the audit. All five share one texture; only the mesh differs.

The GUIDs below are pre-generated and must stay distinct.

- [ ] **Step 1: Add the failing checks to the audit**

In `tools/quiver-audit.py`, add:

```python
PROPS_SCRIPT = MEDIA / "scripts" / "quivers" / "RadArcheryQuiverArrows.txt"
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"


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
```

Add `check_props(defects)` to `main()`.

Also extend `check_props`' reach by asserting the props never appear in loot — add to the same function:

```python
    loot = read(MEDIA / "lua" / "server" / "item" / "RadArcheryLoot.lua") or ""
    for prop in props:
        if prop in loot:
            defects.append(
                "{} appears in RadArcheryLoot.lua. The display props are engine-managed "
                "and must never spawn as loot.".format(prop))
```

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/quiver-audit.py`
Expected: FAIL, reporting `MISSING .../RadArcheryQuiverArrows.txt`.

- [ ] **Step 3: Write the prop scripts and clothing XMLs**

Create `42/media/scripts/quivers/RadArcheryQuiverArrows.txt`:

```
module Base
{
    /* Display-only arrow bundles for the Leather Quiver, driven by
       lua/client/RadArcheryQuiverDisplay.lua. These are NEVER lootable, never craftable,
       and never enter any container -- the handler creates an instance with instanceItem()
       and puts it straight into the radarchery:quiverarrows worn slot, never into the
       player's inventory. Not being in the inventory is also what keeps them out of the
       inventory UI; `Hidden = TRUE` would NOT do that, since Item.isHidden() has only two
       consumers engine-wide and both are wash-blood context menus
       (ISWorldObjectContextMenuLogic.java:4602, 4647).

       Type = Clothing, NOT Type = Weapon. The off-hand nocked arrows must be weapons
       because ModelManager renders a non-weapon in the HAND only when overrideHandModels
       is set. These are worn items and render through the ItemVisuals / ClothingItem path
       instead, where that rule does not apply and WeaponSprite is meaningless.

       EVERY ONE OF THESE MUST HAVE A RESOLVABLE ClothingItem. InventoryItem.getVisual()
       returns null when the ClothingItem is missing or not ready
       (InventoryItem.java:2314-2328), and SyncClothingPacket.java:202-205 dereferences
       getVisual() with no null check -- so a broken XML here does not render wrong, it
       CRASHES every remote client that can see the wearer. tools/quiver-audit.py fails on
       a missing or model-less clothing item for this reason.

       NO Tags, and in particular never radarchery:arrow -- these are props, and a tag
       would offer them to recipes as real arrows. Same rule as the off-hand display arrows
       (.claude/rules/nocked-arrow-display.md).

       Which bundle shows at which arrow count is RadArchery.QuiverArrowTiers, not anything
       in this file. Buckets: 1 / 2 / 3-4 / 5-9 / 10+. All five share one texture; only the
       mesh differs. */

    item RadArcheryQuiverArrows_01
    {
        DisplayCategory = Container,
        Type            = Clothing,
        ItemType        = base:clothing,
        DisplayName     = Quiver Arrows,
        Weight          = 0.0,
        BodyLocation    = radarchery:quiverarrows,
        ClothingItem    = RadArchery_QuiverArrows_01,
        Cosmetic        = true,
    }

    item RadArcheryQuiverArrows_02
    {
        DisplayCategory = Container,
        Type            = Clothing,
        ItemType        = base:clothing,
        DisplayName     = Quiver Arrows,
        Weight          = 0.0,
        BodyLocation    = radarchery:quiverarrows,
        ClothingItem    = RadArchery_QuiverArrows_02,
        Cosmetic        = true,
    }

    item RadArcheryQuiverArrows_03
    {
        DisplayCategory = Container,
        Type            = Clothing,
        ItemType        = base:clothing,
        DisplayName     = Quiver Arrows,
        Weight          = 0.0,
        BodyLocation    = radarchery:quiverarrows,
        ClothingItem    = RadArchery_QuiverArrows_03,
        Cosmetic        = true,
    }

    item RadArcheryQuiverArrows_04
    {
        DisplayCategory = Container,
        Type            = Clothing,
        ItemType        = base:clothing,
        DisplayName     = Quiver Arrows,
        Weight          = 0.0,
        BodyLocation    = radarchery:quiverarrows,
        ClothingItem    = RadArchery_QuiverArrows_04,
        Cosmetic        = true,
    }

    item RadArcheryQuiverArrows_05
    {
        DisplayCategory = Container,
        Type            = Clothing,
        ItemType        = base:clothing,
        DisplayName     = Quiver Arrows,
        Weight          = 0.0,
        BodyLocation    = radarchery:quiverarrows,
        ClothingItem    = RadArchery_QuiverArrows_05,
        Cosmetic        = true,
    }
}
```

Create five clothing XMLs. `RadArchery_QuiverArrows_01.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<clothingItem>
	<m_GUID>1f6eb324-f1b9-43ad-af13-a50f82580d3f</m_GUID>
	<m_MaleModel>models_x\QuiverArrows_01.fbx</m_MaleModel>
	<m_FemaleModel>models_x\QuiverArrows_01.fbx</m_FemaleModel>
	<m_AltMaleModel></m_AltMaleModel>
	<m_AltFemaleModel></m_AltFemaleModel>
	<m_Static>false</m_Static>
	<m_AllowRandomHue>false</m_AllowRandomHue>
	<m_AllowRandomTint>false</m_AllowRandomTint>
	<m_AttachBone></m_AttachBone>
	<textureChoices>QuiverArrows</textureChoices>
</clothingItem>
```

Repeat for `_02` … `_05`, changing only the two model paths (`QuiverArrows_02.fbx` … `_05.fbx`) and the GUID. Use these GUIDs, one each, in order:

| File | `m_GUID` |
|---|---|
| `RadArchery_QuiverArrows_02.xml` | `ff92ab4f-45fb-496f-b601-f4c0f3bc3f26` |
| `RadArchery_QuiverArrows_03.xml` | `9226c257-b95c-4954-a275-113d833e71ec` |
| `RadArchery_QuiverArrows_04.xml` | `6a798cf7-af15-47ca-bd58-353a49f4fe68` |
| `RadArchery_QuiverArrows_05.xml` | `0f4a787f-6c72-4266-9447-54c25c178838` |

- [ ] **Step 4: Run the audit to verify it passes**

Run: `python tools/quiver-audit.py`
Expected: `OK`, with `ART NOT YET PRESENT` warnings for the five FBX files and the shared texture.

- [ ] **Step 5: Commit**

```bash
git add 42/media/scripts/quivers/RadArcheryQuiverArrows.txt 42/media/clothing/clothingItems/RadArchery_QuiverArrows_0*.xml tools/quiver-audit.py
git commit -F - <<'EOF'
feat(radarchery): add the five quiver display-arrow props

One per bucket -- 1 / 2 / 3-4 / 5-9 / 10+ -- worn in radarchery:quiverarrows
and swapped by the display handler. They are engine-managed props: never
looted, never crafted, never in a container, and never in the player's
inventory. Staying out of the inventory is also what keeps them out of the
inventory UI, since Hidden = TRUE would not do that -- isHidden() has two
consumers engine-wide and both are wash-blood context menus.

Type = Clothing rather than the Type = Weapon the off-hand nocked arrows need.
That rule exists because ModelManager renders a non-weapon in the hand only
when overrideHandModels is set; worn items render through the ClothingItem path
where it does not apply.

No Tags, and never radarchery:arrow -- a tag would offer these props to recipes
as real arrows.

The audit now checks tier-to-item coverage in BOTH directions: a tier naming a
missing item renders an empty quiver at exactly one count, and an item no tier
names is dead weight. It also fails if a prop's ClothingItem is unresolvable,
which is a remote-client crash rather than a cosmetic fault.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 6: The display handler

**Files:**
- Create: `42/media/lua/client/RadArcheryQuiverDisplay.lua`
- Modify: `tools/quiver-audit.py`

**Interfaces:**
- Consumes: `RadArchery.Quivers`, `RadArchery.quiverProp` (Task 2); `RadArchery.QuiverBodyLocation` (Task 1); the prop items (Task 5).
- Produces: no API. Registers `Events.OnPlayerUpdate`.

**Background the implementer needs:**

- **Use the arity-0 instance method `player:isLocalPlayer()`.** The static `IsoPlayer.isLocalPlayer(x)` is overloaded at the same arity on `(IsoGameCharacter)` and `(Object)`; Kahlua's dispatch across that has already cost this mod two releases. Do **not** compare against `getPlayer()` — it only ever returns player 0 and silently excludes split-screen player 2.
- **Do not try to handle remote players.** `OnPlayerUpdate` does not fire for them at all: the trigger sits in the else-branch of `if (this.updateRemotePlayer())` and a remote player returns early (`IsoPlayer.java:2238-2287`). Remote characters receive the prop over `SyncClothing`, which `setWornItem` sends automatically (`IsoGameCharacter.java:3823-3824`).
- **Compare before writing.** `setWornItem` calls `resetModelNextFrame()` (`:3814`) and sends a network packet; an unconditional per-tick write would do both every frame.
- Count arrows by tag, using the same `radarchery:arrow` seam the accept function uses, so a later arrow is counted with no change here.

- [ ] **Step 1: Add the failing checks to the audit**

In `tools/quiver-audit.py`, add:

```python
DISPLAY_FILE = MEDIA / "lua" / "client" / "RadArcheryQuiverDisplay.lua"


def check_display_handler(defects):
    text = read(DISPLAY_FILE)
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
```

Add `check_display_handler(defects)` to `main()`.

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/quiver-audit.py`
Expected: FAIL, reporting `MISSING .../RadArcheryQuiverDisplay.lua`.

- [ ] **Step 3: Write the handler**

Create `42/media/lua/client/RadArcheryQuiverDisplay.lua`:

```lua
-- Shows the arrows in a worn quiver on the character.
--
-- The quiver item itself is never touched. A separate display prop is worn in
-- radarchery:quiverarrows and swapped as the count crosses a bucket boundary, so the
-- container -- which the player may have open -- is never replaced and its contents never
-- move. Same engine-managed-prop pattern as the off-hand nocked arrow.
--
-- LOCAL PLAYER ONLY, and that is not a limitation to work around. OnPlayerUpdate is
-- triggered inside the else-branch of `if (this.updateRemotePlayer())` in IsoPlayer.update;
-- a remote player returns early at :2240 and never reaches the trigger
-- (IsoPlayer.java:2238-2287), so THE EVENT DOES NOT FIRE FOR OTHER PLAYERS' CHARACTERS AT
-- ALL. Remote characters get the prop from the network instead: setWornItem sends
-- SyncClothing (IsoGameCharacter.java:3823-3824) and the server relays it
-- (SyncClothingPacket.java:231). Dropping the isLocalPlayer guard would not help anyone --
-- it would just be a less obvious no-op.
--
-- COMPARE BEFORE WRITING. setWornItem calls resetModelNextFrame (IsoGameCharacter.java:3814)
-- and sends a packet, so an unconditional per-tick write would rebuild the character model
-- and hit the network every frame.

require "RadArcheryRegistry"

local DEBUG = RadArchery.Debug

local ARROW_TAG = "radarchery:arrow"

-- How many arrows are in this container. Counted by TAG rather than by item id, the same
-- seam the accept function uses, so an arrow added later is counted with no change here.
local function arrowCount(container)
    local n = 0
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item and item:hasTag(ARROW_TAG) then n = n + 1 end
    end
    return n
end

-- The quiver the character is wearing, or nil. Identified by its registry entry rather than
-- by a hardcoded id, so later quiver types are picked up for free.
local function wornQuiver(player)
    local item = player:getWornItem(ItemBodyLocation.SATCHEL)
    if item == nil then return nil end
    if RadArchery.Quivers[item:getType()] == nil then return nil end
    return item
end

local function sync(player)
    -- The ARITY-0 INSTANCE method, never the static IsoPlayer.isLocalPlayer(x) -- that one
    -- is overloaded at the same arity on (IsoGameCharacter) and (Object), and Kahlua's
    -- dispatch across it has already cost this mod two releases. Comparing against
    -- getPlayer() would be wrong for a different reason: it only ever returns player 0.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local location = RadArchery.QuiverBodyLocation

    local want = nil
    local quiver = wornQuiver(player)
    if quiver then
        local container = quiver:getItemContainer()
        if container then
            want = RadArchery.quiverProp(arrowCount(container))
        end
    end

    local currentItem = player:getWornItem(location)
    local current = currentItem and currentItem:getType() or nil
    if current == want then return end

    if want == nil then
        player:setWornItem(location, nil)
        if DEBUG then print("[RadArchery] quiver bundle cleared") end
        return
    end

    -- instanceItem() can return nil if the item failed to parse. Leave the slot as it is
    -- rather than clearing it: a stale bundle is a cosmetic error, and clearing on a failed
    -- create would make a script typo look like a working empty quiver.
    local prop = instanceItem(want)
    if prop then
        player:setWornItem(location, prop)
        if DEBUG then print("[RadArchery] quiver bundle -> " .. want) end
    end
end

local function onPlayerUpdate(player)
    sync(player)
end

-- Removed before adding so a /reloadlua does not leave the old closure registered alongside
-- the new one, swapping the prop twice per tick.
Events.OnPlayerUpdate.Remove(onPlayerUpdate)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
```

- [ ] **Step 4: Run the audit to verify it passes**

Run: `python tools/quiver-audit.py`
Expected: `OK` (art warnings still present).

- [ ] **Step 5: Confirm the ladder test still passes**

Run: `luajit tools/quiver-prop-test.lua`
Expected: `OK`

- [ ] **Step 6: Commit**

```bash
git add 42/media/lua/client/RadArcheryQuiverDisplay.lua tools/quiver-audit.py
git commit -F - <<'EOF'
feat(radarchery): show the arrows in a worn quiver on the character

Swaps a display prop in radarchery:quiverarrows as the arrow count crosses a
bucket boundary. The quiver item is never replaced, so a container the player
may have open never has its contents moved.

Local player only, and deliberately so: OnPlayerUpdate is triggered in the
else-branch of if (updateRemotePlayer()) and a remote player returns early, so
the event does not fire for other players' characters at all. They receive the
prop over SyncClothing, which setWornItem sends by itself. Dropping the guard
would not reach them -- it would just be a less obvious no-op.

Compares before writing. setWornItem both resets the character model and sends
a packet, so an unconditional per-tick write would do both every frame.

Arrows are counted by tag, matching the accept function, so a later arrow is
counted with no change here. A failed instanceItem leaves the slot alone rather
than clearing it, so a script typo cannot masquerade as a working empty quiver.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 7: The crafting recipe

**Files:**
- Create: `42/media/scripts/crafting/RadArcheryQuiverRecipes.txt`
- Modify: `tools/quiver-audit.py`

**Interfaces:**
- Consumes: item `Base.LeatherQuiver` (Task 4).
- Produces: `craftRecipe SewLeatherQuiver`, needing translation key `SewLeatherQuiver` in Task 9.

**Background the implementer needs:**

Modelled on vanilla `SewHideSatchel` (`media/scripts/generated/recipes/recipes_tailoring_leatherAndHide.txt:356`), one skill level lower. Tailoring is B42's leather skill.

`NeedToBeLearn = false` matches this mod's own bow recipes: always visible in the tab, greyed with its requirement until the player qualifies.

**`base:heavythread` must not carry `mode:destroy`.** It is a drainable; destroying one to spend two units is exactly what `recipe-consumption-audit.py` catches. Vanilla's own satchel recipe writes it without the flag.

- [ ] **Step 1: Add the failing checks to the audit**

In `tools/quiver-audit.py`, add:

```python
RECIPE_FILE = MEDIA / "scripts" / "crafting" / "RadArcheryQuiverRecipes.txt"
RECIPE_NAME = "SewLeatherQuiver"


def check_recipe(defects):
    text = read(RECIPE_FILE)
    if text is None:
        defects.append("MISSING {}".format(RECIPE_FILE))
        return

    if "craftRecipe {}".format(RECIPE_NAME) not in text:
        defects.append("{} does not declare craftRecipe {}.".format(
            RECIPE_FILE.name, RECIPE_NAME))

    m = re.search(r"\bSkillRequired\s*=\s*([^,\n]+)", text)
    if not m:
        defects.append("{} has no SkillRequired.".format(RECIPE_FILE.name))
    elif m.group(1).strip() != "Tailoring:2":
        defects.append("{} sets SkillRequired = {}, expected Tailoring:2.".format(
            RECIPE_FILE.name, m.group(1).strip()))

    if "Base.{}".format(QUIVER_ITEM) not in text:
        defects.append("{} does not output Base.{}.".format(
            RECIPE_FILE.name, QUIVER_ITEM))

    # heavythread is a drainable. Destroying one to spend two units is the exact defect
    # recipe-consumption-audit.py exists to catch; vanilla's own satchel recipe omits the flag.
    for line in text.splitlines():
        if "heavythread" in line and "mode:destroy" in line:
            defects.append(
                "{} destroys a whole heavythread drainable to spend a few units of it. "
                "Drop mode:destroy, as vanilla SewHideSatchel does."
                .format(RECIPE_FILE.name))
```

Add `check_recipe(defects)` to `main()`.

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/quiver-audit.py`
Expected: FAIL, reporting `MISSING .../RadArcheryQuiverRecipes.txt`.

- [ ] **Step 3: Write the recipe**

Create `42/media/scripts/crafting/RadArcheryQuiverRecipes.txt`:

```
module Base
{
    /* Modelled directly on vanilla craftRecipe SewHideSatchel
       (recipes_tailoring_leatherAndHide.txt:356), one skill level lower -- a quiver is a
       simpler object than a shoulder bag, and SewHideSatchel outputs Bag_HideSatchel, which
       wears on the same base:satchel slot this quiver does.

       Tailoring, not Carving and not Archery. Tailoring is unambiguously B42's leather
       skill (145 recipes against Carving's 58, and every leather and hide recipe is there).
       No Archery requirement by design: a brand-new archer must be able to make the thing
       that carries their arrows, and a tailor who never draws a bow can craft one to trade.

       NeedToBeLearn = false matches the mod's own bow recipes -- always visible in the
       Tailoring tab, greyed with its requirement until the player qualifies, so the item is
       discoverable from level 1 rather than hidden behind a magazine that would also have
       to be built.

       base:heavythread carries NO mode:destroy. It is a DRAINABLE, and destroying a whole
       one to spend two units of it is exactly the defect tools/recipe-consumption-audit.py
       exists to catch. Vanilla's own satchel recipe omits the flag for the same reason.
       Base.LeatherStrips is not a drainable and mode:destroy is correct there. */

    craftRecipe SewLeatherQuiver
    {
        timedAction     = SewingCloth,
        time            = 200,
        SkillRequired   = Tailoring:2,
        NeedToBeLearn   = false,
        xpAward         = Tailoring:15,
        category        = Tailoring,
        Tags            = AnySurfaceCraft,
        AllowBatchCraft = false,
        inputs
        {
            item 1 tags[base:scissors;base:sharpknife] mode:keep flags[IsNotDull;MayDegradeLight],
            item 1 tags[base:sewingneedle] mode:keep flags[MayDegradeLight],
            item 1 tags[base:leathercrudetannedmedium;base:leatherfurtannedmedium],
            item 2 tags[base:heavythread],
            item 1 [Base.LeatherStrips] mode:destroy,
        }
        outputs
        {
            item 1 Base.LeatherQuiver,
        }
    }
}
```

- [ ] **Step 4: Run the audit and the consumption audit**

Run: `python tools/quiver-audit.py`
Expected: `OK`

Run: `python tools/recipe-consumption-audit.py`
Expected: `OK` — it now covers the new recipe.

- [ ] **Step 5: Commit**

```bash
git add 42/media/scripts/crafting/RadArcheryQuiverRecipes.txt tools/quiver-audit.py
git commit -F - <<'EOF'
feat(radarchery): craft the Leather Quiver at Tailoring 2

Modelled on vanilla SewHideSatchel one level lower. That recipe is almost this
item already -- leather, heavy thread, an awl and leather strips, outputting a
bag that wears on the same base:satchel slot -- so it is the right calibration
point, and a quiver is the simpler object of the two.

Tailoring rather than Carving or the mod's own Archery skill: Tailoring is B42's
leather skill by a wide margin, and gating on Archery would stop a brand-new
archer from making the thing that carries their arrows.

Always visible rather than learned, matching the mod's bow recipes, so the item
is discoverable from level 1 without a magazine that would also have to exist.

base:heavythread deliberately carries no mode:destroy -- it is a drainable, and
destroying one to spend two units is the defect recipe-consumption-audit.py
exists to catch.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 8: Loot

**Files:**
- Modify: `42/media/lua/server/item/RadArcheryLoot.lua`
- Modify: `tools/quiver-audit.py`

**Interfaces:**
- Consumes: item `Base.LeatherQuiver` (Task 4), the existing `addFlat(itemType, lists)` helper.
- Produces: no API.

**Background the implementer needs:**

`addFlat(itemType, lists)` already exists in the file and takes an unqualified item type, prefixing `Base.` itself. Weights are independent percent chances per roll and may be fractional. Every injection is recorded in `__RADARCHERY_LOOT_LOG` and replayed by `RadArcheryLootAudit.lua`, so a misspelled list name fails loudly instead of silently never spawning.

- [ ] **Step 1: Add the failing check to the audit**

In `tools/quiver-audit.py`, add:

```python
LOOT_FILE = MEDIA / "lua" / "server" / "item" / "RadArcheryLoot.lua"


def check_loot(defects):
    text = read(LOOT_FILE)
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
```

Add `check_loot(defects)` to `main()`.

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/quiver-audit.py`
Expected: FAIL, reporting that `RadArcheryLoot.lua` has no `QUIVER_LISTS`.

- [ ] **Step 3: Add the loot table**

In `42/media/lua/server/item/RadArcheryLoot.lua`, add after the `ARROW_LISTS` table:

```lua
-- ---------------------------------------------------------------------------
-- Quivers
--
-- Deliberately NARROWER than the bows. The quiver is hobbyist gear, so it is absent from
-- the garage and generic-household lists a bow reaches: a bow leaning on a garage shelf
-- tells a story, a lone quiver in a junk crate does not.
--
-- Crafted at Tailoring 2 as well, so these weights are a convenience rather than the only
-- route to one.
-- ---------------------------------------------------------------------------

local QUIVER_LISTS = {
    Hunter = 5, HuntingLockers = 5,
    RangerStorageGuns = 3, RangerLockers = 3,
    ClosetSportsEquipment = 3, CrateSports = 2,
    PawnShopGuns = 2, GunStoreAccessories = 2,
    CampingLockers = 1.5, CrateCamping = 1.5, SurvivalGear = 1.5,
}
```

And in `injectLoot()`, add after the arrow line:

```lua
    addFlat("LeatherQuiver", QUIVER_LISTS)
```

- [ ] **Step 4: Run the audit to verify it passes**

Run: `python tools/quiver-audit.py`
Expected: `OK`

- [ ] **Step 5: Verify the injection actually lands**

Run: `luajit tools/loot-audit-offline.lua`
Expected: `OK`, with the quiver's eleven list injections all reported as landing on lists that exist. If any list name is reported missing, correct the name — a missing list is a silent never-spawns.

- [ ] **Step 6: Commit**

```bash
git add 42/media/lua/server/item/RadArcheryLoot.lua tools/quiver-audit.py
git commit -F - <<'EOF'
feat(radarchery): make the Leather Quiver lootable

Hunting, ranger, sporting, pawn and camping lists, deliberately narrower than
the bows: the quiver is absent from the garage and generic-household lists a
bow reaches, because a bow leaning on a garage shelf tells a story and a lone
quiver in a junk crate does not.

The audit fails if QUIVER_LISTS is defined but never injected. A loot table
nothing reads spawns nothing and says nothing, which is the same class of
silent no-op RadArcheryLootAudit.lua already replays the log to catch.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 9: Translations

**Files:**
- Modify: `42/media/lua/shared/Translate/EN/ItemName.json`
- Modify: `42/media/lua/shared/Translate/EN/Recipes.json`
- Modify: `42/media/lua/shared/Translate/EN/Tooltip.json`
- Modify: `tools/quiver-audit.py`

**Interfaces:**
- Consumes: the item ids and recipe name from Tasks 4, 5 and 7.
- Produces: no API.

**Background the implementer needs:**

EN is authoritative; `translation-audit.py` checks CN, IT and PTBR against it and will report the new keys as missing in those three. That is expected — non-EN translation is a separate pass, exactly as it was for previous features.

The five props are named even though they should never appear in UI: it costs one line each and turns a hypothetical leak into readable text rather than a raw item id.

- [ ] **Step 1: Add the failing checks to the audit**

In `tools/quiver-audit.py`, add:

```python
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
```

Add `check_translations(defects)` to `main()`.

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/quiver-audit.py`
Expected: FAIL, reporting seven missing translation entries.

- [ ] **Step 3: Add the EN entries**

In `42/media/lua/shared/Translate/EN/ItemName.json`, add before the closing brace (adding a comma to the previous last entry):

```json
    "Base.LeatherQuiver": "Leather Quiver",
    "Base.RadArcheryQuiverArrows_01": "Quiver Arrows",
    "Base.RadArcheryQuiverArrows_02": "Quiver Arrows",
    "Base.RadArcheryQuiverArrows_03": "Quiver Arrows",
    "Base.RadArcheryQuiverArrows_04": "Quiver Arrows",
    "Base.RadArcheryQuiverArrows_05": "Quiver Arrows"
```

In `42/media/lua/shared/Translate/EN/Recipes.json`:

```json
    "SewLeatherQuiver": "Sew Leather Quiver"
```

In `42/media/lua/shared/Translate/EN/Tooltip.json`:

```json
    "Tooltip_LeatherQuiver": "A stitched leather quiver that rides on the hip, cut to hold arrows and nothing else. Keeps fifteen shafts to hand and out of your pack."
```

- [ ] **Step 4: Run the audits**

Run: `python tools/quiver-audit.py`
Expected: `OK`

Run: `python tools/translation-audit.py`
Expected: reports the seven new keys as missing in CN, IT and PTBR. That is expected and is not a defect in this task — non-EN translation is a separate pass. Confirm no EN-side error is reported.

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/shared/Translate/EN/ItemName.json 42/media/lua/shared/Translate/EN/Recipes.json 42/media/lua/shared/Translate/EN/Tooltip.json tools/quiver-audit.py
git commit -F - <<'EOF'
docs(radarchery): add EN strings for the Leather Quiver

Item name, recipe name and tooltip, plus a name for each of the five display
props. The props should never surface in any UI -- they are never in the
player's inventory -- but naming them costs one line each and means a leak
shows readable text instead of a raw item id.

CN, IT and PTBR will report these keys as missing until the next translation
pass, as they did for previous features.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

---

### Task 10: Prove the audit fails when it should

**Files:**
- Modify: `tools/quiver-audit.py` (only if a check is found not to fire)

**Interfaces:**
- Consumes: everything built so far.
- Produces: no API. Produces confidence, which is the deliverable.

**Background the implementer needs:**

This repo's convention is that every audit is negative-tested and the commit message records that it was — `bow-strain-audit.py` had twelve, `item-tag-audit.py` nine, `anim-var-sync-audit.py` ten, and in that last case a negative test caught a check that would have passed vacuously forever. An audit nobody has seen fail is not evidence.

Each test below breaks one thing, confirms the audit reports **that specific defect**, then restores the file. Use `git stash` or `git checkout --` to restore; never hand-edit back.

- [ ] **Step 1: Run the ten negative tests**

For each row: apply the break, run `python tools/quiver-audit.py`, confirm the expected defect appears **and that the run exits non-zero**, then `git checkout -- <file>` to restore.

| # | Break | Expected defect |
|---|---|---|
| N1 | In `registries.lua`, wrap the register call in `if ItemBodyLocation then ... end` | guarded registration |
| N2 | In `registries.lua`, change the id to `quiverarrows` (drop the namespace) | id not namespaced |
| N3 | Delete `42/media/lua/shared/RadArcheryQuiverLocation.lua` | missing file, with the "registered but not in the group" reason |
| N4 | In `RadArcheryQuiverLocation.lua`, replace `RadArchery.QuiverBodyLocation` with the literal string | spells the id as a literal |
| N5 | In `RadArcheryRegistry.lua`, change one tier's `prop` to `RadArcheryQuiverArrows_99` | tier names an item that does not exist, **and** `_0N` is now a dead item |
| N6 | In `RadArchery_QuiverArrows_03.xml`, blank out `<m_MaleModel>` | clothing item has no model |
| N7 | Delete `RadArchery_QuiverArrows_04.xml` | ClothingItem unresolvable, citing the remote-client crash |
| N8 | In `LeatherQuiver.txt`, remove the `AcceptItemFunction` line | quiver accepts any item |
| N9 | In `RadArcheryQuiverRecipes.txt`, add `mode:destroy` to the `heavythread` row | destroys a drainable |
| N10 | In `RadArcheryQuiverDisplay.lua`, replace `RadArchery.QuiverBodyLocation` with the literal string | handler spells the id as a literal |

- [ ] **Step 2: Run the same negative test on the ladder test**

Break: in `RadArcheryRegistry.lua`, change the bottom tier's `min` from `1` to `2`.

Run: `luajit tools/quiver-prop-test.lua`
Expected: FAIL on both `1 arrow` and `bottom tier is min = 1`, and a non-zero exit.

Restore: `git checkout -- 42/media/lua/shared/RadArcheryRegistry.lua`

- [ ] **Step 3: Fix any check that did not fire**

If any test above passed when it should have failed, that check is vacuous — fix it and re-run that test. Note in the commit message which one was found, as `anim-var-sync-audit.py` did for its N3.

- [ ] **Step 4: Confirm everything is green again**

Run: `python tools/quiver-audit.py && luajit tools/quiver-prop-test.lua && git status --short`
Expected: `OK`, `OK`, and a clean tree — every break restored.

- [ ] **Step 5: Commit**

Only if Step 3 changed something:

```bash
git add tools/quiver-audit.py
git commit -F - <<'EOF'
test(radarchery): close a vacuous check in the quiver audit

Found by negative testing. An audit nobody has watched fail is not evidence --
anim-var-sync-audit.py's N3 caught exactly this class of gap, where the check
that mattered most passed because nothing could reach it.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

If Step 3 changed nothing, skip the commit and record the result in Task 11's message instead.

---

### Task 11: Port to the MP twin and gate on real assets

**Files:**
- Copy: every file created or modified in Tasks 1–10 into `../RadArcheryMPTest/`
- Modify: `tools/quiver-audit.py` (promote the art warnings to defects)

**Interfaces:**
- Consumes: everything.
- Produces: a build that can be tested on a real server.

**Background the implementer needs:**

Risky bow, model-attachment and animation changes are developed in `RadArcheryMPTest`, tested on a real MP server, and only then ported. This feature is the first in the mod to put a **worn item** on the network, so it belongs in that category.

`python tools/parity-audit.py` must be run **before** starting and after porting. `docs/superpowers/specs/` is now allowlisted, so specs do not need porting; everything else does.

**No offline audit can see multiplayer.** They prove the wiring exists, not that the packet arrives.

- [ ] **Step 1: Promote the art warnings to defects**

In `tools/quiver-audit.py`, change `clothing_asset_check` so a missing model or texture file appends to `defects` rather than `warnings`, keeping the message text, and delete the now-unused `warnings` list and its print loop.

Rationale to put in the code comment: the warning existed so the wiring could be verified before the art landed. Once the art is expected, an absent mesh is a quiver that renders as nothing and a texture that falls back to a default — both silent.

- [ ] **Step 2: Run the audit to confirm it now blocks on missing art**

Run: `python tools/quiver-audit.py`
Expected: FAIL, listing the six missing meshes and two missing textures — unless the art has already been delivered, in which case `OK`.

**If the art is not yet delivered, stop here.** Report to the user which files are outstanding, and do not proceed to Step 3. Tasks 1–10 are complete and committed; this task resumes when the FBX and PNG files land.

- [ ] **Step 3: Place the art and confirm green**

Place the delivered files:

```
42/media/models_x/LeatherQuiver.fbx
42/media/models_x/QuiverArrows_01.fbx  ... _05.fbx
42/media/textures/LeatherQuiver.png
42/media/textures/QuiverArrows.png
42/media/textures/Item_LeatherQuiver.png
```

Run: `python tools/quiver-audit.py && python tools/icon-audit.py`
Expected: both `OK`. `icon-audit.py` fails unless `Item_LeatherQuiver.png` is exactly 32×32.

- [ ] **Step 4: Run the full audit suite**

```bash
python tools/quiver-audit.py
python tools/item-tag-audit.py
python tools/recipe-consumption-audit.py
python tools/icon-audit.py
python tools/translation-audit.py
python tools/nocked-arrow-audit.py
luajit tools/quiver-prop-test.lua
luajit tools/loot-audit-offline.lua
```

Expected: all `OK`, except `translation-audit.py` reporting the new keys missing in CN/IT/PTBR, which is expected.

- [ ] **Step 5: Port to the twin and confirm parity**

```bash
python tools/parity-audit.py
```

Copy every file this feature created or modified into `../RadArcheryMPTest/`, preserving paths, then:

```bash
python tools/parity-audit.py
```

Expected: `DRIFT (0) -- the twins are aligned`.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -F - <<'EOF'
feat(radarchery): gate the quiver audit on real art and port to the MP twin

The audit reported absent meshes and textures as warnings while the wiring was
being built, so each task could go green before the art existed. That allowance
ends here: a missing mesh renders the quiver as nothing and a missing texture
falls back to a default, and both are silent.

Ported to RadArcheryMPTest. This feature is the first in the mod to put a WORN
item on the network, so it goes through the twin before it ships -- the prop
reaches remote clients only through SyncClothingPacket's third fallback branch,
which no offline audit can exercise.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
```

- [ ] **Step 7: Test on a real multiplayer server**

Run `RadArcheryMPTest` on a dedicated server **with a second player watching**. Confirm, in this order:

1. Craft the quiver at Tailoring 2. Confirm it appears in the Tailoring tab greyed at level 0–1.
2. Wear it. Confirm it renders on the hip, and that **the second player sees it**.
3. Load arrows one at a time. Confirm the bundle appears at 1 and changes at 2, 3, 5 and 10 — and that **the second player sees each change**. This is the check the whole MP pass exists for; "the wearer sees it, nobody else does" is a failure this mod has shipped once.
4. Try to put a non-arrow in. Confirm it is refused.
5. Fill to 15, then try a 16th. Confirm it is refused.
6. Nock and fire from the quiver. Confirm arrows are drawn from it and the bundle shrinks.
7. Unequip and drop the quiver. Confirm the bundle disappears and no prop item is left on the ground or in the inventory.
8. Relog. Confirm the quiver and its contents persist and the bundle is restored.
9. Check `console.txt` for parse errors and Lua exceptions.

**Item 6 is the one most likely to fail.** `RadArcheryArrowSelect.lua:38` counts with `getItemCountRecurse`, which searches bags; the nock action then fetches with `getSomeType` (`RadArcheryNockAction.lua:53`). If `getSomeType` does not recurse into containers the same way, the count will see the quiver and the fetch will not — a silent no-op reporting success, and exactly the failure class this codebase is built against. If that happens, it is a real bug to fix, not a quirk to note.

- [ ] **Step 8: Report results and stop**

Report what passed and what did not. **Do not port back to `RadArchery` or merge** until the MP pass is clean — that is the user's call.

---

## Self-Review

**Spec coverage:**

| Spec section | Task |
|---|---|
| Two items, not one | 4, 5 |
| Body location registration + group | 1 |
| Registry / bucket ladder | 2 |
| Restricting contents to arrows | 3 |
| Capacity is not the count limit | 3, 4 |
| Accept function in `lua/shared` | 3 |
| Display handler | 6 |
| Multiplayer / deployment split | 6, 11 |
| Remote-client NPE | 4 (`clothing_asset_check`), 5, 11 |
| Crafting | 7 |
| Loot | 8 |
| Assets required | 4, 5, 11 |
| Translations | 9 |
| Audits | 1–9 incrementally, 10 negative-tested |
| Testing | 11 |
| Open question (paperdoll UI) | 11, step 7 item 7 |

**Naming consistency checked:** `RadArchery.QuiverBodyLocation` / `QuiverBodyLocationId` (Task 1) are the names read in Tasks 3, 6 and the audit. `RadArchery.Quivers` and `RadArchery.QuiverArrowTiers` and `RadArchery.quiverProp` (Task 2) match every later reference. Prop item ids `RadArcheryQuiverArrows_01`–`_05` match between the registry (Task 2), the scripts (Task 5), the clothing XML names `RadArchery_QuiverArrows_0N` (Task 5) and the translations (Task 9). `AcceptItemFunction.RadArchery_Quiver` matches between Task 3's definition and Task 4's script reference. `SewLeatherQuiver` matches between Task 7 and Task 9. The audit helper `clothing_asset_check` is defined in Task 4 and reused in Task 5.

**Note on the one deliberate deferral:** Task 11 stops if the art has not arrived. Tasks 1–10 are complete and committed at that point and the feature is fully wired; only visual confirmation and the MP pass wait on the meshes.
