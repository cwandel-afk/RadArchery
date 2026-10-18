-- The crossbow's doors: tap R, the hold-R radial and the weapon context menu all reach the cock,
-- load and unload actions here, and never a vanilla load. Courtesy only -- each action's
-- initVars is the authority on every host. Plan: 2026-10-18-crossbow-plan.md.

require "ISUI/ISFirearmRadialMenu"
require "ISUI/ISInventoryPaneContextMenu"
require "TimedActions/RadArcheryCrossbowCockAction"
require "TimedActions/RadArcheryCrossbowLoadAction"
require "TimedActions/RadArcheryCrossbowUnloadAction"
require "RadArcheryRegistry"
require "RadArcheryVehicle"
require "RadArcheryFirecracker"
require "RadArcheryHookGuard"
require "RadArcheryCrossbow"

RadArchery.CrossbowSelect = RadArchery.CrossbowSelect or {}
local Select = RadArchery.CrossbowSelect

local function displayName(itemKey)
    local script = getScriptManager():FindItem(itemKey)
    return script and script:getDisplayName() or itemKey
end

-- Ordered by preference, not by count; blocked = a detonating bolt with no igniter carried.
function Select.carried(character)
    local out = {}
    local inv = character and character:getInventory()
    if not inv then return out end
    local lit
    for _, key in ipairs(RadArchery.CrossbowBoltPreference) do
        local entry = RadArchery.CrossbowBolts[key]
        if entry then
            local n = inv:getItemCountRecurse(entry.item)
            if n > 0 then
                local blocked = false
                if RadArchery.arrowDetonates(entry) then
                    if lit == nil then lit = RadArchery.hasIgniter(character) end
                    blocked = not lit
                end
                out[#out + 1] = { entry = entry, count = n, blocked = blocked }
            end
        end
    end
    return out
end

-- The last bolt loaded if still carried and usable, else the best carried; never a blocked one.
function Select.autoPick(character, gun)
    local carried = Select.carried(character)
    if #carried == 0 then return nil end
    local md = gun.getModData and gun:getModData()
    local sticky = md and md.RadArchery_loadedArrow
    if type(sticky) == "string" then
        for _, row in ipairs(carried) do
            if row.entry.item == sticky and not row.blocked then return sticky end
        end
    end
    for _, row in ipairs(carried) do
        if not row.blocked then return row.entry.item end
    end
    return nil
end

-- Seated, a queued step has no node to finish it and isLoading sticks (arrow-nocking.md).
local function refusedSeated(character)
    if RadArchery.inVehicle(character) then
        HaloTextHelper.addBadText(character, getText("IGUI_RadArchery_NoCrossbowInVehicle"))
        return true
    end
    return false
end

function Select.cock(character, gun)
    if not (character and gun) then return end
    if refusedSeated(character) then return end
    if RadArchery.crossbowItemState(gun) ~= "uncocked" then return end
    ISTimedActionQueue.add(RadArcheryCrossbowCockAction:new(character, gun))
end

-- Mirrors CLoadRounds:invoke with a chosen bolt; refused before the bolt is moved.
function Select.load(character, gun, itemKey)
    if not (character and gun and itemKey) then return end
    if refusedSeated(character) then return end
    if RadArchery.crossbowItemState(gun) ~= "cocked" then return end
    if RadArchery.arrowDetonates(RadArchery.BoltByItemKey[itemKey])
            and not RadArchery.hasIgniter(character) then
        HaloTextHelper.addBadText(character, getText("IGUI_RadArchery_NoIgniter"))
        return
    end
    local moved = ISInventoryPaneContextMenu.transferBullets(
        character, itemKey, gun:getCurrentAmmoCount(), gun:getMaxAmmo())
    if moved == 0 then return end
    ISTimedActionQueue.add(RadArcheryCrossbowLoadAction:new(character, gun, itemKey))
end

-- Delegates, because the rack key reaches the same unload -- neither door may drift.
function Select.unload(character, gun)
    RadArchery.crossbowUnload(character, gun)
end

-- One step of the state machine: loaded -> unload, uncocked -> cock, cocked -> load a bolt.
function Select.step(character, gun)
    local nextStep = RadArchery.crossbowNextStep(RadArchery.crossbowItemState(gun))
    if nextStep == "unload" then return Select.unload(character, gun) end
    if nextStep == "cock" then return Select.cock(character, gun) end
    if nextStep == "load" then

        local itemKey = Select.autoPick(character, gun)
        if itemKey then Select.load(character, gun, itemKey) end
    end
end

-- Tap R / RB. Refuses behind ANY queued action, as keyboard's checkKey does (arrow-nocking.md).
function Select.tapReload(character, gun)
    local queue = ISTimedActionQueue.queues[character]
    if queue and #queue.queue > 0 then return end
    Select.step(character, gun)
end

-- Hold R: Cock, a Load slice per carried bolt, or Unload. Rebuilt -- vanilla's are file-locals.
function Select.fillMenu(frm)
    local weapon = frm:getWeapon()
    local character = frm.character
    local menu = getPlayerRadialMenu(frm.playerNum)
    menu:clear()

    local state = RadArchery.crossbowItemState(weapon)
    -- Offer nothing seated rather than a slice the doors would only refuse.
    local seated = RadArchery.inVehicle(character)
    local into = getTexture("media/ui/FirearmRadial_BulletsIntoFirearm.png")

    if not seated and state == "uncocked" then
        menu:addSlice(getText("IGUI_RadArchery_CrossbowCock"), into,
            function() Select.cock(character, weapon) end)
    elseif not seated and state == "cocked" then
        for _, row in ipairs(Select.carried(character)) do
            if not row.blocked then
                local itemKey = row.entry.item
                local text = getText("IGUI_RadArchery_CrossbowLoad", displayName(itemKey))
                             .. "\n" .. tostring(row.count)
                menu:addSlice(text, into, function() Select.load(character, weapon, itemKey) end)
            end
        end
    elseif not seated and state == "loaded" then
        local bolt = RadArchery.loadedArrow(weapon)
        menu:addSlice(getText("IGUI_RadArchery_CrossbowUnload", displayName(bolt.item)),
            getTexture("media/ui/FirearmRadial_BulletsFromFirearm.png"),
            function() Select.unload(character, weapon) end)
    end

    -- An empty ring is vanilla's no-action render; cocked with nothing to load says why.
    if #menu.slices == 0 then
        if not seated and state == "cocked" then
            menu:addSlice(getText("IGUI_RadArchery_CrossbowNoBolts"), nil, nil)
        else
            menu:addSlice(nil, nil, nil)
        end
    end
end

-- "Insert N bolts": vanilla would queue ITS load straight onto an uncocked crossbow.
local function onLoadBulletsIntoFirearmCrossbow(callThrough, playerObj, weapon)
    if not RadArchery.isCrossbow(weapon) then
        return callThrough(playerObj, weapon)
    end
    -- Equip as vanilla does; Select.step skips tap-R's queue gate, which the equip would trip.
    ISInventoryPaneContextMenu.equipWeapon(weapon, true, false, playerObj:getPlayerNum())
    Select.step(playerObj, weapon)
end

-- "Unload rounds": vanilla returns the AmmoType's item, a Fletched Bolt, whatever is loaded.
local function onUnloadBulletsFromFirearmCrossbow(callThrough, playerObj, weapon)
    if not RadArchery.isCrossbow(weapon) then
        return callThrough(playerObj, weapon)
    end
    ISInventoryPaneContextMenu.equipWeapon(weapon, true, false, playerObj:getPlayerNum())
    Select.unload(playerObj, weapon)
end

local function onCockCrossbow(playerObj, weapon)
    ISInventoryPaneContextMenu.equipWeapon(weapon, true, false, playerObj:getPlayerNum())
    Select.cock(playerObj, weapon)
end

-- Uncocked, vanilla's "Insert 1 bolt" would be a cock in disguise: name the step instead.
local function doBulletMenuCrossbow(callThrough, playerObj, weapon, context)
    if not (RadArchery.isCrossbow(weapon)
            and RadArchery.crossbowItemState(weapon) == "uncocked") then
        return callThrough(playerObj, weapon, context)
    end
    context:addOption(getText("IGUI_RadArchery_CrossbowCock"), playerObj, onCockCrossbow, weapon)
end

RadArchery.installTableHook("doBulletMenu", ISInventoryPaneContextMenu,
    "doBulletMenu", doBulletMenuCrossbow)
RadArchery.installTableHook("onLoadBulletsIntoFirearm", ISInventoryPaneContextMenu,
    "onLoadBulletsIntoFirearm", onLoadBulletsIntoFirearmCrossbow)
RadArchery.installTableHook("onUnloadBulletsFromFirearm", ISInventoryPaneContextMenu,
    "onUnloadBulletsFromFirearm", onUnloadBulletsFromFirearmCrossbow)
