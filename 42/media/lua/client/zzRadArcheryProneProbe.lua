-- TEMPORARY DIAGNOSTIC -- DELETE BEFORE COMMITTING.
--
-- EVERYTHING TO UNDO AFTER THIS DIAGNOSIS (all three, or debug spam ships):
--   1. delete this file
--   2. RadArcheryProneBlock.lua:47   local DEBUG = true  -> false
--   3. RadArcheryNockedArrow.lua:42  local DEBUG = true  -> false
--
-- Added 2026-08-25 to diagnose "prone while NOCKED gives a handgun hold and the LS crawl".
-- Offline selection proved the symptom is a single value: Weapon stuck at "handgun" while
-- prone (tools/node-selection-audit.py's model, extended with the unmodelled nocked+prone
-- row). What it cannot tell us is WHY the sentinel is not sticking. This reads the state
-- back off the character rather than inferring it, which is the only way to tell a value
-- that was never written from one that was written and then clobbered.
--
-- Named zz* so it loads AFTER the real handlers and therefore observes their settled output
-- within the same frame.
require "RadArcheryAnimVars"
require "RadArcheryProne"
require "RadArcheryUnnock"

local WEAPON_VAR = RadArchery.AnimVars.Weapon
local NOCKED_VAR = RadArchery.AnimVars.Nocked
local RANGED_VAR = RadArchery.AnimVars.RangedType

local last = {}
local burstUntil = {}
local wasProne = {}

local function probe(player)
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary   = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    local prone     = RadArchery.isProne(player)
    local now       = getTimestampMs()

    -- Burst for 3s across the prone transition, then settle to 1 line per second, so the
    -- transition frames are visible without drowning console.txt afterwards.
    if prone ~= wasProne[player] then burstUntil[player] = now + 3000 end
    wasProne[player] = prone

    local bursting = (burstUntil[player] or 0) > now
    if not bursting and last[player] and now - last[player] < 1000 then return end
    if not prone and not bursting then return end
    last[player] = now

    print(string.format(
        "[RadArcheryProbe] prone=%s bow=%s ammo=%s 2nd=%s | Weapon=%q Nocked=%q Ranged=%q ltsprone=%s",
        tostring(prone),
        tostring(primary and primary:getType() or "nil"),
        tostring(primary and primary.getCurrentAmmoCount and primary:getCurrentAmmoCount() or "-"),
        tostring(secondary and secondary:getType() or "nil"),
        tostring(player:getVariableString(WEAPON_VAR)),
        tostring(player:getVariableString(NOCKED_VAR)),
        tostring(player:getVariableString(RANGED_VAR)),
        tostring(player:getVariableBoolean("ltsproneposition"))))
end

Events.OnPlayerUpdate.Remove(probe)
Events.OnPlayerUpdate.Add(probe)
