-- Where an arrow coming back out of a bow goes: worn quiver first, main inventory as fallback.
-- Three doors must agree here; the arity, the count-not-return-value add and the lua/shared home
-- are all load-bearing. See quiver.md.

require "RadArcheryRegistry"

-- One definition, because base:satchel is a fact about the item, not this file (quiver.md).
function RadArchery.wornQuiver(character)
    if character == nil or character.getWornItem == nil then return nil end
    local item = character:getWornItem(ItemBodyLocation.SATCHEL)
    if item == nil then return nil end
    if RadArchery.Quivers[item:getType()] == nil then return nil end
    return item
end

-- Owns the add AND its multiplayer sync together -- splitting them desyncs the two hosts.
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
        -- Both weights are the same on purpose: the third is weightAddedToFloor (quiver.md).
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
