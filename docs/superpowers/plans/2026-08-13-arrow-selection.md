# RadArchery Arrow Selection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the player choose which of the six arrows to nock, from the reload radial or by right-clicking the arrow, and make that choice work on a multiplayer server.

**Architecture:** Stop rebinding the bow's live `AmmoType` from client Lua — that field is neither synced nor saved, which is why servers only ever load carved arrows. Carry the chosen arrow instead as a constructor parameter on a custom timed action (`NetTimedAction` already serialises those by name) plus one never-cleared modData key on the bow, both of which cross to the server through paths the engine already supports.

**Tech Stack:** Project Zomboid Build 42, Lua 5.1 (Kahlua). Offline checks in Python 3 and LuaJIT — no build step; the game loads the mod folder directly.

**Spec:** `docs/superpowers/specs/2026-08-13-arrow-selection-design.md`

## Global Constraints

- **Timed-action classes MUST live in `42/media/lua/shared/TimedActions/`.** `NetTimedAction.parse` resolves the class server-side with `LuaManager.get(type)` (`:150`); a client-only class leaves `action = null` and the reload silently never happens on a server.
- **A timed action's `new()` parameter name must equal the field name it assigns.** `NetTimedAction.set` pairs them by name (`:41-52`). A mismatch serialises `nil` to the server: multiplayer-only, silent.
- **`setAmmoType` is never called again anywhere in this mod.** Bows keep `AmmoType = radarchery:carved_arrow` from their script, permanently.
- **`RadArchery_loadedArrow` is written only inside a timed action's `loadAmmo`, and is never cleared.** `SyncHandWeaponFieldsPacket.processClient` calls `getModData():wipe()` before copying the server's table in (`:219-227`), so client-side writes to it do not survive.
- **Never use the static `IsoPlayer.isLocalPlayer(x)`.** It is overloaded at the same arity on `(IsoGameCharacter)` and `(Object)`, and Kahlua picks wrong silently. Use the arity-0 instance method, guarded as `p.isLocalPlayer and p:isLocalPlayer()`.
- **No file under `42/media/scripts/` is edited by this plan.** No bow, arrow, tracer-registrar or `registries.lua` change.
- **Translation files load at startup only.** `/reloadlua` does not re-read them; testing new keys needs a full game restart.
- LuaJIT is on PATH as `luajit`. Python audits are run as `python tools/<name>.py` from the repo root.

---

### Task 1: The shared arrow resolver

Four handlers currently each work out which arrow is bound by reaching for `getAmmoType()`. This replaces all of them with one function, and it is the only piece of this change that can be genuinely unit tested offline.

**Files:**
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (append after `RadArchery.ArrowByItemKey`, around `:54`)
- Test: `tools/loaded-arrow-test.lua` (create)

**Interfaces:**
- Consumes: `RadArchery.BowArrows`, `RadArchery.ArrowByItemKey` (both already exist).
- Produces: `RadArchery.loadedArrow(weapon)` → a `BowArrows` entry table, or `nil` only when `weapon` is nil. Tasks 3, 4 and 6 all call it.

- [ ] **Step 1: Write the failing test**

Create `tools/loaded-arrow-test.lua`:

```lua
-- Offline unit test for RadArchery.loadedArrow.
--
--   luajit tools/loaded-arrow-test.lua
--
-- loadedArrow is the second genuinely unit-testable function in this mod (recover-chance-test.lua
-- is the first): it touches only modData and getAmmoType, and a plain table stands in for both.
-- Everything downstream reads the nocked arrow through this one function -- damage bonus, hit
-- bonus, off-hand display model, arrow recovery -- so a wrong answer here is wrong in four places
-- at once and not one of them raises an error.
--
-- THE FALLBACK CASES ARE THE POINT. A bow that this version has never nocked -- one out of an
-- existing save, or one the engine just created -- carries no modData key at all. Resolving that
-- to nil would silently drop the damage bonus and the off-hand arrow with nothing in console.txt.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryRegistry"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-50s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-50s ok", label))
    end
end

-- Minimal stand-in for a HandWeapon. `loaded` is the modData key's value (nil = key absent);
-- `ammo` is the item key getAmmoType():getItemKey() would return (nil = no AmmoType at all).
local function weapon(loaded, ammo)
    local md = { RadArchery_loadedArrow = loaded }
    return {
        getModData  = function() return md end,
        getAmmoType = function()
            if ammo == nil then return nil end
            return { getItemKey = function() return ammo end }
        end,
    }
end

local A = RadArchery.BowArrows

print("RadArchery.loadedArrow:")
check("nil weapon returns nil",
      RadArchery.loadedArrow(nil), nil)
check("modData names the arrow",
      RadArchery.loadedArrow(weapon("Base.CarbonHuntingArrow", nil)), A.hunting)
check("modData outranks the live AmmoType",
      RadArchery.loadedArrow(weapon("Base.CarbonHuntingArrow", "Base.CarvedArrow")), A.hunting)
check("no modData falls back to AmmoType",
      RadArchery.loadedArrow(weapon(nil, "Base.StoneTippedArrow")), A.stone)
check("no modData and no AmmoType falls back to carved",
      RadArchery.loadedArrow(weapon(nil, nil)), A.carved)
check("unknown modData key falls through to AmmoType",
      RadArchery.loadedArrow(weapon("Base.NotAnArrow", "Base.BoneTippedArrow")), A.bone)
check("both unknown falls back to carved",
      RadArchery.loadedArrow(weapon("Base.Nope", "Base.AlsoNope")), A.carved)
check("non-string modData key is ignored",
      RadArchery.loadedArrow(weapon(42, "Base.FineCarvedArrow")), A.fine)
check("weapon with no getModData does not error",
      RadArchery.loadedArrow({ getAmmoType = function() return nil end }), A.carved)
check("weapon with neither accessor does not error",
      RadArchery.loadedArrow({}), A.carved)

-- Every arrow must be reachable by its own item key, or an arrow added later silently resolves
-- to carved everywhere -- the same gap that left fine/stone/bone untested for two days in
-- recover-chance-test.lua.
print("Every registry arrow resolves to itself:")
for name, entry in pairs(A) do
    check("  " .. name, RadArchery.loadedArrow(weapon(entry.item, nil)), entry)
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `luajit tools/loaded-arrow-test.lua`
Expected: FAIL — `attempt to call field 'loadedArrow' (a nil value)`.

- [ ] **Step 3: Write the implementation**

Append to `42/media/lua/shared/RadArcheryRegistry.lua`, immediately after the `RadArchery.ArrowByItemKey` loop that ends at `:54`:

```lua
-- Which arrow is nocked in this bow -- or, when the bow is empty, which one the player last
-- chose. ONE key serves both readings and it is NEVER cleared: read it while
-- getCurrentAmmoCount() > 0 and it names what is nocked; read it while the bow is empty and it
-- names the sticky preference for the next nock. Nothing has to clear it, so there is no
-- second write to lose.
--
-- NOT CLEARING IT IS WHAT MAKES IT SURVIVE. SyncHandWeaponFieldsPacket.processClient calls
-- getModData():wipe() before copying the server's table in (:219-227), so any key the client
-- writes on its own is destroyed the next time the server syncs that weapon. The nock action
-- writes this key server-side, in the same breath as the ammo count, which is the one write
-- that lasts.
--
-- The two fallbacks are for weapons this version has never nocked. A bow out of an existing
-- save has no key, and since ammoType is not persisted either (HandWeapon.save writes none,
-- :1612-1730) it comes back on the script default -- so such a bow resolves to carved. That is
-- a deliberate one-arrow downgrade, once, per bow; see the spec. Returning nil instead would
-- silently drop the damage bonus, the hit bonus and the off-hand arrow all at once.
function RadArchery.loadedArrow(weapon)
    if weapon == nil then return nil end

    local md = weapon.getModData and weapon:getModData()
    local key = md and md.RadArchery_loadedArrow
    if type(key) == "string" then
        local entry = RadArchery.ArrowByItemKey[key]
        if entry ~= nil then return entry end
    end

    -- getAmmoType() returns an AmmoType OBJECT, not a string; getItemKey() is the stable string
    -- identity ArrowByItemKey is keyed on. Indexing the table with the raw object misses on
    -- every call, silently.
    local at = weapon.getAmmoType and weapon:getAmmoType()
    if at ~= nil then
        local entry = RadArchery.ArrowByItemKey[at:getItemKey()]
        if entry ~= nil then return entry end
    end

    return RadArchery.BowArrows.carved
