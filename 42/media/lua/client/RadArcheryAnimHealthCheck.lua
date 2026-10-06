-- Detects, once per client process, whether this mod's own Bob_Rad* clips actually registered --
-- because a missing LOCOMOTION clip leaves the archer unable to move at all, not merely
-- mis-animated. Detection and fallback only, never repair. See bow-anim-health-check.md.

require "RadArcheryRegistry"
local getTimestampMs = getTimestampMs

-- Debug: set true to trace each sample in console.txt; false for release.
local DEBUG = false

-- Session-wide: the failure is a property of THIS CLIENT PROCESS's asset cache.
local concluded = false

-- Per-player, so two split-screen players arming cannot clobber each other's timers.
local armedAtMs = {}
local lastSampleAtMs = {}
local consecutiveFailures = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

-- States where a non-Bob_Rad root node is legitimate. NOT exhaustive (bow-anim-health-check.md).
local function inExemptState(player)
    return player:getVariableBoolean("IsPerformingAnAction")
        or player:getVehicle() ~= nil
        or player:isSeatedInVehicle()
        or player:isSitOnGround()
        or player:isAsleep()
        or player:isRagdoll()
end

-- The PREFIX is matched deliberately: it must not matter which node won selection.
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
    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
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

    -- A guarded-out sample concludes NOTHING and must not advance the failure count.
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
