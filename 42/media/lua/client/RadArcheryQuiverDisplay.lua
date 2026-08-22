-- Shows the arrows in a worn quiver on the character.
--
-- The quiver item itself is never touched. A separate display prop is worn in
-- radarchery:quiverarrows and swapped as the count crosses a bucket boundary, so the
-- container -- which the player may have open -- is never replaced and its contents never
-- move. Same engine-managed-prop pattern as the off-hand nocked arrow.
--
-- LOCAL PLAYER ONLY, and that is not a limitation to work around. OnPlayerUpdate is
-- triggered inside the else-branch of `if (this.updateRemotePlayer())` in IsoPlayer.update;
-- a remote player returns early at :2240 and never reaches the trigger
-- (IsoPlayer.java:2238-2287), so THE EVENT DOES NOT FIRE FOR OTHER PLAYERS' CHARACTERS AT
-- ALL. Remote characters get the prop from the network instead: setWornItem sends
-- SyncClothing (IsoGameCharacter.java:3823-3824) and the server relays it
-- (SyncClothingPacket.java:231). Dropping the isLocalPlayer guard would not help anyone --
-- it would just be a less obvious no-op.
--
-- COMPARE BEFORE WRITING. setWornItem calls resetModelNextFrame (IsoGameCharacter.java:3814)
-- and sends a packet, so an unconditional per-tick write would rebuild the character model
-- and hit the network every frame.

require "RadArcheryRegistry"
require "RadArcheryQuiverStow"

local DEBUG = RadArchery.Debug

-- How many arrows are in this container. Counted by TAG, item by item, rather than taking
-- container:getItems():size() wholesale -- that would look equivalent, since the accept
-- function already restricts this container to arrows, but it is not: ItemContainer.AddItem
-- (:466) and AddItemBlind (:515) do NOT consult isItemAllowed, which is where the accept
-- function actually runs (called from hasRoomFor, :210-213). A debug spawner, admin tool or
-- scripted transfer can place a non-arrow into a quiver regardless of the accept function, and
-- counting by tag means such an item cannot inflate the displayed arrow count. Same seam the
-- accept function uses (RadArchery.ArrowTag, lua/shared/RadArcheryQuiver.lua), so an arrow
-- added later is counted with no change here.
--
-- THE TAG IS AN OBJECT, NOT A STRING. InventoryItem.hasTag has exactly two overloads --
-- hasTag(ItemTag...) and hasTag(ItemTag) (InventoryItem.java:3180,3184) -- neither takes a
-- String. RadArchery.ArrowTag, set in registries.lua to the object ItemTag.register(...)
-- returns, is the only handle to it.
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
    -- The ARITY-0 INSTANCE method, never the static IsoPlayer.isLocalPlayer(x) -- that one
    -- is overloaded at the same arity on (IsoGameCharacter) and (Object), and Kahlua's
    -- dispatch across it has already cost this mod two releases. Comparing against
    -- getPlayer() would be wrong for a different reason: it only ever returns player 0.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local location = RadArchery.QuiverBodyLocation

    local want = nil
    -- RadArchery.wornQuiver, never a local copy of it. This file carried its own identical
    -- one until 2026-08-22; the slot it looks in (base:satchel) is a fact about the ITEM, so
    -- a second copy is a second place to forget when a quiver ships on another slot. The
    -- symptom of a stale copy is a quiver that is worn and visible and simply never shows
    -- its arrows. quiver-audit.py fails if this file defines its own again.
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

    -- The THIRD ARGUMENT (forceDropTooHeavy) is NOT a redundant default -- it must be false.
    -- The arity-2 setWornItem delegates to the arity-3 form with forceDropTooHeavy = true
    -- (IsoGameCharacter.java:3770-3771), which at :3791 fires
    --   forceDropTooHeavy && itemCur != null && this instanceof IsoPlayer
    --       && !this.getInventory().hasRoomFor(this, itemCur)
    -- and on a true reading REMOVES the outgoing prop from the slot and
    -- AddWorldInventoryItems it onto the square under the player. These props are Weight =
    -- 0.0, which sounds safe, but hasRoomFor ends in floatingPointCorrection(capacityWeight)
    -- + weightVal <= effectiveCapacity (ItemContainer.java:267) -- for an overweight player
    -- capacityWeight already exceeds effectiveCapacity, so adding zero still fails. Being
    -- overweight is routine, not an edge case, so an unguarded call would litter the ground
    -- with a stray icon-less "Quiver Arrows" item on every bucket crossing and every clear.
    -- forceDropTooHeavy exists to rehome items the PLAYER owns; these props are never in the
    -- player's inventory at all, so there is nothing legitimate for it to rehome -- decline
    -- the drop outright rather than clean up after it.
    if want == nil then
        player:setWornItem(location, nil, false)
        if DEBUG then print("[RadArchery] quiver bundle cleared") end
        return
    end

    -- instanceItem() can return nil if the item failed to parse. Leave the slot as it is
    -- rather than clearing it: a stale bundle is a cosmetic error, and clearing on a failed
    -- create would make a script typo look like a working empty quiver.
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

-- Removed before adding so a /reloadlua does not leave the old closure registered alongside
-- the new one, swapping the prop twice per tick.
Events.OnPlayerUpdate.Remove(onPlayerUpdate)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