end
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `luajit tools/loaded-arrow-test.lua`
Expected: PASS — every line `ok`, final line `OK`.

- [ ] **Step 5: Confirm the existing unit test still passes**

Run: `luajit tools/recover-chance-test.lua`
Expected: `OK`.

- [ ] **Step 6: Commit**

```bash
git add 42/media/lua/shared/RadArcheryRegistry.lua tools/loaded-arrow-test.lua
git commit -m "feat(radarchery): resolve the nocked arrow from modData, not AmmoType"
```

---

### Task 2: The nock action

The class that actually fixes multiplayer. Everything else in this plan is plumbing around it.

**Files:**
- Create: `42/media/lua/shared/TimedActions/RadArcheryNockAction.lua`

**Interfaces:**
- Consumes: `RadArchery.BowReloadAnim` (registry, already exists).
- Produces: `RadArcheryNockAction:new(character, gun, arrowType)` where `arrowType` is an item key string such as `"Base.StoneTippedArrow"`. Tasks 4 and 8 depend on the parameter being named exactly `arrowType`. Writes `gun:getModData().RadArchery_loadedArrow`.

- [ ] **Step 1: Create the action class**

Create `42/media/lua/shared/TimedActions/RadArcheryNockAction.lua`:

```lua
-- Nock a chosen arrow into a bow -- RadArchery's replacement for vanilla's "load rounds" path.
--
-- WHY THIS CLASS EXISTS. A weapon has exactly one AmmoType, and that field is neither synced
-- (SyncHandWeaponFieldsPacket carries no ammoType, :29-70) nor saved (HandWeapon.save writes
-- none, :1612-1730). RadArchery needs six arrows on one bow. Until 2026-08-13 the mod rebound
-- the LIVE AmmoType from client Lua, which works in single-player and cannot work on a server:
-- ISReloadWeaponAction:serverStart -> initVars looks the ammo up by getAmmoType():getItemKey()
-- (:123-126) against the SERVER's copy of the bow, which still holds the script value, finds
-- nothing, and forceCompletes (:167-169). Only carved arrows ever loaded. Single-player never
-- runs serverStart, which is why it never reproduced locally.
--
-- The chosen arrow rides across as a CONSTRUCTOR PARAMETER instead. NetTimedAction.set walks the
-- named parameters of new() and serialises the same-named field off the action object (:41-52);
-- the server rebuilds the action by calling RadArcheryNockAction.new(...) with them (:150-168).
-- No packet of our own, and no ordering to get wrong.
--
-- THREE THINGS HERE ARE LOAD-BEARING AND EVERY ONE OF THEM FAILS SILENTLY:
--   * This file is in lua/shared/, NOT lua/client/. NetTimedAction.parse resolves the class
--     server-side with LuaManager.get(type) (:150); a client-only class leaves action = null and
--     the reload simply never happens on the server.
--   * The derive() name must match the global name, because NetTimedAction.set reads the type
--     off the metatable's "Type" field (:38), which ISBaseObject:derive is what sets.
--   * new()'s parameter `arrowType` must have the same name as the field `o.arrowType`. The
--     serialiser pairs them BY NAME. Rename one and nil crosses to the server: multiplayer
--     breaks, single-player does not, and nothing is logged.
-- tools/arrow-selection-audit.py checks all three.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"

RadArcheryNockAction = ISReloadWeaponAction:derive("RadArcheryNockAction")

function RadArcheryNockAction:new(character, gun, arrowType)
    local o = ISReloadWeaponAction.new(self, character, gun)
    o.arrowType = arrowType
    return o
end

-- Find the CHOSEN arrow rather than the bow's AmmoType. This one substitution is the entire
-- multiplayer fix: both sides hold self.arrowType, so the server's lookup finds the same arrow
-- the player picked. Everything else matches vanilla initVars (ISReloadWeaponAction.lua:118-132)
-- exactly -- same getItemCountRecurse, same getSomeType, same self.bullets / self.ammoCount
-- contract -- so update() and loadAmmo() need no change to their arithmetic.
function RadArcheryNockAction:initVars()
    ISReloadWeaponAction.setReloadSpeed(self.character, false)

    if not self.arrowType then return end

    local inv = self.character:getInventory()
    local ammoCount = math.min(inv:getItemCountRecurse(self.arrowType),
                               self.gun:getMaxAmmo() - self.gun:getCurrentAmmoCount())
    if ammoCount <= 0 then return end

    local bullets = inv:getSomeType(self.arrowType, ammoCount)
    if bullets and not bullets:isEmpty() then
        self.bullets = bullets
        self.ammoCount = ammoCount
    end
end

-- Record WHICH arrow is in the bow, in the same breath as the ammo count.
--
-- ORDER MATTERS: the key is set BEFORE delegating, because the syncHandWeaponFields call inside
-- vanilla's loadAmmo (:244) is what carries modData down to the client
-- (SyncHandWeaponFieldsPacket:97, 219-227). Set it afterwards and the client does not learn what
-- it is holding until the next sync, if one ever comes.
--
-- In multiplayer vanilla gates the insertion `if not isClient()` (:199), so this runs
-- server-side, which is exactly what is wanted -- the server is the side whose modData survives.
-- The key is never cleared; see RadArchery.loadedArrow for the two readings it carries.
function RadArcheryNockAction:loadAmmo()
    if self.arrowType then
        self.gun:getModData().RadArchery_loadedArrow = self.arrowType
    end
    ISReloadWeaponAction.loadAmmo(self)
end

-- Bows keep WeaponReloadType = handgun on the item script so the reload LOGIC stays vanilla;
-- only the anim variable is redirected, which is what selects
-- AnimSets/player/actions/LoadBow.xml. This absorbs what lua/client/RadArcheryBowReload.lua did
-- by wrapping the vanilla action -- unnecessary now that bows have an action class of their own,
-- and better here, where it cannot affect a firearm.
function RadArcheryNockAction:start()
    ISReloadWeaponAction.start(self)
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end
```

- [ ] **Step 2: Verify the file parses as Lua**

Run: `luajit -bl 42/media/lua/shared/TimedActions/RadArcheryNockAction.lua > /dev/null && echo "parses"`
Expected: `parses`. (This only checks syntax — `luajit` cannot resolve the engine globals, and is not being asked to run the file.)

- [ ] **Step 3: Confirm the parameter and field names match**

Run: `grep -n "function RadArcheryNockAction:new\|o\.arrowType\|self\.arrowType" 42/media/lua/shared/TimedActions/RadArcheryNockAction.lua`
Expected: `new(character, gun, arrowType)`, `o.arrowType = arrowType`, and every read spelled `self.arrowType`. Task 8 automates this; check it by eye now because nothing else can catch it yet.

- [ ] **Step 4: Commit**

```bash
git add 42/media/lua/shared/TimedActions/RadArcheryNockAction.lua
git commit -m "feat(radarchery): carry the nocked arrow to the server on the action itself"
```

---

### Task 3: The unnock action

Unloading is broken the same way and in the same place. `ISUnloadBulletsFromFirearm:animEvent` builds the returned item from `self.gun:getAmmoType():getItemKey()` (`:75`) inside a block gated `if not isClient()` (`:73`), so on a server, unloading a bow with a hunting arrow nocked hands back a carved one.

