-- Archery replaces Aiming as the skill that drives bow accuracy.
--
-- Only three Aiming effects route through per-weapon fields, so only these three can be
-- moved from one skill to the other:
--
--   hit chance   CombatManager.java:2652  hitChance += getAimingPerkHitChanceModifier() * perkLevel(Aiming)
--   crit chance  IsoPlayer.java:3854      var14    += getAimingPerkCritModifier()      * perkLevel(Aiming)
--   max range    HandWeapon.java:966      maxRange  + getAimingPerkRangeModifier()     * (perkLevel(Aiming) / 2)
--
-- We zero those three weapon fields (so the Aiming level contributes nothing) and fold an
-- Archery-scaled bonus into the weapon's base HitChance / CriticalChance / MaxRange instead.
-- The base values and per-level rates come from RadArchery.BowArcheryScaling rather than the
-- script item, because Item.java exposes those fields with no getters -- see the registry
-- comment. They mirror each bow's own script values, so hit chance and crit follow the same
-- curve Aiming would have produced. MaxRange does NOT: see "RANGE BONUS LEAKS INTO TARGET
-- ACQUISITION" below -- that divergence is deliberate, not a bug.
--
-- RANGE BONUS LEAKS INTO TARGET ACQUISITION -- deliberate, kept on purpose, not a bug.
-- Vanilla's AimingPerkRangeModifier only ever enters play through the owner-aware
-- HandWeapon.getMaxRange(owner) overload (HandWeapon.java:966), which CombatManager calls when
-- actually firing (e.g. CombatManager.java:3584). Target ACQUISITION -- the candidate-target
-- list CombatManager rebuilds every tick -- instead calls the raw, no-arg weapon.getMaxRange()
-- multiplied by weapon.getRangeMod(owner) (CombatManager.java:1404). getRangeMod
-- (HandWeapon.java:516-529) returns 1.0 for anything that isn't a high-level Blunt/Axe/Spear
-- melee weapon, so for a bow it is always 1.0 -- the raw field is exactly what target
-- acquisition uses. Because we fold the Archery range bonus into the base MaxRange field
-- itself, rather than leaving it in AimingPerkRangeModifier where vanilla keeps it, that raw
-- getMaxRange() sees the scaled value too. So, UNLIKE vanilla Aiming, Archery extends how far a
-- bow can ACQUIRE targets, not just how far it can fire once aiming: at Archery 10
-- CompoundBowHeavyRed (base MaxRange 26, +1/level) acquires targets to 31 tiles instead of
-- vanilla's 26. This has
-- been reviewed and the buff is being KEPT -- do not "fix" scaleBow() by routing the range
-- bonus back through AimingPerkRangeModifier.
--
-- AimingPerkMinAngleModifier is zeroed too, but it is NOT a lever: it is applied only at
-- IsoGameCharacter.java:8643-8644, which feeds the LineDrawer calls that draw the aim
-- outline. Real target selection uses the raw getMinAngle() (CombatManager.java:1407, :1585;
-- IsoLivingCharacter.java:107). Zeroing it just stops the drawn cone widening with a skill
-- that no longer applies to bows. MinAngle itself is deliberately left at its script value --
-- changing it would be a real targeting buff that vanilla never grants.
--
-- NOT removable, and knowingly left reading Aiming: recoil variance
-- (IsoGameCharacter.java:1246), recoil delay (HandWeapon.java:1576), aim sway
-- (IsoGameCharacter.java:11792 -- and a second, distinct Aiming term earlier in that same
-- updateAimingDelay at IsoGameCharacter.java:11784), effective sight range
-- (HandWeapon.java:1887, :1902), the wind penalty (CombatManager.java:2592), the
-- (aiming + nimble) / 40 hit-chance penalty scale (CombatManager.java:2536), a PvP ranged
-- crit term (CombatManager.java:3312), and animals shot with a bow bleeding out faster
-- (IsoAnimal.java:1166: dropDeadTimer /= 1 + perkLevel(Aiming) / 10). All read the perk off the
-- CHARACTER, with no weapon field in between. A rifle-trained character therefore still holds
-- a bow marginally steadier, and kills animals with it faster too.
--
-- RESOLVED 2026-08-18 -- muscleStrainMod. This was recorded here for months as an accepted
-- limitation, on the reasoning that "StrainModifier scales the WHOLE term, so no value of it
-- can cancel just the skill factor without also changing the base strain rate". That is true,
-- and it was the wrong thing to want: the answer was to stop correcting the engine's number and
-- replace it outright.
--
-- The problem it described was real. HandWeapon.getPerk() (:804, ranged branch at :816) returns
-- Perks.Aiming for ANY ranged weapon category, bows included; that feeds getWeaponSkill() (:827)
-- and muscleStrainMod() (:820: mod = (1 - skill * 0.075) * getStrainModifier()), which
-- IsoGameCharacter's arm-strain math consumes at :16990 inside the branch gated on
-- weapon.isAimedFirearm() (:16987) -- TRUE for every bow. So Aiming, and only Aiming, reduced
-- the arm strain of drawing a bow. (The second muscleStrainMod() call at :17034 sits in the
-- mutually-exclusive melee `else if`, which additionally requires !weapon.isRanged() and is
-- unreachable for a bow.)
--
-- Every bow now ships StrainModifier = 0, which makes that whole product 0, and the branch
-- applies nothing at all when it is (`if (value != 0.0F)`, :16997). The engine contributes no
-- bow strain whatsoever, and lua/client/RadArcheryStrainShot.lua applies an Archery-scaled
-- replacement instead. NOTHING IN THIS FILE IS INVOLVED -- strain is not one of the three
-- per-weapon fields above, so do not add it here. See .claude/rules/muscle-strain.md.
--
-- HIT CHANCE CAPS AT 95. CombatManager.java:2651 reads min(weapon.getHitChance(), 95)
-- (MAXIMUM_START_TO_HIT_CHANCE, combat/CombatConfigKey.java:28) BEFORE adding the perk
-- modifier, so a bonus folded into the base saturates where vanilla's post-clamp modifier
-- would not. Two bows are affected: CompoundBowRed reaches the cap at Archery 9 and
-- CompoundBowHeavyRed reaches it at Archery 8; each stops improving there once capped, while
-- crit and range keep climbing. Accepted; see the design spec.
--
-- SCALED VALUES PERSIST ON THE ITEM -- known, accepted, cosmetic limitation. HandWeapon
-- serialises maxRange and hitChance, so a bow scaled at Archery 10 keeps e.g. 105 / 31 across
-- save/load and in inventory until the next OnEquipPrimary/Secondary or OnPlayerUpdate tick
-- recomputes it. A stashed bow's tooltip can therefore show already-scaled values, and a nil
-- Perks.Archery does NOT leave an already-scaled bow at its base stats -- it freezes at
-- whatever was last applied. This self-corrects the moment the bow is next equipped; no
-- restore-on-unequip path is planned.
--
-- Separate file from RadArcheryBow.lua on purpose: that handler already carries three jobs
-- and touches damage and ammo, which are disjoint from the three fields written here, so
-- both can tick every frame without interfering.

