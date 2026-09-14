-- THE RELOAD-BUTTON DOOR: pressing 'R'/RB while a bow's nock or un-nock is running. Vanilla's
-- second press treats it as "cancel and rack", which force-completes doing nothing on an empty
-- chamberless bow -- so spamming R silently kills the nock. arrow-nocking.md.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
require "RadArcheryHookGuard"

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

-- Puts back what checkReloading just stomped (IsoPlayer.java:3531), for the bow's own clip.
local function reassertBowAnim(player, gun)
    local anim = RadArchery.BowReloadAnim[gun:getType()]
    if anim then
        player:setVariable("WeaponReloadType", anim)
    end
end

-- Idempotent by stored reference, never a boolean guard: /reloadalllua re-adds vanilla's.
local function installReloadHook()
    if RadArchery._reloadHook then
        Events.OnPressReloadButton.Remove(RadArchery._reloadHook)
        RadArchery._reloadHook = nil
    end

    local vanilla = ISReloadWeaponAction and ISReloadWeaponAction.OnPressReloadButton
    if not vanilla then
        -- Install NOTHING rather than half of it -- 'R' would still cancel a nock either way.
        print("[RadArchery] reload hook NOT installed: ISReloadWeaponAction.OnPressReloadButton "
            .. "was not found, so vanilla's listener could not be removed. Spamming 'R'/RB while "
            .. "nocking a bow will still cancel it. A game patch probably renamed that function.")
        RadArchery.recordHookStatus("OnPressReloadButton",
            "NOT installed: ISReloadWeaponAction.OnPressReloadButton was not found.")
        return
    end

    Events.OnPressReloadButton.Remove(vanilla)

    RadArchery._reloadHook = function(player, gun)
        if not isBow(gun) then
            return vanilla(player, gun)
        end

        -- Un-nocking sets isUnloading, never isLoading -- both must be swallowed the same way.
        local loading = player:getVariableBoolean("isLoading")
        local unloading = player:getVariableBoolean("isUnloading")
        if not (loading or unloading) then
            return vanilla(player, gun)
        end

        reassertBowAnim(player, gun)
    end

    Events.OnPressReloadButton.Add(RadArchery._reloadHook)
    RadArchery.recordHookStatus("OnPressReloadButton", "installed.")
end

installReloadHook()
