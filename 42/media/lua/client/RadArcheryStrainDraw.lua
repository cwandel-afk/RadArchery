-- Detects a bow DRAW and the HOLD that follows it, and charges the archer's arms for both.
--
-- REPLACES RadArcheryStrainShot.lua, 2026-09-02. That file charged a discrete amount on the
-- release cue, which made snap-shooting the expensive thing and holding a bead free. This one
-- charges a one-off DRAW IMPULSE on the rising edge of isAiming() with a bow in hand, plus a
-- per-second HOLD DRAIN for as long as the aim is held -- so waiting is what tires the arms, and
-- a compound bow's mechanical let-off makes it the bow you can afford to wait with. It occupies
-- the same OnPlayerUpdate handler slot the old file held; it is not a ninth handler.
--
-- WHY THIS EXISTS AT ALL: every bow ships StrainModifier = 0, which switches the engine's own
-- arm-strain contribution off completely for bows (see the block comment on any bow script, and
-- RadArchery.BowStrain in RadArcheryRegistry.lua for the full derivation). This file is the
-- replacement. Delete it and bows become the only weapon in the game that never tires anyone.
--
-- WHERE THE STRAIN IS APPLIED, in each of the three deployments. This is the part to read
-- carefully; the mod has lost two releases to getting this exact question wrong elsewhere.
--
--                  draw impulse (apply / send)     hold drain (apply / send)
--   SINGLE PLAYER  yes / no                        yes, every frame / no
--   MP CLIENT      yes / yes, on the rising edge   yes, every frame / yes, throttled
--   MP SERVER      never runs this file            never runs this file
--
-- A dedicated server loads lua/client with onlyChecksum = true (GameServer.java:1453), so this
-- file is hashed for the integrity check and never executed. It therefore cannot observe aiming
-- at all, which is why the hold report has to carry elapsed time -- unlike a discrete shot there
-- is no single moment for the server to react to. lua/server/RadArcheryStrainCommand.lua is the
-- server's half.
--
-- A SHOVE IS NOT A DRAW, and this file needs no isDoShove guard to say so -- for a new reason.
-- The old file was safe because shoving never plays the bow release clip; this one is safe
-- because shoving never sets isAiming(). Both are stated because the absence of that guard here,
-- next to two sibling handlers that both carry one, otherwise reads like an omission.
--
-- PRONE ARCHERS ARE EXEMPT FOR FREE. isAiming() returns false whenever isIgnoringAimingInput()
-- is set (IsoGameCharacter.java:14441-14449), which is exactly the lever
-- RadArcheryProneBlock.lua already pulls to suppress aiming while prone -- so both the impulse
-- and the drain switch themselves off with no special-casing here. See lethal-stealth.md.

require "RadArcheryStrain"

-- Debug: set true to trace each application in console.txt; false for release.
-- TEMPORARILY TRUE, 2026-09-03 -- see the TEMPORARY DIAGNOSTIC block below. Set back to false
-- with that block's removal.
local DEBUG = true

-- Per-player state, keyed PER PLAYER rather than as bare values, for the same reason
-- RadArcheryBowFireSound.lua keys its own: two local split-screen players can be aiming on the
-- same tick, and shared state would have one player's edge suppress the other's.
--
-- aimingBow holds the bow type while aiming and nil otherwise, so it doubles as the edge flag.
local aimingBow = {}
-- getTimestampMs() at the last hold report, or at the rising edge before the first one.
local holdReportedAt = {}
-- TEMPORARY DIAGNOSTIC state, 2026-09-03 -- remove with the probe block below.
-- probeStartedAt is the rising edge itself, which holdReportedAt cannot stand in for because the
-- report throttle resets it every second; the probe needs total time under draw.
local probeStartedAt = {}
local probedAt = {}

local function isBow(item)
    return item and item.getType and RadArchery.Bows[item:getType()] ~= nil
end