**Files:**
- Create: `42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua`

**Interfaces:**
- Consumes: `RadArchery.loadedArrow(weapon)` (Task 1), `RadArchery.BowReloadAnim`.
- Produces: `RadArcheryUnnockAction:new(character, gun)`. Task 4 queues it.

- [ ] **Step 1: Create the action class**

Create `42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua`:

```lua
-- Un-nock the arrow from a bow, giving back the arrow that is ACTUALLY in it.
--
-- Vanilla's ISUnloadBulletsFromFirearm builds the returned item from
-- self.gun:getAmmoType():getItemKey() (:75), inside a block gated `if not isClient()` (:73) --
-- so on a server it runs against the server's copy of the bow, whose AmmoType is permanently
-- the script value. Unloading a nocked hunting arrow handed back a carved one. A downgrade
-- rather than a duplication, but wrong, and it was live.
--
-- The server wrote RadArchery_loadedArrow during the nock, so the server can read it back here.
--
-- Same lua/shared/ requirement as RadArcheryNockAction -- see that file's header for why a
-- client-only timed-action class silently no-ops on a server.

require "TimedActions/ISUnloadBulletsFromFirearm"
require "RadArcheryRegistry"

RadArcheryUnnockAction = ISUnloadBulletsFromFirearm:derive("RadArcheryUnnockAction")

function RadArcheryUnnockAction:new(character, gun)
    return ISUnloadBulletsFromFirearm.new(self, character, gun)
end

-- Redirects the unload CLIP to UnloadBow.xml, which is LoadBow.xml's twin discriminated on
-- isUnloading and played reversed. Absorbs lua/client/RadArcheryBowUnload.lua, exactly as
-- RadArcheryNockAction:start absorbs RadArcheryBowReload.lua.
function RadArcheryUnnockAction:start()
    ISUnloadBulletsFromFirearm.start(self)
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end

-- Only the ammo-returning branch is replaced; every other event is handed straight back to
-- vanilla. The body below is vanilla's (ISUnloadBulletsFromFirearm.lua:60-87) with ONE
-- substitution -- the item key comes from the bow's modData instead of its AmmoType. It has to
-- be copied rather than delegated-and-corrected, because delegating would add the wrong item
-- first and there is no clean way to take it back.
--
-- The `count` logic is kept faithful to vanilla even though every bow has MaxAmmo = 1 and
-- InsertAllBulletsReload = FALSE, so it always resolves to a single pass. Divergence here would
-- be a trap for whoever adds a multi-shot bow.
function RadArcheryUnnockAction:animEvent(event, parameter)
    if event ~= 'playReloadSound' or parameter == 'ejectAmmoStart' then
        return ISUnloadBulletsFromFirearm.animEvent(self, event, parameter)
    end

    -- Guards against looping animation events arriving after the unload has finished. Vanilla
    -- notes the same thing at :60-64, which is why this is not a PlaySound.
    if self.gun:getCurrentAmmoCount() <= 0 then return end

    if self.gun:getEjectAmmoSound() then
        self.character:playSound(self.gun:getEjectAmmoSound())
    end

    local count = 1
    if self.gun:isInsertAllBulletsReload() then
        count = self.gun:getCurrentAmmoCount()
    end

    if not isClient() then
        local arrow = RadArchery.loadedArrow(self.gun)
        local itemKey = arrow and arrow.item or "Base.CarvedArrow"
        while self.gun:getCurrentAmmoCount() > 0 do
            -- instanceItem() then hand AddItem the OBJECT. ItemContainer.AddItem is overloaded
            -- on InventoryItem and String at the same arity, and from Kahlua the string form has
            -- already once added nothing here while returning non-nil -- see CLAUDE.md.
            local newArrow = instanceItem(itemKey)
            self.character:getInventory():AddItem(newArrow)
            self.gun:setCurrentAmmoCount(self.gun:getCurrentAmmoCount() - 1)
            sendAddItemToContainer(self.character:getInventory(), newArrow)
            syncHandWeaponFields(self.character, self.gun)
            count = count - 1
            if count == 0 then break end
        end
    end

    self.unloadFinished = false
end
```

- [ ] **Step 2: Verify the file parses as Lua**

Run: `luajit -bl 42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua > /dev/null && echo "parses"`
Expected: `parses`.

- [ ] **Step 3: Commit**

```bash
git add 42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua
git commit -m "feat(radarchery): give back the arrow that is actually nocked on unload"
```

---

### Task 4: The three selection surfaces

**Files:**
- Create: `42/media/lua/client/RadArcheryArrowSelect.lua`

**Interfaces:**
- Consumes: `RadArcheryNockAction:new(character, gun, arrowType)` (Task 2), `RadArcheryUnnockAction:new(character, gun)` (Task 3), `RadArchery.loadedArrow` (Task 1), `RadArchery.Bows`, `RadArchery.BowArrows`, `RadArchery.BowArrowPreference`, `RadArchery.ArrowByItemKey`.
- Produces: `RadArcherySelect.carried(character)` → array of `{ entry = <BowArrows entry>, count = <number> }`, best first; `RadArcherySelect.autoPick(character, bow)` → item key string or nil; `RadArcherySelect.nock(character, bow, itemKey)`. Uses translation keys `IGUI_RadArchery_Nock`, `IGUI_RadArchery_Unnock`, `IGUI_RadArchery_NockInBow` — Task 7 adds them, and until then the radial shows raw keys.

- [ ] **Step 1: Create the selection module**

Create `42/media/lua/client/RadArcheryArrowSelect.lua`:

```lua
-- Arrow selection: the reload radial, the tap-R quick reload, and the inventory context menu.
--
-- Vanilla's reload UI assumes one weapon has one ammo type, and reads it straight off the weapon
-- everywhere: the radial's load slice (ISFirearmRadialMenu.lua:136), the reload action
-- (ISReloadWeaponAction.lua:123) and the quick reload (:362). A bow has six arrows, so all three
-- entry points are redirected here to a chosen item key.
--
-- Non-bows are handed back to vanilla untouched in every wrapper. Nothing in this file may
-- change how a firearm reloads.

require "ISUI/ISFirearmRadialMenu"
require "TimedActions/ISReloadWeaponAction"
require "TimedActions/RadArcheryNockAction"
require "TimedActions/RadArcheryUnnockAction"
require "RadArcheryRegistry"

RadArcherySelect = RadArcherySelect or {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function displayName(itemKey)
    local script = getScriptManager():FindItem(itemKey)
    return script and script:getDisplayName() or itemKey
end

-- Arrows the character is carrying, best first. Ordered by RadArchery.BowArrowPreference rather
-- than by count so the radial's slice order never jitters as arrows are spent.
-- getItemCountRecurse searches bags too, so an arrow in a backpack is offered; nock() is what
-- brings it to hand.
function RadArcherySelect.carried(character)
    local out = {}
    local inv = character and character:getInventory()
    if not inv then return out end
    for _, key in ipairs(RadArchery.BowArrowPreference) do
        local entry = RadArchery.BowArrows[key]
        if entry then
            local n = inv:getItemCountRecurse(entry.item)
            if n > 0 then
                out[#out + 1] = { entry = entry, count = n }
            end
        end
    end
    return out
end

-- What a bare tap of R should nock: the arrow the player last chose, if they still have any,
-- otherwise the best they are carrying.
--
-- RadArchery.BowArrowPreference used to BE the rule -- the bow picked and the player had no say.
-- Since 2026-08-13 it is only the fallback for a player who has not stated a choice. The stated
-- choice is RadArchery_loadedArrow, read here while the bow is empty, which is the second of the
-- two readings that key carries (see RadArchery.loadedArrow).
function RadArcherySelect.autoPick(character, bow)
    local carried = RadArcherySelect.carried(character)
    if #carried == 0 then return nil end

    local md = bow.getModData and bow:getModData()
    local sticky = md and md.RadArchery_loadedArrow
    if type(sticky) == "string" then
        for _, row in ipairs(carried) do
            if row.entry.item == sticky then return sticky end
        end
    end

    return carried[1].entry.item
end

-- Bring the arrow to the main inventory (it may be in a bag) and queue the nock. Mirrors what
-- CLoadRounds:invoke does for a firearm (ISFirearmRadialMenu.lua:152-161), except the item key
-- is the player's choice instead of the weapon's AmmoType.
function RadArcherySelect.nock(character, bow, itemKey)
    if not (character and bow and itemKey) then return end
    if bow:getCurrentAmmoCount() >= bow:getMaxAmmo() then return end
    local moved = ISInventoryPaneContextMenu.transferBullets(
        character, itemKey, bow:getCurrentAmmoCount(), bow:getMaxAmmo())
    if moved == 0 then return end
    ISTimedActionQueue.add(RadArcheryNockAction:new(character, bow, itemKey))
end

function RadArcherySelect.unnock(character, bow)
    if not (character and bow) then return end
    if bow:getCurrentAmmoCount() <= 0 then return end
    ISTimedActionQueue.add(RadArcheryUnnockAction:new(character, bow))
end

-- ---------------------------------------------------------------------------
-- Hold R: one slice per arrow type carried, plus un-nock.
--
-- The menu is rebuilt from scratch for a bow rather than filtered, because vanilla's command
-- classes (CLoadRounds at :75, CUnloadRounds at :127) are file-locals -- there is nothing to
-- subclass and no way to reach them. Firearms fall through to the original untouched.
-- ---------------------------------------------------------------------------
local original_fillMenu = ISFirearmRadialMenu.fillMenu

function ISFirearmRadialMenu:fillMenu()
    local weapon = self:getWeapon()
    if not isBow(weapon) then
        return original_fillMenu(self)
    end

    local menu = getPlayerRadialMenu(self.playerNum)
    menu:clear()

    local character = self.character

    if weapon:getCurrentAmmoCount() < weapon:getMaxAmmo() then
        for _, row in ipairs(RadArcherySelect.carried(character)) do
            local itemKey = row.entry.item
            local text = getText("IGUI_RadArchery_Nock", displayName(itemKey))
                         .. "\n" .. tostring(row.count)
            menu:addSlice(text, getTexture("media/ui/FirearmRadial_BulletsIntoFirearm.png"),
                function() RadArcherySelect.nock(character, weapon, itemKey) end)
        end
    end

    if weapon:getCurrentAmmoCount() > 0 then
        local arrow = RadArchery.loadedArrow(weapon)
        local text = getText("IGUI_RadArchery_Unnock", displayName(arrow.item))
        menu:addSlice(text, getTexture("media/ui/FirearmRadial_BulletsFromFirearm.png"),
            function() RadArcherySelect.unnock(character, weapon) end)
    end

    -- A radial with no slices renders as an empty ring rather than nothing at all, which is what
    -- vanilla does for a weapon with no available action (:270).
    if #menu.slices == 0 then
        menu:addSlice(nil, nil, nil)
    end
end

-- ---------------------------------------------------------------------------
-- Tap R, and the gamepad reload button, which routes through the same function (:365).
-- ---------------------------------------------------------------------------
local original_BeginAutomaticReload = ISReloadWeaponAction.BeginAutomaticReload

ISReloadWeaponAction.BeginAutomaticReload = function(playerObj, gun)
    if not isBow(gun) then
        return original_BeginAutomaticReload(playerObj, gun)
    end
    if gun:getCurrentAmmoCount() >= gun:getMaxAmmo() then return end
    local itemKey = RadArcherySelect.autoPick(playerObj, gun)
    if itemKey then
        RadArcherySelect.nock(playerObj, gun, itemKey)
    end
end

-- ---------------------------------------------------------------------------
-- Right-click an arrow: "Nock in <bow>".
--
-- Deliberately requires the bow to be in the primary hand. "Whatever bow you have equipped" is
-- the requested behaviour, and it keeps the option off the menu when it would do nothing.
-- ---------------------------------------------------------------------------
local function onFillInventoryObjectContextMenu(playerNum, context, items)
    local character = getSpecificPlayer(playerNum)
    if not character then return end

    local bow = character:getPrimaryHandItem()
    if not isBow(bow) then return end
    if bow:getCurrentAmmoCount() >= bow:getMaxAmmo() then return end

    -- `items` is mixed: an InventoryItem for a single selection, or a table carrying .items for
    -- a stack. Both forms appear in the same list.
    local seen = {}
    for _, selected in ipairs(items) do
        local item = selected
        if not instanceof(selected, "InventoryItem") then
            item = selected.items and selected.items[1]
        end
        local arrow = item and RadArchery.ArrowByItemKey[item:getFullType()]
        if arrow and not seen[arrow.item] then
            seen[arrow.item] = true
            local itemKey = arrow.item
            context:addOption(getText("IGUI_RadArchery_NockInBow", bow:getName()), nil,
                function() RadArcherySelect.nock(character, bow, itemKey) end)
        end
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryObjectContextMenu)
```

- [ ] **Step 2: Verify the file parses as Lua**

Run: `luajit -bl 42/media/lua/client/RadArcheryArrowSelect.lua > /dev/null && echo "parses"`
Expected: `parses`.

- [ ] **Step 3: Commit**

```bash
git add 42/media/lua/client/RadArcheryArrowSelect.lua
git commit -m "feat(radarchery): choose the arrow from the radial, tap-R or right-click"
```

---

### Task 5: Retire the dynamic AmmoType

`RadArcheryBow.lua` loses its reason for most of its length. What stays is the damage bonus and arrow recovery.

**Files:**
- Modify: `42/media/lua/client/RadArcheryBow.lua`
- Delete: `42/media/lua/client/RadArcheryBowReload.lua`, `42/media/lua/client/RadArcheryBowUnload.lua`

**Interfaces:**
- Consumes: `RadArchery.loadedArrow` (Task 1).
- Produces: nothing new. Removes `RadArchery_firedArrow` from the bow's modData.

- [ ] **Step 1: Replace the head of `RadArcheryBow.lua`**

Replace everything from the file's first line through the end of `syncBow` (currently `:1-113`) with:

```lua
-- Bow behaviour the engine does not provide on its own:
--   1. Hunting-arrow damage bonus: reset-then-apply on every tick -- reset Min/MaxDamage to the
--      bow's script base, then add the nocked arrow's bonus. Switching arrows cleanly restores
--      the base.
--   2. Arrow recovery: on a zombie hit, roll the fired arrow's recoverChance and lodge it in the
--      zombie, so it is found on the corpse when the body is looted.
-- Data-driven by RadArchery.Bows / .BowArrows in RadArcheryRegistry.lua.
--
-- THIS FILE NO LONGER TOUCHES THE WEAPON'S AmmoType, and must not start again. Until 2026-08-13
-- it rebound the live AmmoType to whichever arrow the player carried, which is why servers could
-- only ever load carved arrows: the field is in neither SyncHandWeaponFieldsPacket (:29-70) nor
-- HandWeapon.save (:1612-1730), so the server's copy of the bow kept the script value and the
-- reload action's server-side ammo lookup found nothing. The nocked arrow now travels on
-- RadArcheryNockAction and lives in the bow's modData; ask RadArchery.loadedArrow for it.
-- The AmmoType.get / ResourceLocation.of resolution this file used to carry went with it.

require "RadArcheryRegistry"

-- Debug: set true to log recovery rolls, the resolved arrow and the lodge result (including the
-- container's item count before and after) to console.txt. Ships false. This is the only
-- practical way to tell "the roll lost" apart from "the roll won and the arrow vanished" --
-- recovery is rare enough that eyeballing it in game proves nothing either way.
local DEBUG = false

local function isBow(weapon)
    return weapon and weapon.getType and RadArchery.Bows[weapon:getType()] ~= nil
end

local function syncBow(weapon)
    if not isBow(weapon) then return end

    local script = weapon:getScriptItem()
    if not script then return end

    local active = RadArchery.loadedArrow(weapon)
    weapon:setMinDamage(script:getMinDamage() + (active and active.minBonus or 0.0))
    weapon:setMaxDamage(script:getMaxDamage() + (active and active.maxBonus or 0.0))
end

local function onEquip(player, item)
    syncBow(item)
end

local function onPlayerUpdate(player)
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end
    syncBow(player:getPrimaryHandItem())
end
```

