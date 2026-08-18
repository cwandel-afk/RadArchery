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

-- WHAT LANDS IS NOT WHAT IS PASSED, and that is the single most confusing thing here.
-- IsoGameCharacter$XP.AddXP scales every award by `mod`, and when the perk is absent from the
-- character descriptor's XPBoostMap it sets `mod = 0.25` outright
-- (IsoGameCharacter.java:18169-18171). Only Sprinting, Fitness and Strength are exempt
-- (isSkillExcludedFromSpeedReduction, :18292-18298), so Archery is not.
--
-- For a VANILLA skill that penalty is escapable: a profession or trait puts the skill in the
-- map, and a map value of 1 restores mod = 1.0 (:18159-18160). For a MOD skill it is not --
-- no profession or trait in the game grants Archery, so it can never enter the map and is
-- permanently stuck at a quarter rate. Hence the * 4 below, which cancels it exactly: we hand
-- addXp four times the intended value and the engine quarters it back.
--
-- The * 4 is gated on getPerkBoost rather than applied unconditionally because getPerkBoost
-- returns the map value, or 0 when absent (:18053-18057), and both of those cases are the
-- mod = 0.25 branch. A boost of 1 / 2 / >=3 means the engine will use 1.0 / 1.33 / 1.66 and
-- needs no help from us -- unreachable today, but it keeps this correct if another mod ever
-- grants Archery via setPerkBoost (:18059-18065) instead of silently quadrupling on top of a
-- real boost.
--
-- THE RATE. ARCHERY_XP_PER_HIT is what actually LANDS in the skill per connecting hit below
-- Archery 5. It is the only number here worth tuning -- change it and nothing else. It is
-- written as the landed value on purpose: the older form of this function multiplied 2.7 by
-- 0.5 by 4 and landed 1.35, which no reader could see without knowing about the engine's 0.25.
--
-- Retuned 1.35 -> 0.8 on 2026-08-11 after in-game testing, at the request of the mod author:
-- 1.35 levelled faster than intended. NOTE this deliberately gives up the parity the 0.5
-- factor used to buy. That 0.5 existed because we award on every arrow that CONNECTS while
-- vanilla awards only on arrows that pass the hit-chance roll -- roughly twice as many events
-- -- so halving kept the rate per arrow FIRED equal to a vanilla firearm's. At 0.8 the rate
-- per arrow fired is now about 0.59x vanilla's. That is a chosen balance decision, not drift.
--
-- Above Archery 5 the award is divided by 2.7, mirroring vanilla's ranged shape where the 2.7
-- bonus applies only below level 5 (XpUpdate.lua:79-83). Expressed as a division rather than
-- vanilla's multiplication so ARCHERY_XP_PER_HIT stays the literal landed value at the levels
-- players spend most of their time in.
--
-- Players who want a different rate have the sandbox slider: MultiplierConfig.Archery is
-- applied further down the same function and is the intended player-facing tuning knob.
local ARCHERY_XP_PER_HIT = 0.8

-- WHERE THE AWARD IS ALLOWED TO RUN, and it is not "wherever the hook fires".
--
-- The global addXp() is a SILENT NO-OP on a multiplayer client. Its whole body is
--
--     if (player.isExistInTheWorld()) {
--         if (GameServer.server)      { GameServer.addXp(player, perk, amount); }
--         else if (!GameClient.client){ player.getXp().AddXP(perk, amount); }
--     }
--
-- (LuaManager.java:9893-9899) -- with GameClient.client true it falls off the end having done
-- nothing. No exception, nothing in console.txt. isClient() and isServer() return those exact
-- two flags (LuaManager.java:3921-3934), so `not isClient()` is literally "addXp will dispatch".
--
-- This is why the mod awarded no Archery XP at all in multiplayer, in either direction: the
-- award ran only where addXp does nothing, and was skipped where it works. See
-- awardableWielder() for the other half.
--
-- MP XP is server-authoritative and vanilla does the same thing. CombatManager's OnWeaponHitXp
-- trigger is gated `!ignoreHitCountDamage && !GameClient.client && !GameServer.server`
-- (CombatManager.java:1109) -- single-player only -- and the multiplayer trigger is a different
-- one, in WeaponHit.process, gated `GameServer.server` (WeaponHit.java:99-101). The award then
-- reaches the client's skill panel through the ordinary PlayerXp packet, which serialises the
-- whole xp map (PlayerXpPacket.write -> XP.save) and so carries a custom perk with no help.
local function awardRunsHere()
    return not isClient()
