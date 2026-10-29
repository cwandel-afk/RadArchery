-- Offline unit test for RadArchery.loadedArrow.
--
--   luajit tools/loaded-arrow-test.lua
--
-- loadedArrow is the second genuinely unit-testable function in this mod (recover-chance-test.lua
-- is the first): it touches only modData and getAmmoType, and a plain table stands in for both.
-- Everything downstream reads the nocked arrow through this one function -- damage bonus, hit
-- bonus, off-hand display model, arrow recovery -- so a wrong answer here is wrong in four places
-- at once and not one of them raises an error.
--
-- THE FALLBACK CASES ARE THE POINT. A bow that this version has never nocked -- one out of an
-- existing save, or one the engine just created -- carries no modData key at all. Resolving that
-- to nil would silently drop the damage multiplier and the off-hand arrow, with nothing in
-- console.txt. The fallback is `fine` (Fletched), not the legacy `carved` item: under the
-- multiplier model carved is no longer a 0.0 baseline but the harshest row in the table
-- (0.1x damage, 0.5x range), so falling back to it would quietly apply the worst penalty in
-- the game to a bow we merely failed to identify. `fine` is the lowest ordinary arrow.
-- See bow-damage-model.md.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryRegistry"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-50s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-50s ok", label))
    end
end

-- Minimal stand-in for a HandWeapon. `loaded` is the modData key's value (nil = key absent);
-- `ammo` is the item key getAmmoType():getItemKey() would return (nil = no AmmoType at all).
local function weapon(loaded, ammo)
    local md = { RadArchery_loadedArrow = loaded }
    return {
        getModData  = function() return md end,
        getAmmoType = function()
            if ammo == nil then return nil end
            return { getItemKey = function() return ammo end }
        end,
    }
end

local A = RadArchery.BowArrows

print("RadArchery.loadedArrow:")
check("nil weapon returns nil",
      RadArchery.loadedArrow(nil), nil)
check("modData names the arrow",
      RadArchery.loadedArrow(weapon("Base.RadPinpointCarbonArrow", nil)), A.pinpointCarbon)
check("modData names the firecracker arrow",
      RadArchery.loadedArrow(weapon("Base.RadFirecrackerArrow", nil)), A.firecracker)
check("modData outranks the live AmmoType",
      RadArchery.loadedArrow(weapon("Base.RadPinpointCarbonArrow", "Base.RadCarvedArrow")), A.pinpointCarbon)
check("no modData falls back to AmmoType",
      RadArchery.loadedArrow(weapon(nil, "Base.RadStoneTippedArrow")), A.stoneTipped)
check("no modData and no AmmoType falls back to fine",
      RadArchery.loadedArrow(weapon(nil, nil)), A.fletched)
check("unknown modData key falls through to AmmoType",
      RadArchery.loadedArrow(weapon("Base.NotAnArrow", "Base.RadBoneTippedArrow")), A.boneTipped)
check("both unknown falls back to fine",
      RadArchery.loadedArrow(weapon("Base.Nope", "Base.AlsoNope")), A.fletched)
check("non-string modData key is ignored",
      RadArchery.loadedArrow(weapon(42, "Base.RadFletchedArrow")), A.fletched)
check("weapon with no getModData does not error",
      RadArchery.loadedArrow({ getAmmoType = function() return nil end }), A.fletched)
check("weapon with neither accessor does not error",
      RadArchery.loadedArrow({}), A.fletched)

-- Every arrow must be reachable by its own item key, or an arrow added later silently resolves
-- to the fallback everywhere -- the same gap that left fine/stone/bone untested for two days in
-- recover-chance-test.lua.
print("Every registry arrow resolves to itself:")
for name, entry in pairs(A) do
    check("  " .. name, RadArchery.loadedArrow(weapon(entry.item, nil)), entry)
end

-- The crossbow. Its bolts are a PARALLEL table, so the last-resort fallback must be launcher-
-- aware: an unresolved crossbow falling back to an ARROW would lodge an arrow in the zombie.
local B = RadArchery.CrossbowBolts

local function typedWeapon(itemType, loaded, ammo)
    local w = weapon(loaded, ammo)
    w.getType = function() return itemType end
    return w
end

print("Crossbow:")
check("modData names the Fletched Bolt",
      RadArchery.loadedArrow(typedWeapon("RadCrossbow", "Base.RadFletchedBolt", nil)), B.fletched)
