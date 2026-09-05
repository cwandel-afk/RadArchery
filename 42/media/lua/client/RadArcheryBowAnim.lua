-- Sets RadArcheryRangedType to "bow" while a bow is in the primary hand, which is what every bow
-- node in media/AnimSets/player/ is gated on. Data-driven by RadArchery.Bows.
-- See animation-nodes.md; the network registration is in animation-variable-sync.md.

require "RadArcheryRegistry"
require "RadArcheryAnimVars"
require "RadArcheryAnimHealthCheck"

-- Debug: set true to trace variable changes in console.txt; false for release.
local DEBUG = false

-- Referenced, never spelled out, so the setter and the sync list cannot disagree.
local RANGED_VAR = RadArchery.AnimVars.RangedType

-- Per-player cache of the last value written; OnPlayerUpdate runs every tick.
local lastSet = {}

-- "bow" when the player's primary-hand item is one of the mod's bows, else "none".
local function wantedValue(player)
    local item = player and player:getPrimaryHandItem()
    if item and item.getType and RadArchery.Bows[item:getType()]
            and not RadArchery.animClipsUnavailable then
        return "bow"
    end
    return "none"
end

local function sync(player)
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end
    local want = wantedValue(player)
    if lastSet[player] ~= want then
        player:setVariable(RANGED_VAR, want)
        lastSet[player] = want
        if DEBUG then print("[RadArchery] " .. RANGED_VAR .. " -> " .. want) end
    end
end

local function onEquip(player, item)
    sync(player)
end

local function onPlayerUpdate(player)
    sync(player)
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
