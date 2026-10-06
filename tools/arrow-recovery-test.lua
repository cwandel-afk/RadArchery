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

-- ---------------------------------------------------------------------------------------
-- MISSED ARROWS LAND (2026-10-05-missed-arrows-land-plan.md). The one mutator, driven against a
-- stub map: where the arrow lands, which item, and the SAME ground-drop overload contract as the
-- zombie fallback above -- the object, sub-tile offsets never exactly 0, z at 0.0.
-- ---------------------------------------------------------------------------------------

-- Two rolls with two ranges, told apart by the argument: the band roll and the break roll.
local bandRoll, breakRoll = 0, 0
function ZombRand(n)
    if n == 1001 then return bandRoll end
    return breakRoll
end

-- The stub map. Squares are built on demand; each set below changes one property of one square.
local world = {}
local function resetWorld()
    world = { squares = {}, missing = {}, solid = {}, noFloor = {}, below = {}, walls = {},
              windows = {}, hoppable = {}, edges = {}, airAbove = nil, real = {}, placed = {} }
end

local function makeSquare(x, y, z)
    local sq = { x = x, y = y, z = z, objects = 0 }
    local key = x .. "," .. y .. "," .. z
    sq.getX = function() return x end
    sq.getY = function() return y end
    sq.getZ = function() return z end
    sq.isSolid = function() return world.solid[key] == true end
    sq.TreatAsSolidFloor = function() return world.noFloor[key] ~= true end
    sq.getFloorSquareBelow = function() return world.below[key] end
    sq.getWindowTo = function(_, other)
        return world.windows[x .. "," .. y .. "|" .. other:getX() .. "," .. other:getY()]
    end
    -- Edge objects keyed "x,y,z|N" or "|W": "wall", "door", "openDoor", or a window() table.
    -- getWindow/getDoor/hasBlockedDoor take the jar's facing enum; a boolean there must fail.
    local function edge(north) return world.edges[key .. (north and "|N" or "|W")] end
    local function facing(f)
        if f ~= GridSquareEdgeFacingDirection.NORTH_SOUTH and f ~= GridSquareEdgeFacingDirection.EAST_WEST then
            error("No implementation found for function: getWindow/getDoor(" .. tostring(f) .. ")")
        end
        return edge(f == GridSquareEdgeFacingDirection.NORTH_SOUTH)
    end
    sq.getWindow = function(_, f) local e = facing(f); return type(e) == "table" and e or nil end
    sq.getDoor = function(_, f)
        local e = facing(f); return (e == "door" or e == "openDoor") and {} or nil
    end
    sq.hasBlockedDoor = function(_, f) return facing(f) == "door" end
    sq.getWall = function(_, north)
        if type(north) ~= "boolean" then error("getWall takes a boolean") end
        return edge(north) ~= nil and {} or nil
    end
    sq.isHoppableTo = function(_, other)
        return world.hoppable[x .. "," .. y .. "|" .. other:getX() .. "," .. other:getY()] == true
    end
    sq.getWorldObjects = function() return { size = function() return sq.objects end } end
    sq.AddWorldInventoryItem = function(self, item, ox, oy, oz)
        sq.objects = sq.objects + 1
        table.insert(world.placed, { square = self, item = item, x = ox, y = oy, z = oz })
    end
    return sq
end

local function squareAt(x, y, z)
    local key = x .. "," .. y .. "," .. z
    if world.missing[key] then return nil end
    -- Open air above ground: the engine builds no square there.
    if world.airAbove and z > 0 and x > world.airAbove and not world.real[key] then return nil end
    if world.squares[key] == nil then world.squares[key] = makeSquare(x, y, z) end
    return world.squares[key]
end

local CELL = { getGridSquare = function(_, x, y, z) return squareAt(x, y, z) end }

-- TRUE MEANS BLOCKED, keyed "from|to" in walk order: the stub only blocks when called (next, prev).
local losCalls = 0
LosUtil = {
    lineClearCollide = function(x1, y1, _, x0, y0, _, ignoreDoors)
        losCalls = losCalls + 1
        if ignoreDoors ~= false then error("lineClearCollide must be passed bIgnoreDoors = false") end
        return world.walls[x0 .. "," .. y0 .. "|" .. x1 .. "," .. y1] == true
    end,
}
Vector2 = { new = function() return {} end }
GridSquareEdgeFacingDirection = { NORTH_SOUTH = { "NORTH_SOUTH" }, EAST_WEST = { "EAST_WEST" } }

