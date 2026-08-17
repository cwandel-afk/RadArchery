-- Offline unit test for the Archery XP award, driven through the real OnHitZombie listener
-- that lua/server/RadArcheryXP.lua registers.
--
--   luajit tools/xp-award-test.lua
--
-- WHY THIS EXISTS. The award shipped MP-broken and single-player-perfect, which is the exact
-- failure shape this repo keeps losing releases to. Two engine facts do it:
--
--   * The global addXp() dispatches ONLY when GameServer.server, or when neither client nor
--     server (LuaManager.java:9893-9899). On a multiplayer CLIENT it falls off the end of the
--     if/else and returns having done nothing -- no exception, nothing in console.txt.
--   * IsoPlayer.isLocalPlayer() returns false unconditionally when GameServer.server
--     (IsoPlayer.java:6538-6540). So on a dedicated server that guard can never pass.
--
-- Together those two mean an award guarded on isLocalPlayer() runs in exactly one place --
-- the MP client -- where addXp is a no-op, and is skipped in the one place -- the server --
-- where it would work. Vanilla awards ranged XP from the SERVER in MP: CombatManager's
-- OnWeaponHitXp trigger is gated `!GameClient.client && !GameServer.server`
-- (CombatManager.java:1109), and the multiplayer trigger is WeaponHit.process's, gated
-- `GameServer.server` (WeaponHit.java:99-101).
--
-- Neither half is observable offline by reading the code, and neither raises an error in
-- game, so this drives the listener directly with isClient()/isServer() stubbed to each of
-- the three real deployments.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;"
            .. here .. "/../42/media/lua/server/?.lua;"
            .. package.path

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-56s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-56s ok", label))
    end
end

-- ---------------------------------------------------------------------------------------
-- Engine stubs. Only what RadArcheryXP.lua actually touches.
-- ---------------------------------------------------------------------------------------

-- isClient()/isServer() are read at CALL time by the listener, so the deployment can be
-- switched between assertions without reloading the module. They mirror GameClient.client
-- and GameServer.server exactly (LuaManager.java:3921-3934) -- the same two flags addXp
-- branches on, which is why they are the right thing to gate the award with.
local deployment = { client = false, server = false }
function isClient() return deployment.client end
function isServer() return deployment.server end

local function asSinglePlayer() deployment.client, deployment.server = false, false end
local function asMpClient()     deployment.client, deployment.server = true,  false end
local function asMpServer()     deployment.client, deployment.server = false, true  end

local awarded = nil  -- {perk, amount} of the last addXp call, or nil if it was never called
function addXp(player, perk, amount) awarded = { player = player, perk = perk, amount = amount } end

Perks = { Archery = "Archery", Aiming = "Aiming" }

local registered = {}
local function fakeEvent(name)
    return {
        Add    = function(fn) registered[name] = fn end,
        Remove = function(fn) if registered[name] == fn then registered[name] = nil end end,
    }
end
Events = {
    OnWeaponHitXp        = fakeEvent("OnWeaponHitXp"),
    OnHitZombie          = fakeEvent("OnHitZombie"),
    OnWeaponHitCharacter = fakeEvent("OnWeaponHitCharacter"),
}

-- Vanilla's listener, so install() takes its normal (non-DEGRADED) branch.
local vanillaCalls = 0
xpUpdate = { onWeaponHitXp = function() vanillaCalls = vanillaCalls + 1 end }

require "RadArcheryRegistry"
require "RadArcheryXP"

local hook = registered.OnHitZombie
if hook == nil then
    print("*** RadArcheryXP.lua registered no OnHitZombie listener -- nothing to test.")
    os.exit(1)
end

-- ---------------------------------------------------------------------------------------
-- Actors
-- ---------------------------------------------------------------------------------------

-- A bow the registry actually knows, so isBow() cannot pass for the wrong reason.
local bowType = next(RadArchery.Bows)
local BOW_DISPLAY_NAME = "Test Bow"
local BOW    = {
    getType       = function() return bowType end,
    getScriptItem = function() return { getDisplayName = function() return BOW_DISPLAY_NAME end } end,
}
local HAMMER = { getType = function() return "HammerStone" end }

-- IsoPlayer stand-in. `localPlayer` is what the arity-0 instance isLocalPlayer() returns --
-- note the engine hardcodes it to FALSE on a dedicated server, which the MP-server cases
-- below reproduce.
local function player(opts)
    opts = opts or {}
    return {
        isLocalPlayer = function() return opts.localPlayer == true end,
        isDoShove     = function() return opts.shove == true end,
        getPerkLevel  = function(_, _) return opts.level or 0 end,
        getXp         = function()
            return { getPerkBoost = function(_, _) return opts.boost or 0 end }
        end,
        getModData    = function() return opts.modData or {} end,
    }
end

-- A zombie or any other non-IsoPlayer wielder: isLocalPlayer() is arity-0 on IsoPlayer and
-- IsoAnimal only, and is absent from IsoGameCharacter, so the guard must fall out on the
-- nil check rather than dispatching.
local NOT_A_PLAYER = { getPerkLevel = function() return 0 end }