-- THE TWO COPIES ARE NOT SUMMED, and that is why applying on both sides is not double-counting.
-- They are separate BodyDamage objects on separate hosts, and every path that reconciles them --
-- PlayerDamagePacket -> BodyDamage.load -- REPLACES the table wholesale rather than merging, so a
-- resync makes one side adopt the other's value. Worst case the two drift by a draw or two after
-- a dropped packet and the next sync settles it. The local copy is what the player actually sees:
-- BodyDamage.Update returns early for non-local players on a client (BodyDamage.java:2115-2118),
-- so the Pain moodle being watched is computed from the client's own copy.
--
-- `isClient()` is the right test rather than isLocalPlayer(): it returns GameClient.client
-- verbatim (LuaManager.java:3921-3934), i.e. literally "there is a server to tell". The same
-- distinction RadArcheryXP.lua's awardRunsHere() and RadArcheryRecovery.lua's recoveryRunsHere()
-- are built on.
local function chargeImpulse(player, bowType)
    local applied = RadArchery.applyBowStrain(player, bowType)

    if isClient() then
        -- FOUR ARGUMENTS SELECTS THE PLAYER-AWARE OVERLOAD. sendClientCommand is declared at
        -- both (String, String, KahluaTable) and (IsoPlayer, String, String, KahluaTable)
        -- (LuaManager.java:7592, :7613). The arities differ, so Kahlua picks correctly -- but
        -- the three-argument form associates the command with no player, and the server handler
        -- would then have nobody to strain. Do not "tidy" the player argument away.
        --
        -- ONLY THE BOW TYPE CROSSES THE WIRE. Perk levels are read server-side from the
        -- server's own copy of the player, so a modified client cannot dictate its own strain
        -- -- see RadArchery.applyBowStrain.
        sendClientCommand(player, RadArchery.StrainCommandModule, RadArchery.StrainCommandName,
                          { bow = bowType })
    end

    if DEBUG then
        print("[RadArchery] bow draw strain " .. tostring(bowType) .. " -> "
            .. string.format("%.3f", applied) .. " per arm part"
            .. (isClient() and " (local copy; command sent to server)" or " (single player)"))
    end
end

-- One frame's worth of the hold drain, on the local copy only.
--
-- RUNS IN EVERY DEPLOYMENT THAT EXECUTES THIS FILE -- single player and MP client alike, with no
-- isClient() split -- because it only ever mutates the local copy, exactly like the impulse's
-- local half above. It uses GameTime.getMultiplier() directly rather than any elapsed-ms figure,
-- which is what makes it exact and framerate-independent by construction: OnPlayerUpdate fires
-- once per RENDER FRAME (IsoPlayer.java:2312), so counting invocations would tire a 144fps
-- player 2.4x faster than a 60fps one. Nothing here needs throttling; only the network report
-- costs a packet.
local function localHoldTick(player, bowType)
    local archery, strength = RadArchery.strainPerkLevels(player)
    if archery == nil then return end

    local rate = RadArchery.strainHoldPerSecond(bowType, archery, strength)
    local multiplier = GameTime.getInstance():getMultiplier()
    local amount = RadArchery.strainHoldFrameAmount(rate, multiplier)

    RadArchery.applyBowStrainAmount(
        player, amount, RadArchery.strainHoldOffHandFrameAmount(rate, multiplier))

    -- Returned for the TEMPORARY DIAGNOSTIC probe only (2026-09-03). No caller depends on these;
    -- drop the return when the probe goes.
    return amount, rate
end

-- Tells the server how long the bead has been held since the last report.
--
-- The server clamps elapsedMs -- the clamp lives once, in RadArchery.strainHoldAmount -- so
-- nothing needs clamping here. The <= 0 skip is purely to avoid sending an empty packet.
local function reportHold(player, bowType, elapsedMs)
    if elapsedMs <= 0 then return end

    sendClientCommand(player, RadArchery.StrainCommandModule, RadArchery.StrainHoldCommandName,
                      { bow = bowType, elapsedMs = elapsedMs })
end

-- ==========================================================================================
-- TEMPORARY DIAGNOSTIC -- ADDED 2026-09-03, REMOVE BEFORE RELEASE.
--
-- The first in-game test of this feature saw no Pain moodle at all, and nothing in the build
-- could tell the two candidate causes apart from the outside: the hold drain never accumulating
-- any stiffness, or the stiffness accumulating exactly as designed while the PAIN stat never
-- crosses the moodle threshold.
--
-- SETTLED 2026-09-03, and it was NEITHER. The first run was taken with god mode on, which calls
-- RestoreToFullHealth() every BodyDamage update (BodyDamage.java:2126-2128) and zeroes stiffness
-- inside it (BodyPart.java:627), pinning every reading at one frame's worth. With god mode off
-- the hold drain accumulates exactly as designed and the moodle fires, twice, reaching level 2.
--
-- What the run DID find is two calibration defects, both now fixed in the registry: the off-hand
-- share sits under the engine's decay floor and so contributes nothing, and the threshold had
-- been derived from a modifier sum of 1.81 that should have been 1.70.
--
-- BodyDamage.java:2367-2369 walking PAIN toward its target by a 500th of the gap per update is
-- real, and it does delay the icon -- measured over one unbroken 103-second hold at 10.3 s for
-- level 1 (firing at a contribution of 12.6, not 10.0) and 8.9 s for level 2 (at 22.2, not
-- 20.0). It is a lag on top of the corners, not a barrier to them.
--
-- TO REMOVE: delete this block, the probeStartedAt/probedAt state above, localHoldTick's return
-- statement, the four probe calls in onPlayerUpdate, and set DEBUG back to false.

