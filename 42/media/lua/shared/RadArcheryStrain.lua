-- Applies bow muscle strain to a character, and owns the one spelling of the two client->server
-- command names -- two spellings would fail on every server forever, silently.
-- The formulas are in RadArcheryRegistry.lua so they stay testable offline. See muscle-strain.md.

require "RadArcheryRegistry"
local type = type

RadArchery.StrainCommandModule = "RadArchery"
RadArchery.StrainCommandName   = "bowStrain"

-- The hold drain must carry elapsed time: a server never runs lua/client and has no aim clock.
RadArchery.StrainHoldCommandName = "bowStrainHold"

-- The formulas live in RadArcheryRegistry.lua so they stay testable offline. muscle-strain.md.
function RadArchery.strainPerkLevels(character)
    if character == nil or character.getPerkLevel == nil then return nil, nil end

    local archery = 0
    if Perks and Perks.Archery then
        archery = character:getPerkLevel(Perks.Archery)
    end

    return archery, character:getPerkLevel(Perks.Strength)
end

-- Reads perks off `character`, never the wire, and treats a nil Perks.Archery as level 0.
function RadArchery.applyBowStrainAmount(character, amount, offHandAmount, parts, offHandParts)
    if character == nil then return 0 end
    -- A bug tripwire on the registry formulas, not a guard: addStiffness must fail loudly.
    if type(amount) ~= "number" then return 0 end

    -- Zero is a legitimate player choice (MuscleStrainFactor 0), not a suspicious result.
    if amount <= 0 then return 0 end

    local function strainPart(name, partAmount)
        -- FromString returns the MAX sentinel for an unknown name, never nil (muscle-strain.md).
        local part = BodyPartType.FromString(name)
        if part == nil or part == BodyPartType.MAX then
            print("[RadArchery] strain SKIPPED for body part " .. tostring(name)
                .. ": BodyPartType.FromString did not resolve it. Check "
                .. "RadArchery.StrainParts in RadArcheryRegistry.lua.")
            return
        end
        -- The RAW addStiffness -- addArmMuscleStrain would double the sandbox factor and x2.5.
        character:addStiffness(part, partAmount)
    end

    -- Only the HOLD paths compensate the off hand for decay; an impulse has no drain to out-run.
    local offHand = offHandAmount
    if type(offHand) ~= "number" then
        offHand = amount * RadArchery.StrainOffHandRatio
    end

    parts = parts or RadArchery.StrainParts
    for i = 1, #parts do
        strainPart(parts[i], amount)
    end
    offHandParts = offHandParts or RadArchery.StrainPartsOffHand
    for i = 1, #offHandParts do
        strainPart(offHandParts[i], offHand)
    end

    return amount
end

-- One draw impulse for `bowType`. Fires on the aiming RISING EDGE since the 2026-09-02 retune.
function RadArchery.applyBowStrain(character, bowType)
    local archery, strength = RadArchery.strainPerkLevels(character)
    if archery == nil then return 0 end

    return RadArchery.applyBowStrainAmount(
        character, RadArchery.strainDrawImpulse(bowType, archery, strength))
end

-- Does NOT re-clamp elapsedMs: the bound lives once in strainHoldAmount (muscle-strain.md).
function RadArchery.applyBowStrainHold(character, bowType, elapsedMs)
    local archery, strength = RadArchery.strainPerkLevels(character)
    if archery == nil then return 0 end

    return RadArchery.applyBowStrainAmount(
        character,
        RadArchery.strainHoldAmount(bowType, archery, strength, elapsedMs),
        RadArchery.strainHoldOffHandAmount(bowType, archery, strength, elapsedMs))
end
