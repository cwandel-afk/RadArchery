-- Bow behavior the engine does not provide on its own:
--   1. Dynamic ammo binding: a bow's AmmoType is a single value, but any bow must be able
--      to load either arrow. While the bow is EMPTY this rebinds its live AmmoType to the
--      preferred arrow the player is carrying (RadArchery.BowArrowPreference order). It never
--      rebinds while an arrow is nocked, so a loaded arrow keeps its identity.
--   2. Hunting-arrow damage bonus: reset-then-apply on every tick -- reset Min/MaxDamage to
--      the bow's script base, then add the currently-bound arrow's bonus. Removal (switching
--      back to wooden) cleanly restores the base.
--   3. Arrow recovery: on a zombie hit, roll the fired arrow's recoverChance and lodge it in
--      the zombie, so it is found on the corpse when the body is looted. The fired arrow is
--      snapshotted on the swing (into weapon modData) so recovery credits the right arrow
--      even after the bow rebinds when it empties.
-- Data-driven by RadArchery.Bows / .BowArrows / .BowArrowPreference in RadArcheryRegistry.lua.
--
-- IMPORTANT (engine API): the weapon's ammo binding is an AmmoType *object*, not a string.
-- weapon:getAmmoType() returns an AmmoType (or nil); weapon:setAmmoType() REQUIRES an AmmoType
-- (passing a String throws a hard Java exception every tick and kills the game). We resolve the
-- object once via AmmoType.get(ResourceLocation.of(id)) -- the SAME call the engine uses to resolve a
-- script's AmmoType field (see Documentation/vanilla/ammo-and-magazines.md) -- keyed by the registered
-- ammo id ("radarchery:carved_arrow"), then use AmmoType:getItemKey() ("Base.CarvedArrow") as the stable
-- string identity for lookups.
--
-- Two resolution pitfalls, both hit here before landing on the line above:
--   * AmmoType.get(id) with a bare STRING throws "expected argument of type ResourceLocation, got
--     String" -- it needs a ResourceLocation, so wrap the id with ResourceLocation.of(id).
--   * AmmoType.getByItemKey(itemKey) returns a java.util.Optional, and PZ's Kahlua does not expose
--     Optional as an indexable object, so ANY access on it (.orElse / .isPresent / :get()) throws
--     "attempted index ... of non-table" every tick. Don't use it.
-- Every engine call here is nil-guarded so a failed resolution degrades to "bow stays on its script
-- default arrow", never a crash.

require "RadArcheryRegistry"

-- Debug: set true to log recovery rolls, the resolved arrow and the lodge result (including
-- the container's item count before and after) to console.txt. Ships false. This is the only
-- practical way to tell "the roll lost" apart from "the roll won and the arrow vanished" --
-- recovery is rare enough that eyeballing it in game proves nothing either way.
local DEBUG = false

-- Reverse lookup: item key ("Base.CarvedArrow") -> arrow entry, for damage bonus + recovery.
local byItemKey = {}
for _, e in pairs(RadArchery.BowArrows) do
    byItemKey[e.item] = e
end

-- The AmmoType object for an arrow entry, resolved from its registered ammo id and cached on the
-- entry. This mirrors exactly how the engine resolves a script's AmmoType field (per
-- Documentation/vanilla/ammo-and-magazines.md): AmmoType.get(ResourceLocation.of(id)). AmmoType.get
-- takes a ResourceLocation, NOT a String -- passing the bare id string throws "expected argument of
-- type ResourceLocation, got String". ResourceLocation.of(id) wraps the string; AmmoType.get returns
-- the bare AmmoType (or nil if the id was never registered in registries.lua). Callers must nil-check.
local function ammoObjFor(entry)
    if entry._ammoObj == nil then
        entry._ammoObj = AmmoType.get(ResourceLocation.of(entry.ammoType)) or false
    end
    if entry._ammoObj == false then return nil end
    return entry._ammoObj
end

-- The item key of the weapon's currently-bound AmmoType, or nil.
local function currentArrowKey(weapon)
    local at = weapon:getAmmoType()
    if at == nil then return nil end
    return at:getItemKey()
end

local function isBow(weapon)
    return weapon and weapon.getType and RadArchery.Bows[weapon:getType()] ~= nil
end

