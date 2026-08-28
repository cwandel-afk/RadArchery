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
-- SKILL BOOK MIRROR: the vanilla side, snapshotted BEFORE the mod runs.
--
-- RadArcheryLoot.lua does not author book weights, it copies BookAiming's. That makes its
-- BOOK_EXPECTED counts a claim about the SHIPPED GAME, and a claim nobody re-checks is a
-- constant waiting to go stale -- so this reads the same vanilla files the mod reads and
-- re-derives them here. Snapshotting before dofile() of the loot script matters: afterwards
-- the arrays hold BookArchery too, and a check that walked them then could not tell a
-- faithful copy from one that had copied itself.
--
-- Deduped by table identity for the same reason the mirror is: vanilla aliases one array
-- under several keys (three bag tables share SurvivorItems), so a name-keyed count would
-- report more lists than exist.
-- ---------------------------------------------------------------------------
local BOOK_SOURCE, BOOK_MINE = "BookAiming", "BookArchery"

-- Vanilla's own thinning curve across the five tiers, restated here because the themed
-- supplement is checked against it. Every vanilla list carrying a full set uses this shape:
-- GunStoreLiterature 10/8/6/4/2, BookstoreBooks 1/0.8/0.6/0.4/0.2, GarageFirearms the same.
local BOOK_TIER_SCALE = { 1, 0.8, 0.6, 0.4, 0.2 }

local function bookWeightsIn(items)
    local found, n = nil, #items
    for i = 1, n - 1, 2 do
        local tier = type(items[i]) == "string" and items[i]:match("^" .. BOOK_SOURCE .. "([1-5])$")
        if tier then
            found = found or {}
            found[tonumber(tier)] = tonumber(items[i + 1])
        end
    end
    return found
end

local vanillaBooks = { container = {}, vehicle = {}, bag = {} }
do
    local function sweep(root, unwrap, into)
        local seen = {}
        for name, v in pairs(root or {}) do
            local items = unwrap(v)
            if items and not seen[items] then
                seen[items] = true
                local w = bookWeightsIn(items)
                if w then into[name] = w end
            end
        end
    end
    local wrapped = function(v)
        if type(v) == "table" and type(v.items) == "table" then return v.items end
    end
    local flat = function(v)
        if type(v) == "table" and type(v[1]) == "string" then return v end
    end
    sweep(ProceduralDistributions.list, wrapped, vanillaBooks.container)
    sweep(VehicleDistributions, wrapped, vanillaBooks.vehicle)
    sweep(BagsAndContainers, flat, vanillaBooks.bag)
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
    for _, e in ipairs(_G.__RADARCHERY_LOOT_LOG) do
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

