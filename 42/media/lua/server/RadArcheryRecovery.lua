-- Arrow recovery: roll recoverChance on a zombie hit and ATTACH the arrow to the zombie via
-- the engine's own stuck-weapon mechanism, so it is visibly stuck and the engine owns the
-- corpse handoff. lua/server since 2026-08-17 -- see arrow-recovery.md.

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

-- Try-order per BodyPartType; all 7 are pre-registered by vanilla's own AttachedLocations.lua.

-- AUDITIONED 2026-09-20 and deliberately narrowed from 15 to these 7. The eight dropped
-- locations were the six back mounts, the shoulder and JawStab: vanilla hangs a sheathed
-- weapon there, so an arrow read as strapped-on rather than shot in. Front torso, hip and
-- thigh are the ones that look like a hit. Their union is the simultaneous-arrow cap, which
-- arrow-recovery-test.lua pins -- widening this list raises that cap.
local ATTACH_LOCATIONS = {
    Torso_Upper = {
        "Knife Stomach", "Stomach", "Belt Left", "Belt Right", "Wrench Right",
        "Knife Left Leg", "Knife Right Leg",
    },
    Torso_Lower = {
        "Stomach", "Knife Stomach", "Belt Right", "Belt Left", "Wrench Right",
        "Knife Left Leg", "Knife Right Leg",
    },
}
-- OnHitZombie only ever passes Torso_Upper / Torso_Lower / Head (IsoZombie.java:1364-1369).
-- A head shot has no location of its own now that JawStab is gone, so it lodges in the torso.
local DEFAULT_ATTACH_LOCATIONS = {
    "Stomach", "Knife Stomach", "Belt Right", "Belt Left", "Wrench Right",
    "Knife Left Leg", "Knife Right Leg",
}

local function attachLocationsFor(bodyPart)
    local part = bodyPart and bodyPart.toString and bodyPart:toString()
    return (part and ATTACH_LOCATIONS[part]) or DEFAULT_ATTACH_LOCATIONS
end

-- Attaches the arrow so the engine renders it stuck and merges it into the corpse at death.
local function lodgeArrow(zombie, arrow, bodyPart)
    if not (zombie and zombie.setAttachedItem and zombie.getAttachedItem) then return nil end
    local item = instanceItem(arrow.item)
    if not item then
        if DEBUG then
            print("[RadArchery] lodge: instanceItem returned nil for " .. tostring(arrow.item))
        end
        return nil
    end

    for _, location in ipairs(attachLocationsFor(bodyPart)) do
        if not zombie:getAttachedItem(location) then
            zombie:setAttachedItem(location, item)
            -- Broadcasts the LIVE attach; the corpse handoff itself needs no packet of ours.
            if isServer() then
                sendAttachedItem(zombie, location, item)
            end
            if DEBUG then
                print(("[RadArchery] lodge: attached %s at %s"):format(arrow.item, location))
            end
            return "attached:" .. location
        end
    end

    -- All candidates occupied -- drop rather than clobber, as OnBreak.lua does in this spot.
    local square = zombie:getSquare()
    if not square then return nil end
    -- INSTANCE + fractional offsets, matching OnBreak.lua's own drop call (arrow-recovery.md).
    square:AddWorldInventoryItem(item, ZombRand(100) / 100, ZombRand(100) / 100, 0.0)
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
        local vars = SandboxVars and SandboxVars.RadArchery
        local raw = vars and arrow.sandboxKey and vars[arrow.sandboxKey]
        print(("[RadArchery] bow hit: %s recovery chance %d%% (from %s)")
            :format(arrow.item, chance,
                    type(raw) == "number" and "sandbox option" or "registry default"))
    end

    -- ZombRand(100) is 0..99, so 0 never recovers and 100 always does. No special-casing.
    local roll = ZombRand(100)
    local toLodge = arrow
    if roll >= chance then
        -- Every hit now returns AN arrow -- losing the roll breaks it instead of losing it.
        if arrow.broken == nil then
            if DEBUG then
                print(("[RadArchery] bow hit: %s has no broken counterpart -- lost")
                    :format(arrow.item))
            end
            return
        end
        toLodge = { item = arrow.broken }
        if DEBUG then
            print(("[RadArchery] bow hit: %s broke (rolled %d, needed < %d)")
                :format(arrow.item, roll, chance))
        end
    end

    local where = lodgeArrow(zombie, toLodge, bodyPart)
    if DEBUG then
        print("[RadArchery] bow hit: " .. toLodge.item .. " " ..
            (where or "lost -- no valid attach location and no square"))
    end
end

-- Removal by stored reference, so /reloadlua replaces the listener instead of doubling recovery.
if RadArchery._recoveryHook then
    Events.OnHitZombie.Remove(RadArchery._recoveryHook)
end
RadArchery._recoveryHook = onHitZombie
Events.OnHitZombie.Add(RadArchery._recoveryHook)
