-- Applying bow muscle strain to a character, plus the one definition of the client->server
-- commands that carry it.
--
-- SHARED because both halves need it and they must not disagree:
--   lua/client/RadArcheryStrainDraw.lua    detects the draw and the hold, applies the local copy
--   lua/server/RadArcheryStrainCommand.lua applies the server's copy in multiplayer
--
-- THE COMMAND MODULE AND BOTH NAMES LIVE HERE, IN ONE PLACE, ON PURPOSE. A client that sends
-- "bowStrain" to a server listening for "bowstrain" fails completely silently -- no error, no
-- console line, just no strain on any server, forever. That is the exact failure class this
-- codebase exists to design against, and the cheapest defence is making it impossible to have
-- two spellings. Do not inline these strings into either handler; tools/bow-strain-audit.py
-- fails if either handler carries a literal instead of referencing these.
--
-- The formulas themselves are NOT here -- they are RadArchery.strainDrawImpulse and
-- RadArchery.strainHoldAmount in RadArcheryRegistry.lua, which are pure so
-- tools/bow-strain-test.lua can assert the whole curve offline. This file is only the part that
-- needs the engine.

require "RadArcheryRegistry"

RadArchery.StrainCommandModule = "RadArchery"
RadArchery.StrainCommandName   = "bowStrain"

-- The hold drain's own command, added with the aim-hold retune on 2026-09-02. Wire shape is
-- { bow = <type>, elapsedMs = <clamped server-side by RadArchery.strainHoldAmount> } -- unlike
-- the draw impulse it must carry elapsed time, because a dedicated server never runs lua/client
-- (GameServer.java:1453) and so has no clock on when this player's aim started.
RadArchery.StrainHoldCommandName = "bowStrainHold"

-- Reads Archery and Strength off `character`, or nil, nil if it cannot.
--
-- WHERE THE PERK LEVELS COME FROM IS LOAD-BEARING IN MULTIPLAYER. They are read off the
-- character passed in, never sent over the wire, so the server scores the draw with its own
-- authoritative view of the player's Archery and Strength. The commands carry only which bow,
-- and for the hold, how long.
--
-- Perks.Archery may be nil -- 42/media/perks.txt is parsed at startup and a malformed block is
-- DROPPED with only a debug-log warning (CustomPerks.java:98-123). Treating that as Archery 0
-- rather than bailing out is deliberate: the bow should still tire the arms on a game where
-- the skill failed to register, just without the skill relief. getPerkLevel(nil) would error.
-- Perks.Strength is read unguarded because it is a vanilla perk and always present.
function RadArchery.strainPerkLevels(character)
    if character == nil or character.getPerkLevel == nil then return nil, nil end

    local archery = 0
    if Perks and Perks.Archery then
        archery = character:getPerkLevel(Perks.Archery)
    end

    return archery, character:getPerkLevel(Perks.Strength)
end

-- Adds `amount` of arm stiffness to `character`'s primary arm parts, and a tenth of it to the
-- off-hand parts. Returns the amount applied to each primary part, or 0 if nothing was applied
-- -- the return value is for logging and for the audits, never for control flow.
--
-- TAKES A RAW AMOUNT rather than computing one, because the draw impulse and the hold drain
-- differ only in how the number is arrived at. Everything below this line is identical for both
-- and must stay that way.
function RadArchery.applyBowStrainAmount(character, amount, offHandAmount)
    if character == nil then return 0 end
    -- A non-number would throw on the comparison below, and every caller reaches here through a
    -- registry formula that always returns a number -- so this is a bug tripwire, not a guard on
    -- an engine call. addStiffness itself is NEVER probed for existence: a missing engine method
    -- has to fail loudly rather than degrade into a strain-free bow nobody notices.
    if type(amount) ~= "number" then return 0 end

    -- Zero is a legitimate, player-chosen outcome here -- MuscleStrainFactor 0 or
    -- BowStrainFactor 0 both mean "no bow strain" -- so returning early is correct rather
    -- than suspicious. Calling addStiffness with 0 would be harmless but pointless.
    if amount <= 0 then return 0 end

    local function strainPart(name, partAmount)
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
        -- would both double-count the sandbox factor the registry formulas already applied and
        -- inflate every number in RadArchery.BowStrain by 2.5x.
        character:addStiffness(part, partAmount)
    end

    -- `offHandAmount` is passed by the HOLD paths, which compensate the off hand for the decay
    -- that would otherwise swallow it whole (RadArchery.strainHoldOffHandPerSecond). The draw
    -- impulse passes nothing and falls back to the plain ratio: an impulse is a one-off spike
    -- with no ongoing drain to out-run, so there is nothing there to compensate for.
    local offHand = offHandAmount
    if type(offHand) ~= "number" then
        offHand = amount * RadArchery.StrainOffHandRatio
    end

    for _, name in ipairs(RadArchery.StrainParts) do
        strainPart(name, amount)
    end
    for _, name in ipairs(RadArchery.StrainPartsOffHand) do
        strainPart(name, offHand)
    end

    return amount
end

-- Adds one draw's worth of arm stiffness to `character` for a draw on `bowType`.
--
-- CALLED ON THE AIMING RISING EDGE, not on release -- the aim-hold retune of 2026-09-02 moved
-- the trigger. The signature and return contract are unchanged from the per-shot version so the
-- server command handler did not have to change with it.
function RadArchery.applyBowStrain(character, bowType)
    local archery, strength = RadArchery.strainPerkLevels(character)
    if archery == nil then return 0 end

    return RadArchery.applyBowStrainAmount(
        character, RadArchery.strainDrawImpulse(bowType, archery, strength))
end

-- Adds `elapsedMs` worth of held-aim stiffness to `character` for a hold on `bowType`.
--
-- DOES NOT RE-CLAMP elapsedMs. The clamp that closes the self-heal exploit lives once, inside
-- RadArchery.strainHoldAmount, so this wrapper and any future caller cannot disagree about the
-- bound. See that function's comment for what an unclamped negative report would buy a client.
function RadArchery.applyBowStrainHold(character, bowType, elapsedMs)
    local archery, strength = RadArchery.strainPerkLevels(character)
    if archery == nil then return 0 end

    return RadArchery.applyBowStrainAmount(
        character,
        RadArchery.strainHoldAmount(bowType, archery, strength, elapsedMs),
        RadArchery.strainHoldOffHandAmount(bowType, archery, strength, elapsedMs))
end
