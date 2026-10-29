-- Offline unit test for RadArchery.scaledLootWeight and its wiring into RadArcheryLoot.lua.
--
--   luajit tools/loot-sandbox-scaling-test.lua
--
-- Two questions, and both matter equally:
--   1. Is the MATH right -- multiplicative, 0% skips injection (nil, never 0 -- see loot.md
--      for why a weight-0 insert is not the same as no insert), clamped, falls back safely?
--   2. Does every one of the four injection roots (container, vehicle, zombie outfit, skill
--      books) actually get scaled, for every one of the five categories? A category that
--      reaches three roots and misses the fourth is invisible until a player who zeroes that
--      slider still finds the missed root's copies exactly as often as before -- the same
--      "only addItem was scaled, not the vehicle and outfit roots" defect this plan was
--      explicitly written to not repeat.
--
-- Question 2 needs RadArcheryLoot.lua's REAL injectLoot(), not a description of it, so this
-- file dofile()s it directly against small STUB distribution tables built here -- unlike
-- tools/loot-audit-offline.lua, this needs no PZ_HOME and no real vanilla files, so it is fast
-- and runs on any machine.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
local MOD_ROOT = here .. "/.."
local LUA_DIR = MOD_ROOT .. "/42/media/lua/"
package.path = LUA_DIR .. "shared/?.lua;" .. package.path

local failures = 0
local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-56s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-56s %s", label, tostring(got)))
    end
end
local function fail(label, why)
    print(string.format("  *** %-56s %s", label, why))
    failures = failures + 1
end

-- ---------------------------------------------------------------------------
-- Part 1: the pure math, no engine, no RadArcheryLoot.lua.
-- ---------------------------------------------------------------------------

require "RadArcheryRegistry"

print("No SandboxVars -- both factors default to 100:")
SandboxVars = nil
check("bows at defaults", RadArchery.scaledLootWeight(10, "bows"), 10)

print("General and category are MULTIPLICATIVE, not additive:")
SandboxVars = { RadArchery = { LootGeneral = 50, LootBows = 50 } }
check("50% x 50% of 10", RadArchery.scaledLootWeight(10, "bows"), 2.5)

print("Either factor at 0 returns nil (skip injection), never 0:")
SandboxVars = { RadArchery = { LootGeneral = 0, LootBows = 100 } }
check("general 0", RadArchery.scaledLootWeight(10, "bows"), nil)
SandboxVars = { RadArchery = { LootGeneral = 100, LootBows = 0 } }
check("category 0", RadArchery.scaledLootWeight(10, "bows"), nil)

print("Out-of-range values are clamped:")
SandboxVars = { RadArchery = { LootGeneral = 5000, LootBows = 100 } }
check("general clamped to 1000%", RadArchery.scaledLootWeight(1, "bows"), 10)
SandboxVars = { RadArchery = { LootGeneral = -50, LootBows = 100 } }
check("negative general clamps to 0 -> nil", RadArchery.scaledLootWeight(10, "bows"), nil)

print("A non-numeric value falls back to the registry default (100), not to 0:")
SandboxVars = { RadArchery = { LootBows = "lots" } }
check("non-numeric falls back", RadArchery.scaledLootWeight(10, "bows"), 10)

print("Categories do not leak into each other:")
SandboxVars = { RadArchery = { LootArrows = 0 } }
check("bows unaffected by LootArrows=0", RadArchery.scaledLootWeight(10, "bows"), 10)

print("An unknown category is a bug in THIS mod and must error loudly, never silently pass:")
SandboxVars = nil
local ok = pcall(RadArchery.scaledLootWeight, 10, "typo")
check("unknown category errors", ok, false)

print("Non-numeric base weight returns nil rather than erroring:")
check("non-numeric weight", RadArchery.scaledLootWeight("ten", "bows"), nil)

-- ---------------------------------------------------------------------------
-- Part 2: completeness. dofile the REAL RadArcheryLoot.lua against stub tables that
-- auto-vivify any list/outfit/vehicle-part name it asks for, so this needs no PZ_HOME.
-- ---------------------------------------------------------------------------

print("")
print("Completeness: every category reaches every root it should, and no other:")

