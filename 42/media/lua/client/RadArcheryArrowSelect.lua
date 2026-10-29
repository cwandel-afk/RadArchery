-- Arrow selection: the reload radial, the tap-R quick reload, and the inventory context menu.
-- Vanilla reads one ammo type off the weapon at all three, so all three are redirected to a
-- chosen item key. Non-bows are handed straight back untouched. See arrow-nocking.md.

require "ISUI/ISFirearmRadialMenu"
require "TimedActions/ISReloadWeaponAction"
require "TimedActions/RadArcheryNockAction"
require "TimedActions/RadArcheryUnnockAction"
require "RadArcheryRack"
require "RadArcheryRegistry"
require "RadArcheryVehicle"
require "RadArcheryHookGuard"
require "RadArcheryFirecracker"
require "RadArcheryCrossbowSelect"

RadArchery.Select = RadArchery.Select or {}

local function isBow(item)
    return RadArchery.isBowLike(item)
end

local function displayName(itemKey)
    local script = getScriptManager():FindItem(itemKey)
    return script and script:getDisplayName() or itemKey
end

-- By preference, not count, so slices never jitter; a slingshot is offered only its marbles.
function RadArchery.Select.carried(character, weapon)
    local out = {}
    local inv = character and character:getInventory()
    if not inv then return out end
    local preference, rows = RadArchery.BowArrowPreference, RadArchery.BowArrows
    if RadArchery.isSlingshot(weapon) then
        preference, rows = RadArchery.SlingshotAmmoPreference, RadArchery.SlingshotAmmo
    end
    -- blocked: a detonating arrow with no igniter carried. Asked at most once per call.
    local lit
    for _, key in ipairs(preference) do
        local entry = rows[key]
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

-- What a bare tap of R nocks: the last choice if still carried, else the best (arrow-nocking.md).
function RadArchery.Select.autoPick(character, bow)
    local carried = RadArchery.Select.carried(character, bow)
    if #carried == 0 then return nil end

    local md = bow.getModData and bow:getModData()
    local sticky = md and md.RadArchery_loadedArrow
    if type(sticky) == "string" then
        for _, row in ipairs(carried) do
            if row.entry.item == sticky and not row.blocked then return sticky end
        end
    end

    -- Never a blocked row: nock would refuse it, and a bare tap of R would loop on the refusal.
    for _, row in ipairs(carried) do
        if not row.blocked then return row.entry.item end
    end
    return nil
end

-- Mirrors CLoadRounds:invoke, except the item key is the player's choice, not the AmmoType.
function RadArchery.Select.nock(character, bow, itemKey)
    if not (character and bow and itemKey) then return end
    -- The SOLE door to RadArcheryNockAction: seated, its clip has no node and isLoading sticks.
    if RadArchery.inVehicle(character) then
        HaloTextHelper.addBadText(character, getText("IGUI_RadArchery_NoNockInVehicle"))
        return
    end
    if bow:getCurrentAmmoCount() >= bow:getMaxAmmo() then return end
    -- Refused before the arrow is moved; RadArcheryNockAction:initVars is what holds the line.
    if RadArchery.arrowDetonates(RadArchery.ammoRowFor(bow:getType(), itemKey))
            and not RadArchery.hasIgniter(character) then
        HaloTextHelper.addBadText(character, getText("IGUI_RadArchery_NoIgniter"))
        return
    end
    local moved = ISInventoryPaneContextMenu.transferBullets(
        character, itemKey, bow:getCurrentAmmoCount(), bow:getMaxAmmo())
    if moved == 0 then return end
    ISTimedActionQueue.add(RadArcheryNockAction:new(character, bow, itemKey))
end

-- Delegates, because the rack key reaches the same un-nock -- neither door may drift.
function RadArchery.Select.unnock(character, bow)
    RadArchery.unnock(character, bow)
end