check("no modData falls back to the bolt AmmoType",
      RadArchery.loadedArrow(typedWeapon("RadCrossbow", nil, "Base.RadFletchedBolt")), B.fletched)
check("no modData, no AmmoType falls back to a BOLT",
      RadArchery.loadedArrow(typedWeapon("RadCrossbow", nil, nil)), B.fletched)
check("both unknown on a crossbow falls back to a BOLT",
      RadArchery.loadedArrow(typedWeapon("RadCrossbow", "Base.Nope", "Base.AlsoNope")), B.fletched)
check("a bow with getType still falls back to the arrow",
      RadArchery.loadedArrow(typedWeapon("RadRecurveBow", nil, nil)), A.fletched)
check("a bow's unresolved AmmoType still falls back to the arrow",
      RadArchery.loadedArrow(typedWeapon("RadRecurveBow", nil, "Base.AlsoNope")), A.fletched)

print("Every registry bolt resolves to itself:")
local boltCount = 0
for name, entry in pairs(B) do
    boltCount = boltCount + 1
    check("  " .. name, RadArchery.loadedArrow(typedWeapon("RadCrossbow", entry.item, nil)), entry)
end
check("eleven bolt rows", boltCount, 11)
check("the Firecracker Bolt resolves to itself",
      RadArchery.loadedArrow(typedWeapon("RadCrossbow", "Base.RadFirecrackerBolt", nil)), B.firecracker)

print("crossbowBoltByLookIndex (the inverse of crossbowLookIndex):")
local seenIndex = {}
for name, row in pairs(B) do
    check("  " .. name .. " round trip",
          RadArchery.crossbowBoltByLookIndex(RadArchery.crossbowLookIndex("loaded", row)), row)
    seenIndex[row.lookIndex] = true
end
for i = 2, 12 do check("  index " .. i .. " is some bolt's", seenIndex[i], true) end
check("  index 0 (uncocked) has no bolt", RadArchery.crossbowBoltByLookIndex(0), nil)
check("  index 1 (cocked) has no bolt", RadArchery.crossbowBoltByLookIndex(1), nil)
check("  index 13 has no bolt", RadArchery.crossbowBoltByLookIndex(13), nil)
check("  index -1 has no bolt", RadArchery.crossbowBoltByLookIndex(-1), nil)
check("  index 2.5 has no bolt", RadArchery.crossbowBoltByLookIndex(2.5), nil)
check("  nil has no bolt", RadArchery.crossbowBoltByLookIndex(nil), nil)
check("  the string '3' is not an index", RadArchery.crossbowBoltByLookIndex("3"), nil)
check("  index 4 is the Firecracker Bolt", RadArchery.crossbowBoltByLookIndex(4), B.firecracker)
check("  the Firecracker row's item", RadArchery.crossbowBoltByLookIndex(4).item, "Base.RadFirecrackerBolt")
check("  index 3 is the Fletched Bolt", RadArchery.crossbowBoltByLookIndex(3), B.fletched)
check("  location constant", RadArchery.CrossbowBoltLocation, "zRadBolt Rail")
check("  attachment constant", RadArchery.CrossbowBoltAttachment, "Bip01_Prop1")

-- The held model is weaponSpritesByIndex.get(modelIndex), unguarded (HandWeapon.java:2257), so a
-- look index that reached setModelIndex unmapped would throw at render once the list is 2 long.
print("crossbowModelIndex (look index -> model index):")
check("  look 0 (uncocked) -> model 0", RadArchery.crossbowModelIndex(0), 0)
check("  look 1 (cocked) -> model 1", RadArchery.crossbowModelIndex(1), 1)
for i = 2, 12 do
    check("  look " .. i .. " (a loaded look) -> model 1", RadArchery.crossbowModelIndex(i), 1)
end
for name, row in pairs(B) do
    check("  " .. name .. " look -> model 1", RadArchery.crossbowModelIndex(row.lookIndex), 1)
end
check("  look 13 -> nil", RadArchery.crossbowModelIndex(13), nil)
check("  look -1 -> nil", RadArchery.crossbowModelIndex(-1), nil)
check("  look 2.5 -> nil", RadArchery.crossbowModelIndex(2.5), nil)
check("  nil -> nil", RadArchery.crossbowModelIndex(nil), nil)
check("  the string '3' -> nil", RadArchery.crossbowModelIndex("3"), nil)
for i = 0, 12 do
    local model = RadArchery.crossbowModelIndex(i)
    check("  look " .. i .. " has a model", model ~= nil, true)
    check("  look " .. i .. " is cocked-model exactly when >= 1", model == 1, i >= 1)
    check("  look " .. i .. " model within the 2-long list", model ~= nil and model <= 1, true)
