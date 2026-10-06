-- Charges the archer for a bow DRAW (impulse on the aiming rising edge) and the HOLD that
-- follows it (per-second drain). Replaced the per-shot RadArcheryStrainShot.lua on 2026-09-02.
-- Every bow ships StrainModifier = 0, so this is the only thing tiring an archer: muscle-strain.md.

require "RadArcheryStrain"
local getTimestampMs = getTimestampMs
local isClient = isClient

-- Debug: set true to trace each draw/hold in console.txt; false for release.
local DEBUG = false

-- Keyed PER PLAYER: shared state would have one split-screen player's edge suppress the other's.
local aimingBow = {}
-- getTimestampMs() at the last hold report, or at the rising edge before the first one.
local holdReportedAt = {}
-- TEMPORARY DIAGNOSTIC state, 2026-09-03 -- the rising edge, which holdReportedAt cannot be.
local probeStartedAt = {}
local probedAt = {}

local function isBow(item)
    return item and item.getType and RadArchery.Bows[item:getType()] ~= nil
end

-- Both hosts applying is not double-counting: separate BodyDamage objects, replaced not merged.
local function chargeImpulse(player, bowType)
    local applied = RadArchery.applyBowStrain(player, bowType)

    if isClient() then
        -- FOUR ARGUMENTS selects the player-aware overload; only the bow type crosses the wire.
        sendClientCommand(player, RadArchery.StrainCommandModule, RadArchery.StrainCommandName,
                          { bow = bowType })
    end

    if DEBUG then
        print("[RadArchery] bow draw strain " .. tostring(bowType) .. " -> "
            .. string.format("%.3f", applied) .. " per arm part"
            .. (isClient() and " (local copy; command sent to server)" or " (single player)"))
    end
end

-- One frame of the hold drain, local copy only. GameTime multiplier, because this is per FRAME.
local function localHoldTick(player, bowType)
    local archery, strength = RadArchery.strainPerkLevels(player)
    if archery == nil then return end

    local rate = RadArchery.strainHoldPerSecond(bowType, archery, strength)
    local multiplier = GameTime.getInstance():getMultiplier()
    local amount = RadArchery.strainHoldFrameAmount(rate, multiplier)

    RadArchery.applyBowStrainAmount(
        player, amount, RadArchery.strainHoldOffHandFrameAmount(rate, multiplier))

    -- Returned for the TEMPORARY DIAGNOSTIC probe only (2026-09-03); no caller depends on it.
    return amount, rate
end

-- Tells the server how long the bead has been held. The <= 0 skip only avoids an empty packet.
local function reportHold(player, bowType, elapsedMs)
    if elapsedMs <= 0 then return end

    sendClientCommand(player, RadArchery.StrainCommandModule, RadArchery.StrainHoldCommandName,
                      { bow = bowType, elapsedMs = elapsedMs })
end

-- TEMPORARY DIAGNOSTIC, 2026-09-03 -- REMOVE BEFORE RELEASE; checklist is in muscle-strain.md.

-- painModifier per part, duplicated from BodyPartType.java rather than read back.
local PROBE_PARTS = {
    { name = "Hand_R",    painMod = 0.5 },
    { name = "ForeArm_R", painMod = 0.6 },
    { name = "UpperArm_R", painMod = 0.6 },
    { name = "Hand_L",    painMod = 0.5 },
    { name = "ForeArm_L", painMod = 0.6 },
}

