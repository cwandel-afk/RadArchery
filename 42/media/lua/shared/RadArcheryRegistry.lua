-- Shared registry for RadArchery. The archery client handlers read these tables and
-- never need to change when you add a bow or arrow — just edit the data here.
--

RadArchery = RadArchery or {}

-- Development flag. Ships false. When true, RadArcheryLootAudit.lua runs its loot audit
-- automatically on world init and writes the report to console.txt. The audit can also be
-- called by hand as RadArchery.auditLoot() from the in-game Lua console regardless.
RadArchery.Debug = false

-- Bows: arrow types the dynamic-binding handler (lua/client/RadArcheryBow.lua) can load.
--   ammoType      -> the registered AmmoType id (see registries.lua)
--   item          -> full item key lodged in the zombie on recovery / counted in inventory
--   recoverChance -> DEFAULT % chance the fired arrow survives a zombie hit and lodges in
--                    the body. Players override it per arrow in the sandbox options; this
--                    value is the option's default AND the fallback used whenever the
--                    option cannot be read. See RadArchery.getRecoverChance below.
--   sandboxKey    -> shortName of this arrow's sandbox option, i.e. the key under
--                    SandboxVars.RadArchery. Must match an `option RadArchery.<key>` block
--                    in 42/media/sandbox-options.txt -- run tools/archery-skill-audit.py.
--   minBonus/maxBonus -> flat damage added to the bow's Min/MaxDamage while this arrow is bound
--   nockedDisplay -> display-only Type = Weapon item shown in the OFF-HAND while this arrow is
--                    nocked (lua/client/RadArcheryNockedArrow.lua). Never lootable, never in a
--                    container. A typo here fails silently -- run tools/nocked-arrow-audit.py.
--   hitBonus      -> flat points added to the bow's HitChance while this arrow is bound.
--                    APPLIED BY lua/client/RadArcheryAiming.lua, NOT RadArcheryBow.lua --
--                    the two handlers both tick every frame on the same bow and only stay
--                    compatible because they write DISJOINT fields (accuracy vs damage/ammo).
--                    Putting an accuracy term in the damage handler would have them fighting
--                    over HitChance on alternating ticks. Note the engine clamps
--                    min(getHitChance(), 95) before the perk modifier, so at high Archery the
--                    compound bows absorb this bonus in the clamp -- expected, not a bug.
RadArchery.BowArrows = {
    carved  = { ammoType = "radarchery:carved_arrow",        item = "Base.CarvedArrow",        recoverChance = 25, sandboxKey = "CarvedArrowRecovery",       minBonus = 0.00, maxBonus = 0.00, hitBonus = 0, nockedDisplay = "Base.NockedArrowCarved" },
    fine    = { ammoType = "radarchery:fine_carved_arrow",   item = "Base.FineCarvedArrow",    recoverChance = 40, sandboxKey = "FineCarvedArrowRecovery",   minBonus = 0.00, maxBonus = 0.00, hitBonus = 3, nockedDisplay = "Base.NockedArrowCarved" },
    stone   = { ammoType = "radarchery:stone_tipped_arrow",  item = "Base.StoneTippedArrow",   recoverChance = 50, sandboxKey = "StoneTippedArrowRecovery",  minBonus = 0.20, maxBonus = 0.30, hitBonus = 3, nockedDisplay = "Base.NockedArrowCarved" },
    bone    = { ammoType = "radarchery:bone_tipped_arrow",   item = "Base.BoneTippedArrow",    recoverChance = 50, sandboxKey = "BoneTippedArrowRecovery",   minBonus = 0.20, maxBonus = 0.30, hitBonus = 3, nockedDisplay = "Base.NockedArrowCarved" },
    tipped  = { ammoType = "radarchery:tipped_carved_arrow", item = "Base.TippedCarvedArrow",  recoverChance = 55, sandboxKey = "TippedCarvedArrowRecovery", minBonus = 0.15, maxBonus = 0.25, hitBonus = 3, nockedDisplay = "Base.NockedArrowCarved" },
    hunting = { ammoType = "radarchery:hunting_arrow",       item = "Base.CarbonHuntingArrow", recoverChance = 90, sandboxKey = "HuntingArrowRecovery",      minBonus = 0.30, maxBonus = 0.50, hitBonus = 5, nockedDisplay = "Base.NockedArrowHunting" },
    bodkin    = { ammoType = "radarchery:bodkin_arrow",    item = "Base.BodkinArrow",    recoverChance = 75, sandboxKey = "BodkinArrowRecovery",    minBonus = 0.25, maxBonus = 0.35, hitBonus = 4, nockedDisplay = "Base.NockedArrowCarved" },
    broadhead = { ammoType = "radarchery:broadhead_arrow", item = "Base.BroadheadArrow", recoverChance = 65, sandboxKey = "BroadheadArrowRecovery", minBonus = 0.28, maxBonus = 0.45, hitBonus = 4, nockedDisplay = "Base.NockedArrowCarved" },
}

-- Reverse index, ITEM KEY ("Base.CarvedArrow") -> entry, built once. RadArcheryAiming.lua needs
-- the bound arrow to apply hitBonus and has no other way back to the entry.
--
-- KEYED BY entry.item, NOT entry.ammoType, and that is not interchangeable:
-- weapon:getAmmoType() returns an AmmoType *object*, not a string, so it can never match an
-- ammo-id key -- the lookup would just miss on every tick with no error and no bonus, which is
-- exactly the silent-failure class that has cost this project two releases. AmmoType:getItemKey()
-- is the stable string identity; RadArcheryBow.lua resolves the bound arrow the same way.
RadArchery.ArrowByItemKey = {}
for _, entry in pairs(RadArchery.BowArrows) do
    RadArchery.ArrowByItemKey[entry.item] = entry