local function window(opts)
    return {
        isSmashed    = function() return opts.smashed == true end,
        IsOpen       = function() return opts.open == true end,
        isBarricaded = function() return opts.barricaded == true end,
    }
end

-- An archer at (ox, oy, 0) looking along (lx, ly), with the bow in hand for the command block.
local function archer(opts)
    opts = opts or {}
    local lx, ly = opts.lx or 1, opts.ly or 0
    return {
        getX = function() return opts.x or 100.5 end,
        getY = function() return opts.y or 100.5 end,
        getZ = function() return opts.z or 0 end,
        getCell = function() return CELL end,
        getLookVector = function() return { getX = function() return lx end,
                                            getY = function() return ly end } end,
        getPerkLevel = function() return 0 end,
        getPrimaryHandItem = function() return opts.weapon end,
        getMoodles = function() return { getMoodleLevel = function() return 0 end } end,
        getUsername = function() return "tester" end,
        isLocalPlayer = function() return opts.localPlayer ~= false end,
        isDoShove = function() return opts.shove == true end,
        getLastHitCount = function() return opts.hitCount or 0 end,
    }
end

MoodleType = { PANIC = "PANIC" }
asSinglePlayer()
SandboxVars = nil
require "RadArcheryMissedArrow"

local HUNTING_ENTRY = RadArchery.BowArrows.pinpointCarbon
local missRange = RadArchery.effectiveBowRange(bowType, 0, HUNTING_ENTRY.rangeMulti)
local missSteps = math.ceil(missRange * RadArchery.MissStepsPerTile)
local function stepX(ox, k) return math.floor(ox + k / RadArchery.MissStepsPerTile) end

-- Lands one missed arrow; returns the call's result and the single placement (or nil).
local function land(shooter, weapon)
    world.placed = {}
    local result = RadArchery.landMissedArrow(shooter, weapon or bow(HUNTING))
    return result, world.placed[1], #world.placed
end

print("Missed arrows: the ground-drop contract (single player):")
resetWorld()
bandRoll, breakRoll = 0, 99
local result, drop, count = land(archer())
check("an open line lands one arrow", count, 1)
check("... reported as a whole arrow", result, "landed:whole")
check("the drop passes the INSTANCE (a table with itemKey), not a string",
    drop and type(drop.item) == "table" and drop.item.itemKey, HUNTING)
check("x offset is sub-tile [0.01, 0.99]", drop and drop.x >= 0.01 and drop.x <= 0.99, true)
check("y offset is sub-tile [0.01, 0.99]", drop and drop.y >= 0.01 and drop.y <= 0.99, true)
check("z offset is 0.0 (floor level)", drop and drop.z, 0.0)

print("Missed arrows: where on the line it comes down:")
local nearEdge = stepX(100.5, math.floor(missSteps * RadArchery.MissBandLow))
local farEdge  = stepX(100.5, missSteps)
local allInBand = true
for _, r in ipairs({ 0, 250, 500, 750, 1000 }) do
    resetWorld()
    bandRoll = r
    local _, d = land(archer())
    local sx = d and d.square:getX()
    if sx == nil or sx < nearEdge or sx > farEdge or d.square:getY() ~= 100 then
        allInBand = false
    end
end
check("open air lands inside the band, on the shot line, for every roll", allInBand, true)
resetWorld()
bandRoll = 1000
world.walls["105,100|106,100"] = true
_, drop = land(archer())
check("a wall between 105 and 106 stops it on 105", drop and drop.square:getX(), 105)
resetWorld()
world.walls["103,100|104,100"] = true
world.hoppable["103,100|104,100"] = true
world.walls["108,100|109,100"] = true
_, drop = land(archer())
check("a low (hoppable) fence is flown over; the wall behind it stops the arrow",
    drop and drop.square:getX(), 108)
