-- Arrow recovery: roll recoverChance on a zombie hit and lodge the arrow IN the zombie, so it is
-- found on the corpse. lua/server since 2026-08-17 -- in lua/client it was 0% on every server,
-- because only that host's zombie becomes the corpse. See arrow-recovery.md.

require "RadArcheryRegistry"

-- Debug: the only practical way to tell a lost roll from a won roll whose arrow vanished.
local DEBUG = false

local function isBow(weapon)
    return weapon ~= nil and weapon.getType ~= nil and RadArchery.Bows[weapon:getType()] ~= nil
end

-- WHICH HOST MAY RECOVER: `not isClient()` mirrors the gate on DoZombieInventory exactly.
local function recoveryRunsHere()
    return not isClient()
end

-- Not isLocalPlayer() alone -- that is hardcoded false on a server (arrow-recovery.md).
local function recoverableWielder(wielder)
    if not (wielder and wielder.isLocalPlayer) then return false end
    if isServer() then return true end
    return wielder:isLocalPlayer()
end

-- Lodges the arrow IN the zombie. Its live inventory is a SCRATCH BUFFER (arrow-recovery.md).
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

            -- Survives the removeAllItems() DoZombieInventory does at death.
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

    -- A zombie with no container still drops the arrow rather than losing it silently.
    local square = zombie and zombie:getSquare()
    if not square then return nil end
    square:AddWorldInventoryItem(arrow.item, square:getX(), square:getY(), square:getZ())
    return "dropped on the ground"
end

-- ARGUMENT ORDER: (zombie, wielder, bodyPart, weapon) -- the ZOMBIE FIRST, and silently so.
local function onHitZombie(zombie, wielder, bodyPart, weapon)
    if not isBow(weapon) then return end
    -- Load-bearing in DIFFERENT deployments -- see each definition above.
    if not recoveryRunsHere() then return end
    if not recoverableWielder(wielder) then return end
    -- A SHOVE IS NOT A SHOT, AND WITHOUT THIS IT MINTS ARROWS (arrow-recovery.md).
    if wielder.isDoShove and wielder:isDoShove() then return end

    -- The key is never cleared, so it still names the arrow just fired from a now-empty bow.
    local arrow = RadArchery.loadedArrow(weapon)
    if DEBUG then
        print(("[RadArchery] bow hit: weapon=%s arrow=%s")
            :format(weapon:getType(), tostring(arrow and arrow.item)))
    end
    if not arrow then return end

    -- Player-configurable per arrow, and on a server this reads the SERVER's SandboxVars.
    local chance = RadArchery.getRecoverChance(arrow)
    if DEBUG then
        -- Report WHICH source won: a dropped option and a low setting look identical.
        local vars = SandboxVars and SandboxVars.RadArchery
        local raw = vars and arrow.sandboxKey and vars[arrow.sandboxKey]
        print(("[RadArchery] bow hit: %s recovery chance %d%% (from %s)")
            :format(arrow.item, chance,
                    type(raw) == "number" and "sandbox option" or "registry default"))
    end

    -- ZombRand(100) is 0..99, so 0 never recovers and 100 always does. No special-casing.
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

-- Removal by stored reference, so /reloadlua replaces the listener instead of doubling recovery.
if RadArchery._recoveryHook then
    Events.OnHitZombie.Remove(RadArchery._recoveryHook)
end
RadArchery._recoveryHook = onHitZombie
Events.OnHitZombie.Add(RadArchery._recoveryHook)