end

-- The bolt on the rail is drawn from the bolt's StaticModel through that model's item-side
-- Bip01_Prop1 block. Both failures are SILENT in game: an attached item with no StaticModel is
-- invisible (arrow-recovery.md), and a model with no block draws at identity on the bone.
-- Item id -> script filename, explicit: filenames deliberately do not match ids
-- (models-and-icons.md), so this can never be a concat.
local BOLT_FILE = {
    ["Base.RadCarvedBolt"]            = "Bolt_Carved.txt",
    ["Base.RadFletchedBolt"]          = "Bolt_Fletched.txt",
    ["Base.RadFirecrackerBolt"]       = "Bolt_Firecracker.txt",
    ["Base.RadStoneTippedBolt"]       = "Bolt_Stone.txt",
    ["Base.RadBoneTippedBolt"]        = "Bolt_Bone.txt",
    ["Base.RadMetalTippedBolt"]       = "Bolt_Metal.txt",
    ["Base.RadPinpointCarbonBolt"]    = "Bolt_Carbon_Pinpoint.txt",
    ["Base.RadBodkinBolt"]            = "Bolt_Bodkin.txt",
    ["Base.RadBroadheadBolt"]         = "Bolt_Broadhead.txt",
    ["Base.RadBulletPointCarbonBolt"] = "Bolt_Carbon_BulletPoint.txt",
    ["Base.RadBroadheadCarbonBolt"]   = "Bolt_Carbon_Broadhead.txt",
}
-- The ONE file that hosts the bolt models' `model` blocks (models-and-icons.md).
local BOLT_HOST = "models/RadArcheryBoltModels.txt"
-- The ten arrow-model hosts: none may carry the crossbow rail any more.
local ARROW_HOSTS = { "models/RadArcheryModels.txt", "ammo/Arrow_Carved.txt", "ammo/Arrow_Stone.txt",
    "ammo/Arrow_Bone.txt", "ammo/Arrow_Metal.txt", "ammo/Arrow_Carbon_Pinpoint.txt",
    "ammo/Arrow_Bodkin.txt", "ammo/Arrow_Broadhead.txt", "ammo/Arrow_Carbon_BulletPoint.txt",
    "ammo/Arrow_Carbon_Broadhead.txt" }