end

-- Which arrow is nocked in this bow -- or, when the bow is empty, which one the player last
-- chose. ONE key serves both readings and it is NEVER cleared: read it while
-- getCurrentAmmoCount() > 0 and it names what is nocked; read it while the bow is empty and it
-- names the sticky preference for the next nock. Nothing has to clear it, so there is no
-- second write to lose.
--
-- NOT CLEARING IT IS WHAT MAKES IT SURVIVE. SyncHandWeaponFieldsPacket.processClient calls
-- getModData():wipe() before copying the server's table in (:219-227), so any key the client
-- writes on its own is destroyed the next time the server syncs that weapon. The nock action
-- writes this key server-side, in the same breath as the ammo count, which is the one write
-- that lasts.
--
-- The two fallbacks are for weapons this version has never nocked. A bow out of an existing
-- save has no key, and since ammoType is not persisted either (HandWeapon.save writes none,
-- :1612-1730) it comes back on the script default -- so such a bow resolves to carved. That is
-- a deliberate one-arrow downgrade, once, per bow; see the spec. Returning nil instead would
-- silently drop the damage bonus, the hit bonus and the off-hand arrow all at once.
function RadArchery.loadedArrow(weapon)
    if weapon == nil then return nil end

    local md = weapon.getModData and weapon:getModData()
    local key = md and md.RadArchery_loadedArrow
    if type(key) == "string" then
        local entry = RadArchery.ArrowByItemKey[key]
        if entry ~= nil then return entry end
    end

    -- getAmmoType() returns an AmmoType OBJECT, not a string; getItemKey() is the stable string
    -- identity ArrowByItemKey is keyed on. Indexing the table with the raw object misses on
    -- every call, silently.
    local at = weapon.getAmmoType and weapon:getAmmoType()
    if at ~= nil then
        local entry = RadArchery.ArrowByItemKey[at:getItemKey()]
        if entry ~= nil then return entry end
    end

    return RadArchery.BowArrows.carved
end

