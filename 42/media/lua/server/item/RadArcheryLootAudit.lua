-- Loot self-audit — a development tool, inert in normal play.
--
-- Walking into a hunting cabin and not finding a bow proves nothing: container loot is
-- random, so absence is only evidence after dozens of containers. This reads the live
-- distribution tables back instead, which turns "did the loot land where I intended" into
-- a deterministic check that runs in one second.
--
-- Two ways to run it:
--   1. Set RadArchery.Debug = true in lua/shared/RadArcheryRegistry.lua. The audit then
--      runs automatically on world init and writes to console.txt.
--   2. Call RadArchery.auditLoot() from the in-game Lua console at any time. This works
--      regardless of the Debug flag and needs no restart.
--
-- Read the results with:
--   Get-Content "$env:USERPROFILE\Zomboid\console.txt" -Wait -Tail 200 | Select-String "RadArchery"

require 'Items/ProceduralDistributions'
require 'Items/Distributions'
require 'Vehicles/VehicleDistributions'

RadArchery = RadArchery or {}

-- ---------------------------------------------------------------------------
-- Expectations. Deliberately written out here rather than imported from
-- RadArcheryLoot.lua — a check that reads its expectations from the code under test
-- passes no matter what that code does.
-- ---------------------------------------------------------------------------

-- Craft-only. The carved line is gated behind Carving 1/4/9 and its arrows behind
-- Carving 1; finding one in a container would make the whole crafting tier pointless.
local NEVER_LOOTABLE = {
    "CrudeCarvedBow", "CarvedBow", "FineCarvedBow",
    "CarvedArrow", "FineCarvedArrow", "StoneTippedArrow", "BoneTippedArrow",
    "TippedCarvedArrow",
    -- Render-only off-hand items driven by RadArcheryNockedArrow.lua. They are not real
    -- equipment and must never reach a player's inventory as loot.
    "NockedArrowCarved", "NockedArrowHunting",
    -- Parser-only items whose sole job is to make the engine build a bullet-tracer config
    -- for each custom AmmoType (see scripts/ammo/RadArcheryTracerRegistrars.txt). They hold
    -- no art and mean nothing in an inventory.
    "RadArcheryTracerRegistrarCarved", "RadArcheryTracerRegistrarTipped",
    "RadArcheryTracerRegistrarHunting", "RadArcheryTracerRegistrarFineCarved",
    "RadArcheryTracerRegistrarStoneTipped", "RadArcheryTracerRegistrarBoneTipped",
}

-- The colours of each compound tier are mechanically identical, so no colour may be
-- easier to find than another. This is the invariant the pre-release loot pass existed to
-- restore: colours used to be split across two lists, which made three of them
-- reachable only from a gun store's case rack.
local BOW_COLORS = { "Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink" }
local BOW_TIERS = { normal = "CompoundBow", heavy = "CompoundBowHeavy" }

-- GunStoreCases holds bags and cases and no weapon of any kind, so no bow may be in it.
-- Named explicitly because putting bows back is the easy mistake: the list sounds like a
-- weapon rack, and bows did spawn there before v1.
local NO_WEAPONS_LIST = "GunStoreCases"

-- Arrow payload per item, for the supply invariant below. Written out here rather than
-- imported from RadArcheryLoot.lua for the same reason as every other expectation in this
-- file: a check that reads its numbers from the code under test passes no matter what that
-- code does.
local ARROW_PAYLOAD = {
    CarbonHuntingArrow = 1,
    CarbonArrowPack    = 12,
    CarbonArrowCrate   = 60,
}

-- A list may not deliver more than this multiple of its LOOSE arrow weight once packaging
-- payload is counted. At the shipped weights the worst ratio is 3.5, so this leaves real
-- margin without being vacuous.
local SUPPLY_CEILING = 5

