-- Offline loot audit — verifies loot placement WITHOUT launching Project Zomboid.
--
--   luajit tools/loot-audit-offline.lua
--
-- Loads the real vanilla ProceduralDistributions and Distributions tables straight from
-- the game install, stubs the handful of engine globals the loot scripts touch, runs the
-- mod's own RadArchery.auditLoot(), reports the combined crowding when RadGunMod is
-- installed alongside, and then deliberately corrupts the tables to confirm the audit
-- actually reports failures. Exits non-zero if anything is wrong.
--
-- Set PZ_HOME to your Project Zomboid install if it is not auto-detected.

-- Built by appending rather than as a literal: an unset PZ_HOME would be a nil in the
-- middle of a table constructor, and ipairs stops dead at the first nil.
local PZ_CANDIDATES = {}
if os.getenv("PZ_HOME") then table.insert(PZ_CANDIDATES, os.getenv("PZ_HOME")) end
table.insert(PZ_CANDIDATES, "D:/SteamLibrary/steamapps/common/ProjectZomboid")
table.insert(PZ_CANDIDATES, "C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid")
table.insert(PZ_CANDIDATES, "C:/Program Files/Steam/steamapps/common/ProjectZomboid")

local function isDir(path)
    local f = io.open(path .. "/media/lua/server/Items/ProceduralDistributions.lua", "r")
    if f then f:close(); return true end
    return false
end

local PZ_HOME
for _, c in ipairs(PZ_CANDIDATES) do
    if c and isDir(c) then PZ_HOME = c; break end
end
if not PZ_HOME then
    io.stderr:write("Could not find Project Zomboid. Set PZ_HOME to the install folder.\n")
    os.exit(2)
end

-- This file lives in RadArchery/tools/, so the mod root is one level up.
local MOD_ROOT = (arg[0] or ""):match("^(.*)[/\\]tools[/\\]") or "."
local LUA_DIR = MOD_ROOT .. "/42/media/lua/"
local SCRIPTS = MOD_ROOT .. "/42/media/scripts/"
local ITEMS = PZ_HOME .. "/media/lua/server/Items/"
local VEHICLES = PZ_HOME .. "/media/lua/server/Vehicles/"

-- RadGunMod targets many of the same lists. If it sits next to RadArchery, replay its
-- injection too so the crowding numbers reflect what a player running both actually gets.
-- Written as MOD_ROOT/../RadGunMod rather than by stripping the last path component: when
-- the tool is run as `luajit tools/loot-audit-offline.lua`, MOD_ROOT is "." and there is
-- no last component to strip.
local GUNMOD_ROOT = MOD_ROOT .. "/../RadGunMod"

local function listFiles(pattern)
    local out = {}
    local p = io.popen('cmd /c dir /b "' .. pattern:gsub("/", "\\") .. '" 2>nul')
    if p then
        for line in p:lines() do table.insert(out, line) end
        p:close()
    end
    return out
end

local function fileExists(path)
    local f = io.open(path, "r")
    if f then f:close(); return true end
    return false
end

-- Stand in for the engine's item registry: parse the mod's own script files for the
-- "item <Name>" blocks it defines, so a distribution entry pointing at a nonexistent item
-- is caught exactly as it would be in-game.
local registered = {}
local function parseScripts(dir)
    local p = io.popen('cmd /c dir /b /s "' .. dir:gsub("/", "\\") .. '*.txt" 2>nul')
    if not p then return end
    for path in p:lines() do
        local f = io.open(path, "r")
        if f then
            for line in f:lines() do
                local name = line:match("^%s*item%s+([%w_]+)%s*$")
                if name then registered["Base." .. name] = true end
            end
            f:close()
        end
    end
    p:close()
end
parseScripts(SCRIPTS)

local count = 0
for _ in pairs(registered) do count = count + 1 end
print("Project Zomboid: " .. PZ_HOME)
print("Mod item scripts parsed: " .. count)
print("")

-- Engine stubs
local handlers = {}
Events = setmetatable({}, { __index = function(t, k)
    local e = { Add = function(fn) table.insert(handlers, fn) end }
    rawset(t, k, e); return e
end })

-- Stubs for RadArcheryLoot.lua's OnPreDistributionMerge handler; this tool cannot exercise
-- the real SandboxOptions.load(), only confirm the handler runs.
function isServer() return false end
function getSandboxOptions() return { load = function() end } end

function getScriptManager()
    return { getItem = function(_, name) return registered[name] or nil end }
end

local _require = require
function require(mod)
    if mod == "Items/ProceduralDistributions" or mod == "Items/Distributions"
        or mod == "Vehicles/VehicleDistributions"
        or mod == "Items/Distribution_BagsAndContainers" then return end
    return _require(mod)
end

-- ProceduralDistributions references the junk clutter tables and Distributions references
-- BagsAndContainers, so load the Distribution_* files first.
for _, f in ipairs(listFiles(ITEMS .. "Distribution_*.lua")) do dofile(ITEMS .. f) end
dofile(ITEMS .. "ProceduralDistributions.lua")
Distributions = Distributions or {}
dofile(ITEMS .. "Distributions.lua")

-- The third injection root. VehicleDistributions.lua has no requires of its own but reads
-- ClutterTables, which the VehicleDistribution_*Junk.lua files populate, so those load first.
for _, f in ipairs(listFiles(VEHICLES .. "VehicleDistribution_*.lua")) do dofile(VEHICLES .. f) end
dofile(VEHICLES .. "VehicleDistributions.lua")

-- Snapshot the vanilla totals before anything is injected, so the combined-crowding report
-- can attribute weight to each mod.
local function totalOf(items)
    local t = 0
    for i = 2, #items, 2 do t = t + (tonumber(items[i]) or 0) end
    return t
end
local vanillaTotal = {}
for name, l in pairs(ProceduralDistributions.list) do vanillaTotal[name] = totalOf(l.items) end

-- ---------------------------------------------------------------------------
-- SKILL BOOKS: where a player can actually find one, checked room by room.
--
-- The books were mirrored from BookAiming's own 23 lists until 2026-08-28. That mirror was
-- not broken -- the weights landed and the odds were good -- but it put an archery manual
-- where a FIREARM manual belongs, and camping, fishing and hunting stores got nothing from
-- it at all. The placement is authored now, so the check that matters is no longer "does it
-- match vanilla" but "can a player who walks into one of these four kinds of building find
-- one". That question is answered against Distributions.lua, not against a weight table.
-- ---------------------------------------------------------------------------
-- Every book family injectBooks() ships. Fletching added 2026-09-09, sharing BOOK_LISTS/
-- BOOK_TIER_SCALE at a reduced share -- loot.md.
local BOOK_PREFIXES = { "RadBookArchery", "RadBookFletching" }