local function probeHold(player, bowType, elapsedMs, frameAmount, ratePerSecond)
    local damage = player:getBodyDamage()
    if damage == nil then
        print("[RadArchery probe] getBodyDamage() returned nil -- cannot read stiffness.")
        return
    end

    local readings, contribution = {}, 0.0
    for _, entry in ipairs(PROBE_PARTS) do
        local partType = BodyPartType.FromString(entry.name)
        if partType ~= nil and partType ~= BodyPartType.MAX then
            local stiffness = damage:getBodyPart(partType):getStiffness()
            -- BodyPart.java:1110 then BodyDamage.java:2362-2363 (muscle-strain.md).
            contribution = contribution + stiffness / 3.5 * entry.painMod
            table.insert(readings, entry.name .. "=" .. string.format("%.2f", stiffness))
        else
            table.insert(readings, entry.name .. "=UNRESOLVED")
        end
    end

    -- God mode wipes stiffness every tick; name it, or a flat curve reads as a broken formula.
    local cheatsOn = ""
    if player.isGodMod and player:isGodMod() then
        cheatsOn = " | *** GOD MODE ON -- stiffness is wiped every tick, this reading is void ***"
    elseif player.isInvincible and player:isInvincible() then
        cheatsOn = " | (invincible on -- god mode is the one that wipes stiffness, this is fine)"
    end

    print("[RadArchery probe] " .. tostring(bowType)
        .. " held=" .. string.format("%.1f", elapsedMs / 1000) .. "s"
        .. " rate/s=" .. string.format("%.4f", ratePerSecond or -1)
        .. " frame=" .. string.format("%.5f", frameAmount or -1)
        .. " | stiffness " .. table.concat(readings, " ")
        .. " | painContribution=" .. string.format("%.3f", contribution) .. " (moodle needs > 10)"
        .. " | painMoodleLevel="
        .. tostring(player:getMoodles():getMoodleLevel(MoodleType.PAIN))
        .. cheatsOn)
end
-- ==========================================================================================

local function onPlayerUpdate(player)
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()

    -- Aiming an EMPTY bow costs strain on purpose -- no loadedArrow check here (muscle-strain.md).
    local currentlyAiming = isBow(primary) and player:isAiming()
    local bowType = currentlyAiming and primary:getType() or nil

    if currentlyAiming and aimingBow[player] == nil then
        aimingBow[player] = bowType
        holdReportedAt[player] = getTimestampMs()
        -- Gated on DEBUG: probeHold prints unconditionally, so nil here is what silences it.
        if DEBUG then
            probeStartedAt[player] = holdReportedAt[player]
            probedAt[player] = holdReportedAt[player]
        end
        chargeImpulse(player, bowType)
    elseif not currentlyAiming and aimingBow[player] ~= nil then
        -- Flush the remainder, or a hold under StrainHoldReportMs never reaches the server.
        if isClient() then
            reportHold(player, aimingBow[player], getTimestampMs() - holdReportedAt[player])
        end
        -- TEMPORARY DIAGNOSTIC (2026-09-03) -- the only sample showing the peak reached.
        if probeStartedAt[player] ~= nil then
            probeHold(player, aimingBow[player],
                      getTimestampMs() - probeStartedAt[player], 0, 0)
            probeStartedAt[player] = nil
            probedAt[player] = nil
        end
        aimingBow[player] = nil
        holdReportedAt[player] = nil
    end

    if currentlyAiming then
        local frameAmount, ratePerSecond = localHoldTick(player, bowType)

        -- TEMPORARY DIAGNOSTIC (2026-09-03) -- throttled; unthrottled this is 60+ lines a second.
        if probeStartedAt[player] ~= nil then
            local probeNow = getTimestampMs()
            if probeNow - probedAt[player] >= 1000 then
                probeHold(player, bowType, probeNow - probeStartedAt[player],
                          frameAmount, ratePerSecond)
                probedAt[player] = probeNow
            end
        end

        if isClient() then
            local now = getTimestampMs()
            local elapsed = now - holdReportedAt[player]
            if elapsed >= RadArchery.StrainHoldReportMs then
                reportHold(player, bowType, elapsed)
                holdReportedAt[player] = now
            end
        end
    end
end

-- ACCEPTED LIMITATION: a mid-aim bow swap keeps the old rate for the rest of the report window.
Events.OnPlayerUpdate.Add(onPlayerUpdate)