-- painModifier per part, read from BodyPartType.java's enum table (field 7 of the constructor).
-- Duplicated here rather than read from the engine because this is throwaway scaffolding, and a
-- probe that derives its expectation from the same call it is checking proves nothing.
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
            -- BodyPart.java:1110 -- getAdditionalPain(true) adds stiffness / 3.5 -- then
            -- BodyDamage.java:2362-2363 weights each part by its painModifier before summing.
            contribution = contribution + stiffness / 3.5 * entry.painMod
            table.insert(readings, entry.name .. "=" .. string.format("%.2f", stiffness))
        else
            table.insert(readings, entry.name .. "=UNRESOLVED")
        end
    end

    -- BodyDamage.java:2126-2128 -- god mode calls RestoreToFullHealth() on EVERY BodyDamage
    -- Update(), and BodyPart.java:627 zeroes stiffness in it. Stiffness therefore cannot
    -- accumulate at all while god mode is on: each frame's addStiffness is wiped before the
    -- next, pinning the reading at exactly one frame's worth. It is the only thing in the
    -- engine that zeroes stiffness every tick in single player, so the probe names it rather
    -- than leaving a flat curve to be read as a broken formula.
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
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()

    -- THE WHOLE GATE IS isAiming() WITH A BOW IN HAND, REGARDLESS OF NOCKED STATE. This reads
    -- as an omission next to every other handler in this mod, all of which check
    -- RadArchery.loadedArrow first -- it is not one. Aiming an empty bow costs strain on
    -- purpose: the arms are holding the bow up either way, and gating on the arrow would let a
    -- player park an un-nocked bow at full aim indefinitely for free.
    local currentlyAiming = isBow(primary) and player:isAiming()
    local bowType = currentlyAiming and primary:getType() or nil

    if currentlyAiming and aimingBow[player] == nil then
        aimingBow[player] = bowType
        holdReportedAt[player] = getTimestampMs()
        -- TEMPORARY DIAGNOSTIC (2026-09-03) -- remove with the probe block above.
        probeStartedAt[player] = holdReportedAt[player]
        probedAt[player] = holdReportedAt[player]
        chargeImpulse(player, bowType)
    elseif not currentlyAiming and aimingBow[player] ~= nil then
        -- FLUSH THE REMAINDER BEFORE CLEARING. Without this a hold shorter than
        -- StrainHoldReportMs is never reported to the server at all, so a player who only ever
        -- taps aim briefly pays the hold drain locally and nothing at all on the server. That
        -- is a visible-versus-persisted inconsistency rather than a security issue -- the
        -- server's copy is the one that survives a relog -- but it is still a bug worth closing.
        if isClient() then
            reportHold(player, aimingBow[player], getTimestampMs() - holdReportedAt[player])
        end
        -- TEMPORARY DIAGNOSTIC (2026-09-03) -- remove with the probe block above. Read on the
        -- release too: it is the only sample that shows the peak the hold actually reached.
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

        -- TEMPORARY DIAGNOSTIC (2026-09-03) -- remove with the probe block above. Throttled to
        -- one line a second; unthrottled this is 60+ lines a second into console.txt.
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

-- ACCEPTED LIMITATION, not an oversight: a player who swaps to a DIFFERENT bow mid-aim without
-- the aim ever dropping keeps the old bow's rate for the remainder of the current report window.
-- Equipping a new primary-hand item cancels aiming, so ordinary play cannot reach it, and
-- engineering around it would cost a per-frame type comparison for a case that does not occur.
Events.OnPlayerUpdate.Add(onPlayerUpdate)