- [ ] **Step 2: Delete the swing snapshot and repoint the hit handler**

Delete the `onSwing` function entirely (currently `:124-132`) and its registration `Events.OnWeaponSwing.Add(onSwing)` at the end of the file.

It existed only because the bow rebound itself the moment it emptied, so the fired arrow's identity had to be captured before that happened. Nothing rebinds anything now.

Then replace the opening of `onHitZombie` (currently `:213-225`) with:

```lua
local function onHitZombie(zombie, attacker, bodyPart, weapon)
    if not (attacker and attacker.isLocalPlayer and attacker:isLocalPlayer()) then return end
    if not isBow(weapon) then return end

    -- RadArchery_loadedArrow is never cleared, so it still names the arrow that was just fired
    -- even though the bow is now empty. That is the whole reason the swing snapshot could go.
    local arrow = RadArchery.loadedArrow(weapon)
    if DEBUG then
        print(("[RadArchery] bow hit: weapon=%s arrow=%s")
            :format(weapon:getType(), tostring(arrow and arrow.item)))
    end
    if not arrow then return end
```

Leave the rest of `onHitZombie` — the sandbox chance lookup, the roll and the `lodgeArrow` call — exactly as it is.

- [ ] **Step 3: Delete the two absorbed handlers**

```bash
git rm 42/media/lua/client/RadArcheryBowReload.lua 42/media/lua/client/RadArcheryBowUnload.lua
```

Both wrapped a vanilla action only to set the `bownock` anim variable. `RadArcheryNockAction:start` and `RadArcheryUnnockAction:start` now do it on their own classes, where it cannot reach a firearm.

- [ ] **Step 4: Verify no rebinding survives anywhere**

Run: `grep -rn "setAmmoType\|ammoObjFor\|ResourceLocation\|RadArchery_firedArrow\|BowArrowPreference" 42/media/lua/`
Expected: exactly two hits, both `BowArrowPreference` — its definition in `RadArcheryRegistry.lua` and its one use in `RadArcheryArrowSelect.lua`. No `setAmmoType`, no `ResourceLocation`, no `RadArchery_firedArrow`.

- [ ] **Step 5: Verify the file parses and the unit tests still pass**

Run: `luajit -bl 42/media/lua/client/RadArcheryBow.lua > /dev/null && luajit tools/loaded-arrow-test.lua && luajit tools/recover-chance-test.lua`
Expected: both tests print `OK`.

- [ ] **Step 6: Commit**

```bash
git add -A 42/media/lua/client/
git commit -m "refactor(radarchery): stop rebinding the live AmmoType from client Lua"
```

---

### Task 6: Repoint the remaining consumers and fix the split-screen guards

Two handlers still read `getAmmoType()`, and six guards still compare against `getPlayer()`, which only ever returns player 0 — so split-screen player 2 gets none of this mod's behaviour.

**Files:**
- Modify: `42/media/lua/client/RadArcheryAiming.lua` (`:105-114`, `:142`)
- Modify: `42/media/lua/client/RadArcheryNockedArrow.lua` (`:84-91`, `:104`)
- Modify: `42/media/lua/client/RadArcheryBowAnim.lua` (`:33`)
- Modify: `42/media/lua/client/RadArcheryBowFireSound.lua` (`:46`)

**Interfaces:**
- Consumes: `RadArchery.loadedArrow` (Task 1).
- Produces: nothing new.

- [ ] **Step 1: Repoint the hit-chance bonus**

In `RadArcheryAiming.lua`, replace the comment block and lookup at `:105-114` with:

```lua
    -- The nocked arrow's flat hit-chance bonus, 0 when nothing resolves. Read fresh every tick
    -- rather than cached, because the player can nock a different arrow at any time.
    --
    -- This is the ONLY place hitBonus is applied. RadArcheryBow.lua ticks on the same bow every
    -- frame and the two only coexist because they write disjoint fields (accuracy here,
    -- damage/ammo there); an accuracy term in the damage handler would have them fighting over
    -- HitChance on alternating ticks.
    local arrow = RadArchery.loadedArrow(weapon)
    local arrowHit = arrow and arrow.hitBonus or 0
```

- [ ] **Step 2: Repoint the off-hand display arrow**

In `RadArcheryNockedArrow.lua`, replace `wantedDisplayType` at `:84-91` with:

```lua
-- The display item the bow's nocked arrow calls for, or nil. Reads the arrow through the shared
-- resolver rather than off the weapon's AmmoType, which no longer identifies anything.
local function wantedDisplayType(weapon)
    local arrow = RadArchery.loadedArrow(weapon)
    return arrow and arrow.nockedDisplay or nil
end
```

Confirm `displayByArrowKey` has no other reader; if it does not, delete it too.

- [ ] **Step 3: Fix all six local-player guards**

Replace `if player ~= getPlayer() then return end` with the following, at `RadArcheryAiming.lua:142`, `RadArcheryNockedArrow.lua:104`, `RadArcheryBowAnim.lua:33` and `RadArcheryBowFireSound.lua:46`:

```lua
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end
```

The two sites in `RadArcheryBow.lua` were already converted in Task 5.

- [ ] **Step 4: Verify no `getPlayer()` guard and no `getAmmoType()` read survives**

Run: `grep -rn "getPlayer()\|getAmmoType()\|IsoPlayer.isLocalPlayer" 42/media/lua/client/ 42/media/lua/server/`
Expected: no `~= getPlayer()` comparisons, no `getAmmoType()` calls, and no static `IsoPlayer.isLocalPlayer(`. Comment text mentioning them is fine.

Run: `grep -rn "getAmmoType" 42/media/lua/shared/RadArcheryRegistry.lua`
Expected: the one call inside `RadArchery.loadedArrow` — that is the single remaining reader, by design.

- [ ] **Step 5: Verify the files parse**

Run: `for f in 42/media/lua/client/*.lua; do luajit -bl "$f" > /dev/null || echo "SYNTAX: $f"; done; echo done`
Expected: `done` with no `SYNTAX:` lines.

- [ ] **Step 6: Commit**

```bash
git add 42/media/lua/client/
git commit -m "fix(radarchery): resolve arrows through the registry and include player 2"
```

---

### Task 7: Translations

**Files:**
- Modify: `42/media/lua/shared/Translate/EN/IG_UI.json`
- Modify: `42/media/lua/shared/Translate/PTBR/IG_UI.json`, `42/media/lua/shared/Translate/IT/IG_UI.json`

**Interfaces:**
- Consumes: the three key names used in Task 4.
- Produces: `IGUI_RadArchery_Nock`, `IGUI_RadArchery_Unnock`, `IGUI_RadArchery_NockInBow`.

- [ ] **Step 1: Add the EN keys**

`42/media/lua/shared/Translate/EN/IG_UI.json` becomes:

```json
{
    "HEADER_IG_UI_EN_RadArchery": "RadArchery",
    "IGUI_perks_Archery": "Archery",
    "IGUI_perks_Archery_Description": "Increases your chance of hitting a target with bows and crossbows, of doing extra damage, and extends their effective range.",
    "IGUI_RadArchery_Nock": "Nock %1",
    "IGUI_RadArchery_Unnock": "Remove %1",
    "IGUI_RadArchery_NockInBow": "Nock in %1"
}
```

