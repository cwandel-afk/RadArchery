-- The slingshot hangs only in the hip holsters: vanilla's HolsterSmall would also admit the
-- shoulder and ankle slots, so the item carries its own type and only these two slots accept it.

require "RadArcheryRegistry"
require "Hotbar/ISHotbarAttachDefinition"

-- Adds a key to vanilla's slot tables rather than replacing them; idempotent on /reloadlua.
local function admitSlingshot()
    local slotType = RadArchery.SlingshotAttachmentType
    for i = 1, #ISHotbarAttachDefinition do
        local def = ISHotbarAttachDefinition[i]
        local location = def and RadArchery.SlingshotHolsterSlots[def.type]
        if location and def.attachments then
            def.attachments[slotType] = location
        end
    end
end

admitSlingshot()