-- Vanilla's own thinning curve across the five tiers; BOOK_LISTS holds tier 1 and scales.
-- Every vanilla list carrying a full set uses this shape: GunStoreLiterature 10/8/6/4/2,
-- CampingStoreBooks the same for BookTrapping, BookstoreBooks 1/0.8/0.6/0.4/0.2.
local BOOK_TIER_SCALE = { 1, 0.8, 0.6, 0.4, 0.2 }

-- The promise this feature makes, as room types. A player standing in one of these must have
-- a non-zero chance of a book from SOME injected list. Written as rooms rather than as list
-- names on purpose: a list name is a thing this file could get wrong in the same way the
-- code under test could, and it is the room the player actually walks into.
local BOOK_ROOMS = {
    camping = "camping store", campingstorage = "camping store back room",
    outdoorsupply = "outdoor supply", outdoorsupply_storage = "outdoor supply back room",
    fishingstorage = "fishing store",
    hunting = "hunting store", hunterstorage = "hunting store back room",
    library = "public library", universitylibrary = "university library",
}

-- Which rooms draw each procedural list, read out of the loaded Distributions table. The
-- in-game audit builds the same map; this one is built independently and from the vanilla
-- file directly, so the two cannot agree by both being wrong in the same place.
local roomsByList = {}
do
    local function walk(roomName, room)
        if type(room) ~= "table" then return end
        for key, container in pairs(room) do
            if key ~= "procList" and type(container) == "table"
                and type(container.procList) == "table" then
                for _, proc in pairs(container.procList) do
                    if type(proc) == "table" and type(proc.name) == "string" then
                        roomsByList[proc.name] = roomsByList[proc.name] or {}
                        roomsByList[proc.name][roomName] = true
                    end
                end
            end
        end
    end
    for roomName, room in pairs(Distributions[1] or {}) do walk(roomName, room) end
    for roomName, room in pairs(Distributions or {}) do
        if type(roomName) == "string" then walk(roomName, room) end
    end
end

dofile(LUA_DIR .. "shared/RadArcheryRegistry.lua")
dofile(LUA_DIR .. "server/item/RadArcheryLoot.lua")
dofile(LUA_DIR .. "server/item/RadArcheryLootAudit.lua")
for _, fn in ipairs(handlers) do fn() end

local passed = RadArchery.auditLoot()

