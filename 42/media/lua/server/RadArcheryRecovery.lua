-- Arrow recovery: roll recoverChance on a zombie hit and ATTACH the arrow to the zombie via
-- the engine's own stuck-weapon mechanism, so it is visibly stuck and the engine owns the
-- corpse handoff. lua/server since 2026-08-17 -- see arrow-recovery.md.

require "RadArcheryRegistry"
require "RadArcheryFirecracker"

-- Debug: the only practical way to tell a lost roll from a won roll whose arrow vanished.
local DEBUG = false

local function isBow(weapon)
    return weapon ~= nil and weapon.getType ~= nil and RadArchery.Launchers[weapon:getType()] ~= nil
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

-- One warning per session: the vanilla fallback looks normal in play, so console.txt must say so.
local warnedCustomFailure = false

-- First free wins. Returns the location, nil if all are occupied, or false + error on a throw.
local function attachFirstFree(zombie, item, locations)
    for _, location in ipairs(locations or {}) do
        -- An unregistered location THROWS in the getter too (AttachedItems.java:65), not a nil.
        local okGet, occupied = pcall(function() return zombie:getAttachedItem(location) end)
        if not okGet then return false, occupied end
        if not occupied then
            local okSet, err = pcall(function() zombie:setAttachedItem(location, item) end)
            if not okSet then return false, err end
            -- Broadcasts the LIVE attach; the corpse handoff itself needs no packet of ours.
            if isServer() then
                sendAttachedItem(zombie, location, item)
            end
            return location
        end
    end
    return nil
end

-- INSTANCE + fractional offsets, matching OnBreak.lua's own drop call (arrow-recovery.md).
local function dropAtFeet(zombie, item)
    local square = zombie:getSquare()
    if not square then return nil end
    square:AddWorldInventoryItem(item, ZombRand(100) / 100, ZombRand(100) / 100, 0.0)
    return "dropped on the ground"
end

-- Lodges the arrow where the hit reaction says (2026-10-07-arrow-lodging-by-body-part-plan.md).
local function lodgeArrow(zombie, arrow, bodyPart)
    if not (zombie and zombie.setAttachedItem and zombie.getAttachedItem) then return nil end
    local item = instanceItem(arrow.item)
    if not item then
        if DEBUG then
            print("[RadArchery] lodge: instanceItem returned nil for " .. tostring(arrow.item))
        end
        return nil
    end

    local bodyPartName = bodyPart and bodyPart.toString and bodyPart:toString()
    -- Fresh: processHit set it before Hit fired this event, SP and server (arrow-recovery.md).
    local okReaction, reaction = pcall(function() return zombie:getHitReaction() end)
    if not okReaction then reaction = nil end
    local category, source = RadArchery.lodgeCategory(reaction, bodyPartName)

    local location, err = nil, nil
    local useVanilla = not RadArchery.lodgeAnchorsReady
    if not useVanilla then
        location, err = attachFirstFree(zombie, item, RadArchery.LodgeLocations[category])
        if location == false then
            -- A throw would abort recovery outright; today's anchors take over for the session.
            RadArchery.lodgeAnchorsReady = false
            useVanilla = true
            if not warnedCustomFailure then
                warnedCustomFailure = true
                print("[RadArchery] lodge: custom anchor failed (" .. tostring(err)
                    .. "); using vanilla anchors")
            end
        end
    end
    if useVanilla then
        local vanilla = RadArchery.LodgeVanillaLocations
        location, err = attachFirstFree(zombie, item, vanilla[bodyPartName] or vanilla.default)
        if location == false then
            print("[RadArchery] lodge: vanilla anchor failed (" .. tostring(err) .. ")")
            location = nil
        end
    end

    if DEBUG then
        print(("[RadArchery] lodge: %s category=%s source=%s reaction=%s at %s"):format(
            arrow.item, category, source, tostring(reaction), tostring(location)))
    end
    if location then
        return "attached:" .. location
    end

    -- All candidates occupied -- drop rather than clobber, as OnBreak.lua does in this spot.
    return dropAtFeet(zombie, item)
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

    -- A detonating arrow ALWAYS breaks: no roll, no ZombRand, then the bang at the zombie.
    if RadArchery.arrowDetonates(arrow) then
        local where = arrow.broken and lodgeArrow(zombie, { item = arrow.broken }, bodyPart)
        local bang = RadArchery.detonateFirecracker(wielder, zombie:getSquare())
        if DEBUG then
            print(("[RadArchery] bow hit: %s lodged %s %s, firecracker %s"):format(arrow.item,
                tostring(arrow.broken), where or "nowhere", bang))
        end
        return
    end

    -- A bang round (the primer) leaves nothing: no lodge, no roll, no drop -- only the noise.
    if RadArchery.ammoBangs(arrow) then
        local bang = RadArchery.bangPrimer(wielder, zombie:getSquare())
        if DEBUG then
            print(("[RadArchery] bow hit: %s banged, %s"):format(arrow.item, bang))
        end
        return
    end

    -- A ground-only round (the marble) is never lodged: kept or lost, then dropped at the feet.
    if RadArchery.ammoGroundOnly(arrow) then
        if RadArchery.groundOnlyKept(arrow, ZombRand(100)) then
            local item = instanceItem(arrow.item)
            local where = item and dropAtFeet(zombie, item)
            if DEBUG then
                print("[RadArchery] bow hit: " .. arrow.item .. " kept, "
                    .. (where or "lost -- no instance or no square"))
            end
        elseif DEBUG then
            print("[RadArchery] bow hit: " .. arrow.item .. " lost (ground-only, no twin)")
        end
        return
    end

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
