-- Where an arrow coming back OUT of a bow goes: the worn quiver first, the main inventory only
-- as a fallback. Added 2026-08-21; before it, every one of these paths went to the main
-- inventory unconditionally, so un-nocking with a quiver on emptied the quiver over time.
--
-- THERE ARE EXACTLY THREE DOORS AND THEY MUST AGREE. RadArcheryUnnockAction:animEvent (the
-- un-nock action, reached from the radial slice, the 'x' key, and the inventory context menu),
-- ISRackFirearm:removeBullet (the rack backstop under the doors that are NOT re-routed -- see
-- RadArcheryRack.lua's header) and RadArcheryUnequip.lua (taking a nocked bow out of the hand,
-- added 2026-08-21) are the three ways one arrow comes back out of one bow. The first two
-- already carried the same hand-copied `instanceItem` / `AddItem` / `sendAddItemToContainer`
-- block, and this mod's whole failure history is copies that drifted apart quietly. The
-- decision lives here once, which is what let the third door be added without a fourth answer.
--
-- The unequip door is the one that does NOT play a clip: the bow is already out of the hand, so
-- there is nothing to animate and a timed action would fail its own isValid on the first frame.
--
-- lua/shared, and that is load-bearing. Both callers are themselves lua/shared files because
-- the placement happens inside `if not isClient()` -- the SP host and the MP SERVER, the two
-- hosts whose copy of the container is authoritative. A dedicated server loads lua/client with
-- onlyChecksum = true (GameServer.java:1453) and never executes it, so a lua/client home would
-- make this a no-op on every server with nothing in console.txt.
--
-- THE QUIVER HAS TO PASS TWO TESTS, AND THEY ARE DIFFERENT QUESTIONS.
--
--   isItemAllowed  -- "is this the kind of thing that goes in here?" It runs the container's
--   AcceptItemFunction (ItemContainer.java:300-309), which for a quiver is
--   AcceptItemFunction.RadArchery_Quiver in lua/server/RadArcheryQuiver.lua: the
--   radarchery:arrow tag, and nothing else. It does NOT look at weight or count -- read the
--   method, there is no capacity branch anywhere in it -- so on its own it would let un-nocking
--   pile arrows into a quiver forever.
--
--   hasRoomFor -- "does it fit?" The engine's own arithmetic against the item script's
--   `Capacity =` budget. This is the ONLY limit the quiver has since the count cap came out on
--   2026-08-21 (see the accept function's header for why a Lua-side cap cannot hold in MP), so
--   skipping it would leave this path with no limit at all.
--
-- THE THREE-ARGUMENT hasRoomFor IS CHOSEN FOR ITS ARITY, AND THE CHOICE IS NOT COSMETIC.
-- hasRoomFor is overloaded (IsoGameCharacter, InventoryItem) at :210 and (IsoGameCharacter,
-- float) at :233 -- SAME ARITY -- and Kahlua has already picked the wrong same-arity overload
-- in this mod twice (CLAUDE.md). The (chr, float, float) form at :237 is the only
-- three-argument one, so no resolution is required to reach it, and it is exactly what the
-- float overload itself delegates to (:233-235). Do not "tidy" this into two arguments.
--
-- Passing the WEIGHT rather than the ITEM also avoids the InventoryItem overload's branch at
-- :216-224, which decides a worn container's room from the WEARER's total carry weight when
-- the item is not already in their inventory -- and a freshly instanceItem'd arrow never is.
-- That branch would stop an over-encumbered archer from ever stowing to the quiver, which is
-- routine in this game rather than an edge case, and is the behaviour the feature replaced.
-- The three-argument form asks only whether the QUIVER has room, which is the question here.
--
-- A NOCK FOLLOWED BY AN UN-NOCK ALWAYS FITS, by construction: nocking takes the arrow out of
-- the quiver first, so the weight test on the way back is being asked to fit one arrow into
-- the space that same arrow just vacated. The fallback below is therefore not reachable by
-- ordinary play with a legitimately full quiver -- it is there for a quiver overfilled by some
-- other route (an MP drag bypasses every check; see the accept function) and for the far more
-- common case of no quiver being worn at all.
--
-- THE ADD IS CONFIRMED BY COUNTING, never by AddItem's return value. ItemContainer.AddItem is
-- overloaded on InventoryItem and String at the same arity, and Kahlua has already once picked
-- the string form in this mod, adding nothing while returning non-nil (CLAUDE.md). Trusting the
-- return would make the fallback below unreachable and lose the arrow in a container that never
-- received it -- the same discipline lodgeArrow uses in lua/server/RadArcheryRecovery.lua.
--
-- FALLING BACK AFTER A QUIVER ADD THAT DID NOT LAND IS SAFE. AddItem opens with
-- `if (item.container != null) { item.container.Remove(item); }` (:487-489), so handing the same
-- arrow object to the main inventory afterwards removes it from the quiver first. No path
-- leaves one arrow in two containers.

require "RadArcheryRegistry"

-- The quiver the character is wearing, or nil. Matched against RadArchery.Quivers rather than a
-- hardcoded id, so a second quiver type is picked up here for free.
--
-- base:satchel is the slot, which is a fact about the ITEM and not about this file:
-- LeatherQuiver.txt declares `BodyLocation = base:satchel`. tools/quiver-audit.py fails if a
-- quiver is ever added on a different slot without this lookup being widened, because the
-- failure would otherwise be a quiver that is worn, visible, and simply never stowed into.
function RadArchery.wornQuiver(character)
    if character == nil or character.getWornItem == nil then return nil end
    local item = character:getWornItem(ItemBodyLocation.SATCHEL)
    if item == nil then return nil end
    if RadArchery.Quivers[item:getType()] == nil then return nil end
    return item
end

-- Create itemKey and put it where it belongs. Returns the ItemContainer the arrow landed in, or
-- nil if the item could not be created at all.
--
-- CALLERS MUST NOT ADD THE ITEM THEMSELVES. This owns the add AND the multiplayer sync for
-- whichever container won -- they are one decision, and splitting them is how an arrow ends up
-- in the server's quiver and the client's main inventory.
--
-- sendAddItemToContainer is a no-op unless GameServer.server (LuaManager.java:10265-10268), so
-- the single-player path pays nothing for it. On the server it routes through
-- GameServer.sendAddItemToContainer (:2526-2528), whose first branch is
-- `container.getCharacter() instanceof IsoPlayer` -- and a worn quiver's inner container answers
-- that, because getCharacter() walks containingItem -> getContainer() -> getCharacter()
-- (ItemContainer.java:3298-3303) and a worn item IS in the wearer's inventory (setWornItem's own
-- drop branch calls getInventory().Remove on it, IsoGameCharacter.java:3791-3801). The packet
-- addresses the nested container as ContainerID.InventoryContainer, keyed on the quiver item's
-- id and resolved on the client with getItemWithIDRecursiv (ContainerID.java:150-157, :373-377).
function RadArchery.stowArrow(character, itemKey)
    local arrow = instanceItem(itemKey)
    if arrow == nil then
        if RadArchery.Debug then
            print("[RadArchery] stow: instanceItem returned nil for " .. tostring(itemKey))
        end
        return nil
    end

    local quiver = RadArchery.wornQuiver(character)
    local container = quiver and quiver:getItemContainer()
    if container and container:isItemAllowed(arrow) then
        -- Both weight arguments are the same on purpose: the third is weightAddedToFloor, which
        -- only reaches a branch requiring a world item on a square (:249-258), and a worn quiver
        -- has none. This is what hasRoomFor(chr, float) would itself have passed on.
        local weight = arrow:getUnequippedWeight()
        if container:hasRoomFor(character, weight, weight) then
            local before = container:getItems():size()
            container:AddItem(arrow)
            if container:getItems():size() > before then
                sendAddItemToContainer(container, arrow)
                if RadArchery.Debug then
                    print("[RadArchery] stow: " .. tostring(itemKey) .. " -> " .. quiver:getType())
                end
                return container
            end
            if RadArchery.Debug then
                print("[RadArchery] stow: quiver add did not land, falling back to the inventory")
            end
        elseif RadArchery.Debug then
            print("[RadArchery] stow: quiver has no room by weight, falling back to the inventory")
        end
    end

    -- No quiver, a full one, or an add that did not land. The arrow still comes back.
    local inventory = character:getInventory()
    inventory:AddItem(arrow)
    sendAddItemToContainer(inventory, arrow)
    if RadArchery.Debug then
        print("[RadArchery] stow: " .. tostring(itemKey) .. " -> main inventory")
    end
    return inventory
end