-- Item id -> the bolt model block its StaticModel must name. An arrow block name here would draw
-- an arrow on the rail, on the ground and in the zombie, with no error. The Firecracker Bolt
-- shares the Fletched Bolt's block by decision (no Firecracker mesh).
local BOLT_BLOCK = {
    ["Base.RadCarvedBolt"]            = "RadCarvedBolt",
    ["Base.RadFletchedBolt"]          = "RadFletchedBolt",
    ["Base.RadFirecrackerBolt"]       = "RadFletchedBolt",
    ["Base.RadStoneTippedBolt"]       = "RadStoneTippedBolt",
    ["Base.RadBoneTippedBolt"]        = "RadBoneTippedBolt",
    ["Base.RadMetalTippedBolt"]       = "RadMetalTippedBolt",
    ["Base.RadPinpointCarbonBolt"]    = "RadPinpointCarbonBolt",
    ["Base.RadBodkinBolt"]            = "RadBodkinBolt",
    ["Base.RadBroadheadBolt"]         = "RadBroadheadBolt",
    ["Base.RadBulletPointCarbonBolt"] = "RadBulletPointCarbonBolt",
    ["Base.RadBroadheadCarbonBolt"]   = "RadBroadheadCarbonBolt",
}
-- Block -> its mesh and texture. Pins the Carved Bolt's reuse of Bolt_Fletched with the Carved
-- texture, and the carbon bolts' shared Arrow_Carbon: a misnamed one renders nothing, silently.
local BLOCK_ART = {
    RadCarvedBolt            = { mesh = "Bolt_Fletched",           texture = "Arrow_Carved" },
    RadFletchedBolt          = { mesh = "Bolt_Fletched",           texture = "Arrow_Fletched" },
    RadStoneTippedBolt       = { mesh = "Bolt_Stone",              texture = "Arrow_Stone" },
    RadBoneTippedBolt        = { mesh = "Bolt_Bone",               texture = "Arrow_Bone" },
    RadMetalTippedBolt       = { mesh = "Bolt_Metal",              texture = "Arrow_Metal" },
    RadPinpointCarbonBolt    = { mesh = "Bolt_Carbon_Pinpoint",    texture = "Arrow_Carbon" },
    RadBodkinBolt            = { mesh = "Bolt_Bodkin",             texture = "Arrow_Bodkin" },
    RadBroadheadBolt         = { mesh = "Bolt_Broadhead",          texture = "Arrow_Broadhead" },
    RadBulletPointCarbonBolt = { mesh = "Bolt_Carbon_BulletPoint", texture = "Arrow_Carbon" },
    RadBroadheadCarbonBolt   = { mesh = "Bolt_Carbon_Broadhead",   texture = "Arrow_Carbon" },
}
-- Broken item id -> script filename, explicit for the same reason as BOLT_FILE.
local BROKEN_FILE = {
    ["Base.RadBrokenCarvedBolt"]            = "Bolt_Carved_Broken.txt",
    ["Base.RadBrokenFletchedBolt"]          = "Bolt_Fletched_Broken.txt",
    ["Base.RadBrokenStoneTippedBolt"]       = "Bolt_Stone_Broken.txt",
    ["Base.RadBrokenBoneTippedBolt"]        = "Bolt_Bone_Broken.txt",
    ["Base.RadBrokenMetalTippedBolt"]       = "Bolt_Metal_Broken.txt",
    ["Base.RadBrokenPinpointCarbonBolt"]    = "Bolt_Carbon_Pinpoint_Broken.txt",
    ["Base.RadBrokenBodkinBolt"]            = "Bolt_Bodkin_Broken.txt",
    ["Base.RadBrokenBroadheadBolt"]         = "Bolt_Broadhead_Broken.txt",
    ["Base.RadBrokenBulletPointCarbonBolt"] = "Bolt_Carbon_BulletPoint_Broken.txt",
    ["Base.RadBrokenBroadheadCarbonBolt"]   = "Bolt_Carbon_Broadhead_Broken.txt",
}

local function readScript(rel)
    local f = io.open(here .. "/../42/media/scripts/" .. rel, "r")
    if f == nil then return nil end
    local text = f:read("*a")
    f:close()
    return text
end

local function modelPattern(name)
    return "%f[%w]model%s+" .. name .. "%f[^%w_]"
end

-- The body of `model <name> { ... }` in BOLT_HOST, braces counted; nil when absent.
local function modelBlock(name)
    local text = readScript(BOLT_HOST)
    if text == nil then return nil end
    local s, e = text:find(modelPattern(name))
    if s == nil then return nil end
    local open = text:find("{", e, true)
    local depth, i = 0, open
    while i ~= nil and i <= #text do
        local c = text:sub(i, i)
        if c == "{" then depth = depth + 1 elseif c == "}" then depth = depth - 1 end
        if depth == 0 then return text:sub(open, i) end
        i = i + 1
    end
    return nil
end

-- How many times `model <name>` is declared in BOLT_HOST. A second declaration is silently
-- overwritten at parse, and muzzle-attachment-audit.py indexes by name the same way.
local function modelCount(name)
    local text = readScript(BOLT_HOST)
    if text == nil then return 0 end
    local n, init = 0, 1
    while true do
        local s, e = text:find(modelPattern(name), init)
        if s == nil then return n end
        n, init = n + 1, e + 1
    end
end

local function staticModels(text)
    return text:match("%f[%w]StaticModel%s*=%s*([%w_]+)"), text:match("WorldStaticModel%s*=%s*([%w_]+)")
end

