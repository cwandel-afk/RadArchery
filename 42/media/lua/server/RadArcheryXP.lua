-- Redirects a bow's Aiming XP (a slingshot's unless on Aiming, a crossbow's while that option is
-- on) into Archery: wraps vanilla's OnWeaponHitXp, awards on OnHitZombie. A slingshot on Aiming
-- gets vanilla's own Aiming award at a fraction instead. Guards, rate, traps: archery-skill-xp.md.

require "RadArcheryRegistry"

-- Looked up at call time, so a /reloadlua of the registry is honoured.
local function countsAsArchery(weapon)
    return RadArchery.weaponUsesArchery(weapon)
end

-- What LANDS per connecting hit below Archery 5, not what is passed to addXp (see the *4).
local ARCHERY_XP_PER_HIT = 0.8

-- addXp is a SILENT NO-OP on an MP client, so this is literally "addXp will dispatch".
local function awardRunsHere()
    return not isClient()
end

-- Not isLocalPlayer() alone -- that is hardcoded false on a server (archery-skill-xp.md).
local function awardableWielder(wielder)
    if not (wielder and wielder.isLocalPlayer) then return false end
    if isServer() then return true end
    return wielder:isLocalPlayer()
end

local function awardArchery(owner, hitCount)
    local archery = owner:getPerkLevel(Perks.Archery)
    local boostZero = owner:getXp():getPerkBoost(Perks.Archery) == 0
    local xp = RadArchery.archeryXpAmount(archery, boostZero, hitCount, ARCHERY_XP_PER_HIT)

    -- To watch this live use HaloTextHelper too: console.txt may not flush until the game exits.
    addXp(owner, Perks.Archery, xp)
end

-- Mirrors XpUpdate.lua:60-68 exactly, key included, so a bow shares the guns' Fav: counter.
local function updateFavouriteWeapon(owner, weapon)
    local modData = owner:getModData()
    local key = "Fav:" .. weapon:getScriptItem():getDisplayName()
    if modData[key] == nil then
        modData[key] = 1
    else
        modData[key] = modData[key] + 1
    end
end

local function install()
    if Perks.Archery == nil then
        print("[RadArchery] XP hook NOT installed: Perks.Archery is nil, so 42/media/perks.txt "
            .. "failed to parse. Bows keep training Aiming.")
        return
    end

    -- Idempotent by stored reference: a boolean guard would leave vanilla's listener beside ours.
    if RadArchery._xpWrapper then
        Events.OnWeaponHitXp.Remove(RadArchery._xpWrapper)
        RadArchery._xpWrapper = nil
    end

    local vanilla = xpUpdate and xpUpdate.onWeaponHitXp

    if vanilla then
        Events.OnWeaponHitXp.Remove(vanilla)
        RadArchery._xpWrapper = function(owner, weapon, hitObject, damage, hitCount)
            if not countsAsArchery(weapon) then
                -- Slingshot on Aiming: vanilla's award at a fraction; nothing else reads hitCount.
                local scale = RadArchery.weaponAimingXpScale(weapon)
                local count = scale and hitCount * scale or hitCount
                return vanilla(owner, weapon, hitObject, damage, count)
            end
            -- No award here: installHitHook owns it. This only suppresses vanilla's Aiming award.
            updateFavouriteWeapon(owner, weapon)
        end
        print("[RadArchery] XP hook installed: bow hits award Archery, Aiming untouched.")
    else
        RadArchery._xpWrapper = function(owner, weapon, hitObject, damage, hitCount)
            if countsAsArchery(weapon) then
                updateFavouriteWeapon(owner, weapon)
            end
        end
        print("[RadArchery] XP hook DEGRADED: xpUpdate.onWeaponHitXp was not found, so "
            .. "vanilla's Aiming award could not be removed. Bows now train BOTH Archery "
            .. "and Aiming, and a slingshot on Aiming earns full Aiming XP. A game patch "
            .. "probably renamed that function.")
    end

    Events.OnWeaponHitXp.Add(RadArchery._xpWrapper)
end

-- On OnHitZombie, because OnWeaponHitXp skips arrows that fail the roll but still damage.
local function installHitHook()
    if Perks.Archery == nil then
        print("[RadArchery] Archery award NOT installed: Perks.Archery is nil, so "
            .. "42/media/perks.txt failed to parse. Bow hits award no Archery XP.")
        return
    end

    -- Remove by stored reference, as in install(), or /reloadlua doubles every award.
    if RadArchery._xpHitHook then
        Events.OnHitZombie.Remove(RadArchery._xpHitHook)
        RadArchery._xpHitHook = nil
    end

    -- Dev-loop insurance: a pre-2026-08-11 listener may still sit on OnWeaponHitCharacter.
    if RadArchery._xpDamageHook then
        Events.OnWeaponHitCharacter.Remove(RadArchery._xpDamageHook)
        RadArchery._xpDamageHook = nil
    end

    -- ARGUMENT ORDER: (zombie, wielder, bodyPart, weapon) -- the ZOMBIE FIRST, and silently so.
    RadArchery._xpHitHook = function(zombie, wielder, bodyPart, weapon)
        if not countsAsArchery(weapon) then return end
        -- Load-bearing in DIFFERENT deployments -- see each definition above.
        if not awardRunsHere() then return end
        if not awardableWielder(wielder) then return end
        -- isDoShove is trustworthy server-side too: PlayerHit.preProcess applies it first.
        if wielder.isDoShove and wielder:isDoShove() then return end
        awardArchery(wielder, 1)
    end

    Events.OnHitZombie.Add(RadArchery._xpHitHook)
    print("[RadArchery] Archery award installed on OnHitZombie: every arrow that connects "
        .. "with a zombie awards Archery XP.")
end

install()
installHitHook()
