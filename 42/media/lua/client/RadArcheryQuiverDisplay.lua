-- Shows the arrows in a worn quiver as a swappable display prop, so the container is never
-- replaced. Local player only, and compare before writing -- see quiver.md.

require "RadArcheryRegistry"
require "RadArcheryQuiverStow"

local DEBUG = RadArchery.Debug

-- Counted by TAG: AddItem/AddItemBlind bypass the accept function, and the tag is an object.
local function arrowCount(container)
    local n = 0
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item and item:hasTag(RadArchery.ArrowTag) then n = n + 1 end
    end
    return n
end

local function sync(player)
    -- The arity-0 INSTANCE method -- the static overload is a Kahlua trap (quiver.md).
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local location = RadArchery.QuiverBodyLocation

    local want = nil
    -- RadArchery.wornQuiver, never a local copy of it (quiver.md).
    local quiver = RadArchery.wornQuiver(player)
    if quiver then
        local container = quiver:getItemContainer()
        if container then
            want = RadArchery.quiverProp(arrowCount(container))
        end
    end

    local currentItem = player:getWornItem(location)
    local current = currentItem and currentItem:getType() or nil
    if current == want then return end

    -- forceDropTooHeavy MUST be false: on true it drops the prop for any overweight player.
    if want == nil then
        player:setWornItem(location, nil, false)
        if DEBUG then print("[RadArchery] quiver bundle cleared") end
        return
    end

    -- Leave a stale bundle rather than clear it: clearing on a failed create hides a script typo.
    local prop = instanceItem(want)
    if prop then
        -- See the forceDropTooHeavy comment above -- same reasoning, same false.
        player:setWornItem(location, prop, false)
        if DEBUG then print("[RadArchery] quiver bundle -> " .. want) end
    end
end

local function onPlayerUpdate(player)
    sync(player)
end

-- Removed before adding so a /reloadlua does not leave both closures registered.
Events.OnPlayerUpdate.Remove(onPlayerUpdate)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