print("Every bolt's script and model carry the rail display:")
local railPattern = "attachment%s+" .. RadArchery.CrossbowBoltAttachment:gsub("_", "%%_") .. "%s*{"
for name, row in pairs(B) do
    local file = BOLT_FILE[row.item]
    local text = file and readScript("ammo/" .. file)
    if text == nil then
        check("  " .. name .. " script found", tostring(file), "a readable Bolt_*.txt")
    else
        local static, world = staticModels(text)
        check("  " .. name .. " has a StaticModel", static ~= nil and static ~= "", true)
        check("  " .. name .. " StaticModel == WorldStaticModel", static, world)
        check("  " .. name .. " StaticModel is its bolt block", static, BOLT_BLOCK[row.item])
        local block = static and modelBlock(static)
        check("  " .. name .. " model " .. tostring(static) .. " found in " .. BOLT_HOST,
              block ~= nil, true)
        check("  " .. name .. " model declared exactly once", static and modelCount(static) or 0, 1)
        local art = static and BLOCK_ART[static]
        check("  " .. name .. " model has the rail block",
              block ~= nil and block:find(railPattern) ~= nil, true)
        check("  " .. name .. " model scale 0.01",
              block ~= nil and block:find("scale   = 0.01", 1, true) ~= nil, true)
        check("  " .. name .. " model mesh",
              block ~= nil and art ~= nil and block:find("mesh    = " .. art.mesh .. ",", 1, true) ~= nil, true)
        check("  " .. name .. " model texture",
              block ~= nil and art ~= nil and block:find("texture = " .. art.texture .. ",", 1, true) ~= nil,
              true)
        for _, att in ipairs({ "world", "belt_right", "belt_left", "wrench_right" }) do
            check("  " .. name .. " model has attachment " .. att,
                  block ~= nil and block:find("attachment%s+" .. att .. "%s*{") ~= nil, true)
        end
    end
end

-- A Broken bolt draws its intact twin's bolt block (no Broken meshes, by decision). The
-- Firecracker Bolt breaks into the Fletched Bolt's twin, so both rows must agree on its block.
print("Every Broken bolt draws its intact twin's bolt block:")
local brokenBlock, brokenCount = {}, 0
for name, row in pairs(B) do
    local want = BOLT_BLOCK[row.item]
    if brokenBlock[row.broken] == nil then
        brokenBlock[row.broken] = want
        brokenCount = brokenCount + 1
    else
        check("  " .. name .. " agrees on " .. row.broken .. "'s block", want, brokenBlock[row.broken])
    end
end
check("  ten distinct Broken bolts", brokenCount, 10)
check("  Base.RadBrokenFletchedBolt is RadFletchedBolt", brokenBlock["Base.RadBrokenFletchedBolt"],
      "RadFletchedBolt")
for broken, want in pairs(brokenBlock) do
    local file = BROKEN_FILE[broken]
    local text = file and readScript("ammo/" .. file)
    if text == nil then
        check("  " .. broken .. " script found", tostring(file), "a readable Bolt_*_Broken.txt")
    else
        local static, world = staticModels(text)
        check("  " .. broken .. " StaticModel", static, want)
        check("  " .. broken .. " WorldStaticModel", world, want)
    end
end

-- The rail is bolt-only: an arrow never sits in the rail slot, so a block there is dead weight
-- that a later rail tune would be wrongly applied to.
print("No arrow model carries the crossbow rail:")
for _, rel in ipairs(ARROW_HOSTS) do
    local text = readScript(rel)
    check("  " .. rel .. " readable", text ~= nil, true)
    check("  " .. rel .. " has no rail block", text ~= nil and text:find(railPattern) == nil, true)
end
local crossbowText = readScript("crossbows/Crossbow_Standard.txt")
check("  Crossbow_Standard.txt readable", crossbowText ~= nil, true)
check("  Crossbow_Standard.txt names no _Loaded mesh",
      crossbowText ~= nil and crossbowText:find("Crossbow_Standard_Loaded", 1, true) == nil, true)