-- The recovery ladder rose monotonically through 25 / 40 / 50 / 50 / 55 / 90 until
-- 2026-09-02, when bodkin (75) and broadhead (65) landed between `tipped` and `hunting` --
-- and, deliberately, NOT in ascending order relative to each other. `tipped` moved from
-- 35 to 55 on 2026-08-11 because it cannot sit below `fine`, and it lands above stone and
-- bone because a metal shard survives an impact that chips flint or snaps bone. The
-- counterweight is damage -- stone and bone out-damage it, a knapped point being sharper and
-- wider than a scrap shard. `carved` moved 15 -> 25 in the same pass.
--
-- bodkin/broadhead are the mod's first PAIR that trades recovery against damage for real,
-- rather than tying (stone/bone) or simply outranking a cheaper tier on both axes (tipped
-- over stone/bone). Bodkin punches through and comes back (75% recovery, the lower of the
-- pair's damage); Broadhead cuts wider and shatters more (65% recovery, the higher damage,
-- and the mod's best craftable damage short of the looted hunting arrow). See
-- RadArchery.BowArrows above for the exact minBonus/maxBonus/hitBonus figures.
-- EVERY ONE OF THESE MUST MATCH ITS sandbox-options.txt DEFAULT -- see getRecoverChance below.

-- `carved` and `tipped` intentionally SHARE nockedDisplay: the two arrows use the same mesh
-- and texture, so a second display item would be a duplicate with no visual difference. The
-- display item is render-only and carries no per-arrow behaviour, so sharing is safe.
--
-- `carved` is the 0.0 baseline the bow damage tables were designed against; tipping and
-- looting are both upgrades on top of it. Do not "rebalance" by making carved negative
-- without also restating every bow's MinDamage/MaxDamage in the spec.

-- Order the handler tries when auto-picking which arrow to bind while the bow is empty:
-- first match found in the player's inventory wins. The LAST entry is also the fallback.
RadArchery.BowArrowPreference = { "hunting", "bodkin", "broadhead", "stone", "bone", "tipped", "fine", "carved" }

-- Effective recovery chance for an arrow entry, as a percent in 0..100.
--
-- Players set these per arrow in the sandbox options (42/media/sandbox-options.txt, the
-- "RadArchery" page). SandboxOptions.parseName splits an option id of
-- "RadArchery.CarvedArrowRecovery" into tableName "RadArchery" + shortName
-- "CarvedArrowRecovery", and IntegerSandboxOption.toTable writes it to the Lua globals as
-- SandboxVars.RadArchery.CarvedArrowRecovery -- which is exactly what entry.sandboxKey
-- indexes.
--
-- THE FALLBACK IS THE WHOLE POINT. If an option is ever dropped by the parser (a missing
-- min / max / default makes CustomIntegerSandboxOption.parse return null, with only a
-- debug-log warning), or SandboxVars is not populated yet, this returns the registry's own
-- recoverChance -- today's shipped behaviour -- and never 0. A silent degrade to 0%
-- recovery would be indistinguishable from the arrow-lodging bug that already cost a full
-- debugging session, and at a carved arrow's 15% no play-testing would catch it.
--
-- The type check is load-bearing, not defensive noise: a non-numeric value compared with
-- `<` against a number is a hard error in Lua, and this runs on every zombie hit.
--
-- The clamp IS purely defensive. IntegerConfigOption.setValue logs an error and leaves the
-- previous value in place rather than storing an out-of-range one, and initSandboxVars
-- normalises the table at load, so the settings UI cannot produce one. A hand-edited
-- <server>_SandboxVars.lua or another mod writing the table can.
function RadArchery.getRecoverChance(entry)
    if entry == nil then return 0 end
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and entry.sandboxKey and vars[entry.sandboxKey]
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 100 then return 100 end
        return value
    end
    return entry.recoverChance
end

-- All bow item types (getType()) handled by RadArcheryBow.lua, RadArcheryRecovery.lua and
-- RadArcheryXP.lua's isBow(). ADD EVERY NEW BOW.
RadArchery.Bows = {
    CrudeCarvedBow         = true,
    CarvedBow              = true,
    FineCarvedBow          = true,
    CompoundBowRed         = true,
    CompoundBowBlue        = true,
    CompoundBowGreen       = true,
    CompoundBowTan         = true,
    CompoundBowWhite       = true,
    CompoundBowBlack       = true,
    CompoundBowYellow      = true,
    CompoundBowPink        = true,
    CompoundBowHeavyRed    = true,
    CompoundBowHeavyBlue   = true,
    CompoundBowHeavyGreen  = true,
    CompoundBowHeavyTan    = true,
    CompoundBowHeavyWhite  = true,
    CompoundBowHeavyBlack  = true,
    CompoundBowHeavyYellow = true,
    CompoundBowHeavyPink   = true,
}

-- Bow reload animation redirect: bow item type -> the "WeaponReloadType" anim-variable
-- value RadArcheryBowReload.lua forces during reload ("bownock" -> LoadBow.xml). Bows keep
-- WeaponReloadType = handgun on their item script; this parallel table adds the nock anim.
RadArchery.BowReloadAnim = {
    CrudeCarvedBow         = "bownock",
    CarvedBow              = "bownock",
    FineCarvedBow          = "bownock",
    CompoundBowRed         = "bownock",
    CompoundBowBlue        = "bownock",
    CompoundBowGreen       = "bownock",
    CompoundBowTan         = "bownock",
    CompoundBowWhite       = "bownock",
    CompoundBowBlack       = "bownock",
    CompoundBowYellow      = "bownock",
    CompoundBowPink        = "bownock",
    CompoundBowHeavyRed    = "bownock",
    CompoundBowHeavyBlue   = "bownock",
    CompoundBowHeavyGreen  = "bownock",
    CompoundBowHeavyTan    = "bownock",
    CompoundBowHeavyWhite  = "bownock",
    CompoundBowHeavyBlack  = "bownock",
    CompoundBowHeavyYellow = "bownock",
    CompoundBowHeavyPink   = "bownock",
}

-- ============================== BOW NOCK SPEED ==============================
--
-- How long nocking an arrow takes, in MILLISECONDS, at Archery 0, calm, no quiver.
--
-- WHY MILLISECONDS AND NOT A SPEED MULTIPLIER. The anim node scales off the ReloadSpeed
-- variable (<m_SpeedScale>ReloadSpeed</m_SpeedScale> in LoadBow.xml and UnloadBow.xml;
-- AnimNode.getSpeedScale reads a non-numeric m_SpeedScale as a variable name, :200-202), so
-- a multiplier is what the engine ultimately wants. Storing the multiplier is still wrong:
--
--   * The number a designer reasons about is "a heavy compound takes two and a half seconds",
--     and that should be the number in the file.
--   * The clip length then becomes a free variable. Re-export Bob_RadReload_Bow at a different
--     length and only NockClipMs changes -- every duration below stays exactly as designed.
--   * It makes the client and the server agree EXACTLY. See bowNockSpeed.
--
-- KEYED TO DRAW WEIGHT, ascending with the BowStrain ladder, so one physical property explains
-- both costs. Do NOT invert this. BowStrain's own header records that keying strain to
-- RecoilDelay -- which DESCENDS with bow quality -- made the heaviest bow the cheapest to
-- shoot, and calls that a defect; the same inversion here would earn the same verdict.
--
-- EVERY COLOUR OF A TIER MUST CARRY THE SAME NUMBER, and EVERY NEW BOW MUST BE ADDED. A bow
-- missing from this table falls back to vanilla's Reloading-perk speed, silently, which looks
-- like nothing at all in game.
--
-- Run `luajit tools/bow-reload-test.lua` and `python tools/bow-reload-audit.py` after editing.
RadArchery.BowNockMs = {
    CrudeCarvedBow         = 1368,
    CarvedBow              = 1420,
    FineCarvedBow          = 1438,

    CompoundBowRed         = 1486,
    CompoundBowBlue        = 1486,
    CompoundBowGreen       = 1486,
    CompoundBowTan         = 1486,
    CompoundBowWhite       = 1486,
    CompoundBowBlack       = 1486,
    CompoundBowYellow      = 1486,
    CompoundBowPink        = 1486,

    CompoundBowHeavyRed    = 1550,
    CompoundBowHeavyBlue   = 1550,
    CompoundBowHeavyGreen  = 1550,
    CompoundBowHeavyTan    = 1550,
    CompoundBowHeavyWhite  = 1550,
    CompoundBowHeavyBlack  = 1550,
    CompoundBowHeavyYellow = 1550,
    CompoundBowHeavyPink   = 1550,
}

-- Length of Bob_RadReload_Bow in milliseconds. tools/reload-timing-audit.py re-derives this
-- from the .glb, so a re-export cannot silently desynchronise it.
RadArchery.NockClipMs = 1133

-- The nodes' effective blend-out, in milliseconds. AnimNode.getBlendOutTime falls back to
-- m_BlendTime when m_BlendOutTime is unset (:256-261), and m_EarlyTransitionOut makes the End
-- event fire when the blend-out STARTS rather than at the last frame
-- (AnimationTrack.java:425-431).
--
-- LoadBow.xml's own header says m_BlendTime does nothing VISUALLY on the action-anim path, and
-- that is true. It is still load-bearing for TIMING: delete it and the End event moves to the
-- last frame, shifting every duration below by 200 ms.
RadArchery.NockBlendOutMs = 200

-- Archery's payoff: +2.7% speed per level, so 1.27x at level 10.
RadArchery.NockArcheryPerLevel = 0.12

-- Panic's cost, MULTIPLICATIVE, unlike vanilla's flat subtraction (:82). Our speed band is
-- narrower than vanilla's 0.8..1.8, so a flat -0.20 would cost the slowest bow 26% and the
-- fastest 15% -- an asymmetry with no design behind it. Panic levels run 0..4
-- (Moodle.MoodleLevel, MinMoodleLevel..MaxMoodleLevel).
RadArchery.NockPanicPerLevel = 0.05

-- A worn quiver's bonus, filling the slot vanilla's ammo strap occupies. That strap check keys
-- off RELOAD_FAST_BULLETS / RELOAD_FAST_SHELLS and a magazine-or-shell test (:88-105) that no
-- arrow can satisfy, so for bows it is dead code.
RadArchery.NockQuiverBonus = 1.15

-- Floor on the COMPOSITE factor. Unreachable through clamped inputs, which is not a reason to
-- drop it: a zero factor makes the duration infinite and a negative one makes it negative, and
-- emulateAnimEvent with a non-positive duration fires every server tick rather than once
-- (AnimEventEmulator.update; LuaManager.java:10173-10178 passes isOnce = false). Another mod
-- writing these coefficients can produce one.
RadArchery.NockFactorFloor = 0.25

-- How long the nock should take for this bow and this character, in milliseconds.
--
-- PURE ON PURPOSE -- numbers in, a number out, no engine objects -- so
-- tools/bow-reload-test.lua can assert the whole curve offline. A nock that takes 2.2 seconds
-- instead of 2.5 plays identically to the eye.
--
-- Returns nil for an unknown bow rather than a default. The callers fall back to vanilla's
-- setReloadSpeed, which is inert-and-wrong rather than confidently-wrong; the audit is what
-- catches the omission.
function RadArchery.bowNockMs(bowType, archeryLevel, panicLevel, hasQuiver)
    local base = bowType and RadArchery.BowNockMs[bowType]
    if type(base) ~= "number" then return nil end

    local function clamp(value, lo, hi)
        if type(value) ~= "number" then return lo end
        if value < lo then return lo end
        if value > hi then return hi end
        return value
    end

    local factor = (1 + clamp(archeryLevel, 0, 10) * RadArchery.NockArcheryPerLevel)
                 * (1 - clamp(panicLevel, 0, 4) * RadArchery.NockPanicPerLevel)
    if hasQuiver then
        factor = factor * RadArchery.NockQuiverBonus
    end
    if factor < RadArchery.NockFactorFloor then
        factor = RadArchery.NockFactorFloor
    end

    return base / factor
end

-- The ReloadSpeed that lands the clip's end event exactly on `ms`.
--
-- THIS IS WHY THE TABLE IS IN MILLISECONDS. The engine fires the end event at
-- clipMs/speed - blendMs in real time; the server emulates at a millisecond figure directly.
-- Deriving speed from the target makes the blend term cancel:
--
--   clipMs/speed - blendMs = (ms + blendMs) - blendMs = ms
--
-- exactly, at every speed. The previous arrangement stored (clip - blend) pre-subtracted and
-- divided it by ReloadSpeed, which agrees with the engine ONLY at speed 1.0 and drifts in
-- OPPOSITE directions either side of it -- 50 ms early at Reloading 0, 88 ms late at Reloading
-- 10, single player against multiplayer. That was live and invisible.
function RadArchery.bowNockSpeed(ms)
    if type(ms) ~= "number" or ms <= 0 then return 1.0 end
    return RadArchery.NockClipMs / (ms + RadArchery.NockBlendOutMs)
end

-- Read the character, write the anim variable, hand back the duration the caller must emulate.
-- Returns nil for a non-bow (or a nil/malformed character), so the caller can fall back to
-- vanilla.
--
-- RadArchery.wornQuiver is resolved AT CALL TIME rather than required at file scope, because
-- RadArcheryQuiverStow.lua requires this file -- a require here would be a cycle. Both files
-- assign into the same RadArchery global, so by the time an action runs, it is there.
--
-- Perks.Archery may be nil -- 42/media/perks.txt is parsed at startup and a malformed block is
-- DROPPED with only a debug-log warning (CustomPerks.java:98-123). Treating that as Archery 0
-- rather than bailing out is deliberate, the same call RadArchery.applyBowStrain makes: the bow
-- should still nock on a game where the skill failed to register, just without the skill
-- relief. getPerkLevel(nil) would error. MoodleType.PANIC is vanilla and always present, so it
-- is read unguarded -- this mod's own exposure is the Archery read only; the PANIC read
-- inherits vanilla's exposure exactly as setReloadSpeed's own moodle read does (:82).
function RadArchery.setBowNockSpeed(character, gun)
    if character == nil or character.getPerkLevel == nil then return nil end

    local archery = 0
    if Perks and Perks.Archery then
        archery = character:getPerkLevel(Perks.Archery)
    end

    local ms = RadArchery.bowNockMs(
        gun and gun:getType(),
        archery,
        character:getMoodles():getMoodleLevel(MoodleType.PANIC),
        RadArchery.wornQuiver(character) ~= nil)
    if ms == nil then return nil end

    local speed = RadArchery.bowNockSpeed(ms)
    character:setVariable("ReloadSpeed", speed)

    -- WHY THIS DIAGNOSTIC EXISTS. "The nock does not speed up at Archery 10" has exactly two
    -- causes and they need opposite fixes: the perk level is not reaching the arithmetic, or
    -- it is and NockArcheryPerLevel is too small to feel. Nothing on screen tells them apart
    -- -- a nock that is 21% quicker looks much like one that is not quicker at all. Reading
    -- the level back is the only way to know which one you have.
    if RadArchery.Debug then
        print(string.format(
            "[RadArchery] nock %s: Archery %d, panic %d, quiver %s -> %.0f ms, ReloadSpeed %.2f",
            tostring(gun and gun:getType()), archery,
            character:getMoodles():getMoodleLevel(MoodleType.PANIC),
            tostring(RadArchery.wornQuiver(character) ~= nil), ms, speed))
    end

    return ms
end

-- When the server hands the arrow back during an un-nock. UnloadBow.xml puts its
-- playReloadSound event at m_Time = Start, so single-player returns the arrow as the animation
-- BEGINS; this is the server's stand-in for that. It only has to beat the SHORTEST nock the
-- curve can produce, because ISUnloadBulletsFromFirearm:animEvent only sets unloadFinished once
-- the count has reached zero (:88-94) -- fire them in the wrong order and the un-nock waits a
-- whole extra cycle.
--
-- Emulated events REPEAT every duration until the action ends (AnimEventEmulator.update, and
-- LuaManager.java:10173-10178 passes isOnce = false), which is how vanilla empties a shotgun one
-- shell per fire. Harmless at MaxAmmo 1: the second fire finds the bow already empty and returns
-- at RadArcheryUnnockAction:animEvent's own count guard. Do NOT set this to 0 -- that would fire
-- it every server tick.
RadArchery.UnnockReturnMs = 100

-- WHAT THE AMMO COUNT SHOULD BE ONE SHOT LATER, or nil for "do not touch it".
--
-- A MIRROR OF VANILLA'S GUARD BLOCK, and it exists because on a multiplayer CLIENT vanilla
-- deliberately does not run it. ISReloadWeaponAction.onShoot (:499-513) reads:
--
--     if not weapon:isRackAfterShoot() then
--         ...
--         if weapon:getCurrentAmmoCount() >= weapon:getAmmoPerShoot() then
--             ...
--             if not isClient() then
--                 weapon:setCurrentAmmoCount(weapon:getCurrentAmmoCount() - weapon:getAmmoPerShoot())
--             end
--
-- so an MP client's copy of the bow reads "still nocked" for a full round trip, until the
-- server's syncHandWeaponFields lands. That window is normally invisible. It stopped being
-- invisible when the bow loses a point of condition in the same frame: the condition loss runs
-- client-side only (CombatManager.attackCollisionCheck is reached solely from
-- SwipeStatePlayer.java:289, gated on IsoPlayer.isLocalPlayer), and reduceCondition ends in
-- syncItemFields() (InventoryItem.java:4791-4794) -- a SyncItemFieldsPacket that carries
-- currentAmmoCount (:57, :127) and that the server applies without question
-- (processServer, :520, verified against projectzomboid.jar). The client's stale 1 overwrites
-- the server's correct 0, nothing rebroadcasts it back (processServer only relays for a
-- container with a null parent, i.e. the floor), and the bow is unnockable for the rest of the
-- session: RadArcheryNockAction:initVars computes `MaxAmmo - currentAmmoCount` = 0 on the
-- server and serverStart forceCompletes. Reported 2026-08-26 as "when the bow loses durability
-- you become unable to reload until you unequip and re-equip" -- the unequip being
-- RadArcheryUnequip's DOOR 1, which zeroes the count server-side and hands the phantom arrow
-- back. tools/shot-ammo-sync-test.lua replays the whole sequence.
--
-- WHY A MIRROR AND NOT SOMETHING CLEVERER. The packet is Java and there is no Lua hook on it,
-- so the only reachable layer is the staleness itself. Vanilla's design treats a client's item
-- fields as authoritative on this path, which means the client's copy has to be RIGHT at all
-- times -- and the value it should hold is exactly the one the server is about to compute.
-- Mirroring the guards rather than just subtracting is what keeps that true: a rack-after-shoot
-- weapon is spent by ISRackFirearm instead (:499-500), and decrementing it here would spend the
-- round twice.
--
-- PURE ON PURPOSE, like RadArchery.strainPerShot -- numbers in, number out, no engine objects --
-- because the failure this guards against is a silent off-by-one on a host the developer is not
-- sitting at. Garbage is inert rather than an error: the handler runs on every
-- OnWeaponSwingHitPoint the local player produces.
function RadArchery.ammoAfterShot(current, perShot, rackAfterShoot)
    if rackAfterShoot then return nil end
    if type(current) ~= "number" or type(perShot) ~= "number" then return nil end
    if perShot <= 0 then return nil end
    if current < perShot then return nil end
    return current - perShot