end

-- The wielder guard, which cannot be `isLocalPlayer()` alone.
--
-- IsoPlayer.isLocalPlayer() opens with `if (GameServer.server) return false;`
-- (IsoPlayer.java:6538-6540), so on a dedicated server it is false for EVERY player -- there is
-- no local player there to be. Keeping it as the only guard is the second half of the bug above.
--
-- What it is still needed for: presence of the arity-0 instance method is itself the "is this an
-- IsoPlayer" test, because isLocalPlayer() is declared only on IsoPlayer (:6538) and IsoAnimal
-- (:3392) and NOT on IsoGameCharacter, so a zombie or NPC wielder falls out on the nil check.
-- Never the STATIC IsoPlayer.isLocalPlayer(x): that is overloaded at the same arity on
-- (IsoGameCharacter) (:6552) and (Object) (:6556), the same Kahlua overload shape that made
-- ItemContainer.AddItem silently add nothing here.
--
-- On the server every IsoPlayer passes, including an NPC. That is deliberate and safe rather
-- than sloppy: GameServer.addXp resolves getConnectionFromPlayer(player) first and returns
-- without doing anything when it is null (GameServer.java:1909-1921), so an NPC costs a lookup
-- and nothing else. Filtering NPCs here would only duplicate that check less reliably.
local function awardableWielder(wielder)
    if not (wielder and wielder.isLocalPlayer) then return false end
    if isServer() then return true end
    return wielder:isLocalPlayer()
end

local function awardArchery(owner, hitCount)
    local xp = hitCount * ARCHERY_XP_PER_HIT
    if owner:getPerkLevel(Perks.Archery) >= 5 then
        xp = xp / 2.7
    end
    if owner:getXp():getPerkBoost(Perks.Archery) == 0 then
        xp = xp * 4
    end

    -- Debug note: to watch this live, log `owner:getXp():getXP(Perks.Archery)` either side of
    -- the addXp call AND surface it with HaloTextHelper.addText -- console.txt is buffered and
    -- may not flush until the game exits, which is what made this hard to observe the first
    -- time. A landed value of ARCHERY_XP_PER_HIT per connecting hit below Archery 5 is correct;
    -- the value PASSED to addXp is four times that.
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
            -- Deliberately NO award here: installHitHook() owns that now, on OnHitZombie.
            -- This branch exists only to keep vanilla's Aiming award from firing for a bow,
            -- and to keep the favourite-weapon counter on vanilla's own footing (rolled hits
            -- only, the same basis guns are counted on) -- note that is a DIFFERENT set of
            -- events from the award, which fires on every arrow that connects.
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