local ZOMBIE, PART = {}, "Torso_Upper"

local function fire(wielder, weapon)
    awarded = nil
    hook(ZOMBIE, wielder, PART, weapon)
    return awarded and awarded.amount or nil
end

-- ARCHERY_XP_PER_HIT is 0.8 and is the value that LANDS; the engine quarters every custom
-- perk award, so the handler hands addXp four times that. 0.8 * 4 = 3.2.
local PASSED_BELOW_5 = 3.2

-- ---------------------------------------------------------------------------------------
-- Single player -- the deployment that has always worked. Guards against a regression here.
-- ---------------------------------------------------------------------------------------
print("Single player (isClient false, isServer false):")
asSinglePlayer()
check("bow hit by the local player awards",     fire(player{ localPlayer = true }, BOW), PASSED_BELOW_5)
check("melee weapon awards nothing",            fire(player{ localPlayer = true }, HAMMER), nil)
check("nil weapon awards nothing",              fire(player{ localPlayer = true }, nil), nil)
check("a non-local player awards nothing",      fire(player{ localPlayer = false }, BOW), nil)
check("a non-player wielder awards nothing",    fire(NOT_A_PLAYER, BOW), nil)
check("a shove with a bow awards nothing",      fire(player{ localPlayer = true, shove = true }, BOW), nil)

-- ---------------------------------------------------------------------------------------
-- Multiplayer server -- THE REGRESSION. In MP this is the only host where addXp does
-- anything, and it is reached: the client sends PlayerHitZombie, whose WeaponHit.process
-- calls target.Hit(...) (WeaponHit.java:99), and IsoZombie.Hit triggers OnHitZombie
-- unconditionally at its very first statement (IsoZombie.java:1363).
--
-- isLocalPlayer() is FALSE for every wielder here -- IsoPlayer.java:6538-6540 returns false
-- outright when GameServer.server -- so the wielder guard must not depend on it.
-- ---------------------------------------------------------------------------------------
print("Multiplayer server (isServer true, isLocalPlayer always false):")
asMpServer()
check("remote player's bow hit awards",         fire(player{ localPlayer = false }, BOW), PASSED_BELOW_5)
check("melee weapon awards nothing",            fire(player{ localPlayer = false }, HAMMER), nil)
check("a non-player wielder awards nothing",    fire(NOT_A_PLAYER, BOW), nil)
check("a shove with a bow awards nothing",      fire(player{ localPlayer = false, shove = true }, BOW), nil)

-- isDoShove() is trustworthy here: PlayerHit.preProcess() runs wielder.process()
-- (PlayerHit.java:84-86) which applies the packet's shove flag via setDoShove
-- (fields/hit/Player.java:105) BEFORE process() calls hit.process().

-- ---------------------------------------------------------------------------------------
-- Multiplayer client -- addXp() is a no-op here (LuaManager.java:9893-9899). Awarding would
-- be a lie, and once the server awards it would also be the double-count.
-- ---------------------------------------------------------------------------------------
print("Multiplayer client (isClient true -- addXp does nothing):")
asMpClient()
check("local player's bow hit defers to server", fire(player{ localPlayer = true }, BOW), nil)

-- ---------------------------------------------------------------------------------------
-- The rate, checked on the server since that is where MP spends it.
-- ---------------------------------------------------------------------------------------
print("Rate:")
asMpServer()
check("Archery 5+ divides by 2.7",              fire(player{ level = 5 }, BOW), 3.2 / 2.7)
check("a real perk boost cancels the x4",       fire(player{ boost = 1 }, BOW), 0.8)
asSinglePlayer()
check("Archery 5+ divides by 2.7 in SP",        fire(player{ localPlayer = true, level = 5 }, BOW), 3.2 / 2.7)

-- ---------------------------------------------------------------------------------------
-- The OnWeaponHitXp wrapper still delegates non-bows to vanilla untouched. That half is
-- correct in MP already -- WeaponHit.java:99-101 fires the event on the server only, which
-- is where lua/server runs and where vanilla's own award works.
-- ---------------------------------------------------------------------------------------
print("OnWeaponHitXp wrapper:")
local wrapper = registered.OnWeaponHitXp
check("a wrapper is registered",                wrapper ~= nil, true)
if wrapper then
    vanillaCalls = 0
    wrapper(player{ localPlayer = true }, HAMMER, ZOMBIE, 1, 1)
    check("non-bow is delegated to vanilla",    vanillaCalls, 1)

    vanillaCalls = 0
    awarded = nil
    local md = {}
    wrapper(player{ localPlayer = true, modData = md }, BOW, ZOMBIE, 1, 1)
    check("bow is NOT delegated to vanilla",    vanillaCalls, 0)
    check("bow awards nothing from this hook",  awarded, nil)
    check("bow still counts as a favourite",    md["Fav:" .. BOW_DISPLAY_NAME], 1)
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