end

-- Archery-skill accuracy scaling, one row per bow.
--
-- These numbers are DUPLICATED from each bow's own script fields, because
-- scripting/objects/Item.java declares hitChance and the three aimingPerk* fields as bare
-- public fields (:214-218) with no getters; criticalChance is declared separately, also with
-- no getter, at :88. None of these specific fields are readable as public fields from Kahlua
-- either -- that combination (no getter, not Kahlua-visible) is why the values are duplicated
-- here rather than read live. This is NOT a blanket "Item has no getters" situation: Item.
-- getMaxRange() does exist (:790-798), and RadArcheryBow.lua already reads
-- getMinDamage()/getMaxDamage() straight off getScriptItem() for damage bonuses.
--
--   hitChance / crit / maxRange -> the bow's HitChance / CriticalChance / MaxRange
--   *PerLevel                   -> the bow's AimingPerk{HitChance,Crit,Range}Modifier
--
-- Drift here is silent. ALWAYS run `python tools/archery-skill-audit.py` after editing
-- either this table or a bow script. ADD EVERY NEW BOW.
-- Every color variant within a tier is mechanically identical -- the colors differ only by
-- texture -- so all eight normal rows carry one set of numbers and all eight heavy rows
-- another. Change a tier's balance in ALL of that tier's rows and in ALL of its scripts, or
-- the audit will fail on the ones you missed.
RadArchery.BowArcheryScaling = {
    CrudeCarvedBow         = { hitChance = 26, hitChancePerLevel = 4, crit = 18, critPerLevel = 6, maxRange = 15.0, rangePerLevel = 1 },
    CarvedBow              = { hitChance = 34, hitChancePerLevel = 4, crit = 24, critPerLevel = 6, maxRange = 18.0, rangePerLevel = 1 },
    FineCarvedBow          = { hitChance = 40, hitChancePerLevel = 5, crit = 28, critPerLevel = 8, maxRange = 19.0, rangePerLevel = 1 },

    CompoundBowRed         = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowBlue        = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowGreen       = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowTan         = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowWhite       = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowBlack       = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowYellow      = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowPink        = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },

    CompoundBowHeavyRed    = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
    CompoundBowHeavyBlue   = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
    CompoundBowHeavyGreen  = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
    CompoundBowHeavyTan    = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
    CompoundBowHeavyWhite  = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
    CompoundBowHeavyBlack  = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
    CompoundBowHeavyYellow = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
    CompoundBowHeavyPink   = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
}

