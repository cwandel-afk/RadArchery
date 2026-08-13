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
Events.OnHitZombie.Add(onHitZombie)
