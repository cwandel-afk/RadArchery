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
--     does to the zombie is local, to a copy that never becomes the corpse.
--   * The corpse the player actually loots comes from the SERVER, and it does not merge:
--     DeadCharacterPacket.parseCharacterInventory (DeadCharacterPacket.java:190-212) clears
--     the character's container, worn items AND attached items before reading the server's
--     list in. Anything the client created is destroyed on the way to the corpse.
--
-- Net effect: the roll ran only where its result could not survive, and was skipped on the one
-- host whose copy of the zombie becomes the corpse. That is the same shape as the Archery XP
-- bug fixed on 2026-08-17 (see archery-skill-xp.md), one layer further out -- and it is
-- unobservable by playing, because a lost roll and a discarded arrow look identical.
--
-- WHAT A WON ROLL DOES NOW. Since 2026-09-07 the listener never touches the zombie's live
-- ItemContainer. It calls setAttachedItem -- the mechanism vanilla's own OnBreak.lua uses to
-- leave a snapped blade stuck in a live zombie -- and two engine paths carry it from there,
-- neither of them ours:
--
--   * The corpse handoff. IsoZombie.DoZombieInventory (IsoZombie.java:3860-3900) folds every
--     attachedItems entry into the corpse's container at death, and runs from onKilled() only
--     under !GameClient.client -- exactly the `not isClient()` gate the listener already had.
--     No addItemToSpawnAtDeath staging is needed, or done.
--   * The MP visual after death. IsoDeadBody.writeInventory (IsoDeadBody.java:2528-2561)
--     serializes attachedItems into the death packet, which every client parses back onto its
--     live zombie (DeadCharacterPacket.java:190-212) before building the corpse from it. Only
--     the LIVE, pre-death attach needs a packet of ours: sendAttachedItem, server-side only.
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

-- Mirrors the real BodyPartType enum's :toString() -- see IsoZombie.java:5760-5761.
local function bodyPart(name)
    return { toString = function() return name end }
end
local TORSO_UPPER = bodyPart("Torso_Upper")
local TORSO_LOWER = bodyPart("Torso_Lower")
local HEAD        = bodyPart("Head")

-- Tracks every broadcast so a test can assert it fires on the server and nowhere else.
local sentAttach = {}
function sendAttachedItem(zombie, location, item)
    table.insert(sentAttach, { location = location, item = item })
end

-- ---------------------------------------------------------------------------------------
-- Actors
-- ---------------------------------------------------------------------------------------

-- Captures the ground-drop call's full argument list, so a test can assert the offset
-- contract directly rather than merely that SOME drop happened.
local lastGround = nil

