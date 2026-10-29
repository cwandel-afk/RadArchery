-- Loot self-audit -- a development tool, inert in normal play. Absence proves nothing
-- in a random loot table, so this reads the live distribution tables back instead.
-- How to run it, and every design decision in it: loot.md

require 'Items/ProceduralDistributions'
require 'Items/Distributions'
require 'Vehicles/VehicleDistributions'
-- Read by bagRolls and listFor, as a global -- RadArcheryLoot.lua no longer requires it. loot.md
require 'Items/Distribution_BagsAndContainers'

RadArchery = RadArchery or {}

-- Written out, never imported: a check reading them from the code under test always passes.

-- Craft-only: finding one in a container would make the whole crafting tier pointless.
local NEVER_LOOTABLE = {
    "RadCrudeCarvedBow", "RadCarvedBow", "RadFineCarvedBow",
    "RadRecurveBow", "RadHornBow", "RadFiberglassBowStave", "RadCarvedHornLimb",
    "RadCarvedArrow", "RadFletchedArrow", "RadStoneTippedArrow", "RadBoneTippedArrow",
    "RadMetalTippedArrow",
    "RadBodkinArrow", "RadBroadheadArrow", "RadFirecrackerArrow",
    -- Craft-only finished arrows, and loose MFD heads that must only ever appear via a pack.
    "RadBulletPointCarbonArrow", "RadBroadheadCarbonArrow",
    "RadBulletPointArrowhead", "RadBroadheadCarbonArrowhead",
    -- Render-only off-hand items; they must never reach an inventory as loot.
    "RadNockedArrowCarved", "RadNockedArrowFletched",
    "RadNockedArrowBodkin", "RadNockedArrowBroadhead", "RadNockedArrowStoneTipped",
    "RadNockedArrowBoneTipped", "RadNockedArrowMetalTipped", "RadNockedArrowPinpointCarbon",
    "RadNockedArrowBulletPointCarbon", "RadNockedArrowBroadheadCarbon",
    -- Parser-only tracer registrars -- no art, and meaningless in an inventory. ammo-types.md
    "RadTracerCarved", "RadTracerMetalTipped",
    "RadTracerPinpointCarbon", "RadTracerFletched",
    "RadTracerStoneTipped", "RadTracerBoneTipped",
    "RadTracerBodkin", "RadTracerBroadhead",
    "RadTracerBulletPointCarbon", "RadTracerBroadheadCarbon",
    "RadTracerFirecracker", "RadTracerCrossbowBolt", "RadTracerMarble",
    -- The slingshot's render-only off-hand marble.
    "RadNockedMarble",
    -- Craft-only bolts, as their arrows; only the Fletched, Metal-Tipped and Pinpoint are loot.
    "RadCarvedBolt", "RadFirecrackerBolt", "RadStoneTippedBolt", "RadBoneTippedBolt",
    "RadBodkinBolt", "RadBroadheadBolt",
    "RadBulletPointCarbonBolt", "RadBroadheadCarbonBolt",
    -- The primer's tracer registrar and its hidden bang profile (never an inventory item).
    "RadTracerShotgunPrimer", "RadPrimerBang",
    -- Craft-only: the slingshot rock is chiselled from a Stone2, never found.
    "RadSlingshotRock",
    -- The bearing's and the rock's tracer registrars.
    "RadTracerBallBearing", "RadTracerSlingshotRock",
}

-- Loot-only: the crossbow and the bolts that ride with it must each be findable somewhere.
local CROSSBOW_LOOTABLE = { "RadCrossbow", "RadFletchedBolt", "RadMetalTippedBolt",
                            "RadPinpointCarbonBolt" }

-- Loot-only: the slingshot, its marbles and their pouch must each be findable somewhere.
local SLINGSHOT_LOOTABLE = { "RadSlingshot", "RadMarble", "RadMarblePouch" }

-- Loot-only: the shotgun primer and its pack must each be findable somewhere.
local PRIMER_LOOTABLE = { "RadShotgunPrimer", "RadShotgunPrimerPack" }

