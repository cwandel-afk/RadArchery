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

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