`%1` is the parameter form `getText("IGUI_...", arg)` expects — Translator rewrites it to `%1$s`. The `%<digit>` warning in `CLAUDE.md` is about a translator writing a literal percentage such as "50%1"; a substitution parameter is the intended use.

- [ ] **Step 2: Add the same keys, empty, to the PTBR and IT scaffolds**

Add these three lines to each of `PTBR/IG_UI.json` and `IT/IG_UI.json`, keeping each file's existing `HEADER_IG_UI_<LANG>_RadArchery` marker unchanged:

```json
    "IGUI_RadArchery_Nock": "",
    "IGUI_RadArchery_Unnock": "",
    "IGUI_RadArchery_NockInBow": ""
```

Empty values fall back to English by design — `tryFillMapFromFile` loads EN first and only overwrites a key when the value is non-empty. A partial translation is safe to ship.

- [ ] **Step 3: Run the translation audit**

Run: `python tools/translation-audit.py`
Expected: `OK`. Untranslated counts for PTBR and IT are reported as notes, not failures.

- [ ] **Step 4: Commit**

```bash
git add 42/media/lua/shared/Translate/
git commit -m "feat(radarchery): name the nock and un-nock actions in the reload menus"
```

---

### Task 8: The offline audit

Almost every way this change can break is silent, and the multiplayer-only ones cannot be caught by playing single-player at all. This is the check that stands in for that.

**Files:**
- Create: `tools/arrow-selection-audit.py`

**Interfaces:**
- Consumes: the shipped source tree.
- Produces: `audit(mod_root)` → list of defect strings; `negative_tests()` → bool. Same shape as `tools/icon-audit.py`, which is the house pattern.

- [ ] **Step 1: Write the audit with its negative tests**

Create `tools/arrow-selection-audit.py`:

```python
#!/usr/bin/env python3
"""Offline audit for RadArchery's arrow-selection and nock path.

Every defect here is silent, and three of them are silent ONLY in multiplayer -- meaning no
amount of single-player testing can find them. That asymmetry is the whole reason this file
exists: the bug it was written for shipped in v1.0 and survived because the author could not
reproduce it locally.

Checks:
  * Both timed-action classes live under 42/media/lua/shared/TimedActions/. NetTimedAction.parse
    resolves the class server-side with LuaManager.get(type) (:150); a client-only class leaves
    action = null and the reload never happens on a server. Nothing is logged.
  * Each action's derive() name matches its global name and its filename. NetTimedAction.set
    reads the type off the metatable's "Type" field (:38), which derive() sets.
  * Each action's new() parameter names match the field names it assigns. The serialiser pairs
    them BY NAME (:41-52), so a rename on one side only sends nil to the server.
  * No Lua in the mod calls setAmmoType. The dynamic rebinding is retired; reintroducing it
    restores the multiplayer bug.
  * No client or server handler guards on `~= getPlayer()`, which excludes split-screen player 2,
    and none calls the ambiguous static IsoPlayer.isLocalPlayer(x).
  * Every RadArchery.BowArrows entry's item resolves to an `item X` block in 42/media/scripts.
  * Every bow declares the same AmmoType, so no bow can restrict which arrows it accepts, and no
    bow declares a MagazineType, which would route it down vanilla's magazine path instead.
  * Every getText key the selection module uses exists in EN/IG_UI.json.

Usage:  python tools/arrow-selection-audit.py
Exit code 0 = clean, 1 = problems found.
"""
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent

ACTIONS = ["RadArcheryNockAction", "RadArcheryUnnockAction"]


def _read(path):
    return path.read_text(encoding="utf-8") if path.exists() else None


def audit(mod):
    problems = []

    shared_actions = mod / "42/media/lua/shared/TimedActions"
    lua_root = mod / "42/media/lua"
    scripts = mod / "42/media/scripts"

    # --- timed action classes -------------------------------------------------
    for name in ACTIONS:
        path = shared_actions / (name + ".lua")
        src = _read(path)
        if src is None:
            # A class in the wrong folder is the failure worth naming precisely, because the
            # file exists and looks fine -- it is only invisible to the server.
            stray = list(lua_root.rglob(name + ".lua"))
            if stray:
                problems.append(
                    "%s.lua is at %s -- it MUST be under lua/shared/TimedActions/ or the "
                    "server cannot resolve the class and the action silently no-ops in MP"
                    % (name, stray[0].relative_to(mod).as_posix()))
            else:
                problems.append("%s.lua is missing from lua/shared/TimedActions/" % name)
            continue

        if not re.search(r'^\s*%s\s*=\s*\w+:derive\("%s"\)' % (name, name), src, re.M):
            problems.append(
                "%s does not assign itself with derive(\"%s\") -- NetTimedAction.set reads the "
                "class name off the metatable's Type field, so a mismatch breaks MP silently"
                % (name, name))

        m = re.search(r"function\s+%s:new\(([^)]*)\)(.*?)\nend" % name, src, re.S)
        if not m:
            problems.append("%s declares no new() -- NetTimedAction cannot serialise it" % name)
            continue

        params = [p.strip() for p in m.group(1).split(",") if p.strip()]
        body = m.group(2)
        for param in params:
            if param in ("character", "gun"):
                continue  # assigned by the base class constructor
            if not re.search(r"\bo\.%s\s*=\s*%s\b" % (re.escape(param), re.escape(param)), body):
                problems.append(
                    "%s:new takes '%s' but never assigns o.%s = %s -- NetTimedAction pairs "
                    "parameters to fields BY NAME, so nil crosses to the server"
                    % (name, param, param, param))

    # --- the retirement of the dynamic AmmoType -------------------------------
    for path in lua_root.rglob("*.lua"):
        src = _read(path)
        rel = path.relative_to(mod).as_posix()
        for line_no, line in enumerate(src.splitlines(), 1):
            code = line.split("--", 1)[0]
            if "setAmmoType" in code:
                problems.append(
                    "%s:%d calls setAmmoType -- the live AmmoType is neither synced nor saved, "
                    "so rebinding it restores the MP reload bug" % (rel, line_no))
            if re.search(r"~=\s*getPlayer\(\)", code):
                problems.append(
                    "%s:%d guards on ~= getPlayer(), which only ever returns player 0 and so "
                    "excludes split-screen player 2 -- use p.isLocalPlayer and p:isLocalPlayer()"
                    % (rel, line_no))
            if re.search(r"IsoPlayer\.isLocalPlayer\s*\(", code):
                problems.append(
                    "%s:%d calls the STATIC IsoPlayer.isLocalPlayer(x), overloaded at the same "
                    "arity on (IsoGameCharacter) and (Object) -- use the arity-0 instance method"
                    % (rel, line_no))

    # --- arrows resolve to real item scripts ----------------------------------
    registry = _read(mod / "42/media/lua/shared/RadArcheryRegistry.lua") or ""
    declared = set()
    for block in re.finditer(r"item\s+(\w+)", "\n".join(
            _read(p) or "" for p in scripts.rglob("*.txt"))):
        declared.add(block.group(1))

    arrows = re.findall(r'\bitem\s*=\s*"Base\.(\w+)"', registry)
    if not arrows:
        problems.append("could not parse any arrow item keys out of RadArcheryRegistry.lua")
    for arrow in arrows:
        if arrow not in declared:
            problems.append(
                "RadArchery.BowArrows names Base.%s but no item script declares it" % arrow)

    # --- bows accept every arrow ----------------------------------------------
    ammo_types = {}
    for path in (scripts / "bows").glob("*.txt"):
        src = _read(path)
        m = re.search(r"AmmoType\s*=\s*([\w:]+)\s*,", src)
        ammo_types[path.stem] = m.group(1) if m else None
        if re.search(r"MagazineType\s*=", src):
            problems.append(
                "%s declares a MagazineType, which routes it down vanilla's magazine reload "
                "path instead of the nock action" % path.name)
    distinct = {v for v in ammo_types.values()}
    if len(distinct) > 1:
        problems.append(
            "bows declare more than one AmmoType (%s) -- every bow must accept every arrow, "
            "and the type is only a tracer-config anchor now" % ", ".join(sorted(map(str, distinct))))

    # --- translation keys ------------------------------------------------------
    select = _read(mod / "42/media/lua/client/RadArcheryArrowSelect.lua") or ""
    en_path = mod / "42/media/lua/shared/Translate/EN/IG_UI.json"
    try:
        en = json.loads(_read(en_path) or "{}")
    except ValueError as exc:
        en = {}
        problems.append("EN/IG_UI.json does not parse: %s" % exc)
    for key in sorted(set(re.findall(r'getText\("(IGUI_RadArchery_\w+)"', select))):
        if key not in en:
            problems.append(
                "RadArcheryArrowSelect.lua asks for %s but EN/IG_UI.json has no such key -- "
                "getText returns the raw key in game, with no error" % key)

    return problems


def _fixture():
    """A minimal tree that passes cleanly, for the negative tests to break."""
    root = Path(tempfile.mkdtemp())
    actions = root / "42/media/lua/shared/TimedActions"
    client = root / "42/media/lua/client"
    shared = root / "42/media/lua/shared"
    bows = root / "42/media/scripts/bows"
    ammo = root / "42/media/scripts/ammo"
    en = root / "42/media/lua/shared/Translate/EN"
    for d in (actions, client, shared, bows, ammo, en):
        d.mkdir(parents=True, exist_ok=True)

    (actions / "RadArcheryNockAction.lua").write_text(
        'RadArcheryNockAction = ISReloadWeaponAction:derive("RadArcheryNockAction")\n'
        "function RadArcheryNockAction:new(character, gun, arrowType)\n"
        "    local o = ISReloadWeaponAction.new(self, character, gun)\n"
        "    o.arrowType = arrowType\n"
        "    return o\n"
        "end\n", encoding="utf-8")
    (actions / "RadArcheryUnnockAction.lua").write_text(
        'RadArcheryUnnockAction = ISUnloadBulletsFromFirearm:derive("RadArcheryUnnockAction")\n'
        "function RadArcheryUnnockAction:new(character, gun)\n"
        "    return ISUnloadBulletsFromFirearm.new(self, character, gun)\n"
        "end\n", encoding="utf-8")
    (shared / "RadArcheryRegistry.lua").write_text(
        'RadArchery.BowArrows = { carved = { item = "Base.CarvedArrow" } }\n', encoding="utf-8")
    (client / "RadArcheryArrowSelect.lua").write_text(
        'local t = getText("IGUI_RadArchery_Nock", "x")\n', encoding="utf-8")
    (ammo / "CarvedArrow.txt").write_text("module Base { item CarvedArrow { } }\n", encoding="utf-8")
    (bows / "CompoundBowRed.txt").write_text(
        "module Base { item CompoundBowRed { AmmoType = radarchery:carved_arrow, } }\n",
        encoding="utf-8")
    (en / "IG_UI.json").write_text('{"IGUI_RadArchery_Nock": "Nock %1"}', encoding="utf-8")
    return root


# Each case takes a fresh fixture root and breaks exactly one thing in it. Every case gets its
# own tree, built and torn down inside the loop, so one case can never leave the next one dirty.
def _move_action_to_client(root):
    nock = root / "42/media/lua/shared/TimedActions/RadArcheryNockAction.lua"
    (root / "42/media/lua/client/RadArcheryNockAction.lua").write_text(
        nock.read_text(encoding="utf-8"), encoding="utf-8")
    nock.unlink()


def _patch_nock(root, old, new):
    nock = root / "42/media/lua/shared/TimedActions/RadArcheryNockAction.lua"
    nock.write_text(nock.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _write(root, rel, text):
    (root / rel).write_text(text, encoding="utf-8")


CASES = [
    ("action class under client/ instead of shared/", _move_action_to_client),
    ("new() parameter renamed but field not",
     lambda root: _patch_nock(root, "(character, gun, arrowType)", "(character, gun, arrowKey)")),
    ("derive() name does not match the global",
     lambda root: _patch_nock(root, 'derive("RadArcheryNockAction")', 'derive("NockAction")')),
    ("a handler calls setAmmoType again",
     lambda root: _write(root, "42/media/lua/client/RadArcheryBow.lua",
                         "weapon:setAmmoType(obj)\n")),
    ("a handler guards on ~= getPlayer()",
     lambda root: _write(root, "42/media/lua/client/RadArcheryBow.lua",
                         "if player ~= getPlayer() then return end\n")),
    ("a handler calls the static IsoPlayer.isLocalPlayer(x)",
     lambda root: _write(root, "42/media/lua/client/RadArcheryBow.lua",
                         "if not IsoPlayer.isLocalPlayer(w) then return end\n")),
    ("an arrow has no item script",
     lambda root: (root / "42/media/scripts/ammo/CarvedArrow.txt").unlink()),
    ("two bows declare different AmmoTypes",
     lambda root: _write(root, "42/media/scripts/bows/CarvedBow.txt",
                         "module Base { item CarvedBow { AmmoType = radarchery:hunting_arrow, } }\n")),
    ("a bow declares a MagazineType",
     lambda root: _write(root, "42/media/scripts/bows/CompoundBowRed.txt",
                         "module Base { item CompoundBowRed { AmmoType = radarchery:carved_arrow,\n"
                         "MagazineType = Base.Mag, } }\n")),
    ("a getText key is missing from EN",
     lambda root: _write(root, "42/media/lua/shared/Translate/EN/IG_UI.json", "{}")),
]


def negative_tests():
    print("negative tests:")

    root = _fixture()
    try:
        baseline = audit(root)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    if baseline:
        print("  *** the known-good fixture already fails: {}".format(baseline))
        return False
    print("  {:<52} {}".format("known-good tree passes", "ok"))

    all_ok = True
    for label, break_it in CASES:
        root = _fixture()
        try:
            break_it(root)
            detected = bool(audit(root))
        finally:
            shutil.rmtree(root, ignore_errors=True)
        print("  {:<52} {}".format(label, "detected" if detected else "*** MISSED ***"))
        all_ok = all_ok and detected
    return all_ok


def main():
    defects = audit(MOD)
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
```

- [ ] **Step 2: Run the audit against the real tree**

Run: `python tools/arrow-selection-audit.py`
Expected: `OK`, with every negative-test line reading `detected`.

If any negative test reads `*** MISSED ***`, the check for that defect is not actually working — fix the check, not the test.

If the real tree reports defects, fix the source, not the audit.

- [ ] **Step 3: Run every other audit to confirm nothing regressed**

Run each and expect `OK`:

```bash
python tools/tracer-config-audit.py
python tools/nocked-arrow-audit.py
python tools/archery-skill-audit.py
python tools/icon-audit.py
python tools/translation-audit.py
python tools/anim-audit.py
python tools/graph-audit.py
luajit tools/recover-chance-test.lua
luajit tools/loaded-arrow-test.lua
luajit tools/loot-audit-offline.lua
```

`archery-skill-audit.py` is the one most likely to complain — it asserts `RadArcheryXP.lua` registers on `OnHitZombie` and forbids the static `isLocalPlayer`. If it fails on something this plan changed, fix the source.

- [ ] **Step 4: Commit**

```bash
git add tools/arrow-selection-audit.py
git commit -m "test(radarchery): audit the nock path for the MP-only silent failures"
```

---

### Task 9: Documentation and in-game verification

**Files:**
- Modify: `CLAUDE.md`

- [ ] **Step 1: Rewrite the dynamic-binding bullet in `CLAUDE.md`**