-- Loot-only: the steel ball bearing and its pack must each be findable somewhere.
local BEARING_LOOTABLE = { "RadBallBearing", "RadBallBearingPack" }

local BOW_TIERS = { normal = "RadCompoundBow", heavy = "RadHeavyCompoundBow",
                    manufactured = "RadManufacturedRecurveBow" }

-- GunStoreCases holds no weapon of any kind; putting bows back is the easy mistake.
local NO_WEAPONS_LIST = "GunStoreCases"

-- Arrow payload per item, for the supply invariant -- written out, not imported.
local ARROW_PAYLOAD = {
    RadPinpointCarbonArrow = 1,
    RadPinpointCarbonArrowPack    = 12,
    RadPinpointCarbonArrowCrate   = 60,
    -- Manufactured tip chain: the shaft is the loose half, the cases carry their head count.
    RadCarbonArrowShaft               = 1,
    RadCarbonArrowShaftPack           = 12,
    RadBulletPointArrowheadPack5      = 5,
    RadBulletPointArrowheadPack10     = 10,
    RadBroadheadCarbonArrowheadPack5  = 5,
    RadBroadheadCarbonArrowheadPack10 = 10,
}

-- Supply ceiling as a multiple of loose weight; the worst shipped ratio is 3.5.
local SUPPLY_CEILING = 5

-- Rooms this mod claims to serve. A list existing is not a player reaching it. loot.md
local SERVED_ROOMS = {
    -- Retail floors, the places a player goes looking on purpose.
    "gunstore", "hunting", "camping", "sportstore", "armysurplus", "pawnshop",
    "outdoorsupply",
    -- Their stockrooms and back offices.
    "gunstorestorage", "hunterstorage", "campingstorage", "outdoorsupply_storage",
    "pawnshopoffice",
    -- Ranger stations and the camp worker dorms.
    "rangerlocker", "rangeroffice", "rangerstorage", "garage_ranger", "campworkerdorm",
    -- Fishing and the two libraries are served by the SKILL BOOKS alone -- see loot.md.
    "fishingstorage", "library", "universitylibrary",
}

local function say(msg)
    print("[RadArchery] " .. msg)
end

-- items is a flat {name, weight, name, weight, ...} sequence.
local function totalWeight(items)
    local total = 0
    for i = 2, #items, 2 do
        total = total + (tonumber(items[i]) or 0)
    end
    return total
end

-- More than one weight means a double injection -- a broken re-entry guard.
local function weightsOf(items, fullType)
    local found = {}
    for i = 1, #items - 1, 2 do
        if items[i] == fullType then
            table.insert(found, tonumber(items[i + 1]) or 0)
        end
    end
    return found
end

-- A weight is a literal percent per roll; the list total does not divide in. loot.md
local LOOT_MULTIPLIER = 0.6

local function perRollChance(weight)
    return math.min(weight * LOOT_MULTIPLIER / 100, 1)
end

-- Chance a container drawing from this list yields the item at least once across its rolls.
local function containerChance(weight, rolls)
    return 1 - (1 - perRollChance(weight)) ^ (rolls or 1)
end

-- Exported so the offline audit need not restate this formula and drift from it.
RadArchery.containerChance = containerChance

-- Chance at least one item from a set lands, for "any bow" / "any mod item" questions.
local function anyChance(weights, rolls)
    local none = 1
    for _, w in ipairs(weights) do
        none = none * (1 - perRollChance(w)) ^ (rolls or 1)
    end
    return 1 - none
end

-- Sorts by tostring: table.sort throws on the mixed-type keys VehicleDistributions has.
local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do table.insert(keys, k) end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

-- Both roots as {label, name -> listTable} pairs, so one sweep covers container and zombie.
local function scopes()
    local out = {}
    if ProceduralDistributions and ProceduralDistributions.list then
        table.insert(out, { label = "container", lists = ProceduralDistributions.list })
    end
    if Distributions and Distributions[1] and Distributions[1].all then
        table.insert(out, { label = "outfit", lists = Distributions[1].all })
    end
    if VehicleDistributions then
        table.insert(out, { label = "vehicle", lists = VehicleDistributions })
    end
    -- BagsAndContainers is deliberately absent here -- it would read as coverage. loot.md
    return out
