-- Arrow selection: the reload radial, the tap-R quick reload, and the inventory context menu.
--
-- Vanilla's reload UI assumes one weapon has one ammo type, and reads it straight off the weapon
-- everywhere: the radial's load slice (ISFirearmRadialMenu.lua:136), the reload action
-- (ISReloadWeaponAction.lua:123) and the quick reload (:362). A bow has six arrows, so all three
-- entry points are redirected here to a chosen item key.
--
-- Non-bows are handed back to vanilla untouched in every wrapper. Nothing in this file may
-- change how a firearm reloads.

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

-- Arrows the character is carrying, best first. Ordered by RadArchery.BowArrowPreference rather
-- than by count so the radial's slice order never jitters as arrows are spent.
-- getItemCountRecurse searches bags too, so an arrow in a backpack is offered; nock() is what
-- brings it to hand.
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

-- What a bare tap of R should nock: the arrow the player last chose, if they still have any,
-- otherwise the best they are carrying.
--
-- RadArchery.BowArrowPreference used to BE the rule -- the bow picked and the player had no say.
-- Since 2026-08-13 it is only the fallback for a player who has not stated a choice. The stated
-- choice is RadArchery_loadedArrow, read here while the bow is empty, which is the second of the
-- two readings that key carries (see RadArchery.loadedArrow).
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

-- Bring the arrow to the main inventory (it may be in a bag) and queue the nock. Mirrors what
-- CLoadRounds:invoke does for a firearm (ISFirearmRadialMenu.lua:152-161), except the item key
-- is the player's choice instead of the weapon's AmmoType.
function RadArcherySelect.nock(character, bow, itemKey)
    if not (character and bow and itemKey) then return end
    if bow:getCurrentAmmoCount() >= bow:getMaxAmmo() then return end
    local moved = ISInventoryPaneContextMenu.transferBullets(
        character, itemKey, bow:getCurrentAmmoCount(), bow:getMaxAmmo())
    if moved == 0 then return end
    ISTimedActionQueue.add(RadArcheryNockAction:new(character, bow, itemKey))
end

-- Delegates rather than queueing the action itself, because the radial slice is no longer the
-- only door: the rack button ('x') reaches the same un-nock through RadArcheryRack.lua. Both go
-- through RadArchery.unnock so the two can never drift apart.
function RadArcherySelect.unnock(character, bow)
    RadArchery.unnock(character, bow)
end

-- ---------------------------------------------------------------------------
-- Hold R: one slice per arrow type carried, plus un-nock.
--
-- The menu is rebuilt from scratch for a bow rather than filtered, because vanilla's command
-- classes (CLoadRounds at :75, CUnloadRounds at :127) are file-locals -- there is nothing to
-- subclass and no way to reach them. Firearms fall through to the original untouched.
-- ---------------------------------------------------------------------------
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

    -- A radial with no slices renders as an empty ring rather than nothing at all, which is what
    -- vanilla does for a weapon with no available action (:270).
    if #menu.slices == 0 then
        menu:addSlice(nil, nil, nil)
    end
end

-- ---------------------------------------------------------------------------
-- Tap R, and the gamepad reload button, which routes through the same function (:365).
-- ---------------------------------------------------------------------------
local original_BeginAutomaticReload = ISReloadWeaponAction.BeginAutomaticReload

ISReloadWeaponAction.BeginAutomaticReload = function(playerObj, gun)
    if not isBow(gun) then
        return original_BeginAutomaticReload(playerObj, gun)
    end
    if gun:getCurrentAmmoCount() >= gun:getMaxAmmo() then return end
    local itemKey = RadArcherySelect.autoPick(playerObj, gun)
    if itemKey then
        RadArcherySelect.nock(playerObj, gun, itemKey)
    end
end

-- ---------------------------------------------------------------------------
-- Right-click an arrow: "Nock in <bow>".
--
-- Deliberately requires the bow to be in the primary hand. "Whatever bow you have equipped" is
-- the requested behaviour, and it keeps the option off the menu when it would do nothing.
-- ---------------------------------------------------------------------------
local function onFillInventoryObjectContextMenu(playerNum, context, items)
    local character = getSpecificPlayer(playerNum)
    if not character then return end

    local bow = character:getPrimaryHandItem()
    if not isBow(bow) then return end
    if bow:getCurrentAmmoCount() >= bow:getMaxAmmo() then return end

    -- `items` is mixed: an InventoryItem for a single selection, or a table carrying .items for
    -- a stack. Both forms appear in the same list.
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
