-- The Archery Handbook's two entry points: the rebindable key and the inventory context menu.
-- Nothing is drawn while the panel is closed, and nothing here is networked -- other players
-- see nothing when this one opens it. lua/client, never run on a server (GameServer.java:1453).

require "RadArcheryHandbookPanel"
require "RadArcheryHandbookData"

-- OnKeyStartPressed fires ONCE on the press edge, down[n] && !lastDown[n] (GameKeyboard.java:80).

-- OnKeyPressed is the RELEASE edge despite its name, and OnKeyKeepPressed is the repeating one.
local function onKeyStartPressed(key)
    if key ~= getCore():getKey(RadArchery.HandbookKeyBindingValue) then return end
    RadArchery.HandbookPanel.toggle()
end

-- Unbound resolves to 0 (Core.java:2855-2861) and the key loop starts at n = 1, so it never fires.
Events.OnKeyStartPressed.Add(onKeyStartPressed)

-- SCOPED to our items: handbookPageForItem returns nil for anything else, so a knife shows none.
local function onFillInventoryObjectContextMenu(playerNum, context, items)
    local pageId

    -- `items` is mixed: an InventoryItem for one, or a table carrying .items for a stack.
    for _, selected in ipairs(items) do
        local item = selected
        if not instanceof(selected, "InventoryItem") then
            item = selected.items and selected.items[1]
        end
        pageId = item and RadArchery.handbookPageForItem(item:getFullType())
        if pageId then break end
    end

    if not pageId then return end

    -- A SEPARATE listener from RadArcheryArrowSelect's; their order is coincidence, not contract.
    context:addOption(getText("IGUI_RadArcheryHandbook_ContextOption"), nil,
        function() RadArchery.HandbookPanel.open(pageId) end)
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryObjectContextMenu)