resetWorld()
world.solid["106,100,0"] = true
_, drop = land(archer())
check("a solid (furniture) square stops it in front", drop and drop.square:getX(), 105)
resetWorld()
world.windows["105,100|106,100"] = window{}
_, drop = land(archer())
check("a closed window stops it in front", drop and drop.square:getX(), 105)
resetWorld()
world.windows["105,100|106,100"] = window{ open = true, barricaded = true }
_, drop = land(archer())
check("an open but barricaded window stops it too", drop and drop.square:getX(), 105)
resetWorld()
world.windows["105,100|106,100"] = window{ smashed = true }
_, drop = land(archer())
check("a smashed window lets it through", drop and drop.square:getX(), farEdge)
resetWorld()
world.windows["105,100|106,100"] = window{ open = true }
_, drop = land(archer())
check("an open window lets it through", drop and drop.square:getX(), farEdge)
resetWorld()
world.missing["107,100,0"] = true
_, drop = land(archer())
check("a nil (unloaded) square stops it like a wall", drop and drop.square:getX(), 106)
resetWorld()
world.walls["100,100|101,100"] = true
_, drop = land(archer())
check("blocked on the first step lands in the shooter's own square",
    drop and drop.square:getX(), 100)
resetWorld()
_, drop = land(archer{ y = 100.0 })
check("a shot along a tile edge has its exact 0.0 offset clamped to 0.01", drop and drop.y, 0.01)

print("Missed arrows: from an upper floor, over open air:")
local function upper(setup, opts)
    resetWorld()
    world.airAbove = 101
    setup()
    local _, d = land(archer(opts or { z = 1 }))
    return d and (d.square:getX() .. "," .. d.square:getZ())
end
bandRoll = 1000
check("open air at z 1 is flown through and the arrow falls to z 0 in the band",
    upper(function() end), farEdge .. ",0")
local function farEdgeAt110(e)
    return function() world.real["110,100,1"] = true; world.edges["110,100,1|W"] = e end
end
check("a wall on a far square's W edge stops it on the air before, dropped to z 0",
    upper(farEdgeAt110("wall")), "109,0")
check("a closed window on that edge stops it too", upper(farEdgeAt110(window{})), "109,0")
check("a smashed one lets it through", upper(farEdgeAt110(window{ smashed = true })), farEdge .. ",0")
check("an open door lets it through", upper(farEdgeAt110("openDoor")), farEdge .. ",0")
check("a closed door stops it", upper(farEdgeAt110("door")), "109,0")
check("shooting north out of its own square's N wall is stopped (edge owned by prev)",
    upper(function() world.airAbove = 0; world.real["100,100,1"] = true
        world.edges["100,100,1|N"] = window{} end, { z = 1, lx = 0, ly = -1 }), "100,1")
check("shooting west, the wall on its own square's W edge stops it (edge owned by prev)",
    upper(function() world.airAbove = 0; world.real["100,100,1"] = true
        world.edges["100,100,1|W"] = "wall" end,
        { z = 1, lx = -1 }), "100,1")
check("air over an UNLOADED ground square still ends the walk",
    upper(function() world.missing["106,100,0"] = true end), "105,0")

print("Missed arrows: the break roll (default chance, no SandboxVars):")
resetWorld()
breakRoll = 0
result, drop = land(archer())
check("a roll below the chance lands the BROKEN arrow", drop and drop.item.itemKey, HUNTING_BROKEN)
check("... reported as broken", result, "landed:broken")
breakRoll = RadArchery.MissBreakChanceDefault
result, drop = land(archer())
check("a roll at the chance lands the whole arrow", drop and drop.item.itemKey, HUNTING)
breakRoll = 0
RadArchery.BowArrows.pinpointCarbon.broken = nil
result, _, count = land(archer())
RadArchery.BowArrows.pinpointCarbon.broken = HUNTING_BROKEN
check("no broken counterpart -> lost, nothing placed", result .. ":" .. count, "lost:0")
breakRoll = 99

print("Missed arrows: no floor under the landing square:")
resetWorld()
bandRoll = 1000
world.noFloor[farEdge .. ",100,0"] = true
local below = makeSquare(farEdge, 100, -1)
world.below[farEdge .. ",100,0"] = below
_, drop = land(archer())
check("it falls to getFloorSquareBelow()'s square", drop and drop.square, below)
resetWorld()
world.noFloor[farEdge .. ",100,0"] = true
result, _, count = land(archer())
check("with no floor below -> \"no floor\", nothing placed", result .. ":" .. count, "no floor:0")

