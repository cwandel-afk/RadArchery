-- Server half of bow muscle strain: applies the draw impulse and the hold drain to the server's
-- authoritative copy of the player. Its copy is the one that survives a relog.
-- Both copies applying is not double-counting -- see muscle-strain.md.

require "RadArcheryStrain"

-- Debug: set true to trace each applied command in console.txt; false for release.
local DEBUG = false

-- isServer() is the second lock on a door the client half already holds (muscle-strain.md).
local function validatedBow(player, args)
-- Returns the bow `args` names if the wire can be believed, else nil. BOTH branches use it.
    local bowType = args and args.bow
    if type(bowType) ~= "string" or not RadArchery.isBowLikeType(bowType) then
        if DEBUG then
            print("[RadArchery] bow strain command REJECTED: " .. tostring(bowType)
                .. " is not a known bow.")
        end
        return nil
    end

    -- Consistency rather than security: lying would only earn the attacker more fatigue.
    local primary = player:getPrimaryHandItem()
    if primary == nil or primary.getType == nil or primary:getType() ~= bowType then
        if DEBUG then
            print("[RadArchery] bow strain command IGNORED: player is not holding " .. bowType)
        end
        return nil
    end

    return bowType
end

local function onClientCommand(module, command, player, args)
    if module ~= RadArchery.StrainCommandModule then return end
    if not isServer() then return end
    if player == nil then return end

    if command == RadArchery.StrainCommandName then
        local bowType = validatedBow(player, args)
        if bowType == nil then return end

        local applied = RadArchery.applyBowStrain(player, bowType)

        if DEBUG then
            print("[RadArchery] bow draw impulse (server) " .. bowType .. " -> "
                .. string.format("%.3f", applied) .. " per arm part for "
                .. tostring(player:getUsername()))
        end
    elseif command == RadArchery.StrainHoldCommandName then
        local bowType = validatedBow(player, args)
        if bowType == nil then return end

        -- Passed straight through: strainHoldAmount owns the clamp (muscle-strain.md).
        local elapsedMs = args and args.elapsedMs
        local applied = RadArchery.applyBowStrainHold(player, bowType, elapsedMs)

        if DEBUG then
            print("[RadArchery] bow hold strain (server) " .. bowType .. " "
                .. tostring(elapsedMs) .. "ms -> " .. string.format("%.3f", applied)
                .. " per arm part for " .. tostring(player:getUsername()))
        end
    end
    -- Any other command under this module falls through untouched, by design.
end

-- Removal by stored reference: a boolean guard would leave both closures straining the server.
if RadArchery._strainCommandHook then
    Events.OnClientCommand.Remove(RadArchery._strainCommandHook)
    RadArchery._strainCommandHook = nil
end

RadArchery._strainCommandHook = onClientCommand
Events.OnClientCommand.Add(RadArchery._strainCommandHook)

if isServer() then
    print("[RadArchery] bow strain installed: shots reported by clients strain the server's "
        .. "copy of the archer's arms.")
end
