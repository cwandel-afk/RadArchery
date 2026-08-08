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

-- Same shape as vanilla's Aiming award (XpUpdate.lua:79-83), pointed at Archery, plus a
-- compensation factor a custom perk cannot do without.
--
-- THE 0.25 PENALTY. IsoGameCharacter$XP.AddXP scales every award by `mod`, and when the perk
-- is absent from the character descriptor's XPBoostMap it sets `mod = 0.25` outright
-- (IsoGameCharacter.java:18169-18171). Only Sprinting, Fitness and Strength are exempt
-- (isSkillExcludedFromSpeedReduction, :18292-18298), so Archery is not.
--
-- For a VANILLA skill that penalty is escapable: a profession or trait puts the skill in the
-- map, and a map value of 1 restores mod = 1.0 (:18159-18160). For a MOD skill it is not --
-- no profession or trait in the game grants Archery, so it can never enter the map and is
-- permanently stuck at a quarter rate. Combined with the hard-coded hitCount of 1
-- (CombatManager.java:1110) that made a bow hit worth 1 * 2.7 * 0.25 = 0.675 XP, i.e. 111
-- hits for Archery 1 (perks.txt xp1 = 50, which AddPerk scales to 75).
--
-- So: cancel the penalty when, and only when, the engine is about to apply it. Multiplying by
-- 4 pre-multiplication yields 4 * 0.25 = 1.0 and puts a bow hit at 2.7 XP -- exactly what a
-- gun hit gives a character whose profession boosts Aiming. This is parity with vanilla, not
-- a buff past it.
--
-- Gated on getPerkBoost rather than applied unconditionally because getPerkBoost returns the
-- map value, or 0 when absent (:18053-18057), and both of those cases are the mod = 0.25
-- branch. A boost of 1 / 2 / >=3 means the engine will use 1.0 / 1.33 / 1.66 and needs no help
-- from us -- unreachable today, but it keeps this correct if another mod ever grants Archery
-- via setPerkBoost (:18059-18065) instead of silently quadrupling on top of a real boost.
--
-- Players who want a different rate have the sandbox slider: MultiplierConfig.Archery is
-- applied further down the same function and is the intended tuning knob.
--
-- THE 0.5 FACTOR. Vanilla's ranged award fires only on shots that pass the hit-chance roll.
-- We award on every arrow that actually DAMAGES something instead (see installDamageHook
-- below for why), which at a bow's 50-ish HitChance is roughly twice as many events. Halving
-- the per-hit value keeps the rate per arrow FIRED where it already was and spends the change
-- purely on consistency: every hit now pays 1.35 instead of half of them paying 2.7 and half
-- paying nothing. Do not "restore" this to vanilla's 2.7 without also moving the award back
-- onto OnWeaponHitXp, or the effective rate doubles.
local function awardArchery(owner, hitCount)
    local xp = hitCount
    if owner:getPerkLevel(Perks.Archery) < 5 then
        xp = xp * 2.7
    end
    xp = xp * 0.5
    if owner:getXp():getPerkBoost(Perks.Archery) == 0 then
        xp = xp * 4
    end

    -- Debug note: to watch this live, log `owner:getXp():getXP(Perks.Archery)` either side of
    -- the addXp call AND surface it with HaloTextHelper.addText -- console.txt is buffered and
    -- may not flush until the game exits, which is what made this hard to observe the first
    -- time. A landed value of 1.35 per damaging hit is correct.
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
            -- Deliberately NO award here: installDamageHook() owns that now. This branch
            -- exists only to keep vanilla's Aiming award from firing for a bow, and to keep
            -- the favourite-weapon counter on vanilla's own footing (rolled hits only, the
            -- same basis guns are counted on).
            updateFavouriteWeapon(owner, weapon)
        end
        print("[RadArchery] XP hook installed: bow hits award Archery, Aiming untouched.")
    else
        RadArchery._xpWrapper = function(owner, weapon, hitObject, damage, hitCount)
            if isBow(weapon) then
                updateFavouriteWeapon(owner, weapon)
            end
        end
        print("[RadArchery] XP hook DEGRADED: xpUpdate.onWeaponHitXp was not found, so "
            .. "vanilla's Aiming award could not be removed. Bows now train BOTH Archery "
            .. "and Aiming. A game patch probably renamed that function.")
    end

    Events.OnWeaponHitXp.Add(RadArchery._xpWrapper)
end

-- WHY THE AWARD IS NOT ON OnWeaponHitXp.
--
-- That event does not fire for every arrow that damages a zombie. When the hit-chance roll
-- fails, CombatManager does NOT skip the hit: with FirearmUseDamageChance at its default of 2
-- (SandboxOptions.java:247) and the target a zombie, the `continue` at CombatManager.java:728
-- is bypassed and `ignoreHitCountDamage` is set instead. The engine then still calls
-- hitObject.Hit(...) at :1100 with the damage intact -- `bIgnoreDamage |= ignoreHitCountDamage`
-- does not happen until :1177, the end of the iteration, far too late to spare the target --
-- while the XP trigger at :1109 is gated on `!ignoreHitCountDamage` and is skipped.
--
-- Net effect: a bow shot that fails the roll kills the zombie and awards nothing. At a bow's
-- HitChance that was roughly half of all kills silently worth zero XP, which is what made
-- levelling feel broken rather than merely slow. Vanilla firearms have the same behaviour;
-- this is a deliberate divergence from it, chosen so Archery XP tracks kills.
--
-- OnWeaponHitCharacter is triggered from inside IsoGameCharacter.Hit itself
-- (IsoGameCharacter.java:6784), before any of that gating, so it fires on exactly the set we
-- want: every hit that actually damages a character. IsoZombie.Hit reaches it through
-- super.Hit (IsoZombie.java:1366), so zombies and animals both count.
--
-- Three guards, each load-bearing:
--   * isBow -- the event fires for every weapon in the game, including zombies hitting us.
--   * IsoPlayer.isLocalPlayer -- `wielder` can be a zombie or an NPC; addXp takes an IsoPlayer
--     (LuaManager.java:9893) and there is no skill panel behind anyone else.
--   * isDoShove -- shoving with a bow in hand still routes through Hit() with the bow as the
--     weapon (CombatManager.java:1179-1181), and a shove is not archery.
--
-- Known and accepted: the event fires just ahead of the avoidDamage check and the
-- "WeaponHitCharacter" Lua hook (:6786-6790), either of which can still zero the damage
-- afterwards. That costs an occasional award on a hit that ended up doing nothing, which is
-- the right side to err on given the bug this replaces.
local function installDamageHook()
    if Perks.Archery == nil then return end

    -- Same remove-by-stored-reference discipline as install(), and for the same reason: a
    -- boolean guard would leave a stale closure registered after /reloadlua and double every
    -- award. Remove on an unregistered listener is a no-op.
    if RadArchery._xpDamageHook then
        Events.OnWeaponHitCharacter.Remove(RadArchery._xpDamageHook)
        RadArchery._xpDamageHook = nil
    end

    RadArchery._xpDamageHook = function(wielder, victim, weapon, damage)
        if not isBow(weapon) then return end
        if not IsoPlayer.isLocalPlayer(wielder) then return end
        if wielder.isDoShove and wielder:isDoShove() then return end
        awardArchery(wielder, 1)
    end

    Events.OnWeaponHitCharacter.Add(RadArchery._xpDamageHook)
end

install()
installDamageHook()
