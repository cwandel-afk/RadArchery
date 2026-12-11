-- Archery replaces Aiming for bow and slingshot accuracy and sight band (the crossbow's too, while
-- that option is on): AimingPerk* zeroed, Archery folded in; the crossbow off, or the slingshot on
-- SlingshotUsesAiming, gets its script's Aiming terms and band back. See archery-skill-aiming.md.

require "RadArcheryRegistry"
local mathFloor = math.floor

-- Debug: set true to log the computed values every tick; false for release.
local DEBUG = false

-- The crossbow: ON mirrors the script's own Aiming terms onto Archery, OFF writes them back.
local function scaleCrossbow(weapon, character, weaponType)
    local on = Perks.Archery ~= nil and RadArchery.getCrossbowUsesArchery()
    local level = on and character:getPerkLevel(Perks.Archery) or 0
    local hit, crit, perkHit, perkCrit, perkRange, perkAngle =
        RadArchery.crossbowAimingStats(weaponType, level, on)
    if hit == nil then return end
    weapon:setHitChance(hit)
    weapon:setCriticalChance(crit)
    weapon:setAimingPerkHitChanceModifier(perkHit)
    weapon:setAimingPerkCritModifier(perkCrit)
    weapon:setAimingPerkRangeModifier(perkRange)
    weapon:setAimingPerkMinAngleModifier(perkAngle)
    -- Written OFF too: the band persists in the save, so only a write restores the script's 2 / 10.
    local sightMin, sightMax = RadArchery.crossbowSightRange(weaponType, level, on)
    if sightMin ~= nil then
        weapon:setMinSightRange(sightMin)
        weapon:setMaxSightRange(sightMax)
    end
end

-- The slingshot on Aiming: the script's own terms back, so the engine adds Aiming's. No level here.
local function scaleSlingshotAiming(weapon, weaponType)
    local arrow = RadArchery.loadedArrow(weapon)
    local rangeMulti = arrow and arrow.rangeMulti or 1.0
    local hit, crit, range, perkHit, perkCrit, perkRange, perkAngle =
        RadArchery.slingshotAimingStats(weaponType, arrow and arrow.hitBonus or 0, rangeMulti)
    if hit == nil then return end
    weapon:setHitChance(hit)
    weapon:setCriticalChance(crit)
    weapon:setMaxRange(range)
    -- Level 0, no Archery term: the engine scales this band by Aiming (HandWeapon.java:1606).
    local sightMin, sightMax = RadArchery.bowSightRange(weaponType, 0, rangeMulti)
    weapon:setMinSightRange(sightMin)
    weapon:setMaxSightRange(sightMax)
    weapon:setAimingPerkHitChanceModifier(perkHit)
    weapon:setAimingPerkCritModifier(perkCrit)
    weapon:setAimingPerkRangeModifier(perkRange)
    weapon:setAimingPerkMinAngleModifier(perkAngle)
end

-- Reset-then-apply every tick, so de-levelling or unequipping always restores cleanly.
local function scaleBow(weapon, character)
    if weapon == nil or weapon.getType == nil then return end
    local weaponType = weapon:getType()
    local scaling = RadArchery.BowArcheryScaling[weaponType]
    if scaling == nil then
        -- Before the perk guard: a crossbow must be restored even when Archery failed to parse.
        if RadArchery.Crossbows[weaponType] ~= nil then
            scaleCrossbow(weapon, character, weaponType)
        end
        return
    end
    -- Before the perk guard: this branch does not depend on Archery existing at all.
    if RadArchery.Slingshots[weaponType] ~= nil and not RadArchery.weaponUsesArchery(weapon) then
        scaleSlingshotAiming(weapon, weaponType)
        return
    end
    if Perks.Archery == nil then return end

    local level = character:getPerkLevel(Perks.Archery)

    -- Read fresh each tick, and applied HERE only -- RadArcheryBow.lua writes disjoint fields.
    local arrow = RadArchery.loadedArrow(weapon)
    local arrowHit = arrow and arrow.hitBonus or 0
    local arrowRange = arrow and arrow.rangeMulti or 1.0

    -- setHitChance takes an int, and the arrow term goes under the 95 clamp on purpose.
    weapon:setHitChance(mathFloor(scaling.hitChance + scaling.hitChancePerLevel * level + arrowHit))
    weapon:setCriticalChance(scaling.crit + RadArchery.archeryCritBonus(level))
    weapon:setMaxRange(RadArchery.effectiveBowRange(weapon:getType(), level, arrowRange))
    -- The script's band is only the server copy's; an omitted key is 0 (Item.java:1642-1643).
    local sightMin, sightMax = RadArchery.bowSightRange(weaponType, level, arrowRange)
    weapon:setMinSightRange(sightMin)
    weapon:setMaxSightRange(sightMax)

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
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end
    scaleBow(player:getPrimaryHandItem(), player)
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