require "RadArcheryRegistry"

-- Debug: set true to log the computed values every tick; false for release.
local DEBUG = false

-- Reset-then-apply on every tick: recompute from the registry base each time rather than
-- accumulating, so unequipping, de-levelling or a debug level change always restores cleanly.
local function scaleBow(weapon, character)
    if weapon == nil or weapon.getType == nil or Perks.Archery == nil then return end

    local scaling = RadArchery.BowArcheryScaling[weapon:getType()]
    if scaling == nil then return end

    local level = character:getPerkLevel(Perks.Archery)

    -- The nocked arrow's flat hit-chance bonus, 0 when nothing resolves. Read fresh every tick
    -- rather than cached, because the player can nock a different arrow at any time.
    --
    -- This is the ONLY place hitBonus is applied. RadArcheryBow.lua ticks on the same bow every
    -- frame and the two only coexist because they write disjoint fields (accuracy here,
    -- damage/ammo there); an accuracy term in the damage handler would have them fighting over
    -- HitChance on alternating ticks.
    local arrow = RadArchery.loadedArrow(weapon)
    local arrowHit = arrow and arrow.hitBonus or 0

    -- setHitChance takes an int (HandWeapon.java:1547), hence the floor.
    -- The arrow term is added to the BASE here rather than left on a perk modifier, so it
    -- is subject to the 95 clamp documented above: on a bow already at the cap it does
    -- nothing. That is expected -- it is meant to matter early and on the carved bows.
    weapon:setHitChance(math.floor(scaling.hitChance + scaling.hitChancePerLevel * level + arrowHit))
    weapon:setCriticalChance(scaling.crit + scaling.critPerLevel * level)
    weapon:setMaxRange(scaling.maxRange + scaling.rangePerLevel * (level / 2))

    weapon:setAimingPerkHitChanceModifier(0)
    weapon:setAimingPerkCritModifier(0)
    weapon:setAimingPerkRangeModifier(0)
    weapon:setAimingPerkMinAngleModifier(0)

    if DEBUG then
        print("[RadArchery] archery=" .. tostring(level)
            .. " hitChance=" .. tostring(weapon:getHitChance())
            .. " crit=" .. tostring(weapon:getCriticalChance())
            .. " maxRange=" .. tostring(weapon:getMaxRange()))
    end
end

local function onEquip(player, item)
    scaleBow(item, player)
end

local function onPlayerUpdate(player)
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end
    scaleBow(player:getPrimaryHandItem(), player)
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