-- Hold R: a slice per arrow carried, plus un-nock. Rebuilt -- vanilla's classes are file-locals.
local function fillMenuBow(callThrough, self)
    local weapon = self:getWeapon()
    -- The crossbow has its own ring; one hook per field, never a second one (RadArcheryHookGuard).
    if RadArchery.isCrossbow(weapon) then
        return RadArchery.CrossbowSelect.fillMenu(self)
    end
    if not isBow(weapon) then
        return callThrough(self)
    end

    local menu = getPlayerRadialMenu(self.playerNum)
    menu:clear()

    local character = self.character

    -- Offer nothing seated rather than a slice RadArchery.Select.nock would only refuse.
    local inVehicle = RadArchery.inVehicle(character)

    if not inVehicle and weapon:getCurrentAmmoCount() < weapon:getMaxAmmo() then
        for _, row in ipairs(RadArchery.Select.carried(character, weapon)) do
            if not row.blocked then
                local itemKey = row.entry.item
                local text = getText(RadArchery.verbKey(weapon:getType(), "nock"), displayName(itemKey))
                             .. "\n" .. tostring(row.count)
                menu:addSlice(text, getTexture("media/ui/FirearmRadial_BulletsIntoFirearm.png"),
                    function() RadArchery.Select.nock(character, weapon, itemKey) end)
            end
        end
    end

    if weapon:getCurrentAmmoCount() > 0 then
        local arrow = RadArchery.loadedArrow(weapon)
        local text = getText(RadArchery.verbKey(weapon:getType(), "unnock"), displayName(arrow.item))
        menu:addSlice(text, getTexture("media/ui/FirearmRadial_BulletsFromFirearm.png"),
            function() RadArchery.Select.unnock(character, weapon) end)
    end

    -- An empty ring is what vanilla renders for a weapon with no available action.
    if #menu.slices == 0 then
        menu:addSlice(nil, nil, nil)
    end
end

RadArchery.installTableHook("fillMenu", ISFirearmRadialMenu, "fillMenu", fillMenuBow)

-- Tap R, and the gamepad reload button, which routes through the same function.
local function beginAutomaticReloadBow(callThrough, playerObj, gun)
    -- Never calls through for a crossbow: vanilla would load a bolt into an uncocked one.
    if RadArchery.isCrossbow(gun) then
        return RadArchery.CrossbowSelect.tapReload(playerObj, gun)
    end
    if not isBow(gun) then

        return callThrough(playerObj, gun)
    end
    -- Gamepad RB has no queue gate (unlike keyboard's ISFirearmRadialMenu.checkKey).
    local queue = ISTimedActionQueue.queues[playerObj]
    if queue and #queue.queue > 0 then return end
    if gun:getCurrentAmmoCount() >= gun:getMaxAmmo() then return end
    local itemKey = RadArchery.Select.autoPick(playerObj, gun)
    if itemKey then
        RadArchery.Select.nock(playerObj, gun, itemKey)
    end
end

RadArchery.installTableHook("BeginAutomaticReload", ISReloadWeaponAction,
    "BeginAutomaticReload", beginAutomaticReloadBow)

-- Right-click an arrow: "Nock in <bow>" ("Load in" a slingshot). The PRIMARY hand, deliberately.
local function onFillInventoryObjectContextMenu(playerNum, context, items)
    local character = getSpecificPlayer(playerNum)
    if not character then return end

    local bow = character:getPrimaryHandItem()
    if not isBow(bow) then return end
    if bow:getCurrentAmmoCount() >= bow:getMaxAmmo() then return end
    -- Same reason as the radial: never offer an option RadArchery.Select.nock would refuse.
    if RadArchery.inVehicle(character) then return end

    -- `items` is mixed: an InventoryItem for one, or a table carrying .items for a stack.
    local seen = {}
    for _, selected in ipairs(items) do
        local item = selected
        if not instanceof(selected, "InventoryItem") then
            item = selected.items and selected.items[1]
        end
        local arrow = item and RadArchery.ammoRowFor(bow:getType(), item:getFullType())
        -- Same rule again: no option for a Firecracker Arrow nock would refuse for want of a light.
        if arrow and RadArchery.arrowDetonates(arrow) and not RadArchery.hasIgniter(character) then
            arrow = nil
        end
        if arrow and not seen[arrow.item] then
            seen[arrow.item] = true
            local itemKey = arrow.item
            context:addOption(getText(RadArchery.verbKey(bow:getType(), "nockIn"), bow:getName()), nil,
                function() RadArchery.Select.nock(character, bow, itemKey) end)
        end
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryObjectContextMenu)