-- WHY THE AWARD IS ON OnHitZombie.
--
-- Not OnWeaponHitXp: that event does not fire for every arrow that damages a zombie. When
-- the hit-chance roll fails, CombatManager does NOT skip the hit -- with
-- FirearmUseDamageChance at its default of 2 (SandboxOptions.java:247) and the target a
-- zombie, the `continue` at CombatManager.java:728-734 is bypassed and
-- `ignoreHitCountDamage` is set instead. The engine still calls hitObject.Hit(...) at :1101
-- with the damage intact (`bIgnoreDamage |= ignoreHitCountDamage` does not happen until
-- :1177, far too late to spare the target), while the XP trigger at :1109 is gated on
-- `!ignoreHitCountDamage` and is skipped. So a bow shot that fails the roll kills the zombie
-- and awards nothing.
--
-- Not OnWeaponHitCharacter either, which is where this award lived until 2026-08-11. It is
-- triggered from inside IsoGameCharacter.Hit (:6784), which is past damage resolution and
-- immediately before the avoidDamage check and the "WeaponHitCharacter" Lua hook
-- (:6786-6790), either of which can still zero the hit. It means "damaged", not "connected".
--
-- OnHitZombie is triggered at the very top of IsoZombie.Hit (IsoZombie.java:1363), one line
-- before `wielder.setLastHitCharacter(this)` and three before the `super.Hit(...)` that
-- resolves damage and can kill. Nothing gates it but the tutorial-immortal early return. It
-- is the literal "an arrow connected with this zombie" signal, which is what players asked
-- for, and it is the same event lua/server/RadArcheryRecovery.lua uses for arrow recovery -- confirmed
-- firing in game on 2026-08-09, so we know it reaches bow-on-zombie hits in this mod.
--
-- SCOPE IS ZOMBIES ONLY, deliberately. Bow hits on animals and NPCs no longer train
-- Archery. Adding OnWeaponHitCharacter back for the non-zombie case would reintroduce a
-- second award path needing de-duplication against this one, for no reported benefit.
--
-- OnHitZombie reaches the server too, which is what makes multiplayer work at all: the
-- client sends PlayerHitZombie for a ranged hit exactly as it does for a melee one
-- (CombatManager.java:1139 -> GameClient.sendPlayerHit -> GameClient.java:1278-1294), and
-- PlayerHitZombiePacket.process() calls hit.process(...) -> target.Hit(...)
-- (WeaponHit.java:99), so IsoZombie.Hit and therefore this event fire server-side with the
-- real wielder. That is the same server-side crossing vanilla's own ranged XP rides on.
--
-- Four guards, each load-bearing:
--   * isBow -- the event fires for every weapon in the game.
--   * awardRunsHere() -- see the note at the definition. addXp does NOTHING on a multiplayer
--     client (LuaManager.java:9893-9899), so awarding there is a no-op that reports success.
--   * awardableWielder() -- see the note at the definition. This is the "is an IsoPlayer"
--     test, and it must NOT be isLocalPlayer() alone, which is hardcoded false on a server.
--   * isDoShove -- shoving with a bow in hand still routes through Hit() with the bow as
--     the weapon (CombatManager.java:1179-1181), and a shove is not archery.
local function installHitHook()
    if Perks.Archery == nil then
        print("[RadArchery] Archery award NOT installed: Perks.Archery is nil, so "
            .. "42/media/perks.txt failed to parse. Bow hits award no Archery XP.")
        return
    end

    -- Same remove-by-stored-reference discipline as install(), and for the same reason: a
    -- boolean guard would leave a stale closure registered after /reloadlua and double
    -- every award. Remove on an unregistered listener is a no-op.
    if RadArchery._xpHitHook then
        Events.OnHitZombie.Remove(RadArchery._xpHitHook)
        RadArchery._xpHitHook = nil
    end

    -- Dev-loop insurance only. A /reloadlua in a session that had already loaded the
    -- pre-2026-08-11 version of this file leaves that version's listener registered on
    -- OnWeaponHitCharacter, and both would then fire. Harmless on a fresh game.
    if RadArchery._xpDamageHook then
        Events.OnWeaponHitCharacter.Remove(RadArchery._xpDamageHook)
        RadArchery._xpDamageHook = nil
    end

    -- ARGUMENT ORDER: OnHitZombie passes (zombie, wielder, bodyPart, weapon) -- the ZOMBIE
    -- FIRST -- not OnWeaponHitCharacter's (wielder, victim, weapon, damage). Transcribing
    -- the old order onto this event fails SILENTLY: isBow(bodyPart) simply returns false,
    -- the award never fires, and nothing appears in console.txt. That is the exact class of
    -- failure this rewrite exists to fix, so do not "tidy" these parameter names.
    RadArchery._xpHitHook = function(zombie, wielder, bodyPart, weapon)
        if not isBow(weapon) then return end
        -- Both guards are documented at their definitions above, and both are load-bearing
        -- in DIFFERENT deployments: awardRunsHere() is what stops a multiplayer client
        -- calling an addXp that does nothing (and, once the server awards, double-counting),
        -- while awardableWielder() is what lets the server award at all.
        if not awardRunsHere() then return end
        if not awardableWielder(wielder) then return end
        -- isDoShove is trustworthy on the server as well as locally: PlayerHit.preProcess()
        -- runs wielder.process() (PlayerHit.java:84-86), which applies the packet's shove
        -- flag through setDoShove (network/fields/hit/Player.java:105), before process()
        -- calls hit.process() and hence before IsoZombie.Hit fires this event.
        if wielder.isDoShove and wielder:isDoShove() then return end
        awardArchery(wielder, 1)
    end

    Events.OnHitZombie.Add(RadArchery._xpHitHook)
    print("[RadArchery] Archery award installed on OnHitZombie: every arrow that connects "
        .. "with a zombie awards Archery XP.")
end

install()
installHitHook()