-- ---------------------------------------------------------------------------------------
-- Bow muscle strain: drawing a bow tires the arms.
-- ---------------------------------------------------------------------------------------
--
-- THE ENGINE ALREADY DID THIS, BADLY, AND WE TOOK IT OVER. Every bow ships
-- IsAimedFirearm = TRUE, so before this feature each shot ran the firearm branch of
-- IsoGameCharacter.addCombatMuscleStrain (:16987-17002) and added arm stiffness on its own.
-- Two things were wrong with it and neither could be tuned from a script field:
--
--   1. IT SCALED OFF AIMING, THE ONE SKILL THIS MOD REMOVED FROM BOWS. Both terms read it --
--      HandWeapon.getRecoilDelay(owner) (:1571-1578, the 1 - Aiming/40 factor) and
--      HandWeapon.muscleStrainMod (:820-825, the 1 - Aiming * 0.075 factor). A player who
--      levelled Archery to 10 and never touched a gun got no relief at all, while a
--      rifle-trained character picking up a bow for the first time did. lua/client/
--      RadArcheryAiming.lua carried this as an accepted limitation; this is the fix.
--
--   2. THE LADDER RAN BACKWARDS. Strain was driven by the bow RecoilDelay, which is a
--      HANDLING stat and descends with bow quality on this mod curve (crude 25, carved 24,
--      fine 22, compound 19, heavy compound 18). So the 2.5 kg heavy compound with the
--      highest draw weight was the LEAST tiring bow in the mod to shoot -- 0.47 pain per shot
--      against the crude bow 0.65.
--
-- HOW WE TOOK IT OVER, and why it is clean rather than a fight: every bow script now
-- declares StrainModifier = 0. muscleStrainMod ends in `* getStrainModifier()` (:824), so the
-- whole term becomes 0, and the firearm branch guards its application behind
-- `if (value != 0.0F)` (:16997) -- the engine therefore does literally nothing for a bow, no
-- stiffness and no call. Item.strainModifier has exactly ONE consumer in the engine,
-- muscleStrainMod (InventoryItem.java:4761 -> HandWeapon.java:824), and its only other call
-- site is the melee branch at :17034, which additionally requires !weapon.isRanged() and is
-- structurally unreachable for a bow. So zeroing it has no other effect anywhere.
--
-- lua/client/RadArcheryStrainShot.lua then applies the numbers below on each shot. A previous
-- note in RadArcheryAiming.lua concluded no value of StrainModifier could help "without also
-- changing the base strain rate" -- true, and beside the point once we stopped trying to
-- correct the engine number and started replacing it.