-- ---------------------------------------------------------------------------
-- Combined crowding. RadArchery and RadGunMod share PawnShopGuns, GunStoreGuns,
-- GarageFirearms, PlankStashGun, ShelfGeneric and a dozen more. Each mod's own audit only
-- sees its own weight, so neither can tell that together they have taken over a list.
-- ---------------------------------------------------------------------------
local gunLoot = GUNMOD_ROOT .. "/42/media/lua/server/item/RadGunModLoot.lua"
if fileExists(gunLoot) then
    print("")
    print("Combined with RadGunMod (" .. GUNMOD_ROOT .. "):")

    local archeryWeight = {}
    for _, e in ipairs(RadArchery.lootLog) do
        if e.listExists and e.scope == "container" then
            archeryWeight[e.list] = (archeryWeight[e.list] or 0) + e.weight
        end
    end

    parseScripts(GUNMOD_ROOT .. "/42/media/scripts/")
    handlers = {}
    dofile(GUNMOD_ROOT .. "/42/media/lua/shared/RadGunModRegistry.lua")
    dofile(gunLoot)
    for _, fn in ipairs(handlers) do fn() end

    local gunWeight = {}
    for _, e in ipairs(_G.__RADGUNMOD_LOOT_LOG or {}) do
        if e.listExists then gunWeight[e.list] = (gunWeight[e.list] or 0) + e.weight end
    end

    local shared = {}
    for name in pairs(archeryWeight) do
        if gunWeight[name] then table.insert(shared, name) end
    end
    table.sort(shared)

    local worst = 0
    for _, name in ipairs(shared) do
        local total = totalOf(ProceduralDistributions.list[name].items)
        local mine = archeryWeight[name] + gunWeight[name]
        local share = mine / total
        if share > worst then worst = share end
        print(string.format("  %-24s vanilla %6.1f + archery %5.1f + guns %5.1f = %6.1f"
            .. "  combined mod share %5.1f%%%s",
            name, vanillaTotal[name], archeryWeight[name], gunWeight[name], total,
            share * 100, share > 0.25 and "  <-- CROWDED" or ""))
    end
    print(string.format("  %d shared lists, worst combined share %.1f%%", #shared, worst * 100))
    if worst > 0.25 then
        print("  *** a shared list is over 25% mod content — lower a weight in one of the mods")
        passed = false
    end
else
    print("")
    print("RadGunMod not found at " .. GUNMOD_ROOT .. " — skipping combined crowding check.")
end

-- Player-facing loot table dump. The vault's loot-table.csv and loot-table-discord.md quote
-- per-container percentages, and hand-computing them is how those two files drift from
-- what the mod actually ships. Uses the audit's own containerChance so there is exactly
-- one copy of the formula.
--
--   RADARCHERY_LOOT_DUMP=1 luajit tools/loot-audit-offline.lua
if os.getenv("RADARCHERY_LOOT_DUMP") then
    print("")
    print("scope,list,item,weight,chance_percent")
    for _, entry in ipairs(RadArchery.lootLog) do
        if entry.listExists then
            local list
            if entry.scope == "outfit" then
                list = Distributions[1].all[entry.list]
            elseif entry.scope == "vehicle" then
                list = VehicleDistributions[entry.list]
            elseif entry.scope == "bag" then
                -- The bag root IS the flat array; there is no {rolls =, items =} wrapper.
                list = { items = BagsAndContainers[entry.list], rolls = 1 }
            else
                list = ProceduralDistributions.list[entry.list]
            end
            print(string.format("%s,%s,%s,%s,%.4f", entry.scope, entry.list, entry.item,
                tostring(entry.weight),
                RadArchery.containerChance(entry.weight, list.rolls) * 100))
        end
    end
end

-- ---------------------------------------------------------------------------
-- SKILL BOOKS: the mod side, checked against the promise above.
--
-- Four ways the placement can be wrong, and NONE of them is loud at runtime:
--   * a list name that does not exist -- addItem returns without an error;
--   * a list that exists but no room draws from, so the weight lands nowhere a player
--     can reach (this is the defect the arrows shipped with once, see loot.md);
--   * a ladder that lost its higher tiers, or was written as five flat numbers -- reads
--     as a balance decision to anyone who later diffs it;
--   * an injection twice into one list, which spawns books at double rate with a log that
--     looks entirely correct because both injections really did land.
-- ---------------------------------------------------------------------------
print("")
print("Skill books (a player must be able to find one in each promised room type):")

-- Written as a function, not a do-block, so the negative tests at the end of this file can
-- break the tables and re-run it. A check nobody has ever seen fail is a check nobody has
-- seen work -- the same reason every other pass here has a negative case.
local function checkBooks()
    local bookOk = true
    local function bookFail(msg)
        bookOk = false
        print("  ! " .. msg)
    end

    -- What the mod actually injected, read back out of its own log. Keyed by FAMILY first:
    -- a Fletching-only defect must not hide behind a correct Archery ladder, or vice versa.
    local mine, reached = {}, {}
    for _, prefix in ipairs(BOOK_PREFIXES) do
        mine[prefix], reached[prefix] = {}, {}
    end

    for _, entry in ipairs(RadArchery.lootLog) do
        for _, prefix in ipairs(BOOK_PREFIXES) do
            local tier = entry.item:match("^Base%." .. prefix .. "([1-5])$")
            if tier then
                if entry.scope ~= "container" then
                    bookFail(entry.item .. " landed in the '" .. entry.scope .. "' scope; the"
                        .. " books are container-only")
                elseif not entry.listExists then
                    bookFail(entry.item .. " was injected into list '" .. entry.list
                        .. "', which does not exist")
                else
                    mine[prefix][entry.list] = mine[prefix][entry.list] or {}
                    if mine[prefix][entry.list][tonumber(tier)] then
                        bookFail(entry.item .. " injected TWICE into '" .. entry.list .. "'")
                    end
                    mine[prefix][entry.list][tonumber(tier)] = entry.weight
                    for roomName in pairs(roomsByList[entry.list] or {}) do
                        reached[prefix][roomName] = true
                    end
                end
                break
            end
        end
    end

    -- The ladder, per list. Tier 1 is the authored number; the rest must be vanilla's curve.
    local listCount = 0
    for _, prefix in ipairs(BOOK_PREFIXES) do
        for listName, tiers in pairs(mine[prefix]) do
            listCount = listCount + 1
            if not roomsByList[listName] then
                bookFail("'" .. listName .. "' is drawn by no room's procList -- " .. prefix
                    .. " books injected into it can never spawn")
            end
            local base = tiers[1]
            if not base then
                bookFail("'" .. listName .. "' has no " .. prefix .. " tier 1 -- the whole"
                    .. " ladder scales from it")
            else
                for tier, ratio in ipairs(BOOK_TIER_SCALE) do
                    local w = tiers[tier]
                    if w == nil then
                        bookFail(string.format("'%s' is missing %s tier %d", listName, prefix, tier))
                    elseif math.abs(w - base * ratio) > 1e-9 then
                        bookFail(string.format("'%s' %s tier %d is %s, expected %s (%s x %s)",
                            listName, prefix, tier, tostring(w), tostring(base * ratio),
                            tostring(base), tostring(ratio)))
                    end
                end
            end
        end
    end

    -- The promise. Reported room by room rather than as a count, because the count passing
    -- while one shop type yields nothing is exactly the failure this replaced.
    local roomNames = {}
    for roomName in pairs(BOOK_ROOMS) do roomNames[#roomNames + 1] = roomName end
    table.sort(roomNames)
    for _, prefix in ipairs(BOOK_PREFIXES) do
        for _, roomName in ipairs(roomNames) do
            local ok = reached[prefix][roomName]
            print(string.format("  %-12s %-24s %-26s %s", prefix, roomName, BOOK_ROOMS[roomName],
                ok and "reachable" or "*** NO BOOK CAN SPAWN HERE ***"))
            if not ok then
                bookFail(prefix .. ": " .. BOOK_ROOMS[roomName] .. " ('" .. roomName
                    .. "') is drawn by no list this mod puts a " .. prefix .. " book in")
            end
        end
    end
    print(string.format("  %d list-family pair(s) carry a RadArchery book", listCount))

    -- Vacuity guard. Every check above is driven by what the LOG holds, so an injection that
    -- stopped running entirely would pass the ladder checks having examined nothing -- and
    -- the room report would be the only thing that noticed. Say it outright.
    if listCount == 0 then
        bookFail("no RadArchery book was injected anywhere -- this check compared nothing")
    end

    -- The room map is the other half that can be silently empty: if Distributions.lua ever
    -- changes shape, roomsByList comes back empty, every list looks unreachable and the
    -- report blames the mod for a defect in this file.
    local mapped = 0
    for _ in pairs(roomsByList) do mapped = mapped + 1 end
    if mapped < 100 then
        bookFail(string.format("the room map holds only %d list(s) -- Distributions.lua has"
            .. " changed shape and every reachability answer above is this file's fault,"
            .. " not the mod's", mapped))
    end
    return bookOk
end

local bookOk = checkBooks()
print("  " .. (bookOk and "PASS" or "FAIL"))

-- ---------------------------------------------------------------------------
-- THE CROSSBOW (2026-10-18-crossbow-plan.md): rare, never in the shelf/workshop-garage lists or
-- the two RadGunMod-capped ones, never in the case rack, findable from a served room, rarer than
-- the Heavy Compound mod-wide, and its bolts only where it is. The lists are written out here,
-- never read from the loot module, so the check cannot agree with the code by construction.
-- ---------------------------------------------------------------------------
print("")
print("Crossbow placement:")
local CROSSBOW_NEVER = {
    "PawnShopGuns", "GunStoreRifles", "GunStoreCases",
    "ShelfGeneric", "OtherGeneric", "Locker", "CrateRandomJunk",
    "GarageCarpentry", "GarageMechanics", "GarageMetalwork", "GarageTools",
}
local CROSSBOW_SERVED_ROOMS = { "hunting", "hunterstorage", "gunstore", "camping" }
local CROSSBOW_BOLT_TYPES = { "RadFletchedBolt", "RadMetalTippedBolt", "RadPinpointCarbonBolt" }

local function lootRoots()
    return {
        { label = "container", lists = ProceduralDistributions.list },
        { label = "outfit", lists = Distributions[1].all },
        { label = "vehicle", lists = VehicleDistributions or {} },
    }
end

local function weightIn(list, fullType)
    local total = 0
    if type(list) == "table" and type(list.items) == "table" then
        for i = 1, #list.items - 1, 2 do
            if list.items[i] == fullType then total = total + (tonumber(list.items[i + 1]) or 0) end
        end
    end
    return total
end

local function weightEverywhere(fullType)
    local total = 0
    for _, root in ipairs(lootRoots()) do
        for _, list in pairs(root.lists) do total = total + weightIn(list, fullType) end
    end
    return total
end

local function checkCrossbow()
    local ok = true
    local function bad(msg) print("  *** " .. msg); ok = false end

    for _, listName in ipairs(CROSSBOW_NEVER) do
        if weightIn(ProceduralDistributions.list[listName], "Base.RadCrossbow") > 0 then
            bad("Base.RadCrossbow is injected into " .. listName)
        end
    end

    local reached = {}
    for listName, list in pairs(ProceduralDistributions.list) do
        if weightIn(list, "Base.RadCrossbow") > 0 then
            for roomName in pairs(roomsByList[listName] or {}) do reached[roomName] = true end
        end
    end
    local served = 0
    for _, roomName in ipairs(CROSSBOW_SERVED_ROOMS) do
        if reached[roomName] then served = served + 1 end
    end
    if served == 0 then bad("no served room can draw a list holding Base.RadCrossbow") end
    print(string.format("  served rooms reaching a crossbow list: %d/%d", served,
        #CROSSBOW_SERVED_ROOMS))

    local crossbow = weightEverywhere("Base.RadCrossbow")
    local heavy = weightEverywhere("Base.RadHeavyCompoundBow")
    if crossbow <= 0 then bad("Base.RadCrossbow appears in no list at all") end
    if not (crossbow < heavy) then
        bad(string.format("the crossbow (%.3f) is not rarer than the Heavy Compound (%.3f)",
            crossbow, heavy))
    end
    print(string.format("  total weight: crossbow %.3f < heavy compound %.3f", crossbow, heavy))

    for _, boltType in ipairs(CROSSBOW_BOLT_TYPES) do
        local fullType = "Base." .. boltType
        local where = 0
        for _, root in ipairs(lootRoots()) do
            for listName, list in pairs(root.lists) do
                if weightIn(list, fullType) > 0 then
                    where = where + 1
                    if weightIn(list, "Base.RadCrossbow") == 0 then
                        bad(fullType .. " is in " .. root.label .. ":" .. tostring(listName)
                            .. " but the crossbow is not")
                    end
                end
            end
        end
        if where == 0 then bad(fullType .. " appears in no list at all") end
        print(string.format("  %s: %d lists, every one also holds the crossbow", fullType, where))
    end
    return ok
end

local crossbowOk = checkCrossbow()
print("  " .. (crossbowOk and "PASS" or "FAIL"))

-- ---------------------------------------------------------------------------
-- THE FIELD GUIDE (Unidentified Flying Bolts): wherever the crossbow drops, plus the outdoors
-- shelf of a bookstore and the mixed magazine rack, never where the crossbow never goes, and
-- once per list. Written out here, never read from the loot module.
-- ---------------------------------------------------------------------------
print("")
print("Field guide placement:")
local FIELD_GUIDE = "Base.RadMagazineUnidentifiedFlyingBolts"
local FIELD_GUIDE_SHOPS = { "BookstoreOutdoors", "MagazineRackMixed" }

local function entriesIn(list, fullType)
    local n = 0
    if type(list) == "table" and type(list.items) == "table" then
        for i = 1, #list.items - 1, 2 do
            if list.items[i] == fullType then n = n + 1 end
        end
    end
    return n
end

local function checkFieldGuide()
    local ok = true
    local function bad(msg) print("  *** " .. msg); ok = false end

    for _, listName in ipairs(CROSSBOW_NEVER) do
        if weightIn(ProceduralDistributions.list[listName], FIELD_GUIDE) > 0 then
            bad(FIELD_GUIDE .. " is injected into " .. listName)
        end
    end

    local withCrossbow, missing = 0, 0
    for listName, list in pairs(ProceduralDistributions.list) do
        if weightIn(list, "Base.RadCrossbow") > 0 then
            withCrossbow = withCrossbow + 1
            if weightIn(list, FIELD_GUIDE) <= 0 then
                bad(listName .. " holds the crossbow but not " .. FIELD_GUIDE)
                missing = missing + 1
            end
        end
        if entriesIn(list, FIELD_GUIDE) > 1 then
            bad(FIELD_GUIDE .. " is injected " .. entriesIn(list, FIELD_GUIDE) .. " times into "
                .. listName)
        end
    end
    if withCrossbow == 0 then bad("no container list holds Base.RadCrossbow") end
    print(string.format("  crossbow lists also holding the field guide: %d/%d",
        withCrossbow - missing, withCrossbow))

    for _, listName in ipairs(FIELD_GUIDE_SHOPS) do
        if weightIn(ProceduralDistributions.list[listName], FIELD_GUIDE) <= 0 then
            bad(FIELD_GUIDE .. " is missing from " .. listName)
        end
    end
    return ok
end

local fieldGuideOk = checkFieldGuide()
print("  " .. (fieldGuideOk and "PASS" or "FAIL"))

-- ---------------------------------------------------------------------------
-- THE SLINGSHOT and its marbles (2026-10-22-slingshot-plan.md): loot-only, toy and sport
-- containers, the marble wherever the slingshot is, never in the bag-and-case rack.
-- ---------------------------------------------------------------------------
print("")
print("Slingshot placement:")
local SLINGSHOT, MARBLE, POUCH = "Base.RadSlingshot", "Base.RadMarble", "Base.RadMarblePouch"
local SLINGSHOT_NEVER = { "GunStoreCases" }

local function checkSlingshot()
    local ok = true
    local function bad(msg) print("  *** " .. msg); ok = false end

    for _, listName in ipairs(SLINGSHOT_NEVER) do
        for _, fullType in ipairs({ SLINGSHOT, MARBLE, POUCH }) do
            if weightIn(ProceduralDistributions.list[listName], fullType) > 0 then
                bad(fullType .. " is injected into " .. listName)
            end
        end
    end

    local slingLists, marbleLists = {}, {}
    for _, root in ipairs(lootRoots()) do
        for listName, list in pairs(root.lists) do
            local s, m = weightIn(list, SLINGSHOT), weightIn(list, MARBLE)
            if s > 0 then
                slingLists[#slingLists + 1] = string.format("%s:%s=%.2f", root.label,
                    tostring(listName), s)
                if m == 0 then
                    bad(SLINGSHOT .. " is in " .. root.label .. ":" .. tostring(listName)
                        .. " but no marbles are")
                end
            end
            if weightIn(list, POUCH) > 0 and m == 0 then
                bad(POUCH .. " is in " .. root.label .. ":" .. tostring(listName)
                    .. " but no loose marbles are")
            end
            if m > 0 and weightIn(list, POUCH) == 0 then
                bad(MARBLE .. " is in " .. root.label .. ":" .. tostring(listName)
                    .. " but no marble pouch is")
            end
            if m > 0 then
                marbleLists[#marbleLists + 1] = string.format("%s:%s=%.2f", root.label,
                    tostring(listName), m)
            end
        end
    end
    table.sort(slingLists)
    table.sort(marbleLists)
    if #slingLists == 0 then bad(SLINGSHOT .. " appears in no list at all") end
    if #marbleLists == 0 then bad(MARBLE .. " appears in no list at all") end
    print(string.format("  %s: %d lists -- %s", SLINGSHOT, #slingLists,
        table.concat(slingLists, ", ")))
    print(string.format("  %s: %d lists -- %s", MARBLE, #marbleLists,
        table.concat(marbleLists, ", ")))

    local sling = weightEverywhere(SLINGSHOT)
    local heavy = weightEverywhere("Base.RadHeavyCompoundBow")
    if not (sling < heavy) then
        bad(string.format("the slingshot (%.3f) is not rarer than the Heavy Compound (%.3f)",
            sling, heavy))
    end
    print(string.format("  total weight: slingshot %.3f < heavy compound %.3f", sling, heavy))
    return ok
end

local slingshotOk = checkSlingshot()
print("  " .. (slingshotOk and "PASS" or "FAIL"))

-- ---------------------------------------------------------------------------
-- THE SHOTGUN PRIMER (2026-10-25-shotgun-primers-plan.md): loot-only, gun and gun-ammo
-- containers only, a pack wherever a loose primer is, never in the slingshot's toy lists.
-- Every expectation written out here, never read from the loot file.
-- ---------------------------------------------------------------------------
print("")
print("Primer placement:")
local PRIMER, PRIMER_PACK = "Base.RadShotgunPrimer", "Base.RadShotgunPrimerPack"
local PRIMER_NEVER = { "GunStoreCases", "CrateToys", "GiftStoreToys", "GigamartToys",
    "BedroomSidetableChild", "ClosetSportsEquipment", "CrateSports", "SportStoreAccessories" }
local PRIMER_ALLOWED = { GunStoreAmmunition = true, GunStoreMagsAmmo = true,
    GunStoreShotguns = true, ArmyStorageAmmunition = true, SWATStorageAmmunition = true,
    FirearmWeapons = true, FirearmWeapons_Mid = true, FirearmWeapons_Late = true,
    GarageFirearms = true, Hunter = true, HuntingLockers = true }

local function checkPrimers()
    local ok = true
    local function bad(msg) print("  *** " .. msg); ok = false end

    for _, listName in ipairs(PRIMER_NEVER) do
        for _, fullType in ipairs({ PRIMER, PRIMER_PACK }) do
            if weightIn(ProceduralDistributions.list[listName], fullType) > 0 then
                bad(fullType .. " is injected into " .. listName)
            end
        end
    end

    local primerLists = {}
    for _, root in ipairs(lootRoots()) do
        for listName, list in pairs(root.lists) do
            local p, k = weightIn(list, PRIMER), weightIn(list, PRIMER_PACK)
            local where = root.label .. ":" .. tostring(listName)
            if (p > 0 or k > 0)
                and not (root.label == "container" and PRIMER_ALLOWED[listName]) then
                bad("a primer or primer pack is in " .. where .. ", which is not a primer list")
            end
            if p > 0 and k == 0 then bad(PRIMER .. " is in " .. where .. " but no pack is") end
            if k > 0 and p == 0 then bad(PRIMER_PACK .. " is in " .. where .. " but no loose primer is") end
            if p > 0 then
                primerLists[#primerLists + 1] = string.format("%s=%.2f", where, p)
                if weightIn(list, SLINGSHOT) > 0 then
                    bad(SLINGSHOT .. " is in the primer list " .. where)
                end
            end
        end
    end
    table.sort(primerLists)
    if #primerLists == 0 then bad(PRIMER .. " appears in no list at all") end
    print(string.format("  %s: %d lists -- %s", PRIMER, #primerLists,
        table.concat(primerLists, ", ")))

    local primerTotal, marbleTotal = weightEverywhere(PRIMER), weightEverywhere(MARBLE)
    if not (primerTotal < marbleTotal) then
        bad(string.format("primers (%.3f) are not rarer overall than marbles (%.3f)",
            primerTotal, marbleTotal))
    end
    print(string.format("  total weight: primer %.3f < marble %.3f", primerTotal, marbleTotal))
    return ok
end

local primersOk = checkPrimers()
print("  " .. (primersOk and "PASS" or "FAIL"))

-- ---------------------------------------------------------------------------
-- THE STEEL BALL BEARING (2026-10-26-slingshot-ammo-tiers-plan.md): loot-only, the slingshot's
-- seven lists (rarer than the marble in each), mechanics shops and hunting cabins, a pack
-- wherever a loose bearing is. The slingshot rock is craft-only: in no list of any root.
-- Every expectation written out here, never read from the loot file.
-- ---------------------------------------------------------------------------
print("")
print("Bearing placement:")
local BEARING, BEARING_PACK, ROCK = "Base.RadBallBearing", "Base.RadBallBearingPack",
    "Base.RadSlingshotRock"
local BEARING_NEVER = { "GunStoreCases" }
local BEARING_SLINGSHOT_LISTS = { "CrateToys", "GiftStoreToys", "GigamartToys",
    "BedroomSidetableChild", "ClosetSportsEquipment", "CrateSports", "SportStoreAccessories" }
local BEARING_EXTRA_LISTS = { "MechanicShelfTools", "ToolCabinetMechanics", "GarageMechanics",
    "Hunter", "HuntingLockers" }
local BEARING_ALLOWED = { CrateToys = true, GiftStoreToys = true, GigamartToys = true,
    BedroomSidetableChild = true, ClosetSportsEquipment = true, CrateSports = true,
    SportStoreAccessories = true, MechanicShelfTools = true, ToolCabinetMechanics = true,
    GarageMechanics = true, Hunter = true, HuntingLockers = true }

local function checkBearings()
    local ok = true
    local function bad(msg) print("  *** " .. msg); ok = false end

    for _, listName in ipairs(BEARING_NEVER) do
        for _, fullType in ipairs({ BEARING, BEARING_PACK }) do
            if weightIn(ProceduralDistributions.list[listName], fullType) > 0 then
                bad(fullType .. " is injected into " .. listName)
            end
        end
    end

    local bearingLists = {}
    for _, root in ipairs(lootRoots()) do
        for listName, list in pairs(root.lists) do
            local b, k = weightIn(list, BEARING), weightIn(list, BEARING_PACK)
            local where = root.label .. ":" .. tostring(listName)
            if (b > 0 or k > 0)
                and not (root.label == "container" and BEARING_ALLOWED[listName]) then
                bad("a bearing or bearing pack is in " .. where .. ", which is not a bearing list")
            end
            if b > 0 and k == 0 then bad(BEARING .. " is in " .. where .. " but no pack is") end
            if k > 0 and b == 0 then
                bad(BEARING_PACK .. " is in " .. where .. " but no loose bearing is")
            end
            if b > 0 then bearingLists[#bearingLists + 1] = string.format("%s=%.2f", where, b) end
            if weightIn(list, ROCK) > 0 then
                bad(ROCK .. " is in " .. where .. " -- the rock is craft-only")
            end
        end
    end
    table.sort(bearingLists)
    if #bearingLists == 0 then bad(BEARING .. " appears in no list at all") end
    print(string.format("  %s: %d lists -- %s", BEARING, #bearingLists,
        table.concat(bearingLists, ", ")))

    for _, listName in ipairs(BEARING_SLINGSHOT_LISTS) do
        local list = ProceduralDistributions.list[listName]
        local b, m = weightIn(list, BEARING), weightIn(list, MARBLE)
        if not (b < m) then
            bad(string.format("bearings (%.3f) are not rarer than marbles (%.3f) in %s",
                b, m, listName))
        end
    end
    for _, listName in ipairs(BEARING_EXTRA_LISTS) do
        if weightIn(ProceduralDistributions.list[listName], SLINGSHOT) > 0 then
            bad(SLINGSHOT .. " is in the bearing-only list " .. listName)
        end
    end

    local bearingTotal, marbleTotal = weightEverywhere(BEARING), weightEverywhere(MARBLE)
    if not (bearingTotal < marbleTotal) then
        bad(string.format("bearings (%.3f) are not rarer overall than marbles (%.3f)",
            bearingTotal, marbleTotal))
    end
    print(string.format("  total weight: bearing %.3f < marble %.3f", bearingTotal, marbleTotal))
    return ok
end

local bearingsOk = checkBearings()
print("  " .. (bearingsOk and "PASS" or "FAIL"))

-- ---------------------------------------------------------------------------
-- Negative tests: an audit that can only ever pass proves nothing. Break the tables on
-- purpose and confirm each defect class is reported.
-- ---------------------------------------------------------------------------
print("")
print("Negative tests (each must be detected):")

local realPrint = print
local function quiet() print = function() end end
local function loud() print = realPrint end

local pdl = ProceduralDistributions.list
local outfits = Distributions[1].all
local allOk = passed

local function check(label, mutate)
    quiet()
    local undo = mutate()
    local ok = RadArchery.auditLoot()
    if undo then undo() end
    loud()
    local detected = (ok == false)
    print(string.format("  %-48s %s", label, detected and "detected" or "*** MISSED ***"))
    return detected
end

local function appendThenRemove(items, item, weight)
    return function()
        table.insert(items, item)
        table.insert(items, weight)
        return function()
            table.remove(items)
            table.remove(items)
        end
    end
end

local function withExtraLogEntry(entry)
    return function()
        local saved = RadArchery.lootLog
        local copy = {}
        for i, e in ipairs(saved) do copy[i] = e end
        table.insert(copy, entry)
        RadArchery.lootLog = copy
        return function() RadArchery.lootLog = saved end
    end
end

allOk = check("craft-only carved bow made lootable",
    appendThenRemove(pdl.ShelfGeneric.items, "Base.RadFineCarvedBow", 2)) and allOk
allOk = check("render-only nocked arrow made lootable",
    appendThenRemove(pdl.ShelfGeneric.items, "Base.RadNockedArrowFletched", 2)) and allOk
allOk = check("bow put back into the bag-and-case rack",
    appendThenRemove(pdl.GunStoreCases.items, "Base.RadCompoundBow", 2)) and allOk
allOk = check("double injection (re-entry guard broken)",
    appendThenRemove(pdl.Hunter.items, "Base.RadPinpointCarbonArrow", 5)) and allOk
allOk = check("zombie outfit injection lost",
    appendThenRemove(outfits.Outfit_Hunter.items, "Base.RadCompoundBow", 2)) and allOk
allOk = check("misspelled distribution list name", withExtraLogEntry({
    scope = "container", list = "HuntingLockerz", item = "Base.RadPinpointCarbonArrow",
    weight = 5, listExists = false })) and allOk
allOk = check("misspelled zombie outfit name", withExtraLogEntry({
    scope = "outfit", list = "Outfit_Huntr", item = "Base.RadPinpointCarbonArrow",
    weight = 5, listExists = false })) and allOk
allOk = check("injected item that has no script", withExtraLogEntry({
    scope = "container", list = "Hunter", item = "Base.NoSuchItem",
    weight = 5, listExists = true })) and allOk
allOk = check("a list swamped past 25% mod content",
    appendThenRemove(pdl.Hunter.items, "Base.RadPinpointCarbonArrow", 500)) and allOk
allOk = check("packaged arrows flooding a list's ammo supply",
    appendThenRemove(pdl.ShelfGeneric.items, "Base.RadPinpointCarbonArrowPack", 3)) and allOk
allOk = check("packaged arrows in a list holding no loose arrows",
    appendThenRemove(pdl.GunStoreCases.items, "Base.RadPinpointCarbonArrowPack", 1)) and allOk
-- CrateTools: roomy, so +60 trips no swamp check, and holds no bow, so no double-injection either --
-- the ordering check is the ONLY one that fires (CrateRandomJunk, a bow list, would also trip that).
allOk = check("factory recurve made commoner than the light compound",
    appendThenRemove(pdl.CrateTools.items, "Base.RadManufacturedRecurveBow", 60)) and allOk

-- REACHABILITY. These two are the checks that would have caught the 2026-08-26 defect, where
-- every list name was spelled correctly and camping stores still had a zero chance.
-- A REAL list holding a real injection, that no room's procList references. Every other
-- check in this file passes on it: the name is spelled correctly, the list exists, the item
-- exists, the weight is sane. Only the room map can tell that nothing can ever open it.
allOk = check("injection into a list no room draws from", function()
    pdl.RadArcheryOrphanList = { rolls = 4, items = { "Base.RadPinpointCarbonArrow", 5 } }
    local saved = RadArchery.lootLog
    local copy = {}
    for i, e in ipairs(saved) do copy[i] = e end
    table.insert(copy, { scope = "container", list = "RadArcheryOrphanList",
        item = "Base.RadPinpointCarbonArrow", weight = 5, listExists = true })
    RadArchery.lootLog = copy
    return function()
        pdl.RadArcheryOrphanList = nil
        RadArchery.lootLog = saved
    end
end) and allOk

-- Deleting the camping store's own room definition must be reported: the lists all still
-- exist and still hold our items, so nothing upstream of the room map can see this.
allOk = check("a served room type left unreachable", function()
    local dist = Distributions[1]
    local saved = dist.camping
    dist.camping = nil
    return function() dist.camping = saved end
end) and allOk

-- Vehicle loot must be audited on the same terms as container loot. Flooding a truck bed
-- with packaged arrows is invisible to every check that only walks ProceduralDistributions.
allOk = check("a vehicle part flooded with packaged arrows",
    appendThenRemove(VehicleDistributions.HunterTruckBed.items, "Base.RadPinpointCarbonArrowCrate", 3))
    and allOk

-- LockerArmyBedroomHome is defined in ProceduralDistributions and referenced by no room's
-- procList anywhere in the game. It carried a books-only exemption from the reachability
-- failure while the books were mirrored from vanilla; that exemption is gone, and this case
-- pins the dead-list failure it used to have to work around.
--
-- Both halves are needed. The reachability pass walks the LOG, not the tables, so appending
-- to the items array alone proves nothing; adding only the log entry would trip the earlier
-- "missing after injection" check instead, and the case would report "detected" for the
-- wrong reason.
allOk = check("a bow placed in a list no room draws from", function()
    local items = pdl.LockerArmyBedroomHome.items
    table.insert(items, "Base.RadCompoundBow")
    table.insert(items, 2)
    local saved = RadArchery.lootLog
    local copy = {}
    for i, e in ipairs(saved) do copy[i] = e end
    table.insert(copy, { scope = "container", list = "LockerArmyBedroomHome",
        item = "Base.RadCompoundBow", weight = 2, listExists = true })
    RadArchery.lootLog = copy
    return function()
        table.remove(items)
        table.remove(items)
        RadArchery.lootLog = saved
    end
end) and allOk

-- ---------------------------------------------------------------------------
-- The same discipline for the skill books. checkBooks() reads the injection LOG and the
-- room map, so each case breaks one of those and confirms the right check fires.
-- ---------------------------------------------------------------------------
local function bookCheck(label, mutate)
    quiet()
    local undo = mutate()
    local ok = checkBooks()
    if undo then undo() end
    loud()
    print(string.format("  %-48s %s", label, (not ok) and "detected" or "*** MISSED ***"))
    return not ok
end

-- Editing the log rather than BOOK_LISTS: the log is what every check reads, and a case that
-- edited the source table would need the whole injection replayed to mean anything.
local function withLog(mutateCopy)
    local saved = RadArchery.lootLog
    local copy = {}
    for i, e in ipairs(saved) do
        copy[i] = { scope = e.scope, list = e.list, item = e.item, weight = e.weight,
            listExists = e.listExists }
    end
    mutateCopy(copy)
    RadArchery.lootLog = copy
    return function() RadArchery.lootLog = saved end
end

local function isBookEntry(e)
    return e.item:match("^Base%.RadBookArchery[1-5]$") ~= nil
end

print("")
print("Negative tests, skill books (each must be detected):")

-- The promise itself. Dropping every library entry must name the two library rooms, not
-- merely lower a count -- this is the check that replaced the vanilla mirror comparison.
allOk = bookCheck("a whole room type left with no book", function()
    return withLog(function(copy)
        for i = #copy, 1, -1 do
            if isBookEntry(copy[i]) and copy[i].list:match("Library") then
                table.remove(copy, i)
            end
        end
    end)
end) and allOk

allOk = bookCheck("a book list that no room draws from", function()
    return withLog(function(copy)
        table.insert(copy, { scope = "container", list = "LockerArmyBedroomHome",
            item = "Base.RadBookArchery1", weight = 10, listExists = true })
    end)
end) and allOk

allOk = bookCheck("a misspelled book list name", function()
    return withLog(function(copy)
        table.insert(copy, { scope = "container", list = "LibraryOutdoorz",
            item = "Base.RadBookArchery1", weight = 10, listExists = false })
    end)
end) and allOk

-- A ladder that lost its top tiers reads as a balance decision, not as a defect.
allOk = bookCheck("a tier missing from one list's ladder", function()
    return withLog(function(copy)
        for i = #copy, 1, -1 do
            if copy[i].item == "Base.RadBookArchery5" and copy[i].list == "LibraryOutdoors" then
                table.remove(copy, i)
            end
        end
    end)
end) and allOk

-- Five flat numbers instead of vanilla's curve: every tier present, every weight wrong.
allOk = bookCheck("a ladder written flat instead of thinned", function()
    return withLog(function(copy)
        for _, e in ipairs(copy) do
            if isBookEntry(e) and e.list == "LibraryOutdoors" then e.weight = 10 end
        end
    end)
end) and allOk

allOk = bookCheck("one book injected twice into a list", function()
    return withLog(function(copy)
        table.insert(copy, { scope = "container", list = "LibraryOutdoors",
            item = "Base.RadBookArchery1", weight = 10, listExists = true })
    end)
end) and allOk

-- Books are container-only. A vehicle or bag entry means an accessor was wired up wrong.
allOk = bookCheck("a book injected into the vehicle scope", function()
    return withLog(function(copy)
        table.insert(copy, { scope = "vehicle", list = "HunterTruckBed",
            item = "Base.RadBookArchery1", weight = 10, listExists = true })
    end)
end) and allOk

-- The vacuity guard: the injection stopping altogether must be louder than a quiet pass.
allOk = bookCheck("the book injection lost entirely", function()
    return withLog(function(copy)
        for i = #copy, 1, -1 do
            if isBookEntry(copy[i]) then table.remove(copy, i) end
        end
    end)
end) and allOk

-- And the guard on this file's own room map, which would otherwise blame the mod for a
-- change in Distributions.lua.
allOk = bookCheck("the room map coming back empty", function()
    local saved = {}
    for k, v in pairs(roomsByList) do saved[k] = v; roomsByList[k] = nil end
    return function() for k, v in pairs(saved) do roomsByList[k] = v end end
end) and allOk

local function fieldGuideCheck(label, mutate)
    quiet()
    local undo = mutate()
    local ok = checkFieldGuide()
    if undo then undo() end
    loud()
    print(string.format("  %-48s %s", label, (not ok) and "detected" or "*** MISSED ***"))
    return not ok
end

local function removeThenRestore(items, item)
    return function()
        for i = 1, #items - 1, 2 do
            if items[i] == item then
                local weight = items[i + 1]
                table.remove(items, i)
                table.remove(items, i)
                return function()
                    table.insert(items, i, weight)
                    table.insert(items, i, item)
                end
            end
        end
        error("negative test anchor not found: " .. item)
    end
end

print("")
print("Negative tests, field guide (each must be detected):")
allOk = fieldGuideCheck("field guide put on household shelving",
    appendThenRemove(pdl.ShelfGeneric.items, FIELD_GUIDE, 1)) and allOk
allOk = fieldGuideCheck("field guide lost from a crossbow list",
    removeThenRestore(pdl.Hunter.items, FIELD_GUIDE)) and allOk

-- Strips the slingshot out of EVERY list in every root, and puts each entry back after.
local function removeEverywhere(fullType)
    return function()
        local undo = {}
        for _, root in ipairs(lootRoots()) do
            for _, list in pairs(root.lists) do
                local items = type(list) == "table" and list.items
                if type(items) == "table" then
                    for i = #items - 1, 1, -2 do
                        if items[i] == fullType then
                            local weight = items[i + 1]
                            table.remove(items, i)
                            table.remove(items, i)
                            undo[#undo + 1] = function()
                                table.insert(items, i, weight)
                                table.insert(items, i, fullType)
                            end
                        end
                    end
                end
            end
        end
        if #undo == 0 then error("negative test anchor not found: " .. fullType) end
        return function() for j = #undo, 1, -1 do undo[j]() end end
    end
end

local function slingshotCheck(label, mutate)
    quiet()
    local undo = mutate()
    local ok = checkSlingshot()
    if undo then undo() end
    loud()
    print(string.format("  %-48s %s", label, (not ok) and "detected" or "*** MISSED ***"))
    return not ok
end

print("")
print("Negative tests, slingshot (each must be detected):")
allOk = slingshotCheck("slingshot lost from every list", removeEverywhere(SLINGSHOT)) and allOk
allOk = slingshotCheck("slingshot put in the bag-and-case rack",
    appendThenRemove(pdl.GunStoreCases.items, SLINGSHOT, 1)) and allOk

local function primerCheck(label, mutate)
    quiet()
    local undo = mutate()
    local ok = checkPrimers()
    if undo then undo() end
    loud()
    print(string.format("  %-48s %s", label, (not ok) and "detected" or "*** MISSED ***"))
    return not ok
end

print("")
print("Negative tests, primer (each must be detected):")
allOk = primerCheck("primer put in a toy crate",
    appendThenRemove(pdl.CrateToys.items, PRIMER, 1)) and allOk
allOk = primerCheck("primer put in the bag-and-case rack",
    appendThenRemove(pdl.GunStoreCases.items, PRIMER, 1)) and allOk
allOk = primerCheck("primer pack lost from one list",
    removeThenRestore(pdl.Hunter.items, PRIMER_PACK)) and allOk
allOk = primerCheck("primer lost from every list", removeEverywhere(PRIMER)) and allOk

local function bearingCheck(label, mutate)
    quiet()
    local undo = mutate()
    local ok = checkBearings()
    if undo then undo() end
    loud()
    print(string.format("  %-48s %s", label, (not ok) and "detected" or "*** MISSED ***"))
    return not ok
end

print("")
print("Negative tests, bearing (each must be detected):")
allOk = bearingCheck("bearing put in the bag-and-case rack",
    appendThenRemove(pdl.GunStoreCases.items, BEARING, 1)) and allOk
allOk = bearingCheck("bearing no rarer than the marble in CrateSports",
    appendThenRemove(pdl.CrateSports.items, BEARING, 5)) and allOk
allOk = bearingCheck("bearing pack lost from one list",
    removeThenRestore(pdl.MechanicShelfTools.items, BEARING_PACK)) and allOk
allOk = bearingCheck("bearing lost from every list", removeEverywhere(BEARING)) and allOk
allOk = bearingCheck("slingshot rock put in a toy crate",
    appendThenRemove(pdl.CrateToys.items, ROCK, 1)) and allOk
allOk = bearingCheck("bearing put in a list outside its set",
    appendThenRemove(pdl.GunStoreAmmunition.items, BEARING, 1)) and allOk

print("")
allOk = allOk and bookOk and crossbowOk and fieldGuideOk and slingshotOk and primersOk
    and bearingsOk

if allOk then
    print("RESULT: PASS")
else
    print("RESULT: FAIL")
end
os.exit(allOk and 0 or 1)