-- Two model blocks, and the by-index lists exactly that long: getStaticModel's sprite get and
-- synchWithVisual's icon get are both unguarded (HandWeapon.java:2257, InventoryItem.java:2370).
local function byIndexList(text, field)
    local value = text and text:match("\n%s*" .. field .. "%s*=%s*([^,\r\n]*)")
    local entries = {}
    if value == nil then return entries end
    for entry in value:gmatch("[^;]+") do entries[#entries + 1] = entry:match("^%s*(.-)%s*$") end
    return entries
end
local function countModel(text, name)
    local n = 0
    if text == nil then return n end
    for _ in text:gmatch("\n%s*model%s+" .. name .. "%s") do n = n + 1 end
    return n
end
print("Crossbow_Standard.txt carries two model blocks:")
check("  names no RadCrossbow_Loaded block",
      crossbowText ~= nil and crossbowText:find("RadCrossbow_Loaded", 1, true) == nil, true)
check("  model RadCrossbow_Uncocked exactly once", countModel(crossbowText, "RadCrossbow_Uncocked"), 1)
check("  model RadCrossbow_Cocked exactly once", countModel(crossbowText, "RadCrossbow_Cocked"), 1)
local sprites = byIndexList(crossbowText, "WeaponSpritesByIndex")
check("  WeaponSpritesByIndex has 2 entries", #sprites, 2)
check("  sprite 0 is RadCrossbow_Uncocked", sprites[1], "RadCrossbow_Uncocked")
check("  sprite 1 is RadCrossbow_Cocked", sprites[2], "RadCrossbow_Cocked")
check("  WorldStaticModelsByIndex has 2 entries", #byIndexList(crossbowText, "WorldStaticModelsByIndex"), 2)
check("  IconsForTexture has 2 entries", #byIndexList(crossbowText, "IconsForTexture"), 2)
local maxModel = -1
for i = 0, 12 do
    local model = RadArchery.crossbowModelIndex(i)
    if model ~= nil and model > maxModel then maxModel = model end
end
check("  highest model index fits the sprite list", maxModel <= #sprites - 1, true)

-- The SLINGSHOT (2026-10-22-slingshot-plan.md). Its marbles are a third PARALLEL table, so the
-- fallback must be launcher-aware like the crossbow's, and the nock lookup must be exclusive.
local M = RadArchery.SlingshotAmmo
print("Slingshot -- loadedArrow:")
check("the marble is in AmmoByItemKey", RadArchery.AmmoByItemKey["Base.RadMarble"], M.marble)
check("modData names the marble",
      RadArchery.loadedArrow(typedWeapon("RadSlingshot", "Base.RadMarble", nil)), M.marble)
check("no modData falls back to the marble AmmoType",
      RadArchery.loadedArrow(typedWeapon("RadSlingshot", nil, "Base.RadMarble")), M.marble)
check("no modData, no AmmoType falls back to a MARBLE",
      RadArchery.loadedArrow(typedWeapon("RadSlingshot", nil, nil)), M.marble)
check("both unknown on a slingshot falls back to a MARBLE",
      RadArchery.loadedArrow(typedWeapon("RadSlingshot", "Base.Nope", "Base.AlsoNope")), M.marble)
check("a bow with no key still falls back to fletched",
      RadArchery.loadedArrow(typedWeapon("RadCrudeCarvedBow", nil, nil)), A.fletched)

print("Slingshot -- ammoRowFor, the exclusive nock lookup:")
local BOW, SLING, XBOW = "RadCrudeCarvedBow", "RadSlingshot", "RadCrossbow"
check("bow + arrow -> the arrow row", RadArchery.ammoRowFor(BOW, "Base.RadFletchedArrow"), A.fletched)
check("bow + marble -> nil", RadArchery.ammoRowFor(BOW, "Base.RadMarble"), nil)
check("bow + bolt -> nil", RadArchery.ammoRowFor(BOW, "Base.RadFletchedBolt"), nil)
check("slingshot + marble -> the marble row", RadArchery.ammoRowFor(SLING, "Base.RadMarble"), M.marble)
check("slingshot + arrow -> nil", RadArchery.ammoRowFor(SLING, "Base.RadFletchedArrow"), nil)
check("slingshot + bolt -> nil", RadArchery.ammoRowFor(SLING, "Base.RadFletchedBolt"), nil)
check("crossbow + bolt -> nil", RadArchery.ammoRowFor(XBOW, "Base.RadFletchedBolt"), nil)
check("crossbow + arrow -> nil", RadArchery.ammoRowFor(XBOW, "Base.RadFletchedArrow"), nil)
check("crossbow + marble -> nil", RadArchery.ammoRowFor(XBOW, "Base.RadMarble"), nil)
check("nil launcher -> nil", RadArchery.ammoRowFor(nil, "Base.RadMarble"), nil)
check("nil item key -> nil", RadArchery.ammoRowFor(SLING, nil), nil)
check("non-string launcher -> nil", RadArchery.ammoRowFor(42, "Base.RadMarble"), nil)
check("non-string item key -> nil", RadArchery.ammoRowFor(BOW, {}), nil)
for name, entry in pairs(A) do
    check("  every bow takes " .. name, RadArchery.ammoRowFor(BOW, entry.item), entry)
    check("  the slingshot refuses " .. name, RadArchery.ammoRowFor(SLING, entry.item), nil)
end

-- The PRIMER (2026-10-25-shotgun-primers-plan.md): a second slingshot round on its own AmmoType.
-- A shared AmmoType would resolve the primer's fallback to the marble row.
local PRIMER = "Base.RadShotgunPrimer"
print("Slingshot -- the primer:")
check("the primer is in AmmoByItemKey", RadArchery.AmmoByItemKey[PRIMER], M.primer)
check("modData names the primer",
      RadArchery.loadedArrow(typedWeapon(SLING, PRIMER, nil)), M.primer)
check("no modData, the primer AmmoType resolves the primer",
      RadArchery.loadedArrow(typedWeapon(SLING, nil, PRIMER)), M.primer)
check("no modData, no AmmoType still falls back to a MARBLE",
      RadArchery.loadedArrow(typedWeapon(SLING, nil, nil)), M.marble)
check("slingshot + primer -> the primer row", RadArchery.ammoRowFor(SLING, PRIMER), M.primer)
check("slingshot + marble -> still the marble row",
      RadArchery.ammoRowFor(SLING, "Base.RadMarble"), M.marble)
check("bow + primer -> nil", RadArchery.ammoRowFor(BOW, PRIMER), nil)
check("crossbow + primer -> nil", RadArchery.ammoRowFor(XBOW, PRIMER), nil)
for bowType in pairs(RadArchery.Bows) do
    check("  " .. bowType .. " refuses the primer", RadArchery.ammoRowFor(bowType, PRIMER), nil)
end

-- The BEARING and the ROCK (2026-10-26-slingshot-ammo-tiers-plan.md): two more slingshot rounds,
-- each on its own AmmoType -- a shared one would resolve the fallback to the wrong row.
local ROUNDS = { { "bearing", "Base.RadBallBearing" }, { "rock", "Base.RadSlingshotRock" } }
print("Slingshot -- the bearing and the rock:")
for _, r in ipairs(ROUNDS) do
    local key, item = r[1], r[2]
    check("the " .. key .. " is in AmmoByItemKey", RadArchery.AmmoByItemKey[item], M[key])
    check("modData names the " .. key, RadArchery.loadedArrow(typedWeapon(SLING, item, nil)), M[key])
    check("no modData, the " .. key .. " AmmoType resolves the " .. key,
          RadArchery.loadedArrow(typedWeapon(SLING, nil, item)), M[key])
    check("slingshot + " .. key .. " -> the " .. key .. " row", RadArchery.ammoRowFor(SLING, item), M[key])
    check("bow + " .. key .. " -> nil", RadArchery.ammoRowFor(BOW, item), nil)
    check("crossbow + " .. key .. " -> nil", RadArchery.ammoRowFor(XBOW, item), nil)
    for bowType in pairs(RadArchery.Bows) do
        check("  " .. bowType .. " refuses the " .. key, RadArchery.ammoRowFor(bowType, item), nil)
    end
end
check("bearing and rock AmmoTypes differ from the marble's",
      M.bearing.ammoType ~= M.marble.ammoType and M.rock.ammoType ~= M.marble.ammoType
          and M.bearing.ammoType ~= M.rock.ammoType, true)
check("no modData, no AmmoType still falls back to a MARBLE (not a new row)",
      RadArchery.loadedArrow(typedWeapon(SLING, nil, nil)), M.marble)

local pref = RadArchery.SlingshotAmmoPreference
check("SlingshotAmmoPreference has 4 entries", #pref, 4)
check("SlingshotAmmoPreference[1] is bearing", pref[1], "bearing")
check("SlingshotAmmoPreference[2] is marble", pref[2], "marble")
check("SlingshotAmmoPreference[3] is rock", pref[3], "rock")
check("SlingshotAmmoPreference[4] is primer", pref[4], "primer")

-- The Load / Unload wording: one helper, the keys spelled once in the registry.
print("Slingshot -- verbKey:")
check("bow nock", RadArchery.verbKey(BOW, "nock"), "IGUI_RadArchery_Nock")
check("bow unnock", RadArchery.verbKey(BOW, "unnock"), "IGUI_RadArchery_Unnock")
check("bow nockIn", RadArchery.verbKey(BOW, "nockIn"), "IGUI_RadArchery_NockInBow")
check("slingshot nock", RadArchery.verbKey(SLING, "nock"), "IGUI_RadArchery_Load")
check("slingshot unnock", RadArchery.verbKey(SLING, "unnock"), "IGUI_RadArchery_Unload")
check("slingshot nockIn", RadArchery.verbKey(SLING, "nockIn"), "IGUI_RadArchery_LoadInSlingshot")
for bowType in pairs(RadArchery.Bows) do
    check("  " .. bowType .. " reads the bow row",
          RadArchery.verbKey(bowType, "nock"), RadArchery.LauncherVerbKeys.bow.nock)
end
check("crossbow -> nil", RadArchery.verbKey(XBOW, "nock"), nil)
check("nil launcher -> nil", RadArchery.verbKey(nil, "nock"), nil)
check("unknown verb -> nil", RadArchery.verbKey(SLING, "fire"), nil)
check("nil verb -> nil", RadArchery.verbKey(BOW, nil), nil)

-- A key typo would ship as the raw key on screen; read EN's IG_UI.json and match each one.
local function readFile(rel)
    local f = io.open(here .. "/../42/media/" .. rel, "r")
    if f == nil then return nil end
    local text = f:read("*a")
    f:close()
    return text
end
local enUi = readFile("lua/shared/Translate/EN/IG_UI.json")
check("EN IG_UI.json readable", enUi ~= nil, true)
for family, row in pairs(RadArchery.LauncherVerbKeys) do
    for verb, key in pairs(row) do
        check("  " .. family .. "." .. verb .. " key in EN IG_UI.json",
              enUi ~= nil and enUi:find('"' .. key .. '"', 1, true) ~= nil, true)
    end
end

-- The two-mesh slingshot (2026-10-22-two-mesh-slingshot-plan.md): CORE only. Every shot is fired
-- through the Drawn mesh, so its muzzle decides hit registration; the by-index gets are unguarded.
local slingText = readScript("slingshots/Slingshot_Standard.txt")
print("Slingshot_Standard.txt carries the Rest and Drawn blocks:")
check("  Slingshot_Standard.txt readable", slingText ~= nil, true)
check("  model RadSlingshot_Rest exactly once", countModel(slingText, "RadSlingshot_Rest"), 1)
check("  model RadSlingshot_Drawn exactly once", countModel(slingText, "RadSlingshot_Drawn"), 1)
check("  no leftover bare model RadSlingshot", countModel(slingText, "RadSlingshot"), 0)
check("  WeaponSpritesByIndex has 2 entries", #byIndexList(slingText, "WeaponSpritesByIndex"), 2)
check("  WorldStaticModelsByIndex has 2 entries", #byIndexList(slingText, "WorldStaticModelsByIndex"), 2)
check("  IconsForTexture has 2 entries", #byIndexList(slingText, "IconsForTexture"), 2)

-- The body of `model <name> { ... }` in the slingshot script, braces counted; nil when absent.
local function slingBlock(name)
    if slingText == nil then return nil end
    local s, e = slingText:find(modelPattern(name))
    if s == nil then return nil end
    local open = slingText:find("{", e, true)
    local depth, i = 0, open
    while i ~= nil and i <= #slingText do
        local c = slingText:sub(i, i)
        if c == "{" then depth = depth + 1 elseif c == "}" then depth = depth - 1 end
        if depth == 0 then return slingText:sub(open, i) end
        i = i + 1
    end
    return nil
end
local SLING_MUZZLE = "offset = 0.0005 -0.0000 -0.0008, rotate = 180.0000 0.0000 0.0000,"
print("Both slingshot blocks aim the ballistics ray down the bore:")
for _, name in ipairs({ "RadSlingshot_Rest", "RadSlingshot_Drawn" }) do
    local block = slingBlock(name)
    check("  model " .. name .. " found", block ~= nil, true)
    local muzzle = block and block:match("attachment%s+muzzle%s*{(.-)}")
    check("  " .. name .. " has a muzzle", muzzle ~= nil, true)
    check("  " .. name .. " muzzle is the bows'",
          muzzle and (muzzle:gsub("%s+", " "):match("^%s*(.-)%s*$")), SLING_MUZZLE)
end

-- A missing mesh logs `Model not found` and draws nothing (ModelManager.java:1195-1205).
print("Slingshot assets exist:")
for _, rel in ipairs({ "models_x/Slingshot_Standard_Rest.fbx", "models_x/Slingshot_Standard_Drawn.fbx",
                       "textures/Slingshot_Standard.png", "textures/Item_Slingshot_Standard.png" }) do
    local f = io.open(here .. "/../42/media/" .. rel, "rb")
    check("  " .. rel, f ~= nil, true)
    if f then f:close() end
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
