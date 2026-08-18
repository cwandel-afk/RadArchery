-- Offline unit test for arrow recovery, driven through the real OnHitZombie listener that
-- registers it.
--
--   luajit tools/arrow-recovery-test.lua
--
-- WHY THIS EXISTS. Recovery shipped single-player-perfect and multiplayer-dead: on a real MP
-- server no arrow was EVER recovered, at any sandbox setting, including a carbon hunting
-- arrow's 90%. Reported and reproduced 2026-08-17. Three engine facts stack up, and none of
-- them raises an error or writes a line to console.txt:
--
--   * lua/client is NOT EXECUTED on a dedicated server. GameServer loads it with
--     onlyChecksum = true (GameServer.java:1453, LuaManager.LoadDirBase(String, boolean)) --
--     the files are hashed for the client-side integrity check and never run. So a recovery
--     handler living in lua/client never rolls on the server at all.
--   * On the MP CLIENT the handler does run -- CombatManager calls hitObject.Hit(...) locally
--     when the owner is the local player (CombatManager.java:1099-1101), and IsoZombie.Hit
--     triggers OnHitZombie at its first statement (IsoZombie.java:1363) -- but everything it
--     does to the zombie is local. onKilled() runs DoZombieInventory() only under
--     `!GameClient.client` (IsoZombie.java:5466-5468), so the client's itemsToSpawnAtDeath is
--     never even consumed.
--   * The corpse the player actually loots comes from the SERVER, and it does not merge: the
--     DeadZombiePacket the server sends on death carries the server's inventory, and
--     DeadCharacterPacket.parseCharacterInventory clears the character's container, inventory,
--     worn items and attached items before reading it in. Anything the client lodged is
--     destroyed on the way to the corpse.
--
-- Net effect: the roll ran only where its result could not survive, and was skipped on the one
-- host whose copy of the zombie becomes the corpse. That is the same shape as the Archery XP
-- bug fixed on 2026-08-17 (see tools/xp-award-test.lua), one layer further out -- and it is
-- unobservable by playing, because a lost roll and a discarded arrow look identical.
--
-- So this drives the listener directly with isClient()/isServer() stubbed to each of the three
-- real deployments, and asserts WHERE the arrow is created, not just that the roll happened.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;"
            .. here .. "/../42/media/lua/server/?.lua;"
            .. package.path

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-58s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-58s ok", label))
    end
end

-- ---------------------------------------------------------------------------------------
-- Engine stubs. Only what the recovery handler actually touches.
-- ---------------------------------------------------------------------------------------

-- Read at CALL time by the listener, so the deployment can be switched between assertions
-- without reloading the module. They mirror GameClient.client and GameServer.server exactly
-- (LuaManager.java:3921-3934) -- the same two flags that decide whether this host's copy of
-- the zombie is the one that becomes the looted corpse.
local deployment = { client = false, server = false }
function isClient() return deployment.client end
function isServer() return deployment.server end

local function asSinglePlayer() deployment.client, deployment.server = false, false end
local function asMpClient()     deployment.client, deployment.server = true,  false end
local function asMpServer()     deployment.client, deployment.server = false, true  end

-- The roll. ZombRand(100) yields 0..99 and the handler recovers on roll < chance, so 0 always
-- recovers and 99 never does.
local nextRoll = 0
function ZombRand(_) return nextRoll end

function instanceItem(key) return { itemKey = key } end

-- ---------------------------------------------------------------------------------------
-- Actors
-- ---------------------------------------------------------------------------------------