Under **Key mechanics**, replace the bullet beginning "**Dynamic arrow binding:**" with:

```markdown
- **The nocked arrow is chosen by the player and carried in modData — the live AmmoType is
  never rebound.** Until 2026-08-13 `RadArcheryBow.lua` rebound `setAmmoType` from client Lua to
  the best arrow in inventory. That works in single-player and **cannot** work on a server:
  `ammoType` is in neither `SyncHandWeaponFieldsPacket` (`:29-70`) nor `HandWeapon.save`
  (`:1612-1730`), so the server's copy of the bow keeps the script value and
  `ISReloadWeaponAction:serverStart` → `initVars` (`:123-126`) finds no matching ammo and
  `forceComplete`s (`:167-169`). Server players could only ever fire carved arrows, and
  single-player never runs `serverStart`, which is why it did not reproduce locally.
  Now: `RadArcheryNockAction` (`lua/shared/TimedActions/`) takes the arrow as a **constructor
  parameter**, which `NetTimedAction.set` serialises by name (`:41-52`) and the server replays
  through `.new` (`:150-168`); its `loadAmmo` writes `RadArchery_loadedArrow` into the bow's
  modData before delegating, so vanilla's own `syncHandWeaponFields` (`:244`) carries it back
  down to the client. Ask `RadArchery.loadedArrow(weapon)` for the arrow — never `getAmmoType()`.
  - **`RadArchery_loadedArrow` is never cleared, and that is deliberate.** Read it while
    `getCurrentAmmoCount() > 0` and it names what is nocked; read it while the bow is empty and
    it names the sticky preference for the next nock. One key, two readings, and so no
    client-side write to lose — `SyncHandWeaponFieldsPacket.processClient` calls
    `getModData():wipe()` before copying the server's table in (`:219-227`), so anything the
    client writes on its own is destroyed on the next sync of that weapon.
  - **Both timed-action classes MUST stay in `lua/shared/TimedActions/`.** `NetTimedAction.parse`
    resolves the class server-side with `LuaManager.get(type)` (`:150`); from `lua/client/` the
    server gets `action = null` and the reload silently never happens. And `new()`'s parameter
    name must equal the field name it assigns, because the serialiser pairs them by name.
    `python tools/arrow-selection-audit.py` checks both.
  - `RadArchery.BowArrowPreference` survives as the **fallback** for a player who has not chosen,
    not as the rule. Selection UI is `lua/client/RadArcheryArrowSelect.lua`: the reload radial,
    tap-`R`, and right-click → "Nock in *(bow)*".
  - `RadArcheryBowReload.lua` and `RadArcheryBowUnload.lua` are **gone**, absorbed into the two
    action classes' `start` methods, where the `bownock` redirect cannot reach a firearm.
```

- [ ] **Step 2: Add the audit to the Testing section**

Under **Testing**, after the `tracer-config-audit.py` paragraph, add:

```markdown
`python tools/arrow-selection-audit.py` checks the nock path offline. Three of the defects it
catches are silent **only in multiplayer** — a timed-action class outside `lua/shared/`, a
`new()` parameter renamed without its field, a `derive()` name that no longer matches — so no
amount of single-player testing can find them. It also fails on any reintroduced `setAmmoType`,
on a `~= getPlayer()` guard (which excludes split-screen player 2), on the ambiguous static
`IsoPlayer.isLocalPlayer(x)`, on an arrow with no item script, on bows declaring different
AmmoTypes, and on a `getText` key missing from EN. It carries its own negative tests.

`luajit tools/loaded-arrow-test.lua` unit tests `RadArchery.loadedArrow` against the real
registry: modData outranking the live AmmoType, both fallbacks, unknown and non-string keys, and
a weapon missing either accessor.
```

- [ ] **Step 3: Update the Contents section's file list**

In the **Contents** or **Key mechanics** preamble, wherever `RadArcheryBowReload.lua` and
`RadArcheryBowUnload.lua` are named, remove them and name the two action classes instead.

Run: `grep -n "RadArcheryBowReload\|RadArcheryBowUnload" CLAUDE.md`
Expected: no hits outside the historical note added in Step 1.

- [ ] **Step 4: Commit the documentation**

```bash
git add CLAUDE.md
git commit -m "docs(radarchery): record why the AmmoType rebinding had to go"
```

- [ ] **Step 5: Single-player in-game verification**

A full restart is required — translations and scripts load at startup only.

For each of the six arrows (`CarvedArrow`, `FineCarvedArrow`, `StoneTippedArrow`, `BoneTippedArrow`, `TippedCarvedArrow`, `CarbonHuntingArrow`), with a compound bow and again with a carved bow:

1. Hold `R`. The radial lists a slice per arrow type carried, each with its name and count.
2. Pick one. It nocks, and the nock animation plays.
3. The correct arrow model appears in the off-hand.
4. Fire. Damage reflects that arrow's bonus.
5. Right-click the arrow in inventory → "Nock in *(bow)*" appears and works.
6. Hold `R` with an arrow nocked → the un-nock slice names that arrow, and returns **that** arrow, not a carved one.
7. Tap `R` → re-nocks the same arrow you last chose; when you run out, it falls to the next best.

Check `%USERPROFILE%\Zomboid\console.txt` for Lua errors after each.

- [ ] **Step 6: Determine whether the host can reproduce the bug at all**

Start a co-op Host game and run in the Lua console:

```lua
print("isClient=" .. tostring(isClient()) .. " isServer=" .. tostring(isServer()))
```

If `isClient` is **false**, the host takes the single-player path and **cannot** reproduce the original bug — a genuine multiplayer test needs a second player connecting from another machine or Steam account. Record the result either way; it decides whether the multiplayer half ships confirmed or reasoned-from-the-decompiler.

- [ ] **Step 7: Multiplayer verification, from a joining client**

If a second player is available, repeat Step 5's list from the **joining** client, not the host. The original bug is precisely that a non-carved arrow would refuse to load there.

If no second player is available, say so plainly in the release notes rather than claiming the multiplayer fix is verified.

- [ ] **Step 8: Split-screen verification**

Add a second local player on the host and confirm, as player 2: the arrow nocks, the damage bonus applies, the off-hand arrow renders, the fire sound plays, and arrow recovery works. All five were broken for player 2 before this change.

- [ ] **Step 9: Stage the Workshop upload**

Run: `powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1`
Expected: exit 0, every file verified by MD5, and the excluded list showing `planning/`, `tools/`, `docs/` and `CLAUDE.md`.

`docs/` is new since the script was last touched — confirm it appears in the excluded list. If it does not, it is being shipped to subscribers and `$rootFiles` needs it excluded.

---

## Self-Review

**Spec coverage.** Every section of the spec maps to a task: root cause → Tasks 2 and 5; the single modData key → Tasks 1 and 2; `RadArcheryNockAction` → Task 2; `RadArcheryUnnockAction` → Task 3; the shared resolver → Task 1; the three selection surfaces → Task 4; all-arrows-on-all-bows → Task 8's uniform-AmmoType check; local-player guards → Tasks 5 and 6; the file list → Tasks 5, 6 and 7; offline verification → Task 8; in-game and multiplayer verification → Task 9.

**Known gap, deliberate.** There is no automated test for the radial menu, the context menu or either action's runtime behaviour. Nothing in this repo can drive the engine offline, so Task 8 asserts structural invariants and Task 9's in-game list is the behavioural test. Do not let Task 8 passing be mistaken for the feature working.

**Naming consistency.** `arrowType` is the action's constructor parameter and field throughout Tasks 2, 4 and 8. `RadArchery_loadedArrow` is the modData key in Tasks 1, 2, 3, 4 and 6. `RadArchery.loadedArrow` is the resolver in Tasks 1, 3, 5 and 6. `RadArcherySelect.nock/unnock/carried/autoPick` are used only within Task 4.