-- Models attachedItems as a plain table keyed by location, plus the ground-drop fallback.
-- getAttachedItem/setAttachedItem mirror IsoGameCharacter's real semantics: one slot per
-- location, last write wins, no capacity check.
local function zombie()
    local z = { attached = {}, ground = {} }
    z.getAttachedItem = function(_, location) return z.attached[location] end
    z.setAttachedItem = function(_, location, item) z.attached[location] = item end
    z.getSquare = function()
        return {
            getX = function() return 1 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
            AddWorldInventoryItem = function(_, item, x, y, zh)
                lastGround = { item = item, x = x, y = y, z = zh }
                table.insert(z.ground, item)
            end,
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

local HUNTING = RadArchery.BowArrows.pinpointCarbon.item
local CARVED  = RadArchery.BowArrows.carved.item
local PART    = TORSO_UPPER

-- Since 2026-09-19 a LOST roll is not a lost arrow: it lodges the broken counterpart down the
-- very same path, so "none" now means only that a guard refused the hit.
local HUNTING_BROKEN = RadArchery.BowArrows.pinpointCarbon.broken

-- The three try-order tables are file-locals, so they are read out of the module's own TEXT
-- rather than restated here -- restating them is how a re-audition of the attach locations
-- silently desyncs the test (recover-chance-test.lua reads ARCHERY_XP_PER_HIT the same way).
local function readLocations(pattern)
    local f = io.open(here .. "/../42/media/lua/server/RadArcheryRecovery.lua", "r")
    if f == nil then return {} end
    local text = f:read("*a")
    f:close()
    local list = {}
    for name in (text:match(pattern) or ""):gmatch('"([^"]+)"') do
        list[#list + 1] = name
    end
    return list
end

local UPPER   = readLocations("Torso_Upper%s*=%s*{(.-)}")
local LOWER   = readLocations("Torso_Lower%s*=%s*{(.-)}")
local DEFAULT = readLocations("DEFAULT_ATTACH_LOCATIONS%s*=%s*{(.-)}")

-- Fires one hit and reports what came into existence:
--   "attached:<location>:<item>"  -- a NEW location key appeared in attachedItems
--   "ground:<item>"               -- the all-occupied fallback
--   "none"                        -- the roll lost, or a guard rejected the hit
local function fire(wielder, weapon, roll, part, occupied)
    local z = zombie()
    for _, location in ipairs(occupied or {}) do
        z.attached[location] = { itemKey = "placeholder" }
    end
    local before = {}
    for location in pairs(z.attached) do before[location] = true end

    sentAttach = {}
    lastGround = nil
    nextRoll = roll or 0
    hook(z, wielder, part or TORSO_UPPER, weapon)

    for location, item in pairs(z.attached) do
        if not before[location] then
            return "attached:" .. location .. ":" .. tostring(item.itemKey)
        end
    end
    if #z.ground > 0 then
        return "ground:" .. tostring(z.ground[1] and z.ground[1].itemKey)
    end
    return "none"
end

-- The slot a Torso_Upper hit takes first, and so what every default-part assertion expects.
-- DERIVED from the module, never named here: the try-order is re-auditioned as the lodged
-- arrows are looked at in game, and a hardcoded name is exactly the desync readLocations avoids.
local FIRST = "attached:" .. tostring(UPPER[1]) .. ":"

-- ---------------------------------------------------------------------------------------
-- Single player -- the deployment that has always worked. Guards against a regression, since
-- lua/server also runs here (GameLoadingState.java:150 loads it unconditionally) with both
-- flags false.
-- ---------------------------------------------------------------------------------------
print("Single player (isClient false, isServer false):")
asSinglePlayer()
check("winning roll lodges the nocked arrow",   fire(player{ localPlayer = true }, bow(HUNTING), 0),  FIRST .. HUNTING)
check("the arrow lodged is the one nocked",     fire(player{ localPlayer = true }, bow(CARVED), 0),   FIRST .. CARVED)
check("losing roll lodges the BROKEN arrow",    fire(player{ localPlayer = true }, bow(HUNTING), 99), FIRST .. HUNTING_BROKEN)
check("melee weapon recovers nothing",          fire(player{ localPlayer = true }, HAMMER, 0),        "none")
check("nil weapon recovers nothing",            fire(player{ localPlayer = true }, nil, 0),           "none")
check("a non-player wielder recovers nothing",  fire(NOT_A_PLAYER, bow(HUNTING), 0),                  "none")
check("a shove with a bow recovers nothing",    fire(player{ localPlayer = true, shove = true }, bow(HUNTING), 0), "none")

-- ---------------------------------------------------------------------------------------
-- The try-order, and what happens when a slot is already taken. setAttachedItem is an
-- unconditional overwrite that evicts whatever was there (IsoGameCharacter.java:3903-3908), and
-- a bow can land many hits on one zombie -- so each candidate is tested before it is written,
-- and a fourth arrow lands on the ground rather than clobbering a stuck one.
-- ---------------------------------------------------------------------------------------
print("Location try-order and the occupied-location fallback (single player):")
asSinglePlayer()
check("Torso_Upper picks its own first slot",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER),
    "attached:" .. tostring(UPPER[1]) .. ":" .. HUNTING)
-- MUST follow a SUCCESSFUL attach. fire() clears sentAttach on entry, so placing this after
-- a lost roll or the ground-drop would pass on every deployment -- including the server --
-- and prove nothing about the isServer() gate.
check("single player never broadcasts, even on a successful attach",
    #sentAttach, 0)
check("Torso_Lower picks its own first slot",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_LOWER),
    "attached:" .. tostring(LOWER[1]) .. ":" .. HUNTING)
check("Head (no dedicated location) uses the default order's first slot",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, HEAD),
    "attached:" .. tostring(DEFAULT[1]) .. ":" .. HUNTING)
check("the first Torso_Upper slot occupied falls to the second",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, { UPPER[1] }),
    "attached:" .. tostring(UPPER[2]) .. ":" .. HUNTING)
-- Occupies the WHOLE list read from the module, never a hardcoded count: the try-order is
-- provisional pending an in-game audition, and a stale count here would quietly stop testing
-- the ground fallback at all.
check("every Torso_Upper candidate occupied falls to the ground",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, UPPER),
    "ground:" .. HUNTING)
check("ground-drop passes the INSTANCE, not a re-created string item",
    lastGround and type(lastGround.item) == "table" and lastGround.item.itemKey, HUNTING)
check("ground-drop x offset is sub-tile [0.0, 1.0], not the square's world X",
    lastGround and lastGround.x ~= nil and lastGround.x >= 0.0 and lastGround.x <= 1.0, true)
check("ground-drop y offset is sub-tile [0.0, 1.0], not the square's world Y",
    lastGround and lastGround.y ~= nil and lastGround.y >= 0.0 and lastGround.y <= 1.0, true)
check("ground-drop z offset is 0.0 (ground level), matching OnBreak.lua",
    lastGround and lastGround.z, 0.0)