-- Base stiffness one shot adds to each PRIMARY arm part, before skill, strength and the
-- sandbox factors. Keyed to DRAW WEIGHT, which is what actually tires an archer -- deliberately
-- not to RecoilDelay, whose descending curve caused defect 2 above.
--
-- CALIBRATION. The only figure a player can perceive is how many shots it takes to raise the
-- Pain moodle, because arm stiffness has no other gameplay effect in Build 42 -- tracing every
-- consumer of getAdditionalPain(true), arms feed the Pain moodle and nothing else; the run-speed
-- term reads UpperLeg_L (IsoGameCharacter.java:10271) and the crawler-lunge term reads
-- Torso_Lower (:14760). Converting through the engine own constants -- stiffness/3.5
-- (BodyPart.java:1110), the per-part pain modifiers (hand 0.5, forearm 0.6, upper arm 0.6) and
-- the moodle level-1 threshold of 10 (MoodleStat.java:20) -- one shot at base B costs
-- B * 1.81/3.5 pain, so the moodle lands after 19.34 / B shots.
--
-- CarvedBow 1.30 is therefore the ~15-shot reference the feature was specified against, at
-- Archery 0 with Strength 5, firing continuously. Everything else is placed relative to it:
--
--     CrudeCarvedBow  1.15  ~16.8 shots      CompoundBow*        1.50  ~12.9 shots
--     CarvedBow       1.30  ~14.9 shots      CompoundBowHeavy*   1.70  ~11.4 shots
--     FineCarvedBow   1.35  ~14.3 shots
--
-- Those counts IGNORE DECAY and so are the floor, not the estimate: stiffness bleeds off at
-- 0.002 x the frame multiplier every tick (BodyPart.java:467-474), so anything short of
-- continuous fire takes longer. The moodle also lags its own trigger -- pain rises toward its
-- target at (target - current)/500 per tick but drops to it instantly (BodyDamage.java:2366-2370)
-- -- so the shot that crosses the threshold sets the moodle up and it fades in over the next
-- few seconds. That is engine behaviour, not a bug in these numbers.
--
-- EVERY COLOUR OF A TIER MUST CARRY THE SAME NUMBER. The colours differ only by texture, so a
-- single-colour retune is a bug. ADD EVERY NEW BOW -- a bow missing from this table strains
-- nothing at all, silently, which is exactly the shape of failure the audits exist to catch.
-- Run `luajit tools/bow-strain-test.lua` and `python tools/bow-strain-audit.py` after editing.
RadArchery.BowStrain = {
    CrudeCarvedBow         = 1.15,
    CarvedBow              = 1.30,
    FineCarvedBow          = 1.35,

    CompoundBowRed         = 1.50,
    CompoundBowBlue        = 1.50,
    CompoundBowGreen       = 1.50,
    CompoundBowTan         = 1.50,
    CompoundBowWhite       = 1.50,
    CompoundBowBlack       = 1.50,
    CompoundBowYellow      = 1.50,
    CompoundBowPink        = 1.50,

    CompoundBowHeavyRed    = 1.70,
    CompoundBowHeavyBlue   = 1.70,
    CompoundBowHeavyGreen  = 1.70,
    CompoundBowHeavyTan    = 1.70,
    CompoundBowHeavyWhite  = 1.70,
    CompoundBowHeavyBlack  = 1.70,
    CompoundBowHeavyYellow = 1.70,
    CompoundBowHeavyPink   = 1.70,
}

