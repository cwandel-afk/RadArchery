-- Detects, once per client process, whether this mod's own animation clips actually registered
-- with the engine -- and if they did not, stops the mod from sending the archer into a
-- character that cannot move at all.
--
-- WHY THIS EXISTS. See 2026-09-04-bow-nock-freeze-watchdog-plan.md's root cause: on a rare
-- first-launch race, ModelManager.loadModAnimations() can finish its per-mod registration
-- before every one of this mod's 39 Bob_Rad*_Bow clips has actually loaded
-- (ModelManager.java:1696-1777), and that registration never retries for the rest of the
-- process. If the LOCOMOTION clips are among the casualties -- not just the reload one -- the
-- archer's active idle/walk/run node has no AnimationTrack at all, and movement in this engine
-- is entirely animation-root-motion-driven
-- (AnimationPlayer.calculateDeferredMovementAccumInternal, IsoGameCharacter.doDeferredMovement):
-- a node with no track contributes zero displacement, so the character cannot move no matter
-- what is pressed. That is a worse outcome than a wrong-looking but PLAYABLE character.
--
-- THE DETECTOR. IsoGameCharacter:dbgGetAnimTrackName(layerIdx, trackIdx) reads the clip name
-- AnimationPlayer.startClip() assigns the moment a clip actually starts playing
-- (AnimationPlayer.java:395, track.setName(clip.name)). It is null-safe by construction
-- (IsoGameCharacter.java:1398-1429) and confirmed Lua-callable via the Umbrella stubs
-- (library/Umbrella-42.17.0/library/java/zombie/characters/IsoGameCharacter.lua:749). Layer 0
-- is the root/locomotion layer (AdvancedAnimator.java:55,453-465,480) -- exactly where all 19
-- of this mod's bow nodes live -- and registerDebugGameVariables (IsoGameCharacter.java:
-- 1254-1261) confirms the engine itself only ever expects trackIdx 0..8 there.
--
-- If our clips are healthy, SOME track in layer 0 is named "Bob_Rad..." within a couple of
-- frames of equipping a bow, every time. If they are not, NONE ever is, for the rest of the
-- session -- the registration is one-shot; see the plan for why nothing here tries to repair
-- that instead of detecting it.
--
-- THE DOMINANT RISK IS A FALSE ALARM. Telling a healthy player to restart is a real cost. See
-- the plan's Global Constraints for the full reasoning behind every guard below; do not relax
-- one without re-reading it.

require "RadArcheryRegistry"

-- Debug: set true to trace each sample in console.txt; false for release.
local DEBUG = false

-- Session-wide, not per-player: the underlying failure is a property of THIS CLIENT PROCESS's
-- asset cache, identical for every character it renders, so one conclusive result is enough for
-- the whole session regardless of split-screen player count.
local concluded = false

-- Per-(local)player state for the in-flight check. Table, not a single set of locals, so two
-- split-screen players arming independently cannot clobber each other's timers.
local armedAtMs = {}
local lastSampleAtMs = {}
local consecutiveFailures = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

-- True while the root layer is legitimately allowed to show something other than one of our
-- 19 gated locomotion nodes, for reasons that have nothing to do with a missing clip. See the
-- plan for why this list is not claimed to be exhaustive.
local function inExemptState(player)
    return player:getVariableBoolean("IsPerformingAnAction")
        or player:getVehicle() ~= nil
        or player:isSeatedInVehicle()
        or player:isSitOnGround()
        or player:isAsleep()
        or player:isRagdoll()
end

-- True if ANY live track in layer 0 (trackIdx 0..8, per IsoGameCharacter.java:1254-1261) is one
-- of this mod's own clips. The PREFIX is matched, deliberately -- it must not matter which of
-- the 19 locomotion nodes (or a reload/un-nock/prone clip) actually won selection.
local function bowTrackIsPlaying(player)
    for trackIdx = 0, 8 do
        local name = player:dbgGetAnimTrackName(0, trackIdx)
        if name and name:find("^Bob_Rad") then
            return true
        end
    end
    return false
end

local function showRestartModal()
    local text = getText("IGUI_RadArchery_AnimClipsMissing")
    local modal = ISModalRichText:new(0, 0, 400, 220, text, false)
    modal:initialise()
    modal:addToUIManager()
end

local function conclude(healthy)
    concluded = true
    if healthy then
        if DEBUG then print("[RadArchery] anim health check: bow animations confirmed healthy") end
        return
    end

    RadArchery.animClipsUnavailable = true
    print("[RadArchery] WARNING: bow animation clips did not register with the engine this "
        .. "session -- falling back to vanilla rifle animations and asking the player to "
        .. "restart. See 2026-09-04-bow-anim-health-check-plan.md.")
    showRestartModal()
end

local function onPlayerUpdate(player)
    if concluded then return end
    -- getPlayer() only ever returns player 0, so comparing against it silently excludes
    -- split-screen player 2. Use the ARITY-0 INSTANCE method, never the static
    -- IsoPlayer.isLocalPlayer(x) -- overloaded at the same arity on (IsoGameCharacter) and
    -- (Object), and Kahlua's dispatch across it has already cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()
    if not isBow(primary) then return end

    local now = getTimestampMs()
    if armedAtMs[player] == nil then
        armedAtMs[player] = now
        lastSampleAtMs[player] = 0
        consecutiveFailures[player] = 0
        return
    end

    if now - armedAtMs[player] < RadArchery.AnimHealthCheckSettleMs then return end
    if now - lastSampleAtMs[player] < RadArchery.AnimHealthCheckSampleIntervalMs then return end
    lastSampleAtMs[player] = now

    -- A guarded-out sample concludes NOTHING and does not advance the failure count. If the
    -- player un-equips and re-equips while still exempt every time, armedAtMs[player] simply
    -- never restarts (it is set once, on first noticing the bow) -- which is fine, since the
    -- settle/interval timers are wall-clock and keep counting regardless of what the character
    -- is doing in between.
    if inExemptState(player) then
        if DEBUG then print("[RadArchery] anim health check: sample skipped (exempt state)") end
        return
    end

    if bowTrackIsPlaying(player) then
        conclude(true)
        return
    end

    consecutiveFailures[player] = consecutiveFailures[player] + 1
    if DEBUG then
        print("[RadArchery] anim health check: sample " .. consecutiveFailures[player]
            .. "/" .. RadArchery.AnimHealthCheckRequiredFailures .. " failed")
    end
    if consecutiveFailures[player] >= RadArchery.AnimHealthCheckRequiredFailures then
        conclude(false)
    end
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
