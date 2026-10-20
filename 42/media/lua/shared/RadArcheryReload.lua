-- THE RELOAD-BUTTON DOOR: pressing 'R'/RB while a bow's nock or un-nock is running. Vanilla's
-- second press is "cancel and rack", which silently kills the nock -- and a sibling mod's own
-- listener still runs it behind us, which is why the swallow arms a tail. arrow-nocking.md.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
require "RadArcheryHookGuard"
require "RadArcheryCrossbow"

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

RadArchery._reloadTailPending = RadArchery._reloadTailPending or false

-- Tail: Add()ed mid-dispatch, so Event.trigger's re-read loop bound runs it LAST this press.
local function reloadTail(player, gun)
    if not RadArchery._reloadTailPending then return end
    ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPrev
    reassertBowAnim(player, gun)
    RadArchery._reloadTailPending = false
    Events.OnPressReloadButton.Remove(reloadTail)
end

-- One-shot backstop: restores next tick if the tail above never fired this dispatch.
local function reloadTailFailsafe()
    Events.OnTick.Remove(reloadTailFailsafe)
    if not RadArchery._reloadTailPending then return end
    ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPrev
    RadArchery._reloadTailPending = false
    Events.OnPressReloadButton.Remove(reloadTail)
end

-- Arms the tail once per press -- a second swallow before it fires must not stack a duplicate.
local function armReloadTail(prevDisableReloading)
    if RadArchery._reloadTailPending then return end
    RadArchery._reloadTailPrev = prevDisableReloading
    RadArchery._reloadTailPending = true
    Events.OnPressReloadButton.Add(reloadTail)
    Events.OnTick.Add(reloadTailFailsafe)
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
        -- Crossbow: the bow path's swallow-plus-tail, re-asserting the in-flight step's clip.
        if RadArchery.isCrossbow(gun) then
            local phase = RadArchery.crossbowPhase(player)
            if phase == nil then
                return vanilla(player, gun)
            end
            local prev = ISReloadWeaponAction.disableReloading
            ISReloadWeaponAction.disableReloading = true
            player:setVariable("WeaponReloadType", RadArchery.CrossbowReloadAnim[phase])
            armReloadTail(prev)
            return
        end

        if not isBow(gun) then

            return vanilla(player, gun)
        end

        -- Un-nocking sets isUnloading, never isLoading -- both must be swallowed the same way.
        local loading = player:getVariableBoolean("isLoading")
            or RadArchery.actionQueued(player, RadArchery.NockActionType)
        local unloading = player:getVariableBoolean("isUnloading")
            or RadArchery.actionQueued(player, RadArchery.UnnockActionType)
        if not (loading or unloading) then
            return vanilla(player, gun)
        end

        -- Blocks HB/Marz's fallback (checks disableReloading FIRST); tail restores it, not here.
        local prevDisableReloading = ISReloadWeaponAction.disableReloading
        ISReloadWeaponAction.disableReloading = true
        reassertBowAnim(player, gun)
        armReloadTail(prevDisableReloading)
    end

    Events.OnPressReloadButton.Add(RadArchery._reloadHook)
    RadArchery.recordHookStatus("OnPressReloadButton", "installed.")
end

installReloadHook()
