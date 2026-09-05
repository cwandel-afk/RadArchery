-- A BOW THAT IS NOT IN YOUR HAND DOES NOT HOLD AN ARROW -- AND ONE ARRIVING IN IT DOES NOT EITHER.
-- Two doors: a nocked bow leaving the hand, and one arriving still nocked from a past session.
-- lua/shared, mutation gated on the authoritative host. See arrow-nocking.md.

require "RadArcheryRegistry"
-- Not called directly any more, but the door is only as good as its destination being loaded.
require "RadArcheryQuiverStow"
-- Owns the direct un-nock, shared with the prone door. The QUEUED one is a different door.
require "RadArcheryUnnock"

-- The bow each character currently holds. BOUNDED, not a cache (arrow-nocking.md).
local lastBow = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function onEquipPrimary(character, item)
    if character == nil then return end

    local previous = lastBow[character]
    lastBow[character] = isBow(item) and item or nil

    -- The archer's own client is not the side that owns the ammo count; see the header.
    if isClient() then return end

    -- DOOR 1 -- a bow LEAVING the hand.
    if previous ~= nil and previous ~= item and RadArchery.isNocked(previous) then
        RadArchery.unnockNow(character, previous)
    end

    -- DOOR 2 -- a bow ARRIVING already nocked: stale state door 1 cannot reach (arrow-nocking.md).
    if isBow(item) and item ~= previous and RadArchery.isNocked(item) then
        RadArchery.unnockNow(character, item)
    end
end

Events.OnEquipPrimary.Add(onEquipPrimary)