-- WHICH PARTS, AND WHY THESE EXACT ONES. Copied from the engine firearm branch
-- (IsoGameCharacter.java:16998-17002): full strain to the right hand, forearm and upper arm,
-- and a tenth of it to the left hand and forearm. The engine gates that off-hand share behind
-- `getSecondaryHandItem() == weapon`, which is always TRUE for a bow -- every bow ships
-- RequiresEquippedBothHands = TRUE and TwoHandWeapon = TRUE -- so it is unconditional here.
--
-- Kept as STRINGS, resolved to BodyPartType at apply time. That is what lets the pure formula
-- and tools/bow-strain-test.lua run outside the game at all; the engine enum does not exist in
-- a bare luajit.
--
-- Do not "simplify" this to both arms equally. We are replacing the firearm branch, not adding
-- beside it, so a bow that strained a different arm than every gun in the game would read as a
-- bug to any player who noticed.
RadArchery.StrainParts        = { "Hand_R", "ForeArm_R", "UpperArm_R" }
RadArchery.StrainPartsOffHand = { "Hand_L", "ForeArm_L" }
RadArchery.StrainOffHandRatio = 0.1

-- Archery relief per level. Ten levels halve the cost of a shot, which is the "subtle,
-- nothing crazy" the feature was asked for -- compare vanilla own skill term, which is
-- steeper (1 - skill * 0.075, i.e. -75% at level 10) and stacks a second reduction through
-- getRecoilDelay on top.
RadArchery.StrainArcheryPerLevel = 0.05

-- Default for the RadArchery.BowStrainFactor sandbox option, as a PERCENT. Mirrors the
-- `default` in 42/media/sandbox-options.txt and is the fallback used whenever the option
-- cannot be read -- tools/bow-strain-audit.py fails on any drift between the two, the same
-- contract BowArrows[*].recoverChance has.
RadArchery.BowStrainFactorDefault = 100

-- Effective bow-strain percent, 0..1000. Same shape and the same reasoning as
-- getRecoverChance above: the type check is load-bearing rather than defensive noise, because
-- a non-numeric value compared with `<` against a number is a hard error in Lua and this runs
-- on every shot.
--
-- THE CLAMP AT ZERO IS NOT COSMETIC. A negative factor would produce a negative stiffness, and
-- addStiffness would then SUBTRACT (BodyPart.java:1942-1944 clamps the part to 0..100 but
-- happily accepts a negative delta) -- turning the bow into something that cures fatigue from
-- every other source. The settings UI cannot produce one, but a hand-edited
-- <server>_SandboxVars.lua or another mod writing the table can.
function RadArchery.getBowStrainFactor()
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and vars.BowStrainFactor
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 1000 then return 1000 end
        return value
    end
    return RadArchery.BowStrainFactorDefault
end

