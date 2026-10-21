-- Cock-interrupted overhead text behind a Mods tick box; see crossbow.md.
-- Client only: on a server addBadText also sends a packet (HaloTextHelper.java:155-174).

require "PZAPI/ModOptions"
require "RadArcheryRegistry"
require "RadArcheryCrossbow"

-- create() appends every call (ModOptions.lua:247-253); unguarded, /reloadlua adds a 2nd panel.
local function registerOptions()
    if not (PZAPI and PZAPI.ModOptions) then return end
    if PZAPI.ModOptions:getOptions(RadArchery.ModOptionsId) ~= nil then return end
    local text = RadArchery.CrossbowMessageOptionText
    local ids = RadArchery.CrossbowMessageOptions
    local options = PZAPI.ModOptions:create(RadArchery.ModOptionsId, text.title)
    options:addTickBox(ids.cockFailed, text.cockFailed, true, text.cockFailedTip)
end

-- At file scope: the Mods panel is built at main-menu time, from what is registered by then.
registerOptions()

-- Default ON: absent PZAPI, an absent option or a corrupt ini all read as enabled.
function RadArchery.crossbowMessageEnabled(optionId)
    local options = PZAPI and PZAPI.ModOptions and PZAPI.ModOptions:getOptions(RadArchery.ModOptionsId)
    local option = options and options:getOption(optionId)
    if option == nil then return true end
    return option:getValue() ~= false
end

-- Called from the cock action's stop(). The uncocked re-check drops a stale MP walk-cancel.
function RadArchery.onCrossbowCockStopped(character, gun)
    if not (character and gun) then return end
    if not (character.isLocalPlayer and character:isLocalPlayer()) then return end
    if RadArchery.crossbowItemState(gun) ~= "uncocked" then return end
    if not RadArchery.crossbowMessageEnabled(RadArchery.CrossbowMessageOptions.cockFailed) then return end
    HaloTextHelper.addBadText(character, getText(RadArchery.CrossbowCockFailedKey))
end
