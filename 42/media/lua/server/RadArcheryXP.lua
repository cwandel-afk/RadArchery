-- Redirects the XP a bow hit would award to Aiming into the Archery skill instead.
--
-- Vanilla awards ranged XP from LUA, not Java: IsoGameCharacter.XP.AddXP(HandWeapon, int)
-- is @Deprecated and empty (IsoGameCharacter.java:18309-18310). The live path is
-- CombatManager.java:1110 firing "OnWeaponHitXp", listened to by xpUpdate.onWeaponHitXp
-- (vanilla media/lua/server/XpSystem/XpUpdate.lua:48). Its ranged branch (:78-84) keys off
-- weapon:isRanged(), which is TRUE for every bow, so bows train Aiming today.
--
-- Because it is Lua, it can be interposed on: we remove vanilla's listener and register a
-- wrapper. Bows take the Archery path; everything else is delegated to the original
-- function untouched, which keeps the "favourite weapon" modData bookkeeping and the
-- Fitness/Strength awards working for guns and melee. Bows do NOT reach that delegated
-- code, so the favourite-weapon increment (XpUpdate.lua:60-68) is mirrored explicitly in
-- the bow branch below -- see updateFavouriteWeapon().
--
-- WHY NOT simply subtract the Aiming XP back afterwards: vanilla's award can cross a level
-- threshold, which fires LevelPerk and the level-up sound (IsoGameCharacter.java:18239-18250);
-- a compensating negative award then takes the level straight back, so the player would get a
-- phantom Aiming level-up on every bow hit near a threshold. It would also need a special case
-- at Aiming 10, where the newXP > maxXP clamp (:18223-18226) means vanilla awarded nothing but
-- the subtraction would still bite.
--
-- KNOWN LIMITATION: if another mod performs the same Remove+wrap on OnWeaponHitXp, both
-- wrappers delegate to vanilla and non-bow weapons receive DOUBLED XP. The Lua event API
-- cannot enumerate registered listeners, so this is undetectable in code. The install line
-- printed below is what makes it diagnosable from console.txt.

require "RadArcheryRegistry"

local function isBow(weapon)
    return weapon ~= nil and weapon.getType ~= nil and RadArchery.Bows[weapon:getType()] ~= nil
end

-- Same shape as vanilla's Aiming award (XpUpdate.lua:79-83), pointed at Archery.
local function awardArchery(owner, hitCount)
    local xp = hitCount
    if owner:getPerkLevel(Perks.Archery) < 5 then
        xp = xp * 2.7
    end
    addXp(owner, Perks.Archery, xp)
end

-- Mirrors XpUpdate.lua:60-68 exactly, key format included ("Fav:" .. displayName), so a bow
-- kill adds to the SAME counter ISCharacterScreen.lua reads for guns and melee, rather than
-- creating a second, disconnected one under a slightly different key. Without this, a bow
-- could never become the player's favourite weapon, because the bow branch below returns
-- before ever reaching vanilla's delegated call.
--
-- Vanilla gates this increment behind `isShove` (true only when a BareHands hit connects with
-- something not on the floor -- XpUpdate.lua:52-55). That branch can never be true here: this
-- function is only ever called from the bow branch, and a bow's getType() is never
-- "BareHands". So the isShove guard is intentionally not reproduced, not silently dropped --
-- it is structurally unreachable for a bow.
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

    -- Idempotent under /reloadlua. Every re-run removes OUR previous wrapper (if any) and
    -- re-removes vanilla's listener, then registers exactly one fresh wrapper.
    --
    -- A plain boolean "already installed" guard would be WRONG here: /reloadlua re-runs
    -- vanilla's XpUpdate.lua too, which re-adds xpUpdate.onWeaponHitXp. A guard that made us
    -- skip would leave vanilla registered alongside our wrapper -- bows would train Aiming
    -- again and guns would get doubled XP. Removing by stored reference has neither problem;
    -- Remove on a listener that is not registered is a no-op.
    if RadArchery._xpWrapper then
        Events.OnWeaponHitXp.Remove(RadArchery._xpWrapper)
        RadArchery._xpWrapper = nil
    end

    local vanilla = xpUpdate and xpUpdate.onWeaponHitXp

    if vanilla then
        Events.OnWeaponHitXp.Remove(vanilla)
        RadArchery._xpWrapper = function(owner, weapon, hitObject, damage, hitCount)
            if not isBow(weapon) then
                return vanilla(owner, weapon, hitObject, damage, hitCount)
            end
            updateFavouriteWeapon(owner, weapon)
            awardArchery(owner, hitCount)
        end
        print("[RadArchery] XP hook installed: bow hits award Archery, Aiming untouched.")
    else
        RadArchery._xpWrapper = function(owner, weapon, hitObject, damage, hitCount)
            if isBow(weapon) then
                updateFavouriteWeapon(owner, weapon)
                awardArchery(owner, hitCount)
            end
        end
        print("[RadArchery] XP hook DEGRADED: xpUpdate.onWeaponHitXp was not found, so "
            .. "vanilla's Aiming award could not be removed. Bows now train BOTH Archery "
            .. "and Aiming. A game patch probably renamed that function.")
    end

    Events.OnWeaponHitXp.Add(RadArchery._xpWrapper)
end

install()
