-- Bolt recovery for crossbows. On each zombie hit with a crossbow, rolls a chance to
-- drop the fired bolt back on the zombie's square so the player can loot and reuse it.
-- Data-driven by RadArchery.Crossbows in RadArcheryRegistry.lua.
-- Scope: on-hit only. Misses simply consume the bolt (no projectile-flight tracking).

require "RadArcheryRegistry"

-- Debug: set true to log recovery rolls to console.txt; false for release.
local DEBUG = true

local function onHitZombie(zombie, attacker, bodyPart, weapon)
    if not weapon then return end
    local profile = RadArchery.Crossbows[weapon:getType()]
    if not profile then return end

    -- Only the local player's hits spawn loot (avoid duplicate drops in MP).
    if attacker ~= getPlayer() then return end

    if ZombRand(100) >= profile.recoverChance then
        if DEBUG then print("[RadArchery] crossbow hit: bolt not recovered") end
        return
    end

    local square = zombie and zombie:getSquare()
    if not square then return end
    square:AddWorldInventoryItem(profile.bolt, square:getX(), square:getY(), square:getZ())

    if DEBUG then print("[RadArchery] crossbow hit: dropped " .. profile.bolt) end
end

Events.OnHitZombie.Add(onHitZombie)