end

-- Searches both roots, each list's junk table, and both spellings the engine accepts.
local function findItemEverywhere(bareType)
    local hits = {}
    for _, scope in ipairs(scopes()) do
        for listName, list in pairs(scope.lists) do
            if type(list) == "table" then
                for _, sub in ipairs({ list, list.junk }) do
                    if type(sub) == "table" and sub.items then
                        local n = #weightsOf(sub.items, "Base." .. bareType)
                            + #weightsOf(sub.items, bareType)
                        if n > 0 then
                            local key = scope.label .. ":" .. listName
                            hits[key] = (hits[key] or 0) + n
                        end
                    end
                end
            end
        end
    end
    return hits
end

-- Total weight across both roots; used where colours agreeing matters more than the number.
local function totalWeightEverywhere(bareType)
    local total = 0
    for _, scope in ipairs(scopes()) do
        for _, list in pairs(scope.lists) do
            if type(list) == "table" then
                for _, sub in ipairs({ list, list.junk }) do
                    if type(sub) == "table" and sub.items then
                        for _, w in ipairs(weightsOf(sub.items, "Base." .. bareType)) do
                            total = total + w
                        end
                        for _, w in ipairs(weightsOf(sub.items, bareType)) do
                            total = total + w
                        end
                    end
                end
            end
        end
    end
    return total
end

-- Takes the MAXIMUM rolls over every bag referencing the array -- not pairs() order. loot.md
local function bagRolls(items)
    local best = nil
    for _, bag in pairs(BagsAndContainers or {}) do
        if type(bag) == "table" and bag.items == items and tonumber(bag.rolls) then
            local r = tonumber(bag.rolls)
            if not best or r > best then best = r end
        end
    end
    return best or 1
end

local function listFor(entry)
    if entry.scope == "outfit" then
        local all = Distributions and Distributions[1] and Distributions[1].all
        return all and all[entry.list]
    end
    if entry.scope == "vehicle" then
        return VehicleDistributions and VehicleDistributions[entry.list]
    end
    -- Normalises the flat bag array once rather than at four call sites; wrapper is read-only.
    if entry.scope == "bag" then
        local items = BagsAndContainers and BagsAndContainers[entry.list]
        if type(items) ~= "table" then return nil end
        return { items = items, rolls = bagRolls(items) }
    end
    local pd = ProceduralDistributions and ProceduralDistributions.list
    return pd and pd[entry.list]
end

-- `all` is included deliberately -- the pseudo-room whose entries apply in every building.
local function roomsByList()
    local byList = {}
    local dist = Distributions and Distributions[1]
    if type(dist) ~= "table" then return byList end
    for roomName, room in pairs(dist) do
        if type(room) == "table" then
            for _, container in pairs(room) do
                -- Outfit_* entries carry `items`, not `procList`, so this skips them by shape.
                if type(container) == "table" and type(container.procList) == "table" then
                    for _, entry in ipairs(container.procList) do
                        if type(entry) == "table" and entry.name then
                            byList[entry.name] = byList[entry.name] or {}
                            byList[entry.name][roomName] = true
                        end
                    end
                end
            end
        end
    end
    return byList
end