-- Player-facing loot table dump. docs/loot-table.csv and docs/loot-table-discord.md quote
-- per-container percentages, and hand-computing them is how those two files drift from
-- what the mod actually ships. Uses the audit's own containerChance so there is exactly
-- one copy of the formula.
--
--   RADARCHERY_LOOT_DUMP=1 luajit tools/loot-audit-offline.lua
if os.getenv("RADARCHERY_LOOT_DUMP") then
    print("")
    print("scope,list,item,weight,chance_percent")
    for _, entry in ipairs(_G.__RADARCHERY_LOOT_LOG) do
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
-- SKILL BOOK MIRROR: the mod side, checked against the snapshot above.
--
-- Three separate ways the mirror can be wrong, and only the first is loud at runtime:
--   * it copied the wrong NUMBER of lists (the mod prints, but a print in console.txt
--     among the WorldGen warnings is not a test);
--   * it copied the right lists at the WRONG WEIGHTS -- silent, and reads as a balance
--     decision to anyone who later diffs it against vanilla;
--   * it copied a list vanilla puts no book in at all -- silent, and puts Archery books
--     somewhere the firearm books never appear.
-- ---------------------------------------------------------------------------
-- Which lists vanilla ITSELF stocks with skill books, read out of the loaded tables. This is
-- the authoritative answer to "does the mirror already reach this list?", and it exists
-- because the obvious way to ask -- grepping ProceduralDistributions.lua -- gets it wrong:
-- the file mixes tab and four-space indentation, so a name-matching regex attributed
-- HuntingLockers' books to a neighbouring list and BOOK_LISTS was written with a collision
-- in it. Run this before adding an entry to BOOK_LISTS.
--
--   RADARCHERY_BOOK_LISTS=1 luajit tools/loot-audit-offline.lua
if os.getenv("RADARCHERY_BOOK_LISTS") then
    for scope, t in pairs(vanillaBooks) do
        local names = {}
        for n in pairs(t) do names[#names+1] = tostring(n) end
        table.sort(names)
        print("VANILLA-BOOKS " .. scope .. ": " .. table.concat(names, " "))
    end
end

print("")
print("Skill book mirror (Archery books must land exactly where BookAiming does):")

local bookOk = true
local function bookFail(msg)
    bookOk = false
    print("  ! " .. msg)
end

do
    -- What the mod actually injected, read back out of its own log.
    local mine = { container = {}, vehicle = {}, bag = {} }
    for _, entry in ipairs(_G.__RADARCHERY_LOOT_LOG) do
        local tier = entry.item:match("^Base%." .. BOOK_MINE .. "([1-5])$")
        if tier then
            if not entry.listExists then
                bookFail(entry.item .. " was injected into " .. entry.scope .. " list '"
                    .. entry.list .. "', which does not exist")
            else
                local scope = mine[entry.scope]
                if not scope then
                    bookFail(entry.item .. " landed in unexpected scope '" .. entry.scope .. "'")
                else
                    scope[entry.list] = scope[entry.list] or {}
                    if scope[entry.list][tonumber(tier)] then
                        bookFail(entry.item .. " injected TWICE into '" .. entry.list
                            .. "' -- the identity dedupe did not hold")
                    end
                    scope[entry.list][tonumber(tier)] = entry.weight
                end
            end
        end
    end

    for _, scope in ipairs({ "container", "vehicle", "bag" }) do
        local want, got = vanillaBooks[scope], mine[scope]
        local wantN, gotN = 0, 0
        for _ in pairs(want) do wantN = wantN + 1 end
        for _ in pairs(got) do gotN = gotN + 1 end

        for listName, tiers in pairs(want) do
            local hasTiers = got[listName]
            if not hasTiers then
                bookFail(scope .. " list '" .. listName .. "' holds BookAiming but no "
                    .. BOOK_MINE)
            else
                for tier, weight in pairs(tiers) do
                    local h = hasTiers[tier]
                    if h == nil then
                        bookFail(string.format("%s '%s': vanilla has %s%d at %s, mod has no"
                            .. " %s%d", scope, listName, BOOK_SOURCE, tier, tostring(weight),
                            BOOK_MINE, tier))
                    elseif math.abs(h - weight) > 1e-9 then
                        bookFail(string.format("%s '%s': %s%d is %s but %s%d is %s",
                            scope, listName, BOOK_SOURCE, tier, tostring(weight),
                            BOOK_MINE, tier, tostring(h)))
                    end
                end
                for tier in pairs(hasTiers) do
                    if tiers[tier] == nil then
                        bookFail(string.format("%s '%s': mod injected %s%d where vanilla has"
                            .. " no %s%d", scope, listName, BOOK_MINE, tier, BOOK_SOURCE, tier))
                    end
                end
            end
        end
        -- A mod list vanilla puts no book in is NOT a defect -- it is the themed
        -- supplement (BOOK_LISTS in RadArcheryLoot.lua), which exists because vanilla stocks
        -- its firearm books in gun stores and libraries and touches none of the camping,
        -- hunting or ranger lists this mod is built around. It is checked on its own terms
        -- instead of being excused: all five tiers present, and thinned by vanilla's own
        -- 1/0.8/0.6/0.4/0.2 curve. A themed list that quietly lost its higher tiers, or that
        -- was written as five flat numbers, would otherwise look exactly like this one.
        local themed = 0
        for listName, tiers in pairs(got) do
            if not want[listName] then
                if scope ~= "container" then
                    bookFail(scope .. " list '" .. listName .. "' got Archery books, but the"
                        .. " themed supplement is container-only")
                end
                themed = themed + 1
                local base = tiers[1]
                if not base then
                    bookFail("themed list '" .. listName .. "' has no tier 1 -- the whole"
                        .. " ladder is scaled from it")
                else
                    for tier, ratio in ipairs(BOOK_TIER_SCALE) do
                        local w = tiers[tier]
                        if w == nil then
                            bookFail(string.format("themed list '%s' is missing tier %d",
                                listName, tier))
                        elseif math.abs(w - base * ratio) > 1e-9 then
                            bookFail(string.format("themed list '%s' tier %d is %s, expected"
                                .. " %s (%s x %s)", listName, tier, tostring(w),
                                tostring(base * ratio), tostring(base), tostring(ratio)))
                        end
                    end
                end
            end
        end

        -- A themed list that vanilla ALSO stocks would be injected twice. RadArcheryLoot.lua
        -- resolves that in the mirror's favour and prints; this is the check that makes the
        -- print unnecessary to notice.
        for listName in pairs(want) do
            if got[listName] then
                local tiers, vanillaTiers = got[listName], want[listName]
                local n = 0
                for _ in pairs(tiers) do n = n + 1 end
                local vn = 0
                for _ in pairs(vanillaTiers) do vn = vn + 1 end
                if n ~= vn then
                    bookFail(string.format("%s '%s' has %d mod tier(s) against %d vanilla --"
                        .. " the mirror and BOOK_LISTS may have collided", scope, listName,
                        n, vn))
                end
            end
        end

        print(string.format("  %-10s vanilla %d list(s), mirrored %d, themed %d",
            scope, wantN, gotN - themed, themed))
    end

    -- Vacuity guard. Every comparison above is driven by what the SNAPSHOT found, so if the
    -- snapshot came back empty the whole block passes having compared nothing -- which is
    -- exactly what a renamed vanilla book, or a load-order change, would look like.
    local totalVanilla = 0
    for _, scope in pairs(vanillaBooks) do
        for _ in pairs(scope) do totalVanilla = totalVanilla + 1 end
    end
    if totalVanilla == 0 then
        bookFail("no vanilla " .. BOOK_SOURCE .. " placement found at all -- this check"
            .. " compared nothing. The base game has renamed or moved its skill books.")
    end
end

print("  " .. (bookOk and "PASS" or "FAIL"))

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
        local saved = _G.__RADARCHERY_LOOT_LOG
        local copy = {}
        for i, e in ipairs(saved) do copy[i] = e end
        table.insert(copy, entry)
        _G.__RADARCHERY_LOOT_LOG = copy
        return function() _G.__RADARCHERY_LOOT_LOG = saved end
    end
end

allOk = check("craft-only carved bow made lootable",
    appendThenRemove(pdl.ShelfGeneric.items, "Base.FineCarvedBow", 2)) and allOk
allOk = check("render-only nocked arrow made lootable",
    appendThenRemove(pdl.ShelfGeneric.items, "Base.NockedArrowHunting", 2)) and allOk
allOk = check("bow put back into the bag-and-case rack",
    appendThenRemove(pdl.GunStoreCases.items, "Base.CompoundBowBlue", 2)) and allOk
allOk = check("one colour made commoner than its siblings",
    appendThenRemove(pdl.Hunter.items, "Base.CompoundBowRed", 2)) and allOk
allOk = check("double injection (re-entry guard broken)",
    appendThenRemove(pdl.Hunter.items, "Base.CarbonHuntingArrow", 5)) and allOk
allOk = check("zombie outfit injection lost",
    appendThenRemove(outfits.Outfit_Hunter.items, "Base.CompoundBowRed", 2)) and allOk
allOk = check("misspelled distribution list name", withExtraLogEntry({
    scope = "container", list = "HuntingLockerz", item = "Base.CarbonHuntingArrow",
    weight = 5, listExists = false })) and allOk
allOk = check("misspelled zombie outfit name", withExtraLogEntry({
    scope = "outfit", list = "Outfit_Huntr", item = "Base.CarbonHuntingArrow",
    weight = 5, listExists = false })) and allOk
allOk = check("injected item that has no script", withExtraLogEntry({
    scope = "container", list = "Hunter", item = "Base.NoSuchItem",
    weight = 5, listExists = true })) and allOk
allOk = check("a list swamped past 25% mod content",
    appendThenRemove(pdl.Hunter.items, "Base.CarbonHuntingArrow", 500)) and allOk
allOk = check("packaged arrows flooding a list's ammo supply",
    appendThenRemove(pdl.ShelfGeneric.items, "Base.CarbonArrowPack", 3)) and allOk
allOk = check("packaged arrows in a list holding no loose arrows",
    appendThenRemove(pdl.GunStoreCases.items, "Base.CarbonArrowPack", 1)) and allOk

-- REACHABILITY. These two are the checks that would have caught the 2026-08-26 defect, where
-- every list name was spelled correctly and camping stores still had a zero chance.
-- A REAL list holding a real injection, that no room's procList references. Every other
-- check in this file passes on it: the name is spelled correctly, the list exists, the item
-- exists, the weight is sane. Only the room map can tell that nothing can ever open it.
allOk = check("injection into a list no room draws from", function()
    pdl.RadArcheryOrphanList = { rolls = 4, items = { "Base.CarbonHuntingArrow", 5 } }
    local saved = _G.__RADARCHERY_LOOT_LOG
    local copy = {}
    for i, e in ipairs(saved) do copy[i] = e end
    table.insert(copy, { scope = "container", list = "RadArcheryOrphanList",
        item = "Base.CarbonHuntingArrow", weight = 5, listExists = true })
    _G.__RADARCHERY_LOOT_LOG = copy
    return function()
        pdl.RadArcheryOrphanList = nil
        _G.__RADARCHERY_LOOT_LOG = saved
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
    appendThenRemove(VehicleDistributions.HunterTruckBed.items, "Base.CarbonArrowCrate", 3))
    and allOk

-- The skill book reachability exemption must not be a hole. LockerArmyBedroomHome is
-- unreachable in vanilla and is excused for BOOKS ONLY; putting a bow there is a placement
-- this mod chose, and must fail exactly as any other dead list would. Without this case the
-- exemption could widen to "any list holding a book" and nobody would notice.
--
-- Both halves are needed. The reachability pass walks the LOG, not the tables, so appending
-- to the items array alone would leave mirroredOnly[LockerArmyBedroomHome] true and prove
-- nothing; adding only the log entry would trip the earlier "missing after injection" check
-- instead, and the case would report "detected" for the wrong reason.
allOk = check("a bow placed in a list that is unreachable in vanilla", function()
    local items = pdl.LockerArmyBedroomHome.items
    table.insert(items, "Base.CompoundBowRed")
    table.insert(items, 2)
    local saved = _G.__RADARCHERY_LOOT_LOG
    local copy = {}
    for i, e in ipairs(saved) do copy[i] = e end
    table.insert(copy, { scope = "container", list = "LockerArmyBedroomHome",
        item = "Base.CompoundBowRed", weight = 2, listExists = true })
    _G.__RADARCHERY_LOOT_LOG = copy
    return function()
        table.remove(items)
        table.remove(items)
        _G.__RADARCHERY_LOOT_LOG = saved
    end
end) and allOk

print("")
allOk = allOk and bookOk
if allOk then
    print("RESULT: PASS")
else
    print("RESULT: FAIL")
end
os.exit(allOk and 0 or 1)
