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
-- comment. They mirror each bow's own script values, so the power curve is unchanged and
-- only the driving skill differs.
--
-- AimingPerkMinAngleModifier is zeroed too, but it is NOT a lever: it is applied only at
-- IsoGameCharacter.java:8643-8644, which feeds the LineDrawer calls that draw the aim
-- outline. Real target selection uses the raw getMinAngle() (CombatManager.java:1407, :1585;
-- IsoLivingCharacter.java:107). Zeroing it just stops the drawn cone widening with a skill
-- that no longer applies to bows. MinAngle itself is deliberately left at its script value --
-- changing it would be a real targeting buff that vanilla never grants.
--
-- NOT removable, and knowingly left reading Aiming: recoil variance
-- (IsoGameCharacter.java:1246), recoil delay (HandWeapon.java:1576), aim sway (:11792),
-- effective sight range (HandWeapon.java:1887, :1902), the wind penalty
-- (CombatManager.java:2592) and the (aiming + nimble) / 40 hit-chance penalty scale
-- (CombatManager.java:2536). All read the perk off the CHARACTER, with no weapon field in
-- between. A rifle-trained character therefore still holds a bow marginally steadier.
--
-- HIT CHANCE CAPS AT 95. CombatManager.java:2651 reads min(weapon.getHitChance(), 95)
-- (MAXIMUM_START_TO_HIT_CHANCE, combat/CombatConfigKey.java:28) BEFORE adding the perk
-- modifier, so a bonus folded into the base saturates where vanilla's post-clamp modifier
-- would not. Only the Hoyt is affected: it reaches the cap at Archery 8 and its hit chance
-- stops improving there, while crit and range keep climbing. Accepted; see the design spec.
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

    -- setHitChance takes an int (HandWeapon.java:1547), hence the floor.
    weapon:setHitChance(math.floor(scaling.hitChance + scaling.hitChancePerLevel * level))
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
    if player ~= getPlayer() then return end
    scaleBow(player:getPrimaryHandItem(), player)
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