function RadArchery.auditLoot()
    local log = RadArchery.lootLog
    local failures = {}

    local function fail(msg) table.insert(failures, msg) end

    say("================ LOOT AUDIT ================")

    if not (ProceduralDistributions and ProceduralDistributions.list) then
        say("FAIL: ProceduralDistributions.list is missing entirely.")
        return false
    end
    if not (Distributions and Distributions[1] and Distributions[1].all) then
        say("FAIL: Distributions[1].all is missing -- zombie-carried loot cannot be checked.")
        return false
    end
    if not log then
        say("FAIL: no injection log. RadArcheryLoot.lua did not run -- check console.txt")
        say("      above this line for a Lua error in the loot script.")
        return false
    end

    -- Group the injection log by item so the report reads one line per item.
    local byItem, order = {}, {}
    for _, entry in ipairs(log) do
        if not byItem[entry.item] then
            byItem[entry.item] = {}
            table.insert(order, entry.item)
        end
        table.insert(byItem[entry.item], entry)
    end
    table.sort(order)

    say(#order .. " items, " .. #log .. " injections. Chance is per container (or per")
    say("zombie), at default sandbox loot settings. One colour of one tier — multiply by")
    say("the colour count for 'any bow of this tier'. Crowding is reported further down.")
    say("--------------------------------------------")

    for _, fullType in ipairs(order) do
        -- A typo, or a parse error de-registering the item, leaves the entry pointing at nothing.
        if getScriptManager():getItem(fullType) == nil then
            fail(fullType .. " is not a registered item (typo, or its script failed to parse)")
        end

        -- Per-scope rollups: what matters is how likely the item is overall, not list by list.
        local perScope = {}
        for _, entry in ipairs(byItem[fullType]) do
            if not entry.listExists then
                fail(fullType .. ": " .. entry.scope .. " list '" .. entry.list
                    .. "' does not exist -- injection was silently skipped")
            else
                local list = listFor(entry)
                local weights = weightsOf(list.items, fullType)

                if #weights == 0 then
                    fail(fullType .. ": missing from '" .. entry.list .. "' after injection")
                elseif #weights > 1 then
                    fail(fullType .. ": present " .. #weights .. " times in '" .. entry.list
                        .. "' -- double injection, the re-entry guard did not hold")
                else
                    local s = perScope[entry.scope] or { lists = 0, best = 0, sum = 0 }
                    local pct = containerChance(weights[1], list.rolls)
                    s.lists = s.lists + 1
                    s.sum = s.sum + pct
                    if pct > s.best then s.best = pct; s.bestList = entry.list end
                    perScope[entry.scope] = s
                end
            end
        end

        local parts = {}
        for _, scopeName in ipairs(sortedKeys(perScope)) do
            local s = perScope[scopeName]
            table.insert(parts, string.format("%s: %d lists, avg %.2f%%, best %.2f%% (%s)",
                scopeName, s.lists, s.sum / s.lists * 100, s.best * 100, s.bestList))
        end
        say(string.format("  %-30s %s", fullType, table.concat(parts, "  |  ")))
    end

    -- Per-list crowding. Two numbers, both wanted: mod share, and any-mod-item. loot.md
    say("--------------------------------------------")
    say("Share of each list that is now RadArchery content:")
    local modWeight, modWeights = {}, {}
    for _, entry in ipairs(log) do
        if entry.listExists then
            local key = entry.scope .. ":" .. entry.list
            modWeight[key] = (modWeight[key] or 0) + entry.weight
            modWeights[key] = modWeights[key] or {}
            table.insert(modWeights[key], entry.weight)
        end
    end
    for _, key in ipairs(sortedKeys(modWeight)) do
        local scopeName, listName = key:match("^(%a+):(.+)$")
        local list = listFor({ scope = scopeName, list = listName })
        if not (list and list.items) then
            -- Report rather than index nil: an audit that dies partway says less than one failing.
            fail(listName .. " was injected into but no longer exists in the "
                .. scopeName .. " tables")
        else
            local total = totalWeight(list.items)
            local mine = modWeight[key]
            local share = total > 0 and (mine / total) or 0
            local anyMod = anyChance(modWeights[key], list.rolls)
            local flag = ""
            if share > 0.25 then
                flag = "  <-- CROWDED"
                fail(listName .. " is " .. string.format("%.1f%%", share * 100)
                    .. " RadArchery content -- keep a list at or under 25%")
            end
            say(string.format("  %-28s vanilla %6.1f + mod %5.1f = %6.1f  mod share %5.1f%%"
                .. "  any mod item %5.1f%%%s",
                listName, total - mine, mine, total, share * 100, anyMod * 100, flag))
        end
    end

    -- Reachability -- everything above passes on a mod nobody can find loot from. loot.md
    say("--------------------------------------------")
    say("Room reachability (which room types can draw each list):")
    local byList = roomsByList()
    local reachedRooms = {}
    local injectedLists = {}

    -- No exemption: every list in this file is a placement this mod chose, books included.
    for _, entry in ipairs(log) do
        if entry.listExists and entry.scope == "container" then
            injectedLists[entry.list] = true
        end
    end
    for _, listName in ipairs(sortedKeys(injectedLists)) do
        local rooms = byList[listName]
        if not rooms then
            fail(listName .. " is referenced by no room's procList -- nothing injected"
                .. " into it can ever spawn. Check the name against Distributions.lua")
        else
            for roomName in pairs(rooms) do reachedRooms[roomName] = true end
            local names = sortedKeys(rooms)
            local shown = #names <= 4 and table.concat(names, ", ")
                or (table.concat({ names[1], names[2], names[3], names[4] }, ", ")
                    .. ", +" .. (#names - 4) .. " more")
            say(string.format("  %-28s %d room(s): %s", listName, #names, shown))
        end
    end

    -- The positive half: I walked into a camping store, could I have found anything?
    local missing = {}
    for _, roomName in ipairs(SERVED_ROOMS) do
        if not reachedRooms[roomName] then table.insert(missing, roomName) end
    end
    if #missing > 0 then
        fail("no injected list is reachable from these room types: "
            .. table.concat(missing, ", ")
            .. " -- a player searching one of those finds nothing, ever")
    end
    say(string.format("served room types reached: %d/%d",
        #SERVED_ROOMS - #missing, #SERVED_ROOMS))

    -- Arrow-equivalent supply. Crowding counts weight, not payload, so it cannot see this.
    say("--------------------------------------------")
    say("Arrow-equivalent supply per list (loose + 12x pack + 60x crate):")
    local supplyRoots = { { "", ProceduralDistributions.list } }
    if VehicleDistributions then
        table.insert(supplyRoots, { "vehicle:", VehicleDistributions })
    end
    for _, root in ipairs(supplyRoots) do
    local prefix, lists = root[1], root[2]
    for _, listName in ipairs(sortedKeys(lists)) do
        local list = lists[listName]
        if type(list) == "table" and list.items then
            local loose, supply = 0, 0
            for bareType, payload in pairs(ARROW_PAYLOAD) do
                for _, w in ipairs(weightsOf(list.items, "Base." .. bareType)) do
                    supply = supply + w * payload
                    if payload == 1 then loose = loose + w end
                end
            end
            if supply > 0 then
                if loose == 0 then
                    fail(prefix .. listName .. " carries packaged arrows but no loose ones"
                        .. " -- packaging rides alongside the arrow it packages, never alone")
                else
                    if supply > SUPPLY_CEILING * loose then
                        fail(string.format("%s%s delivers %.1f arrow-equivalents against a"
                            .. " loose weight of %.2f (%.1fx, ceiling %dx) -- lower the pack"
                            .. " or crate weight", prefix, listName, supply, loose,
                            supply / loose, SUPPLY_CEILING))
                    end
                    say(string.format("  %-28s loose %5.2f  supply %6.2f  ratio %4.2fx",
                        prefix .. listName, loose, supply, supply / loose))
                end
            end
        end
    end
    end

    -- Negative check: craft-only and render-only items must be reachable from nothing.
    say("--------------------------------------------")
    for _, itemType in ipairs(NEVER_LOOTABLE) do
        for key in pairs(findItemEverywhere(itemType)) do
            fail(itemType .. " is lootable via '" .. key
                .. "' -- craft-only and render-only items must never spawn")
        end
    end
    say("craft-only / render-only items checked: " .. #NEVER_LOOTABLE .. " (all must be absent)")

    -- Each compound tier is ONE item and must be findable somewhere.
    for _, prefix in pairs(BOW_TIERS) do
        if totalWeightEverywhere(prefix) == 0 then
            fail(prefix .. " appears in no list at all")
        end
    end
    say("lootable bow items present: 3 (the colour rolls at spawn, so there is no per-colour weight)")

    for _, itemType in ipairs(CROSSBOW_LOOTABLE) do
        if totalWeightEverywhere(itemType) == 0 then
            fail(itemType .. " appears in no list at all")
        end
    end
    say("lootable crossbow items present: " .. #CROSSBOW_LOOTABLE)

    for _, itemType in ipairs(SLINGSHOT_LOOTABLE) do
        if totalWeightEverywhere(itemType) == 0 then
            fail(itemType .. " appears in no list at all")
        end
    end
    say("lootable slingshot items present: " .. #SLINGSHOT_LOOTABLE)

    for _, itemType in ipairs(PRIMER_LOOTABLE) do
        if totalWeightEverywhere(itemType) == 0 then
            fail(itemType .. " appears in no list at all")
        end
    end
    say("lootable primer items present: " .. #PRIMER_LOOTABLE)

    for _, itemType in ipairs(BEARING_LOOTABLE) do
        if totalWeightEverywhere(itemType) == 0 then
            fail(itemType .. " appears in no list at all")
        end
    end
    say("lootable bearing items present: " .. #BEARING_LOOTABLE)

    -- Negative check: the heavy tier is the rarer find, everywhere and overall.
    local normalTotal = totalWeightEverywhere("RadCompoundBow")
    local heavyTotal = totalWeightEverywhere("RadHeavyCompoundBow")
    if heavyTotal >= normalTotal then
        fail(string.format("heavy compound bows are not rarer than normal ones"
            .. " (heavy %.3f vs normal %.3f total weight)", heavyTotal, normalTotal))
    end
    say(string.format("tier ratio: normal %.3f / heavy %.3f total weight per tier",
        normalTotal, heavyTotal))

    -- Negative check: factory recurve between the compounds, mod-wide (two lists capped). loot.md
    local manuTotal = totalWeightEverywhere("RadManufacturedRecurveBow")
    if not (heavyTotal < manuTotal and manuTotal < normalTotal) then
        fail(string.format("the factory recurve is not between the compounds in rarity"
            .. " (heavy %.3f < manufactured %.3f < normal %.3f total weight wanted)",
            heavyTotal, manuTotal, normalTotal))
    end
    say(string.format("manufactured recurve: %.3f total weight (between heavy and normal)", manuTotal))

    -- Negative check: no bow in the bag-and-case rack.
    local pd = ProceduralDistributions.list
    local caseRack = pd[NO_WEAPONS_LIST]
    if caseRack then
        local leaks = 0
        for _, prefix in pairs(BOW_TIERS) do
            if #weightsOf(caseRack.items, "Base." .. prefix) > 0 then
                leaks = leaks + 1
                fail(prefix .. " is in " .. NO_WEAPONS_LIST
                    .. " -- that list holds bags and cases, never a weapon")
            end
        end
        if #weightsOf(caseRack.items, "Base.RadCrossbow") > 0 then
            leaks = leaks + 1
            fail("RadCrossbow is in " .. NO_WEAPONS_LIST
                .. " -- that list holds bags and cases, never a weapon")
        end
        if #weightsOf(caseRack.items, "Base.RadSlingshot") > 0 then
            leaks = leaks + 1
            fail("RadSlingshot is in " .. NO_WEAPONS_LIST
                .. " -- that list holds bags and cases, never a weapon")
        end
        say(NO_WEAPONS_LIST .. " weapon leaks: " .. leaks .. " (must be 0)")

    end

    say("--------------------------------------------")
    if #failures == 0 then
        say("PASS -- no problems found.")
    else
        say("FAILURES (" .. #failures .. "):")
        for _, msg in ipairs(failures) do say("  ! " .. msg) end
    end
    say("============ END LOOT AUDIT ============")

    return #failures == 0
end

-- Runs after the injection's handler: PZ loads the directory alphabetically. loot.md
Events.OnInitWorld.Add(function()
    if RadArchery.Debug then RadArchery.auditLoot() end
end)
