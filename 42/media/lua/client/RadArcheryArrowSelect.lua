-- Arrow selection: the reload radial, the tap-R quick reload, and the inventory context menu.
-- Vanilla reads one ammo type off the weapon at all three, so all three are redirected to a
-- chosen item key. Non-bows are handed straight back untouched. See arrow-nocking.md.

require "ISUI/ISFirearmRadialMenu"
require "TimedActions/ISReloadWeaponAction"
require "TimedActions/RadArcheryNockAction"
require "TimedActions/RadArcheryUnnockAction"
require "RadArcheryRack"
require "RadArcheryRegistry"

RadArcherySelect = RadArcherySelect or {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function displayName(itemKey)
    local script = getScriptManager():FindItem(itemKey)
    return script and script:getDisplayName() or itemKey
end

-- Ordered by preference, not by count, so the slice order never jitters as arrows are spent.
function RadArcherySelect.carried(character)
    local out = {}
    local inv = character and character:getInventory()
    if not inv then return out end
    for _, key in ipairs(RadArchery.BowArrowPreference) do
        local entry = RadArchery.BowArrows[key]
        if entry then
            local n = inv:getItemCountRecurse(entry.item)
            if n > 0 then
                out[#out + 1] = { entry = entry, count = n }
            end
        end
    end
    return out
end

-- What a bare tap of R nocks: the last choice if still carried, else the best (arrow-nocking.md).
function RadArcherySelect.autoPick(character, bow)
    local carried = RadArcherySelect.carried(character)
    if #carried == 0 then return nil end

    local md = bow.getModData and bow:getModData()
    local sticky = md and md.RadArchery_loadedArrow
    if type(sticky) == "string" then
        for _, row in ipairs(carried) do
            if row.entry.item == sticky then return sticky end
        end
    end

    return carried[1].entry.item
end

-- Mirrors CLoadRounds:invoke, except the item key is the player's choice, not the AmmoType.
function RadArcherySelect.nock(character, bow, itemKey)
    if not (character and bow and itemKey) then return end
    if bow:getCurrentAmmoCount() >= bow:getMaxAmmo() then return end
    local moved = ISInventoryPaneContextMenu.transferBullets(
        character, itemKey, bow:getCurrentAmmoCount(), bow:getMaxAmmo())
    if moved == 0 then return end
    ISTimedActionQueue.add(RadArcheryNockAction:new(character, bow, itemKey))
end

-- Delegates, because the rack key reaches the same un-nock -- neither door may drift.
function RadArcherySelect.unnock(character, bow)
    RadArchery.unnock(character, bow)
end

-- Hold R: a slice per arrow carried, plus un-nock. Rebuilt -- vanilla's classes are file-locals.
local original_fillMenu = ISFirearmRadialMenu.fillMenu

function ISFirearmRadialMenu:fillMenu()
    local weapon = self:getWeapon()
    if not isBow(weapon) then
        return original_fillMenu(self)
    end

    local menu = getPlayerRadialMenu(self.playerNum)
    menu:clear()

    local character = self.character

    if weapon:getCurrentAmmoCount() < weapon:getMaxAmmo() then
        for _, row in ipairs(RadArcherySelect.carried(character)) do
            local itemKey = row.entry.item
            local text = getText("IGUI_RadArchery_Nock", displayName(itemKey))
                         .. "\n" .. tostring(row.count)
            menu:addSlice(text, getTexture("media/ui/FirearmRadial_BulletsIntoFirearm.png"),
                function() RadArcherySelect.nock(character, weapon, itemKey) end)
        end
    end

    if weapon:getCurrentAmmoCount() > 0 then
        local arrow = RadArchery.loadedArrow(weapon)
        local text = getText("IGUI_RadArchery_Unnock", displayName(arrow.item))
        menu:addSlice(text, getTexture("media/ui/FirearmRadial_BulletsFromFirearm.png"),
            function() RadArcherySelect.unnock(character, weapon) end)
    end

    -- An empty ring is what vanilla renders for a weapon with no available action.
    if #menu.slices == 0 then
        menu:addSlice(nil, nil, nil)
    end
end

-- Tap R, and the gamepad reload button, which routes through the same function.
local originalBeginAutomaticReload

local function radArcheryBeginAutomaticReload(playerObj, gun)
    if not isBow(gun) then
        return originalBeginAutomaticReload(playerObj, gun)
    end
    if gun:getCurrentAmmoCount() >= gun:getMaxAmmo() then return end
    local itemKey = RadArcherySelect.autoPick(playerObj, gun)
    if itemKey then
        RadArcherySelect.nock(playerObj, gun, itemKey)
    end
end

-- A plain field is not dispatched like a derive()d method (gunworks-reload-conflict): last wins.
local function installBeginAutomaticReload()
    local current = ISReloadWeaponAction.BeginAutomaticReload
    -- Identity, not a boolean sentinel: a mod re-clobbering between firings is caught too.
    if current == radArcheryBeginAutomaticReload then return end
    originalBeginAutomaticReload = current
    ISReloadWeaponAction.BeginAutomaticReload = radArcheryBeginAutomaticReload
end

installBeginAutomaticReload()
-- OnGameStart: every mod's parse-time overwrite has already landed by then (IngameState.java:763).
Events.OnGameStart.Add(installBeginAutomaticReload)

-- Right-click an arrow: "Nock in <bow>". Requires the bow in the PRIMARY hand, deliberately.
local function onFillInventoryObjectContextMenu(playerNum, context, items)
    local character = getSpecificPlayer(playerNum)
    if not character then return end

    local bow = character:getPrimaryHandItem()
    if not isBow(bow) then return end
    if bow:getCurrentAmmoCount() >= bow:getMaxAmmo() then return end

    -- `items` is mixed: an InventoryItem for one, or a table carrying .items for a stack.
    local seen = {}
    for _, selected in ipairs(items) do
        local item = selected
        if not instanceof(selected, "InventoryItem") then
            item = selected.items and selected.items[1]
        end
        local arrow = item and RadArchery.ArrowByItemKey[item:getFullType()]
        if arrow and not seen[arrow.item] then
            seen[arrow.item] = true
            local itemKey = arrow.item
            context:addOption(getText("IGUI_RadArchery_NockInBow", bow:getName()), nil,
                function() RadArcherySelect.nock(character, bow, itemKey) end)
        end
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryObjectContextMenu)