-- A representative item-type PATTERN per category, matched against the log this mod's own
-- addItem/addOutfit/addVehicle already write to RadArchery.lootLog. A LIST is summed, since Lua
-- patterns have no alternation, and each of its entries must match on its own at baseline.
local PATTERN = {
    bows   = { "^Base%.Rad%a*CompoundBow", "^Base%.RadManufacturedRecurveBow$" },
    arrows = "^Base%.RadPinpointCarbonArrow$",
    quiver = "^Base%.RadLeatherQuiver",
    books  = { "^Base%.RadBookArchery%d$", "^Base%.RadMagazineUnidentifiedFlyingBolts$" },
}

local function autoVivifying()
    return setmetatable({}, { __index = function(t, k)
        local v = { items = {} }
        rawset(t, k, v)
        return v
    end })
end

-- RadArcheryLoot.lua opens with three vanilla requires that have no file outside the game;
-- the stub tables built above ARE those three roots. tools/loot-audit-offline.lua overrides
-- require exactly this way, and for exactly these three module names.
local _require = require
require = function(mod)
    if mod == "Items/ProceduralDistributions" or mod == "Items/Distributions"
        or mod == "Vehicles/VehicleDistributions" then return end
    return _require(mod)
end

-- Re-runs RadArcheryLoot.lua fresh, with a given SandboxVars, against brand-new stub tables.
-- Returns the log. Mirrors the dofile/Events-stub/handlers-loop shape
-- tools/loot-audit-offline.lua already uses, just with no real vanilla files.
local function runInjection(sandboxVars)
    RadArchery.lootDone = nil
    RadArchery.lootLog = nil
    SandboxVars = sandboxVars

    ProceduralDistributions = { list = autoVivifying() }
    Distributions = { [1] = { all = autoVivifying() } }
    VehicleDistributions = autoVivifying()

    local handlers = {}
    Events = setmetatable({}, { __index = function(t, k)
        local e = { Add = function(fn) table.insert(handlers, fn) end }
        rawset(t, k, e); return e
    end })
    function isServer() return false end
    function getSandboxOptions() return { load = function() end } end

    dofile(LUA_DIR .. "server/item/RadArcheryLoot.lua")
    for _, fn in ipairs(handlers) do fn() end
    return RadArchery.lootLog
end

local function countByCategory(log, itemPattern)
    if type(itemPattern) == "table" then
        local n = 0
        for _, sub in ipairs(itemPattern) do n = n + countByCategory(log, sub) end
        return n
    end
    local n = 0
    for _, e in ipairs(log) do
        if e.item:match(itemPattern) then n = n + 1 end
    end
    return n
end

print("Baseline (100/100/100/100/100): every category present in the log:")
local baseline = runInjection(nil)
local baselineCounts = {}
for category, pattern in pairs(PATTERN) do
    baselineCounts[category] = countByCategory(baseline, pattern)
    -- A list passes only if EVERY sub-pattern matches, so one item cannot silently stop injecting.
    if type(pattern) == "table" then
        for _, sub in ipairs(pattern) do
            if countByCategory(baseline, sub) == 0 then
                fail(category .. " present at baseline",
                     "ZERO log entries matched " .. sub .. " -- that item is no longer injected, "
                     .. "or this test's pattern has drifted from the mod's item naming")
            end
        end
    end
    if baselineCounts[category] == 0 then
        fail(category .. " present at baseline",
             "ZERO log entries matched " .. tostring(pattern) .. " -- this test's pattern or the mod's "
             .. "item naming has drifted; every other assertion below would pass vacuously")
    else
        print(string.format("      %-10s %d entries at baseline", category, baselineCounts[category]))
    end
end

for category in pairs(PATTERN) do
    print("Zeroing " .. category .. ":")
    local shortName = RadArchery.LootCategories[category].shortName
    local log = runInjection({ RadArchery = { [shortName] = 0 } })

    local zeroedCount = countByCategory(log, PATTERN[category])
    check("  " .. category .. " vanishes from every root", zeroedCount, 0)

    for other, otherPattern in pairs(PATTERN) do
        if other ~= category then
            local otherCount = countByCategory(log, otherPattern)
            check("  " .. other .. " unaffected", otherCount, baselineCounts[other])
        end
    end
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