-- ---------------------------------------------------------------------------------------
-- HOW MANY ARROWS ONE ZOMBIE HOLDS. Every location is a single slot, so the cap is exactly the
-- union of the three try-orders -- the one part of "a handful of arrows before they hit the
-- ground" that can be checked without a zombie. Rendering at each anchor cannot be, and is not.
-- The band was 10..15 until the 2026-09-20 audition dropped the back, shoulder and jaw mounts
-- for looking strapped-on rather than shot in; 7 sensible anchors beat 15 that break the read.
-- ---------------------------------------------------------------------------------------
print("The simultaneous-arrow cap:")
check("the try-orders were read out of the module at all",
    #UPPER > 0 and #LOWER > 0 and #DEFAULT > 0, true)
local seen, unionSize = {}, 0
for _, list in ipairs({ UPPER, LOWER, DEFAULT }) do
    for _, location in ipairs(list) do
        if not seen[location] then
            seen[location] = true
            unionSize = unionSize + 1
        end
    end
end
if unionSize < 5 or unionSize > 8 then
    print(string.format("  *** %-58s got %d, want 5..8",
        "union of the three try-orders", unionSize))
    failures = failures + 1
else
    print(string.format("      %-58s %d", "union of the three try-orders", unionSize))
end

-- ---------------------------------------------------------------------------------------
-- THE BREAK BRANCH. A lost roll walks the identical lodgeArrow path as a won one, so it must
-- pick the same slot and only the ITEM may differ. The nil-counterpart branch below is the one
-- remaining way an arrow can vanish outright, and it is a safety net, not a behaviour.
-- ---------------------------------------------------------------------------------------
print("A lost roll breaks the arrow instead of losing it (single player):")
asSinglePlayer()
check("a broken arrow takes the first FREE slot, not the first slot",
    fire(player{ localPlayer = true }, bow(HUNTING), 99, TORSO_UPPER, { UPPER[1] }),
    "attached:" .. tostring(UPPER[2]) .. ":" .. HUNTING_BROKEN)

-- Restored on the next line: BowArrows and ArrowByItemKey share one entry table, so leaving
-- this nil would silently rewrite every assertion after it.
local savedBroken = RadArchery.BowArrows.pinpointCarbon.broken
RadArchery.BowArrows.pinpointCarbon.broken = nil
check("an arrow with no broken counterpart is still simply lost",
    fire(player{ localPlayer = true }, bow(HUNTING), 99), "none")
RadArchery.BowArrows.pinpointCarbon.broken = savedBroken
check("... and the counterpart was put back",
    RadArchery.BowArrows.pinpointCarbon.broken, HUNTING_BROKEN)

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
check("remote player's winning roll lodges",    fire(player{ localPlayer = false }, bow(HUNTING), 0),  FIRST .. HUNTING)
check("losing roll lodges the BROKEN arrow",    fire(player{ localPlayer = false }, bow(HUNTING), 99), FIRST .. HUNTING_BROKEN)
check("melee weapon recovers nothing",          fire(player{ localPlayer = false }, HAMMER, 0),        "none")
check("a non-player wielder recovers nothing",  fire(NOT_A_PLAYER, bow(HUNTING), 0),                   "none")
check("a shove with a bow recovers nothing",    fire(player{ localPlayer = false, shove = true }, bow(HUNTING), 0), "none")

-- A SHOVE IS NOT A SHOT. Shoving with a bow in hand routes through Hit() with the bow as the
-- weapon (CombatManager.java:1179-1181), so this event fires for an arrow that was never fired.
-- Without the isDoShove guard recovery mints an arrow out of nothing, repeatable at will --
-- server-authoritative once recovery moved here, which is what made it worth closing.

-- setAttachedItem's own broadcast guard only covers a PLAYER attaching to THEMSELVES
-- (IsoGameCharacter.java:3921-3923), so a server attaching to a zombie reaches nobody without
-- this packet -- which is why OnBreak.lua issues the identical call in the identical spot.
print("sendAttachedItem fires on the server, and only on the server:")
asMpServer()
fire(player{ localPlayer = false }, bow(HUNTING), 0)
check("MP server broadcasts exactly once per successful attach", #sentAttach, 1)
check("the broadcast names the location actually used", sentAttach[1] and sentAttach[1].location,
    UPPER[1])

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
check("MP client never broadcasts either (recoveryRunsHere blocks it first)",
    #sentAttach, 0)

-- ---------------------------------------------------------------------------------------
-- The chance actually used is the sandbox option when there is one, and the registry default
-- otherwise. Checked here rather than in recover-chance-test.lua because what matters is that
-- the LISTENER reads it, on the server, where SandboxVars is the server's own copy.
-- ---------------------------------------------------------------------------------------
print("Chance source, on the server:")
asMpServer()
SandboxVars = { RadArchery = { PinpointCarbonArrowRecovery = 0 } }
check("sandbox 0% always breaks",               fire(player{ localPlayer = false }, bow(HUNTING), 0),
    FIRST .. HUNTING_BROKEN)
SandboxVars = { RadArchery = { PinpointCarbonArrowRecovery = 100 } }
check("sandbox 100% always recovers",           fire(player{ localPlayer = false }, bow(HUNTING), 99), FIRST .. HUNTING)
SandboxVars = nil
check("no SandboxVars falls back to registry",  fire(player{ localPlayer = false }, bow(HUNTING), 89), FIRST .. HUNTING)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