-- Records every way an arrow could come into existence, so a test can tell "lodged in the
-- zombie" from "dropped on the floor" from "nothing happened at all". The distinction is the
-- entire point of the file: the pre-fix MP client did lodge, into a copy that was thrown away.
local function zombie()
    local z = { items = {}, stagedAtDeath = {}, ground = {} }
    local container = {
        getItems    = function() return { size = function() return #z.items end } end,
        AddItem     = function(_, item) table.insert(z.items, item) end,
        getType     = function() return "none" end,
        getCapacity = function() return 50 end,
    }
    z.getInventory = function() return container end
    z.addItemToSpawnAtDeath = function(_, item) table.insert(z.stagedAtDeath, item) end
    z.getSquare = function()
        return {
            getX = function() return 1 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
            AddWorldInventoryItem = function(_, key) table.insert(z.ground, key) end,
        }
    end
    return z
end

-- A bow the registry actually knows, carrying a nocked arrow in modData exactly as
-- RadArcheryNockAction writes it server-side.
local bowType = next(RadArchery and RadArchery.Bows or {})
local function bow(arrowItem)
    return {
        getType    = function() return bowType end,
        getModData = function() return { RadArchery_loadedArrow = arrowItem } end,
    }
end

local HAMMER = { getType = function() return "HammerStone" end }

-- IsoPlayer stand-in. `localPlayer` is what the arity-0 instance isLocalPlayer() returns --
-- the engine hardcodes it to FALSE on a dedicated server (IsoPlayer.java:6538-6540), which the
-- MP-server cases below reproduce.
local function player(opts)
    opts = opts or {}
    return {
        isLocalPlayer = function() return opts.localPlayer == true end,
        isDoShove     = function() return opts.shove == true end,
    }
end

-- Not an IsoPlayer: isLocalPlayer() is declared on IsoPlayer (:6538) and IsoAnimal (:3392) and
-- NOT on IsoGameCharacter, so the guard must fall out on the nil check rather than dispatch.
local NOT_A_PLAYER = { getType = function() return "Zombie" end }

local registered = {}
local function fakeEvent(name)
    return {
        Add    = function(fn) registered[name] = fn end,
        Remove = function(fn) if registered[name] == fn then registered[name] = nil end end,
    }
end
Events = {
    OnHitZombie       = fakeEvent("OnHitZombie"),
    OnEquipPrimary    = fakeEvent("OnEquipPrimary"),
    OnEquipSecondary  = fakeEvent("OnEquipSecondary"),
    OnPlayerUpdate    = fakeEvent("OnPlayerUpdate"),
}

require "RadArcheryRegistry"
require "RadArcheryRecovery"

local hook = registered.OnHitZombie
if hook == nil then
    print("*** RadArcheryRecovery.lua registered no OnHitZombie listener -- nothing to test.")
    os.exit(1)
end

-- Re-resolve now that the registry is loaded (bow() closed over it before the require).
bowType = next(RadArchery.Bows)

local HUNTING = RadArchery.BowArrows.hunting.item
local CARVED  = RadArchery.BowArrows.carved.item
local PART    = "Torso_Upper"

-- Fires one hit and reports what came into existence, as a single comparable string:
--   "lodged:<item>"  -- in the zombie's container AND staged in itemsToSpawnAtDeath
--   "ground:<item>"  -- the no-container fallback
--   "none"           -- the roll lost, or a guard rejected the hit
local function fire(wielder, weapon, roll)
    local z = zombie()
    nextRoll = roll or 0
    hook(z, wielder, PART, weapon)

    if #z.items > 0 then
        if #z.stagedAtDeath == 0 then return "lodged-but-not-staged:" .. tostring(z.items[1].itemKey) end
        return "lodged:" .. tostring(z.items[1].itemKey)
    end
    if #z.ground > 0 then return "ground:" .. tostring(z.ground[1]) end
    return "none"
end

-- ---------------------------------------------------------------------------------------
-- Single player -- the deployment that has always worked. Guards against a regression, since
-- lua/server also runs here (GameLoadingState.java:150 loads it unconditionally) with both
-- flags false.
-- ---------------------------------------------------------------------------------------
print("Single player (isClient false, isServer false):")
asSinglePlayer()
check("winning roll lodges the nocked arrow",   fire(player{ localPlayer = true }, bow(HUNTING), 0),  "lodged:" .. HUNTING)
check("the arrow lodged is the one nocked",     fire(player{ localPlayer = true }, bow(CARVED), 0),   "lodged:" .. CARVED)
check("losing roll recovers nothing",           fire(player{ localPlayer = true }, bow(HUNTING), 99), "none")
check("melee weapon recovers nothing",          fire(player{ localPlayer = true }, HAMMER, 0),        "none")
check("nil weapon recovers nothing",            fire(player{ localPlayer = true }, nil, 0),           "none")
check("a non-player wielder recovers nothing",  fire(NOT_A_PLAYER, bow(HUNTING), 0),                  "none")
check("a shove with a bow recovers nothing",    fire(player{ localPlayer = true, shove = true }, bow(HUNTING), 0), "none")

-- ---------------------------------------------------------------------------------------
-- Multiplayer server -- THE REGRESSION. This is the only host whose zombie becomes the corpse
-- the player loots: onKilled runs DoZombieInventory only under !GameClient.client
-- (IsoZombie.java:5466-5468), and the resulting inventory is what DeadZombiePacket ships.
--
-- The event is reached here -- the client sends PlayerHitZombie for a ranged hit exactly as
-- for a melee one (CombatManager.java:1139), and PlayerHitZombiePacket.process() ->
-- hit.process(...) -> target.Hit(...) (WeaponHit.java:99) runs IsoZombie.Hit server-side.
--
-- isLocalPlayer() is FALSE for every wielder here (IsoPlayer.java:6538-6540), so the wielder
-- guard must not depend on it alone.
-- ---------------------------------------------------------------------------------------
print("Multiplayer server (isServer true, isLocalPlayer always false):")
asMpServer()
check("remote player's winning roll lodges",    fire(player{ localPlayer = false }, bow(HUNTING), 0),  "lodged:" .. HUNTING)
check("losing roll recovers nothing",           fire(player{ localPlayer = false }, bow(HUNTING), 99), "none")
check("melee weapon recovers nothing",          fire(player{ localPlayer = false }, HAMMER, 0),        "none")
check("a non-player wielder recovers nothing",  fire(NOT_A_PLAYER, bow(HUNTING), 0),                   "none")
check("a shove with a bow recovers nothing",    fire(player{ localPlayer = false, shove = true }, bow(HUNTING), 0), "none")

-- A SHOVE IS NOT A SHOT. Shoving with a bow in hand routes through Hit() with the bow as the
-- weapon (CombatManager.java:1179-1181), so this event fires for an arrow that was never fired.
-- Without the isDoShove guard recovery mints an arrow out of nothing, repeatable at will --
-- server-authoritative once recovery moved here, which is what made it worth closing.

-- ---------------------------------------------------------------------------------------
-- Multiplayer client -- creating the arrow here is worse than useless. DoZombieInventory never
-- runs (IsoZombie.java:5466), and when the server's DeadZombiePacket arrives
-- DeadCharacterPacket.parseCharacterInventory clears the container, inventory, worn items and
-- attached items before reading the server's list in. A client-side arrow is destroyed
-- unconditionally, and rolling here would also double the roll against the server's.
-- ---------------------------------------------------------------------------------------
print("Multiplayer client (isClient true -- this copy of the zombie is discarded):")
asMpClient()
check("local player's winning roll defers",     fire(player{ localPlayer = true }, bow(HUNTING), 0), "none")
check("remote player's hit is not ours either", fire(player{ localPlayer = false }, bow(HUNTING), 0), "none")

-- ---------------------------------------------------------------------------------------
-- The chance actually used is the sandbox option when there is one, and the registry default
-- otherwise. Checked here rather than in recover-chance-test.lua because what matters is that
-- the LISTENER reads it, on the server, where SandboxVars is the server's own copy.
-- ---------------------------------------------------------------------------------------
print("Chance source, on the server:")
asMpServer()
SandboxVars = { RadArchery = { HuntingArrowRecovery = 0 } }
check("sandbox 0% never recovers",              fire(player{ localPlayer = false }, bow(HUNTING), 0), "none")
SandboxVars = { RadArchery = { HuntingArrowRecovery = 100 } }
check("sandbox 100% always recovers",           fire(player{ localPlayer = false }, bow(HUNTING), 99), "lodged:" .. HUNTING)
SandboxVars = nil
check("no SandboxVars falls back to registry",  fire(player{ localPlayer = false }, bow(HUNTING), 89), "lodged:" .. HUNTING)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
