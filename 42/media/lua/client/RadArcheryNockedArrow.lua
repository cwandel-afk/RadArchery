-- Nocked arrow in the off-hand: a display-only arrow in the SECONDARY hand so it tracks
-- Bip01_Prop2. This file is the SOLE owner of that slot and of the `Weapon` variable, which it
-- must force back to firearm while the slot is taken. See nocked-arrow-display.md.

require "RadArcheryRegistry"
require "RadArcheryAnimVars"
require "RadArcheryOffHand"
require "RadArcheryProne"
local getTimestampMs = getTimestampMs

-- Debug: set true to trace off-hand swaps in console.txt; false for release.
local DEBUG = false

local FIRING_VAR = "RadArcheryFiring"
local SHOT_VAR   = "RadArcheryBowShot"
local WEAPON_VAR = RadArchery.AnimVars.Weapon
local WEAPON_BOW = "firearm"

-- "OUR display arrow is in the off-hand" -- narrower than RadArcheryRangedType, and a STRING.
local NOCKED_VAR = RadArchery.AnimVars.Nocked

-- When we last WROTE the prone sentinel, per player, in getTimestampMs() milliseconds.
local proneWrittenAt = {}

-- Writes the prone Weapon sentinel. TWO WRITES, neither mergeable (animation-variable-sync.md).
local function proneResync(player)
    local now = getTimestampMs()
    local last = proneWrittenAt[player]

    -- THE HEARTBEAT: reached on elapsed time alone, never on the value having changed.
    if last == nil or now - last >= RadArchery.ProneResyncMs then
        player:setVariable(WEAPON_VAR, RadArchery.ProneWeaponValue)
        proneWrittenAt[player] = now
        if DEBUG then
            print("[RadArchery] prone " .. WEAPON_VAR .. " -> " .. RadArchery.ProneWeaponValue)
        end
        return
    end

    -- THE REPAIR: only ADDS writes, and can never suppress the heartbeat, which already returned.
    if player:getVariableString(WEAPON_VAR) ~= RadArchery.ProneWeaponValue then
        player:setVariable(WEAPON_VAR, RadArchery.ProneWeaponValue)
        proneWrittenAt[player] = now
        if DEBUG then
            print("[RadArchery] prone " .. WEAPON_VAR .. " repaired -> "
                .. RadArchery.ProneWeaponValue)
        end
    end
end

-- Set of display item full types, for "is this ours?" tests.
local isDisplayType = {}

for _, e in pairs(RadArchery.BowArrows) do
    if e.nockedDisplay then
        isDisplayType[e.nockedDisplay] = true
    end
end

-- The slingshot's marble display too, so the leak guards see it as ours (slingshot.md).
for _, e in pairs(RadArchery.SlingshotAmmo) do
    if e.nockedDisplay then
        isDisplayType[e.nockedDisplay] = true
    end
end

local function isBow(item)
    return RadArchery.isBowLike(item)
end

local function isDisplayItem(item)
    return item ~= nil and item.getFullType ~= nil and isDisplayType[item:getFullType()] == true
end

-- Through the shared resolver, never the AmmoType, which no longer identifies anything.
local function wantedDisplayType(weapon)
    local arrow = RadArchery.loadedArrow(weapon)
    return arrow and arrow.nockedDisplay or nil
end

-- True across the release frame. The fire node moves this and BowFireSound's thwip together.
local function isMidRelease(player)
    return player:getVariableString(FIRING_VAR) == "true"
       and player:getVariableString(SHOT_VAR) == "true"
end

local function sync(player)
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary   = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    local ours      = isDisplayItem(secondary)

    local wantType = nil
    if isBow(primary) and primary:getCurrentAmmoCount() > 0 and not isMidRelease(player) then
        wantType = wantedDisplayType(primary)
    end

    -- Four kinds so offHandPlan is pure string logic; a FOREIGN slot is left entirely alone.
    local kind = "foreign"
    if ours then
        kind = "ours"
    elseif secondary == nil then
        kind = "empty"
    elseif secondary == primary then
        kind = "bow"
    end

    local claimable = RadArchery.offHandClaimable(kind)

    -- Lying down: the bow must stop reading as a firearm, so LS's un-gated base poses the archer.
    local prone = isBow(primary) and claimable and RadArchery.isProne(player)

    local plan = RadArchery.offHandPlan(isBow(primary), wantType, kind, prone)

    if plan == "claim" then
        if not ours or secondary:getFullType() ~= wantType then
            local display = instanceItem(wantType)
            if display then
                player:setSecondaryHandItem(display)
                if DEBUG then print("[RadArchery] off-hand arrow -> " .. wantType) end
            end
        end
        -- setSecondaryHandItem ends by recomputing Weapon as "handgun". Compare-then-set.
        if not prone and player:getVariableString(WEAPON_VAR) ~= WEAPON_BOW then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] forced " .. WEAPON_VAR .. " -> " .. WEAPON_BOW) end
        end
    elseif plan == "restore" then
        -- Restores the true grip -- including for a slot emptied by SOMEBODY ELSE (2026-08-25).
        player:setSecondaryHandItem(primary)
        if DEBUG then print("[RadArchery] off-hand -> " .. tostring(primary and primary:getType())
            .. " (was " .. kind .. ")") end
    end

    -- After the branches, so both see the settled off-hand and get the last word on WEAPON_VAR.
    if prone then
        proneResync(player)
    elseif proneWrittenAt[player] ~= nil then
        -- Standing up: the sentinel must be taken back, or all 19 bow nodes fail their own gate.
        proneWrittenAt[player] = nil
        if isBow(primary) and claimable then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] prone ended, " .. WEAPON_VAR .. " -> "
                .. WEAPON_BOW) end
        end
    end

    -- Published last and read back off the character, so it cannot drift from the real slot.
    local nocked = isDisplayItem(player:getSecondaryHandItem()) and "true" or "false"
    if player:getVariableString(NOCKED_VAR) ~= nocked then
        player:setVariable(NOCKED_VAR, nocked)
        if DEBUG then print("[RadArchery] " .. NOCKED_VAR .. " -> " .. nocked) end
    end
end

local function onEquip(player, item)
    sync(player)
end

local function onPlayerUpdate(player)
    sync(player)
end

-- Leak guard: dropHandItems() would strand a display arrow on the ground as a fake pickup.
local function onItemFall(item)
    if not isDisplayItem(item) then return end
    local world = item:getWorldItem()
    if world then
        local square = world:getSquare()
        if square then square:transmitRemoveItemFromSquare(world) end
    end
    if DEBUG then print("[RadArchery] discarded dropped off-hand arrow") end
end

Events.onItemFall.Add(onItemFall)

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
