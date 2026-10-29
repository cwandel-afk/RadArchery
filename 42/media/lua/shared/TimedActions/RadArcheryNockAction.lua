-- Nock a chosen arrow into a bow. The arrow rides across as a CONSTRUCTOR PARAMETER because a
-- weapon has one AmmoType and it is neither synced nor saved. The lua/shared home, the derive()
-- name and the parameter name all fail SILENTLY in MP only -- see arrow-nocking.md.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
require "RadArcheryFirecracker"
-- Named rather than left to load order: the registry cannot require this back.
require "RadArcheryQuiverStow"

RadArcheryNockAction = ISReloadWeaponAction:derive("RadArcheryNockAction")

-- What LANDS per nock, not what is passed to addXp -- a token award (archery-skill-xp.md).
local NOCK_ARCHERY_XP = 0.25

-- Called only where addXp dispatches; nil Perks means perks.txt failed and XP.lua already said so.
local function awardNockXp(character)
    if not (Perks and Perks.Archery) then return end
    local archery = character:getPerkLevel(Perks.Archery)
    local boostZero = character:getXp():getPerkBoost(Perks.Archery) == 0
    addXp(character, Perks.Archery,
          RadArchery.archeryXpAmount(archery, boostZero, 1, NOCK_ARCHERY_XP))
end

function RadArcheryNockAction:new(character, gun, arrowType)
    local o = ISReloadWeaponAction.new(self, character, gun)
    o.arrowType = arrowType
    return o
end

-- The chosen arrow instead of the bow's AmmoType -- the one substitution that is the whole MP fix.
function RadArcheryNockAction:initVars()
    -- Nock speed is ARCHERY's, not the Reloading perk's, and is KEPT for serverStart's reuse.
    local nockMs = RadArchery.setBowNockSpeed(self.character, self.gun)
    if nockMs == nil then
        -- LOUD on purpose: nothing on screen distinguishes a bow nocking on the wrong perk.
        print("[RadArchery] WARNING: " .. tostring(self.gun and self.gun:getType()) ..
              " is not in RadArchery.BowNockMs -- nocking at the vanilla Reloading speed")
        ISReloadWeaponAction.setReloadSpeed(self.character, false)
    end
    self.nockMs = nockMs

    if not self.arrowType then return end
    -- A bolt, a foreign family or an unknown key is never nocked: refused before self.bullets.
    local row = RadArchery.ammoRowFor(self.gun:getType(), self.arrowType)
    if row == nil then return end

    -- THE authoritative refusal, on every host: no bullets -> start forceStops, serverStart ends.
    if RadArchery.arrowDetonates(row)
            and RadArchery.findIgniter(self.character:getInventory()) == nil then
        return
    end

    local inv = self.character:getInventory()
    local ammoCount = math.min(inv:getItemCountRecurse(self.arrowType),
                               self.gun:getMaxAmmo() - self.gun:getCurrentAmmoCount())
    if ammoCount <= 0 then return end

    local bullets = inv:getSomeType(self.arrowType, ammoCount)
    if bullets and not bullets:isEmpty() then
        self.bullets = bullets
        self.ammoCount = ammoCount
    end
end

-- Records WHICH arrow is in the bow, BEFORE delegating -- vanilla's loadAmmo is what syncs it.
function RadArcheryNockAction:loadAmmo()
    if self.arrowType then
        self.gun:getModData().RadArchery_loadedArrow = self.arrowType
    end
    ISReloadWeaponAction.loadAmmo(self)
end

-- WATCHDOG: a clip that never plays means loadFinished never arrives, and nothing else bounds it.
function RadArcheryNockAction:update()
    ISReloadWeaponAction.update(self)
    if self._radArcheryWatchdogStart
            and self.character:getVariableBoolean("isLoading")
            and RadArchery.nockWatchdogExpired(self._radArcheryWatchdogStart, self.nockMs) then
        print("[RadArchery] WARNING: nock watchdog fired for "
            .. tostring(self.gun and self.gun:getType())
            .. " -- loadFinished never arrived within "
            .. tostring((self.nockMs or 1000) + RadArchery.NockWatchdogMarginMs)
            .. " ms, aborting the reload instead of leaving the character stuck in it")
        self._radArcheryWatchdogStart = nil
        self:forceStop()
    end
end

-- Bows keep WeaponReloadType = handgun; only the anim variable is redirected, to LoadBow.xml.
function RadArcheryNockAction:start()
    ISReloadWeaponAction.start(self)
    self._radArcheryWatchdogStart = getTimestampMs()
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end

-- loadFinished COPIED, not delegated: vanilla awards RELOADING there (archery-skill-xp.md).
function RadArcheryNockAction:animEvent(event, parameter)
    if event ~= 'loadFinished' then
        ISReloadWeaponAction.animEvent(self, event, parameter)
        return
    end

    -- STOPS THE NOCK CLIP PLAYING TWICE ON A SERVER: an MP client never clears isLoading itself.
    if isClient() then
        self.character:clearVariable("isLoading")
        return
    end

    -- Vanilla's own guard: single-player and the server load the ammo, an MP client never does.
    self:loadAmmo()
    -- A marble load pays nothing in either mode (user, 2026-10-23); only a bow pays the token.
    if RadArchery.Slingshots[self.gun:getType()] == nil then awardNockXp(self.character) end
end

-- Completes on the CLIP, and NOT through getReloadTime, which would divide a real duration.
function RadArcheryNockAction:serverStart()
    self:initVars()
    if isServer() then
        self:ejectSpentRounds()
        if not self.bullets then
            self.netAction:forceComplete()
        end
    end
    -- Unreachable while bow-reload-audit.py passes; vanilla's figure is right for an unlisted bow.
    emulateAnimEvent(self.netAction, self.nockMs or 1000, "loadFinished", nil)
end

    -- Unreachable while bow-reload-audit.py passes; vanilla's figure suits an unlisted bow.
function RadArcheryNockAction:complete()
    return true
end