-- Stiffness one shot of `bowType` adds to each PRIMARY arm part, for a character at these
-- perk levels. The off-hand parts get this value times StrainOffHandRatio.
--
-- PURE ON PURPOSE -- numbers in, a number out, no engine objects. Arm stiffness is invisible
-- until it crosses the Pain moodle threshold about fifteen shots later, so a wrong coefficient
-- here is indistinguishable from a right one by playing; keeping it pure is what lets
-- tools/bow-strain-test.lua assert the whole curve offline. Callers pass
-- character:getPerkLevel(...) results in.
--
-- An unknown or nil bowType returns 0 rather than a default. The handlers gate on
-- RadArchery.Bows before calling, so arriving here with anything else means that gate broke,
-- and an inert 0 is a far better failure than straining the player arm on every axe swing.
--
-- THE PERK LEVELS ARE CLAMPED, and that is not paranoia about getPerkLevel. Strength above 10
-- makes (15 - Strength)/10 negative, which is the healing-strain sign bug the factor clamp
-- above also guards; the debug menu, another mod, or a hand-edited save can all produce one.
--
-- VANILLA MuscleStrainFactor IS OBEYED, non-negotiably. Every strain site in the engine is
-- gated on it (IsoGameCharacter.java:16996, :17057, :17067, :17084), so ignoring it would make
-- bows the one weapon still straining on a server whose owner turned strain off. Note the
-- fallback when it is unreadable is 1.0, NOT 0 -- a silent degrade to "no strain ever" would
-- look exactly like the feature failing to install.
function RadArchery.strainPerShot(bowType, archeryLevel, strengthLevel)
    local base = bowType and RadArchery.BowStrain[bowType]
    if type(base) ~= "number" then return 0 end

    local function clampLevel(level)
        if type(level) ~= "number" then return 0 end
        if level < 0 then return 0 end
        if level > 10 then return 10 end
        return level
    end

    local archery = clampLevel(archeryLevel)
    local strength = clampLevel(strengthLevel)

    -- Vanilla own strength curve, verbatim from the firearm branch (:16991) and from every
    -- other strain site in addCombatMuscleStrain. Strength 5 is the neutral 1.0 the bases
    -- above are calibrated against.
    local strengthScale = (15 - strength) / 10

    local skillScale = 1 - archery * RadArchery.StrainArcheryPerLevel
    if skillScale < 0 then skillScale = 0 end

    local muscleStrainFactor = SandboxVars and SandboxVars.MuscleStrainFactor
    if type(muscleStrainFactor) ~= "number" then
        muscleStrainFactor = 1.0
    elseif muscleStrainFactor < 0 then
        muscleStrainFactor = 0
    end

    return base * skillScale * strengthScale * muscleStrainFactor
        * (RadArchery.getBowStrainFactor() / 100)
end

-- Quivers ------------------------------------------------------------------------------
--
-- WHICH WORN ITEMS ARE QUIVERS. That is all this table is. Every quiver lookup in the mod
-- is a membership test against it -- RadArchery.wornQuiver, the display handler, the accept
-- function's callers -- so a second quiver type is picked up everywhere by adding a key
-- here and nothing else.
--
-- IT NO LONGER CARRIES A COUNT. Each row used to read `{ capacity = 15 }`, enforced by
-- AcceptItemFunction.RadArchery_Quiver. Removed 2026-08-21: a client-side cap cannot hold in
-- multiplayer, because ISInventoryTransferAction:isValid returns true at :75 for any MP
-- client and never reaches the isItemAllowed call at :117 -- so dragging ignored the cap
-- while un-nocking obeyed it, and an overfilled quiver stopped accepting returned arrows.
-- How many arrows fit is now the item script's `Capacity =` weight budget, which the engine
-- applies uniformly. See lua/server/RadArcheryQuiver.lua for the full account.
--
-- The rows stay tables rather than `true` so a future per-quiver property has somewhere to
-- go without touching every membership test.
RadArchery.Quivers = {
    LeatherQuiver = {},
}

-- How many arrows the character is SEEN to carry. Descending by `min`; first match wins.
--
-- Buckets: 1 / 2 / 3 / 4 / 5-6 / 7-9 / 10+. The top tier is deliberately open-ended, so a
-- later quiver with a larger capacity needs no new mesh and no change here.
--
-- THE PROP SUFFIX IS THE ARROW COUNT ITS MESH DRAWS, so every closed bucket reads
-- `min = N, prop = ..._0N`. That identity is what makes the ladder checkable by eye, and it
-- did NOT hold before 2026-08-22: five meshes covered the whole range and _05 was the 10+
-- bundle. Only the two open-topped tiers, 7-9 and 10+, name a count they can exceed.
--
-- These are display buckets, NOT balance numbers -- but they are still checked offline by
-- luajit tools/quiver-prop-test.lua, because a wrong boundary renders a perfectly
-- plausible bundle and cannot be told from a right one by playing.
RadArchery.QuiverArrowTiers = {
    { min = 10, prop = "RadArcheryQuiverArrows_10" },
    { min = 7,  prop = "RadArcheryQuiverArrows_07" },
    { min = 5,  prop = "RadArcheryQuiverArrows_05" },
    { min = 4,  prop = "RadArcheryQuiverArrows_04" },
    { min = 3,  prop = "RadArcheryQuiverArrows_03" },
    { min = 2,  prop = "RadArcheryQuiverArrows_02" },
    { min = 1,  prop = "RadArcheryQuiverArrows_01" },
}

-- The display prop for a given arrow count, or nil when nothing should be worn.
--
-- Pure: a number in, a string or nil out, no engine objects. That is what lets
-- tools/quiver-prop-test.lua assert every boundary with no game running.
function RadArchery.quiverProp(count)
    if type(count) ~= "number" or count <= 0 then return nil end
    for _, tier in ipairs(RadArchery.QuiverArrowTiers) do
        if count >= tier.min then return tier.prop end
    end
    return nil
end
