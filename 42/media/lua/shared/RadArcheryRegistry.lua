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

-- The recovery ladder rises monotonically: 25 / 40 / 50 / 50 / 55 / 90. `tipped` moved from
-- 35 to 55 on 2026-08-11 because it cannot sit below `fine`, and it lands above stone and
-- bone because a metal shard survives an impact that chips flint or snaps bone. The
-- counterweight is damage -- stone and bone out-damage it, a knapped point being sharper and
-- wider than a scrap shard. Urban players get durability, rural players get damage; the two
-- heads are a genuine choice, not a strict ordering. `carved` moved 15 -> 25 in the same pass.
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
RadArchery.BowArrowPreference = { "hunting", "stone", "bone", "tipped", "fine", "carved" }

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

-- When the server should end a bow reload action, in milliseconds, before the ReloadSpeed
-- divide that ISReloadWeaponAction.getReloadTime applies (:69-72). ONE number covers both the
-- nock and the un-nock: LoadBow.xml and UnloadBow.xml are the same clip (UnloadBow just plays
-- Bob_RadReload_Bow with m_AnimReverse) with the same m_BlendTime, so their End events land at
-- the same moment.
--
-- WHY THIS IS NOT VANILLA'S NUMBER. Vanilla hardcodes a duration per weapon class and expects
-- the clip to match it: 1000 ms for the nock (ISReloadWeaponAction.lua:180 -- bows declare
-- WeaponReloadType = handgun, so they land in that else-branch) and 2300 ms for the un-nock
-- (ISUnloadBulletsFromFirearm.lua:40). Bob_RadReload_Bow is 667 ms. That slack is not merely
-- cosmetic on a server -- it is long enough for the anim graph to play the whole thing A SECOND
-- TIME. See RadArcheryNockAction:animEvent for the chain, and note the un-nock's 2300 ms made
-- it the worse of the two.
--
-- 467 = 667 (clip) - 200 (the nodes' m_BlendTime, which AnimNode.getBlendOutTime falls back to
-- because m_BlendOutTime is unset, :256-261). m_EarlyTransitionOut fires a node's End event
-- when the blend-out STARTS, not at the last frame (AnimationTrack.java:425-431), so the
-- client's loadFinished / unloadFinished lands at 467 ms, and this is the number that matches.
--
-- Both sides scale by ReloadSpeed, so this stays aligned across Reloading levels: the client's
-- track advances at speedDelta x real time (AnimationTrack.java:392) while the server divides
-- by the same figure. The residual is 0.2 x (1 - 1/ReloadSpeed) seconds -- 50 ms early at
-- Reloading 0, 89 ms late at Reloading 10. tools/reload-timing-audit.py re-derives this whole
-- number from the clips and the nodes so it cannot drift when the animation is re-authored.
RadArchery.BowActionEndMs = 467

-- When the server hands the arrow back during an un-nock. UnloadBow.xml puts its
-- playReloadSound event at m_Time = Start, so single-player returns the arrow as the animation
-- BEGINS; this is the server's stand-in for that. It only has to beat BowActionEndMs, because
-- ISUnloadBulletsFromFirearm:animEvent only sets unloadFinished once the count has reached zero
-- (:88-94) -- fire them in the wrong order and the un-nock waits a whole extra cycle.
--
-- Emulated events REPEAT every duration until the action ends (AnimEventEmulator.update, and
-- LuaManager.java:10173-10178 passes isOnce = false), which is how vanilla empties a shotgun one
-- shell per fire. Harmless at MaxAmmo 1: the second fire finds the bow already empty and returns
-- at RadArcheryUnnockAction:animEvent's own count guard. Do NOT set this to 0 -- that would fire
-- it every server tick.
RadArchery.UnnockReturnMs = 100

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
