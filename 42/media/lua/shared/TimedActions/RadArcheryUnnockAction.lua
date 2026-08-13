-- Un-nock the arrow from a bow, giving back the arrow that is ACTUALLY in it.
--
-- Vanilla's ISUnloadBulletsFromFirearm builds the returned item from
-- self.gun:getAmmoType():getItemKey() (:75), inside a block gated `if not isClient()` (:73) --
-- so on a server it runs against the server's copy of the bow, whose AmmoType is permanently
-- the script value. Unloading a nocked hunting arrow handed back a carved one. A downgrade
-- rather than a duplication, but wrong, and it was live.
--
-- The server wrote RadArchery_loadedArrow during the nock, so the server can read it back here.
--
-- Same lua/shared/ requirement as RadArcheryNockAction -- see that file's header for why a
-- client-only timed-action class silently no-ops on a server.

require "TimedActions/ISUnloadBulletsFromFirearm"
require "RadArcheryRegistry"

RadArcheryUnnockAction = ISUnloadBulletsFromFirearm:derive("RadArcheryUnnockAction")

function RadArcheryUnnockAction:new(character, gun)
    return ISUnloadBulletsFromFirearm.new(self, character, gun)
end

-- Redirects the unload CLIP to UnloadBow.xml, which is LoadBow.xml's twin discriminated on
-- isUnloading and played reversed. Absorbs lua/client/RadArcheryBowUnload.lua, exactly as
-- RadArcheryNockAction:start absorbs RadArcheryBowReload.lua.
function RadArcheryUnnockAction:start()
    ISUnloadBulletsFromFirearm.start(self)
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end

-- Only the ammo-returning branch is replaced; every other event is handed straight back to
-- vanilla. The body below is vanilla's (ISUnloadBulletsFromFirearm.lua:60-87) with ONE
-- substitution -- the item key comes from the bow's modData instead of its AmmoType. It has to
-- be copied rather than delegated-and-corrected, because delegating would add the wrong item
-- first and there is no clean way to take it back.
--
-- The `count` logic is kept faithful to vanilla even though every bow has MaxAmmo = 1 and
-- InsertAllBulletsReload = FALSE, so it always resolves to a single pass. Divergence here would
-- be a trap for whoever adds a multi-shot bow.
function RadArcheryUnnockAction:animEvent(event, parameter)
    if event ~= 'playReloadSound' or parameter == 'ejectAmmoStart' then
        return ISUnloadBulletsFromFirearm.animEvent(self, event, parameter)
    end

    -- Guards against looping animation events arriving after the unload has finished. Vanilla
    -- notes the same thing at :60-64, which is why this is not a PlaySound.
    if self.gun:getCurrentAmmoCount() <= 0 then return end

    if self.gun:getEjectAmmoSound() then
        self.character:playSound(self.gun:getEjectAmmoSound())
    end

    local count = 1
    if self.gun:isInsertAllBulletsReload() then
        count = self.gun:getCurrentAmmoCount()
    end

    if not isClient() then
        local arrow = RadArchery.loadedArrow(self.gun)
        local itemKey = arrow and arrow.item or "Base.CarvedArrow"
        while self.gun:getCurrentAmmoCount() > 0 do
            -- instanceItem() then hand AddItem the OBJECT. ItemContainer.AddItem is overloaded
            -- on InventoryItem and String at the same arity, and from Kahlua the string form has
            -- already once added nothing here while returning non-nil -- see CLAUDE.md.
            local newArrow = instanceItem(itemKey)
            self.character:getInventory():AddItem(newArrow)
            self.gun:setCurrentAmmoCount(self.gun:getCurrentAmmoCount() - 1)
            sendAddItemToContainer(self.character:getInventory(), newArrow)
            syncHandWeaponFields(self.character, self.gun)
            count = count - 1
            if count == 0 then break end
        end
    end

    self.unloadFinished = false
end
