-- Offline unit test for RadArchery.isProne and the prone constants.
--
--   luajit tools/prone-test.lua
--
-- isProne is the mod's ONLY contact point with Lethal Stealth, and its whole job is to be
-- inert when LS is absent. That is the case worth testing offline, because it is the case a
-- developer with LS installed can never see: a missing guard would make every RadArchery
-- install without LS throw on the first OnPlayerUpdate tick, which is a hard crash for the
-- majority of users and invisible on the machine that shipped it.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryProne"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-56s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-56s ok", label))
    end
end

-- A character stand-in. isProne must never call anything on it directly; everything goes
-- through RET_LTS, so an empty table is enough and proves we are not poking the character.
local character = {}

print("Lethal Stealth absent:")
RET_LTS = nil
check("no RET_LTS at all", RadArchery.isProne(character), false)

RET_LTS = {}
check("RET_LTS exists but has no isPronePosition", RadArchery.isProne(character), false)

print("Lethal Stealth present:")
RET_LTS = { isPronePosition = function() return true end }
check("LS says prone", RadArchery.isProne(character), true)

RET_LTS = { isPronePosition = function() return false end }
check("LS says not prone", RadArchery.isProne(character), false)

-- LS returns `((md.ret_lts_acostado) or false)`, which is a Lua truthiness expression rather
-- than a guaranteed boolean. Anything truthy must normalise to exactly `true`, because callers
-- compare against booleans and a table would silently pass `== true` checks nowhere else.
RET_LTS = { isPronePosition = function() return "yes" end }
check("truthy non-boolean normalises to true", RadArchery.isProne(character), true)

RET_LTS = { isPronePosition = function() return nil end }
check("nil normalises to false", RadArchery.isProne(character), false)

print("Nil character:")
RET_LTS = { isPronePosition = function() error("must not be called for a nil character") end }
check("nil character short-circuits", RadArchery.isProne(nil), false)

print("Constants:")
check("command module", RadArchery.ProneCommandModule, "RadArchery")
check("command name", RadArchery.ProneCommandName, "proneUnnock")
check("weapon sentinel", RadArchery.ProneWeaponValue, "radarcheryprone")
check("resync interval ms", RadArchery.ProneResyncMs, 1000)

-- The sentinel exists to match NOTHING. An empty string is a live gate value in LS
-- (aim/LTS_aim_acostado.xml gates Weapon on an empty m_Value), and every real weapon class
-- below is a value some node in vanilla or LS gates on.
print("Sentinel collides with no real weapon class:")
for _, real in ipairs({ "", "firearm", "handgun", "1handed", "2handed", "heavy",
                        "knife", "spear", "chainsaw", "throwing", "unarmed" }) do
    check("  differs from '" .. real .. "'",
          RadArchery.ProneWeaponValue ~= real, true)
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
