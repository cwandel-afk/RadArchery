-- Applying bow muscle strain to a character, plus the one definition of the client->server
-- command that carries it.
--
-- SHARED because both halves need it and they must not disagree:
--   lua/client/RadArcheryStrainShot.lua    detects the shot and applies the local copy
--   lua/server/RadArcheryStrainCommand.lua applies the server's copy in multiplayer
--
-- THE COMMAND MODULE AND NAME LIVE HERE, IN ONE PLACE, ON PURPOSE. A client that sends
-- "bowStrain" to a server listening for "bowstrain" fails completely silently -- no error, no
-- console line, just no strain on any server, forever. That is the exact failure class this
-- codebase exists to design against, and the cheapest defence is making it impossible to have
-- two spellings. Do not inline these strings into either handler; tools/bow-strain-audit.py
-- fails if either handler carries a literal instead of referencing these.
--
-- The formula itself is NOT here -- it is RadArchery.strainPerShot in RadArcheryRegistry.lua,
-- which is pure so tools/bow-strain-test.lua can assert the whole curve offline. This file is
-- only the part that needs the engine.

require "RadArcheryRegistry"

RadArchery.StrainCommandModule = "RadArchery"
RadArchery.StrainCommandName   = "bowStrain"

-- Adds one shot's worth of arm stiffness to `character` for a shot from `bowType`.
-- Returns the stiffness applied to each primary arm part, or 0 if nothing was applied --
-- the return value is for logging and for the audits, never for control flow.
--
-- WHERE THE PERK LEVELS COME FROM IS LOAD-BEARING IN MULTIPLAYER. They are read off the
-- character passed in, never sent over the wire, so the server scores the shot with its own
-- authoritative view of the player's Archery and Strength. The command carries only which bow
-- fired.
--
-- Perks.Archery may be nil -- 42/media/perks.txt is parsed at startup and a malformed block is
-- DROPPED with only a debug-log warning (CustomPerks.java:98-123). Treating that as Archery 0
-- rather than bailing out is deliberate: the bow should still tire the arms on a game where
-- the skill failed to register, just without the skill relief. getPerkLevel(nil) would error.
function RadArchery.applyBowStrain(character, bowType)
    if character == nil or character.getPerkLevel == nil then return 0 end

    local archery = 0
    if Perks and Perks.Archery then
        archery = character:getPerkLevel(Perks.Archery)
    end
    local strength = character:getPerkLevel(Perks.Strength)

    local strain = RadArchery.strainPerShot(bowType, archery, strength)
    -- Zero is a legitimate, player-chosen outcome here -- MuscleStrainFactor 0 or
    -- BowStrainFactor 0 both mean "no bow strain" -- so returning early is correct rather
    -- than suspicious. Calling addStiffness with 0 would be harmless but pointless.
    if strain <= 0 then return 0 end

    local function strainPart(name, amount)
        -- BodyPartType.FromString RETURNS THE `MAX` SENTINEL FOR AN UNKNOWN NAME, NOT NIL
        -- (BodyPartType.java:254-256, findOrDefault with MAX as the default). So a typo in
        -- RadArchery.StrainParts does not throw and does not return nil -- it resolves to a
        -- sentinel that is not a real body part, and addStiffness would then write to
        -- whatever getBodyPart(MAX) yields. Comparing against MAX is the only way to catch it,
        -- and it is why this is not a one-liner.
        local part = BodyPartType.FromString(name)
        if part == nil or part == BodyPartType.MAX then
            print("[RadArchery] strain SKIPPED for body part " .. tostring(name)
                .. ": BodyPartType.FromString did not resolve it. Check "
                .. "RadArchery.StrainParts in RadArcheryRegistry.lua.")
            return
        end
        -- addStiffness(BodyPartType, float) is declared exactly once on IsoGameCharacter
        -- (:17108), so there is no same-arity overload for Kahlua to pick wrongly between --
        -- worth stating, because that dispatch has cost this mod two releases elsewhere.
        --
        -- Note this is the RAW addStiffness, matching the engine's own firearm branch
        -- (IsoGameCharacter.java:16998-17002) -- NOT addArmMuscleStrain, which multiplies by
        -- 2.5 and re-applies MuscleStrainFactor (:17083-17090). Routing through that helper
        -- would both double-count the sandbox factor strainPerShot already applied and inflate
        -- every number in RadArchery.BowStrain by 2.5x.
        character:addStiffness(part, amount)
    end

    for _, name in ipairs(RadArchery.StrainParts) do
        strainPart(name, strain)
    end
    for _, name in ipairs(RadArchery.StrainPartsOffHand) do
        strainPart(name, strain * RadArchery.StrainOffHandRatio)
    end

    return strain
end