-- ROOMS THIS MOD CLAIMS TO SERVE.
--
-- A distribution list existing is not the same as a player being able to reach it.
-- Distributions.lua maps each room type to the lists its containers roll, and until
-- 2026-08-26 nothing here checked that mapping -- so `CampingLockers` (which resolves to
-- `campworkerdorm`, not a camping store) and `GunStoreGuns` (referenced twice, both in
-- `pawnshopoffice`) both read as correct while a player could search camping stores
-- forever and find nothing. Two camping stores and two gun stores were searched in a real
-- session; the camping stores had a mathematically zero chance.
--
-- Every room below must be reachable by at least one list RadArchery injects into. These
-- are written out as an expectation, not derived from the loot tables, for the same reason
-- as everything else in this file: a check that reads its expectations from the code under
-- test passes no matter what that code does.
local SERVED_ROOMS = {
    -- Retail floors, the places a player goes looking on purpose.
    "gunstore", "hunting", "camping", "sportstore", "armysurplus", "pawnshop",
    "outdoorsupply",
    -- Their stockrooms and back offices.
    "gunstorestorage", "hunterstorage", "campingstorage", "outdoorsupply_storage",
    "pawnshopoffice",
    -- Ranger stations and the camp worker dorms.
    "rangerlocker", "rangeroffice", "rangerstorage", "garage_ranger", "campworkerdorm",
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

-- Returns every weight this item was entered at. More than one entry means the item got
-- injected twice, which is what a broken re-entry guard looks like.
local function weightsOf(items, fullType)
    local found = {}
    for i = 1, #items - 1, 2 do
        if items[i] == fullType then
            table.insert(found, tonumber(items[i + 1]) or 0)
        end
    end
    return found
end

-- A weight is a LITERAL PERCENT CHANCE PER ROLL, independent of every other item in the
-- list. getActualSpawnChance (ItemPickerJava.java:2118) computes
--   (weight * 100 * lootModifier + zombieDensity) * overTimeModifier
-- and compares it to Rand.Next(10000), so weight 8 with the default modifier is a 4.8%
-- chance per roll. The list's total weight does NOT divide into it — a big list is not a
-- worse place to be, it just holds more stuff.
--
-- lootModifier is the per-category sandbox setting: getLootType (:1563) sorts a bow into
-- "RangedWeapon" and the carbon arrow into "Ammo" (DisplayCategory = Ammo), and both of
-- those options default to 0.6 (SandboxOptions.java:89-95). Players who raise or lower
-- loot settings scale everything below with them.
local LOOT_MULTIPLIER = 0.6

local function perRollChance(weight)
    return math.min(weight * LOOT_MULTIPLIER / 100, 1)
end

-- Chance a container drawing from this list yields the item at least once across its rolls.
local function containerChance(weight, rolls)
    return 1 - (1 - perRollChance(weight)) ^ (rolls or 1)
end

-- Exported so tools/loot-audit-offline.lua can print the player-facing loot table without
-- restating this formula. A second copy of it would drift from this one silently.
RadArchery.containerChance = containerChance

-- Chance at least one item from a set lands, for "any bow" / "any mod item" questions.
local function anyChance(weights, rolls)
    local none = 1
    for _, w in ipairs(weights) do
        none = none * (1 - perRollChance(w)) ^ (rolls or 1)
    end
    return 1 - none
end

-- Sorts by tostring rather than by the raw key. VehicleDistributions mixes string part
-- names with numeric indices, and table.sort throws outright on a mixed-type comparison --
-- so a plain table.sort here crashes the whole audit the moment vehicles are walked.
local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do table.insert(keys, k) end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

-- Both roots the mod injects into, as {label, name -> listTable} pairs, so a sweep covers
-- container loot and zombie-carried loot in one pass.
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
    -- BagsAndContainers is DELIBERATELY absent. This function feeds findItemEverywhere and
    -- totalWeightEverywhere, whose only callers are the bow-colour fairness and tier-ratio
    -- checks, and no bow is injected into a bag. Both walk `sub.items`, which a flat bag
    -- array does not have, so adding the root here would silently contribute nothing while
    -- reading as coverage. The bag scope is checked where it is actually used: through
    -- listFor, in the replay and crowding passes.
    return out
end

-- Every list an item lives in, searching both roots, each list's junk sub-table, and both
-- the "Base."-prefixed and bare spellings the engine accepts.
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

-- Total weight an item carries across every list in both roots. Used for the colour
-- fairness check, where the absolute number matters less than colours agreeing.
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

-- How many rolls a bag array actually gets, which is NOT a property of the array. The array
-- is shared: three bag tables set `items = BagsAndContainers.SurvivorItems`, and each carries
-- its own `rolls`. The worst case is the one worth reporting, so this takes the maximum over
-- every bag that references the array -- not the first one found, which would depend on
-- pairs() order and make the printed chance vary between runs.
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
    -- The bag root is the one shape that is not {rolls =, items =}: BagsAndContainers.<name>
    -- IS the flat array (see addBag in RadArcheryLoot.lua). Every caller below reads
    -- `.items` and `.rolls`, so it is normalised here rather than special-cased at each of
    -- the four call sites -- the alternative is four places to forget.
    --
    -- The wrapper is a fresh table each call, so it must never be compared by identity or
    -- written through. It is read-only reporting scaffolding; the real array is `.items`.
    if entry.scope == "bag" then
        local items = BagsAndContainers and BagsAndContainers[entry.list]
        if type(items) ~= "table" then return nil end
        return { items = items, rolls = bagRolls(items) }
    end
    local pd = ProceduralDistributions and ProceduralDistributions.list
    return pd and pd[entry.list]
end

-- Every room type that references each distribution list, read out of the live
-- Distributions[1] room table. `all` is included deliberately -- it is the pseudo-room
-- whose entries apply in every building.
local function roomsByList()
    local byList = {}
    local dist = Distributions and Distributions[1]
    if type(dist) ~= "table" then return byList end
    for roomName, room in pairs(dist) do
        if type(room) == "table" then
            for _, container in pairs(room) do
                -- Outfit_* entries live in `all` alongside container types and carry
                -- `items` rather than `procList`, so this skips them without a name test.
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
    local log = _G.__RADARCHERY_LOOT_LOG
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
        -- The item must exist as a registered script item. A typo here, or a script parse
        -- error that de-registered the item, leaves a distribution entry pointing at
        -- nothing.
        if getScriptManager():getItem(fullType) == nil then
            fail(fullType .. " is not a registered item (typo, or its script failed to parse)")
        end

        -- Per-scope rollups: 30-odd lists per item is too many to print one by one, and
        -- the number that matters is how likely the item is overall.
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

    -- Per-list crowding. The per-item numbers above each look tiny, but a list receives
    -- fourteen bow colours at once, so their sum is what a player actually experiences.
    --
    -- Two different numbers, both wanted. "mod share" is mod weight over the list's total:
    -- since every item rolls independently at its own weight, that ratio is the expected
    -- fraction of what spawns here that is mod content. "any mod item" is the probability a
    -- container yields at least one, which comes from the per-roll chances, not the ratio.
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
            -- The log said this list existed at injection time and it does not now, so
            -- something removed it afterwards. Report it rather than indexing nil: an
            -- audit that dies partway through has told you less than one that fails.
            fail(listName .. " was injected into but no longer exists in the "
                .. scopeName .. " tables")
            goto continue
        end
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
        ::continue::
    end

    -- REACHABILITY. Everything above this point can pass on a mod nobody can find loot
    -- from: it all asks whether an item landed in a list, never whether a player can open
    -- a container that draws from that list. Distributions.lua answers that, and it was
    -- sitting unread in memory the whole time.
    say("--------------------------------------------")
    say("Room reachability (which room types can draw each list):")
    local byList = roomsByList()
    local reachedRooms = {}
    local injectedLists = {}

    -- MIRRORED LISTS ARE EXEMPT FROM THE FAILURE, AND ONLY THEY ARE.
    --
    -- The reachability check asks "did this mod pick a list name that reads right and goes
    -- nowhere?" -- CampingLockers, GunStoreGuns, the mistakes that cost this mod months.
    -- That question has no meaning for the skill books: their placement is not chosen here,
    -- it is copied from where vanilla puts BookAiming (see RadArcheryLoot.lua's mirror), so
    -- an unreachable list among them is a fact about the base game rather than a defect in
    -- this file. LockerArmyBedroomHome is exactly that -- defined in ProceduralDistributions,
    -- referenced by no room's procList anywhere in the game, and holding vanilla's own
    -- Aiming and Reloading books, which therefore cannot spawn there either.
    --
    -- The exemption is deliberately the NARROWEST one that works: a list is exempt only if
    -- EVERY container injection into it is a book. The moment a bow, arrow or quiver is also
    -- injected there, this mod HAS chosen the list and the failure comes back -- so this
    -- cannot quietly excuse a curated placement mistake in a list that happens to hold books.
    local mirroredOnly = {}
    for _, entry in ipairs(log) do
        if entry.listExists and entry.scope == "container" then
            injectedLists[entry.list] = true
            local isBook = entry.item:match("^Base%.BookArchery[1-5]$") ~= nil
            if mirroredOnly[entry.list] == nil then
                mirroredOnly[entry.list] = isBook
            elseif not isBook then
                mirroredOnly[entry.list] = false
            end
        end
    end
    for _, listName in ipairs(sortedKeys(injectedLists)) do
        local rooms = byList[listName]
        if not rooms then
            if mirroredOnly[listName] then
                say(string.format("  %-28s UNREACHABLE IN VANILLA TOO -- mirrored skill book"
                    .. " placement only, not a placement this mod chose", listName))
            else
                fail(listName .. " is referenced by no room's procList -- nothing injected"
                    .. " into it can ever spawn. Check the name against Distributions.lua")
            end
        else
            for roomName in pairs(rooms) do reachedRooms[roomName] = true end
            local names = sortedKeys(rooms)
            local shown = #names <= 4 and table.concat(names, ", ")
                or (table.concat({ names[1], names[2], names[3], names[4] }, ", ")
                    .. ", +" .. (#names - 4) .. " more")
            say(string.format("  %-28s %d room(s): %s", listName, #names, shown))
        end
    end

    -- The positive half, and the one that catches the real mistake. Above, a plausible
    -- but wrong list name still passes as long as SOME room references it -- CampingLockers
    -- is referenced by campworkerdorm and looked fine for months. This asks the question
    -- the player actually asks: I walked into a camping store, could I have found anything?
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

    -- ARROW-EQUIVALENT SUPPLY. A weight buys its item -- but a PACK's weight buys twelve
    -- arrows and a CRATE's buys sixty, so a packaging weight that reads as rare on the
    -- table can quietly multiply a list's ammo supply. Nothing else in this file can see
    -- that: crowding counts weight, not payload, so a flooded list and a correct one look
    -- identical from every angle except playing for a week. Setting a pack to "half the
    -- loose arrow rate" would multiply a list's supply by about nine.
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

    -- Negative check: no colour of a tier may be more findable than its siblings, and no
    -- colour may be missing. The colours are mechanically identical, so any spread here is
    -- a distribution bug rather than a design choice.
    for tier, prefix in pairs(BOW_TIERS) do
        local reference, referenceColor
        for _, color in ipairs(BOW_COLORS) do
            local w = totalWeightEverywhere(prefix .. color)
            if w == 0 then
                fail(prefix .. color .. " appears in no list at all")
            elseif not reference then
                reference, referenceColor = w, color
            elseif math.abs(w - reference) > 1e-6 then
                fail(string.format("%s colours are not evenly distributed: %s totals %.4f"
                    .. " but %s totals %.4f", tier, color, w, referenceColor, reference))
            end
        end
    end
    say("bow colour fairness checked: " .. (#BOW_COLORS * 2) .. " variants across 2 tiers")

    -- Negative check: the heavy tier is the rarer find, everywhere and overall.
    local normalTotal = totalWeightEverywhere("CompoundBow" .. BOW_COLORS[1])
    local heavyTotal = totalWeightEverywhere("CompoundBowHeavy" .. BOW_COLORS[1])
    if heavyTotal >= normalTotal then
        fail(string.format("heavy compound bows are not rarer than normal ones"
            .. " (heavy %.3f vs normal %.3f total weight)", heavyTotal, normalTotal))
    end
    say(string.format("tier ratio: normal %.3f / heavy %.3f total weight per colour",
        normalTotal, heavyTotal))

    -- Negative check: no bow in the bag-and-case rack.
    local pd = ProceduralDistributions.list
    local caseRack = pd[NO_WEAPONS_LIST]
    if caseRack then
        local leaks = 0
        for tier, prefix in pairs(BOW_TIERS) do
            for _, color in ipairs(BOW_COLORS) do
                if #weightsOf(caseRack.items, "Base." .. prefix .. color) > 0 then
                    leaks = leaks + 1
                    fail(prefix .. color .. " is in " .. NO_WEAPONS_LIST
                        .. " -- that list holds bags and cases, never a weapon")
                end
            end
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

-- Runs after RadArcheryLoot.lua's own OnInitWorld handler: PZ loads this directory
-- alphabetically, so ...Loot.lua registers before ...LootAudit.lua and handlers fire in
-- registration order. If that ever changes, the manual RadArchery.auditLoot() call still
-- works from the console.
Events.OnInitWorld.Add(function()
    if RadArchery.Debug then RadArchery.auditLoot() end
end)