print("Missed arrows: the mutator refuses an MP client:")
resetWorld()
asMpClient()
local ok = pcall(RadArchery.landMissedArrow, archer(), bow(HUNTING))
check("isClient() true raises", ok, false)
check("... and placed nothing", #world.placed, 0)
asSinglePlayer()

-- ---------------------------------------------------------------------------------------
-- The server command. lua/server runs in all three deployments, so the handler must be inert
-- everywhere but a real server, and on the server it re-derives everything the wire omits.
-- ---------------------------------------------------------------------------------------
Events.OnClientCommand = fakeEvent("OnClientCommand")
local clock = 10000
function getTimestampMs() return clock end
require "RadArcheryMissCommand"
local command = registered.OnClientCommand
check("RadArcheryMissCommand.lua registered an OnClientCommand listener", command ~= nil, true)
command = command or function() end

-- A stand-in for the server's own raycast, so a target on the line can be put there on demand.
local targetOnLine = false
RadArchery.raycastForTarget = function() if targetOnLine then return {} end return nil end

local MOD, CMD = RadArchery.MissCommandModule, RadArchery.MissCommandName
local function claim(shooter, module, name)
    world.placed = {}
    command(module or MOD, name or CMD, shooter, {})
    return #world.placed
end

print("Missed arrows: the server command, per deployment:")
resetWorld()
bandRoll, breakRoll = 1000, 99
asSinglePlayer()
check("single player: inert (the client half lands it directly)",
    claim(archer{ weapon = bow(HUNTING) }), 0)
asMpClient()
check("MP client: inert", claim(archer{ weapon = bow(HUNTING) }), 0)
asMpServer()
check("MP server: places exactly one arrow", claim(archer{ weapon = bow(HUNTING) }), 1)
check("a wrong module places nothing", claim(archer{ weapon = bow(HUNTING) }, "NotOurs"), 0)
check("a wrong command places nothing",
    claim(archer{ weapon = bow(HUNTING) }, nil, "archeryTargetHit"), 0)
check("no bow in hand places nothing", claim(archer{ weapon = HAMMER }), 0)
check("an empty hand places nothing", claim(archer{}), 0)
targetOnLine = true
check("an archery target on the server's line places nothing",
    claim(archer{ weapon = bow(HUNTING) }), 0)
targetOnLine = false

print("Missed arrows: the server command's rate limit:")
local floorMs = RadArchery.bowNockMs(bowType, 0, 0, false) or 500
local spammer = archer{ weapon = bow(HUNTING) }
clock = 50000
check("the first claim lands", claim(spammer), 1)
clock = clock + math.floor(floorMs) - 1
check("a second claim inside the nock floor places nothing", claim(spammer), 0)
clock = clock + 2
check("the first claim after the floor lands", claim(spammer), 1)
asSinglePlayer()

-- ---------------------------------------------------------------------------------------
-- The client decide step. ONE pending mark, ONE consumer: a shot is a zombie hit, a target hit
-- or a miss, never two of them, and never twice. The mutators are swapped for counters here --
-- what is asserted is which door the shot goes through, and how many times.
-- ---------------------------------------------------------------------------------------
Events.OnWeaponSwingHitPoint = fakeEvent("OnWeaponSwingHitPoint")
local calls = { miss = 0, target = 0, sends = {} }
local targetSquare = nil
RadArchery.raycastForTarget = function() return targetSquare end
RadArchery.landMissedArrow = function() calls.miss = calls.miss + 1 return "landed:whole" end
RadArchery.resolveTargetHit = function() calls.target = calls.target + 1 return "lodged" end
function sendClientCommand(...)
    table.insert(calls.sends, { n = select("#", ...), args = { ... } })
end
dofile(here .. "/../42/media/lua/client/RadArcheryTargetShot.lua")
local onSwing, onUpdate = registered.OnWeaponSwingHitPoint, registered.OnPlayerUpdate
check("the shot file registered both listeners", onSwing ~= nil and onUpdate ~= nil, true)
onSwing, onUpdate = onSwing or function() end, onUpdate or function() end

local function resetCalls()
    calls.miss, calls.target, calls.sends = 0, 0, {}
end
-- Marks one shot and runs one decide step; the bow is the archer's own, as the engine passes it.
local function shoot(shooter)
    onSwing(shooter, shooter:getPrimaryHandItem())
    onUpdate(shooter)
end
local function isEmpty(t)
    return type(t) == "table" and next(t) == nil
end

print("Missed arrows: the decide step (single player):")
asSinglePlayer()
targetSquare = nil
resetCalls()
local sp = archer{ weapon = bow(HUNTING) }
shoot(sp)
check("a clean miss lands exactly one arrow", calls.miss, 1)
check("... and sends nothing", #calls.sends, 0)
onUpdate(sp)
check("a second update with no new mark does nothing (once per shot)", calls.miss, 1)
-- Task H1: the gate is "did a zombie TAKE the arrow" (OnHitZombie), not getLastHitCount().
local onZombieHit = registered.OnHitZombie
check("the shot file registered an OnHitZombie listener",
    onZombieHit ~= nil and onZombieHit ~= hook, true)
onZombieHit = onZombieHit or function() end
local ZOMBIE = {}
resetCalls()
local hitter = archer{ weapon = bow(HUNTING), hitCount = 1 }
onSwing(hitter, hitter:getPrimaryHandItem())
onZombieHit(ZOMBIE, hitter, TORSO_UPPER, hitter:getPrimaryHandItem())
targetSquare = { getX = function() return 5 end, getY = function() return 6 end,
                 getZ = function() return 0 end }
onUpdate(hitter)
targetSquare = nil
check("a zombie that took the arrow -> no miss", calls.miss, 0)
check("... and no target credit, even with a target on the line", calls.target, 0)
resetCalls()
shoot(hitter)
check("the flag never carries to the next shot", calls.miss, 1)
resetCalls()
shoot(archer{ weapon = bow(HUNTING), hitCount = 1 })
check("a counted engine hit with no OnHitZombie (a whiff) -> exactly one miss", calls.miss, 1)
resetCalls()
local early = archer{ weapon = bow(HUNTING) }
onZombieHit(ZOMBIE, early, TORSO_UPPER, early:getPrimaryHandItem())
shoot(early)
check("a stale flag from before the mark is cleared by the mark", calls.miss, 1)
resetCalls()
local meleeHit = archer{ weapon = bow(HUNTING) }
onSwing(meleeHit, meleeHit:getPrimaryHandItem())
onZombieHit(ZOMBIE, meleeHit, TORSO_UPPER, HAMMER)
onUpdate(meleeHit)
check("a non-bow OnHitZombie sets no flag", calls.miss, 1)
resetCalls()
local remote = archer{ weapon = bow(HUNTING), localPlayer = false }
local mine = archer{ weapon = bow(HUNTING) }
onSwing(mine, mine:getPrimaryHandItem())
onZombieHit(ZOMBIE, remote, TORSO_UPPER, remote:getPrimaryHandItem())
onUpdate(mine)
check("another player's hit does not cover this player's miss", calls.miss, 1)
resetCalls()
targetSquare = { getX = function() return 5 end, getY = function() return 6 end,
                 getZ = function() return 0 end }
shoot(archer{ weapon = bow(HUNTING) })
check("a target on the line -> the target path", calls.target, 1)
check("... and no miss", calls.miss, 0)
targetSquare = nil
resetCalls()
shoot(archer{ weapon = bow(HUNTING), shove = true })
check("a shove never marks, so nothing lands", calls.miss + calls.target + #calls.sends, 0)

print("Missed arrows: the decide step (MP client):")
asMpClient()
resetCalls()
local mp = archer{ weapon = bow(HUNTING) }
shoot(mp)
local sent = calls.sends[1]
check("a clean miss sends exactly one command", #calls.sends, 1)
check("... with FOUR arguments (the player-aware overload)", sent and sent.n, 4)
check("... from this player", sent and sent.args[1], mp)
check("... on the miss module", sent and sent.args[2], RadArchery.MissCommandModule)
check("... naming the miss command", sent and sent.args[3], RadArchery.MissCommandName)
check("... carrying no coordinates", sent and isEmpty(sent.args[4]), true)
check("... and never lands one itself", calls.miss, 0)
onUpdate(mp)
check("a second update sends nothing more", #calls.sends, 1)
resetCalls()
onSwing(mp, mp:getPrimaryHandItem())
onZombieHit(ZOMBIE, mp, TORSO_UPPER, mp:getPrimaryHandItem())
onUpdate(mp)
check("a zombie that took the arrow sends nothing", #calls.sends, 0)
resetCalls()
shoot(archer{ weapon = bow(HUNTING), hitCount = 1 })
check("a whiff sends exactly one miss command",
    #calls.sends == 1 and calls.sends[1].args[3], RadArchery.MissCommandName)
resetCalls()
targetSquare = { getX = function() return 5 end, getY = function() return 6 end,
                 getZ = function() return 0 end }
shoot(archer{ weapon = bow(HUNTING) })
check("a target on the line sends the TARGET command only",
    #calls.sends == 1 and calls.sends[1].args[3], RadArchery.TargetCommandName)
targetSquare = nil
asSinglePlayer()

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
