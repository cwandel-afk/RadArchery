-- Bow animation redirect.
--
-- Some bow animations cannot be selected by the item script alone; the player animation graph
-- picks a node by matching anim-variable conditions. This handler sets a mod anim variable,
-- RadArcheryRangedType, to "bow" while a bow is in the primary hand and "none" otherwise. Every
-- bow node in media/AnimSets/player/ -- idle, walk, run, sprint, the four sneak states, both strafe
-- nodes, aim, and fire -- is gated on RadArcheryRangedType == bow, so bows (and only bows) get the
-- bow clip set. Parallel to RadArcheryBowReload.lua (nock).
--
-- Data-driven by RadArchery.Bows in RadArcheryRegistry.lua; adding a bow there needs no change here.

require "RadArcheryRegistry"

-- Debug: set true to trace variable changes in console.txt; false for release.
local DEBUG = false

local RANGED_VAR = "RadArcheryRangedType"

-- Per-player cache of the last value we wrote, so we only call setVariable on an actual change
-- (OnPlayerUpdate runs every tick; a redundant set every tick is wasteful).
local lastSet = {}

-- "bow" when the player's primary-hand item is one of the mod's bows, else "none".
local function wantedValue(player)
    local item = player and player:getPrimaryHandItem()
    if item and item.getType and RadArchery.Bows[item:getType()] then
        return "bow"
    end
    return "none"
end

local function sync(player)
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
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