-- First arrow (by preference order) the player is actually carrying; falls back to the
-- last preference entry when they carry none.
local function preferredArrow(character)
    local inv = character and character:getInventory()
    if inv then
        for _, key in ipairs(RadArchery.BowArrowPreference) do
            local e = RadArchery.BowArrows[key]
            if e and inv:getItemCountRecurse(e.item) > 0 then
                return e
            end
        end
    end
    local fallbackKey = RadArchery.BowArrowPreference[#RadArchery.BowArrowPreference]
    return RadArchery.BowArrows[fallbackKey]
end

local function syncBow(weapon, character)
    if not isBow(weapon) then return end

    -- Rebind ammo type only when empty, so a nocked arrow is never silently reclassified.
    -- setAmmoType takes an AmmoType object; only call it when we have a resolved object AND
    -- the binding actually needs to change (avoids a no-op set every tick).
    if weapon:getCurrentAmmoCount() <= 0 then
        local arrow = preferredArrow(character)
        if arrow then
            local obj = ammoObjFor(arrow)
            if obj ~= nil and currentArrowKey(weapon) ~= arrow.item then
                weapon:setAmmoType(obj)
            end
        end
    end

    -- Reset-then-apply damage from the script base + the bound arrow's bonus.
    local script = weapon:getScriptItem()
    if not script then return end
    local baseMin, baseMax = script:getMinDamage(), script:getMaxDamage()
    local key = currentArrowKey(weapon)
    local active = key and byItemKey[key] or nil
    local minB = active and active.minBonus or 0.0
    local maxB = active and active.maxBonus or 0.0
    weapon:setMinDamage(baseMin + minB)
    weapon:setMaxDamage(baseMax + maxB)
end

local function onEquip(player, item)
    syncBow(item, player)
end

local function onPlayerUpdate(player)
    if player ~= getPlayer() then return end
    syncBow(player:getPrimaryHandItem(), player)
end

-- Snapshot the fired arrow (by item key) so recovery is correct even after the bow rebinds
-- on empty. Stored as a plain string in per-instance modData.
local function onSwing(attacker, weapon)
    if attacker ~= getPlayer() or not isBow(weapon) then return end
    local key = currentArrowKey(weapon)
    if key then
        weapon:getModData().RadArchery_firedArrow = key
    end
end

-- Put the recovered arrow INSIDE the zombie rather than on the floor, so it is found on the
-- corpse when the body is looted and a zombie that survives the shot walks off still carrying
-- it. Returns a short description of where the arrow went, for the debug log.
--
-- THE CRITICAL ENGINE FACT: a live zombie's inventory is a SCRATCH BUFFER, not its loot.
-- IsoZombie.onKilled() calls DoZombieInventory() (IsoZombie.java:5467), whose very first act
-- is `this.getInventory().removeAllItems()` (:3831). It then rebuilds the container from
-- scratch out of the zombie's worn items, its attached items, and -- crucially --
-- `itemsToSpawnAtDeath` (:3851-3863), which it spawns AFTER the wipe. So zombie loot is
-- generated at the moment of death, and anything a mod put in the container while the zombie
-- was alive is destroyed on the way to the corpse.
--
-- That is why we do BOTH:
--   * inv:AddItem(item) -- the zombie genuinely carries the arrow while it is still walking
--     around, and it is the only thing that survives for the two cases DoZombieInventory
--     skips outright (isReanimatedPlayer / wasFakeDead, guarded at :3826).
--   * zombie:addItemToSpawnAtDeath(item) (:4949) -- the engine's own hook for "this zombie
--     must drop this specific item", used by vanilla for story keys and planted weapons. It
--     survives the wipe because it is replayed after it. ORDERING is safe: OnHitZombie fires
--     at IsoZombie.java:1363, before the super.Hit() on the next line that applies damage and
--     can kill, so the registration always lands before onKilled runs.
-- No duplication results: on the normal path removeAllItems drops the AddItem copy (it only
-- nulls item.container and clears the list, ItemContainer.java:2948-2967) and
-- ItemSpawner.spawnItem re-adds that SAME object (ItemSpawner.java:71-86). On the skipped
-- path the wipe never happens and the AddItem copy is the one that stays. Either way: one arrow.
--
-- Two deliberate choices about HOW the item is added, both because the obvious version is
-- unverifiable:
--   * We build the InventoryItem ourselves with instanceItem() and hand AddItem an object,
--     instead of passing the type string. ItemContainer overloads AddItem on BOTH
--     InventoryItem and String at the same arity, and Kahlua's overload dispatch across a
--     single argument is not something to bet a feature on.
--   * We confirm the add by COUNTING the container before and after, rather than trusting
--     AddItem's return value. A non-nil return that did not actually land would make the
--     ground fallback unreachable and lose the arrow silently -- which is exactly the
--     failure mode that is impossible to notice while playing.
local function lodgeArrow(zombie, arrow)
    local inv = zombie and zombie:getInventory()
    if inv then
        local item = instanceItem(arrow.item)
        if item then
            local items = inv:getItems()
            local before = items and items:size() or 0
            inv:AddItem(item)
            items = inv:getItems()
            local after = items and items:size() or 0

            -- Register with the engine's death-loot list so the arrow survives the
            -- removeAllItems() that DoZombieInventory does when this zombie is killed.
            local staged = false
            if zombie.addItemToSpawnAtDeath then
                zombie:addItemToSpawnAtDeath(item)
                staged = true
            end

            if DEBUG then
                print(("[RadArchery] lodge: container=%s cap=%s items %d -> %d, spawnAtDeath=%s")
                    :format(tostring(inv:getType()), tostring(inv:getCapacity()),
                            before, after, tostring(staged)))
            end
            if after > before then
                return "lodged in the zombie"
            end
        elseif DEBUG then
            print("[RadArchery] lodge: instanceItem returned nil for " .. tostring(arrow.item))
        end
    elseif DEBUG then
        print("[RadArchery] lodge: zombie has no inventory container")
    end

    -- Fallback: a zombie with no container, or an add that did not land, still drops the
    -- arrow where it stood rather than silently destroying it. This was the behaviour of
    -- every recovery before lodging.
    local square = zombie and zombie:getSquare()
    if not square then return nil end
    square:AddWorldInventoryItem(arrow.item, square:getX(), square:getY(), square:getZ())
    return "dropped on the ground"
end

local function onHitZombie(zombie, attacker, bodyPart, weapon)
    if attacker ~= getPlayer() or not isBow(weapon) then return end

    local snapshot = weapon:getModData().RadArchery_firedArrow
    local key = snapshot or currentArrowKey(weapon)
    local arrow = key and byItemKey[key] or nil
    if DEBUG then
        print(("[RadArchery] bow hit: weapon=%s key=%s (%s) known=%s")
            :format(weapon:getType(), tostring(key),
                    snapshot and "swing snapshot" or "live ammo binding",
                    tostring(arrow ~= nil)))
    end
    if not arrow then return end

    -- Player-configurable per arrow; falls back to arrow.recoverChance when the sandbox
    -- option cannot be read. See RadArchery.getRecoverChance in RadArcheryRegistry.lua.
    local chance = RadArchery.getRecoverChance(arrow)
    if DEBUG then
        -- Report WHICH source won. "recovery feels wrong" is unanswerable otherwise: a
        -- dropped option and a deliberately low setting look identical from the roll alone.
        local vars = SandboxVars and SandboxVars.RadArchery
        local raw = vars and arrow.sandboxKey and vars[arrow.sandboxKey]
        print(("[RadArchery] bow hit: %s recovery chance %d%% (from %s)")
            :format(arrow.item, chance,
                    type(raw) == "number" and "sandbox option" or "registry default"))
    end

    -- ZombRand(100) yields 0..99, so chance = 0 never recovers and chance = 100 always
    -- does. Both extremes mean exactly what a player expects; no special-casing needed.
    local roll = ZombRand(100)
    if roll >= chance then
        if DEBUG then
            print(("[RadArchery] bow hit: not recovered (rolled %d, needed < %d)")
                :format(roll, chance))
        end
        return
    end

    local where = lodgeArrow(zombie, arrow)
    if DEBUG then
        print("[RadArchery] bow hit: " .. arrow.item .. " " .. (where or "lost -- no container and no square"))
    end
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
Events.OnWeaponSwing.Add(onSwing)
Events.OnHitZombie.Add(onHitZombie)
