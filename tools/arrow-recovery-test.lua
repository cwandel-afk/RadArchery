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

-- The 7 vanilla locations vanilla's AttachedLocations.lua registers; the rest come from the stub
-- registrar's group below. `zombieMissing` drops one on purpose for the guard cases.
local VANILLA_REGISTERED = {
    ["Knife Stomach"] = true, ["Stomach"] = true, ["Belt Left"] = true, ["Belt Right"] = true,
    ["Wrench Right"] = true, ["Knife Left Leg"] = true, ["Knife Right Leg"] = true,
}
local zombieMissing = {}
local humanGroup
local function locationRegistered(location)
    if zombieMissing[location] then return false end
    return VANILLA_REGISTERED[location] == true
        or (humanGroup ~= nil and humanGroup.locations[location] ~= nil)
end

-- Models attachedItems as a plain table keyed by location, plus the ground-drop fallback.
-- getAttachedItem/setAttachedItem mirror IsoGameCharacter's real semantics: one slot per
-- location, last write wins, no capacity check -- and BOTH throw on a location the "Human"
-- group does not know (AttachedItems.java:40,65 -> AttachedLocationGroup.checkValid).
-- `reaction` is getHitReaction()'s value, or a function to use as the method itself; nil leaves
-- the method absent, which the listener must survive.
local function zombie(reaction)
    local z = { attached = {}, ground = {} }
    z.getAttachedItem = function(_, location)
        if not locationRegistered(location) then error("no such location " .. location) end
        return z.attached[location]
    end
    z.setAttachedItem = function(_, location, item)
        if not locationRegistered(location) then error("no such location " .. location) end
        z.attached[location] = item
    end
    if type(reaction) == "function" then
        z.getHitReaction = reaction
    elseif reaction ~= nil then
        z.getHitReaction = function() return reaction end
    end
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
    OnGameBoot        = fakeEvent("OnGameBoot"),
    OnGameStart       = fakeEvent("OnGameStart"),
    OnHitZombie       = fakeEvent("OnHitZombie"),
    OnEquipPrimary    = fakeEvent("OnEquipPrimary"),
    OnEquipSecondary  = fakeEvent("OnEquipSecondary"),
    OnPlayerUpdate    = fakeEvent("OnPlayerUpdate"),
}

-- ---------------------------------------------------------------------------------------
-- Registrar stubs (RadArcheryLodgeAnchors.lua). Two engine facts are reproduced on purpose:
--   * ModelScript.addAttachment APPENDS on every call (ModelScript.java:195-198), so a second
--     registrar run that re-adds instead of updating in place duplicates the list entry.
--   * Vector3f stores FLOATS, read back through x()/y()/z() -- Kahlua indexes Java methods, not
--     fields (vanilla AttachmentEditorUI.lua:731-736). A registrar that compares with == or
--     reads .x fails here exactly as it would in game.
-- ---------------------------------------------------------------------------------------
local ffi = require("ffi")
local function f32(v) return tonumber(ffi.new("float", v)) end
local function vec3()
    local v, c = {}, { 0, 0, 0 }
    v.set = function(self, x, y, z) c[1], c[2], c[3] = f32(x), f32(y), f32(z) return self end
    v.x = function() return c[1] end
    v.y = function() return c[2] end
    v.z = function() return c[3] end
    return v
end
ModelAttachment = {
    new = function(name)
        local a = { id = name, offset = vec3(), rotate = vec3() }
        a.setBone   = function(_, bone) a.bone = bone end
        a.getOffset = function() return a.offset end
        a.getRotate = function() return a.rotate end
        return a
    end,
}
local function fakeModelScript()
    local s = { list = {}, byId = {} }
    s.getAttachmentById = function(_, id) return s.byId[id] end
    s.addAttachment = function(_, a)
        table.insert(s.list, a)
        s.byId[a.id] = a
    end
    return s
end
local fakeScripts = { ["Base.MaleBody"] = fakeModelScript(), ["Base.FemaleBody"] = fakeModelScript() }
local missingScripts = {}
function getScriptManager()
    return {
        getModelScript = function(_, name)
            if missingScripts[name] then return nil end
            return fakeScripts[name]
        end,
    }
end
humanGroup = { locations = {} }
humanGroup.getOrCreateLocation = function(_, name)
    local loc = humanGroup.locations[name]
    if not loc then
        loc = {}
        loc.setAttachmentName = function(_, att) loc.attachmentName = att end
        loc.getAttachmentName = function() return loc.attachmentName end
        humanGroup.locations[name] = loc
    end
    return loc
end
humanGroup.getLocation = function(_, name) return humanGroup.locations[name] end
AttachedLocations = {
    getGroup = function(name) if name == "Human" then return humanGroup end return nil end,
}

require "RadArcheryRegistry"
require "RadArcheryLodgeAnchors"

-- Runs the registrar with print captured, and returns its own summary's three counts.
local function runRegistrar()
    local lines, realPrint = {}, print
    print = function(s) lines[#lines + 1] = tostring(s) end
    RadArchery.registerLodgeAnchors()
    print = realPrint
    for _, line in ipairs(lines) do
        local a, e, f = line:match("lodge anchors: (%d+) added, (%d+) already existed, (%d+) failed")
        if a then return tonumber(a), tonumber(e), tonumber(f) end
    end
    return nil
end

print("The registrar:")
check("registerLodgeAnchors is hooked on OnGameBoot",
    registered.OnGameBoot == RadArchery.registerLodgeAnchors, true)
check("... and on OnGameStart", registered.OnGameStart == RadArchery.registerLodgeAnchors, true)
check("not ready before any run", RadArchery.lodgeAnchorsReady, false)
local rAdded, rExisted, rFailed = runRegistrar()
check("first run: added / existed / failed", string.format("%s/%s/%s", rAdded, rExisted, rFailed),
    "48/0/0")
check("... and the anchors are ready", RadArchery.lodgeAnchorsReady, true)
rAdded, rExisted, rFailed = runRegistrar()
check("second run: added / existed / failed", string.format("%s/%s/%s", rAdded, rExisted, rFailed),
    "0/48/0")
check("... still ready", RadArchery.lodgeAnchorsReady, true)
check("Base.MaleBody holds exactly 24 attachments (no duplicates)",
    #fakeScripts["Base.MaleBody"].list, 24)
check("Base.FemaleBody holds exactly 24 attachments (no duplicates)",
    #fakeScripts["Base.FemaleBody"].list, 24)
local boundOk = true
for _, anchor in ipairs(RadArchery.LodgeAnchors) do
    local loc = humanGroup.locations[anchor.location]
    if not (loc and loc:getAttachmentName() == anchor.attachment) then
        boundOk = false
        print("  *** location not bound: " .. anchor.location)
    end
end
check("all 24 locations exist and are bound to their attachment", boundOk, true)
local geomOk = true
for _, bodyName in ipairs({ "Base.MaleBody", "Base.FemaleBody" }) do
    local geometry = RadArchery.LodgeAnchorGeometry[bodyName] or {}
    for _, anchor in ipairs(RadArchery.LodgeAnchors) do
        local row = geometry[anchor.attachment]
        local good = row and type(row.bone) == "string" and type(row.offset) == "table"
            and #row.offset == 3 and type(row.rotate) == "table" and #row.rotate == 3
        if good then
            for i = 1, 3 do
                if type(row.offset[i]) ~= "number" or type(row.rotate[i]) ~= "number" then
                    good = false
                end
            end
        end
        if not good then
            geomOk = false
            print("  *** no geometry row: " .. bodyName .. " " .. anchor.attachment)
        end
    end
end
check("a full geometry row for all 24 attachments on both bodies", geomOk, true)
local maleHead1 = fakeScripts["Base.MaleBody"].byId["zradarrow_head1"]
check("geometry reached the model attachment (bone)", maleHead1 and maleHead1.bone, "Bip01_Head")
missingScripts["Base.FemaleBody"] = true
rAdded, rExisted, rFailed = runRegistrar()
check("a missing Base.FemaleBody counts its 24 anchors failed", rFailed, 24)
check("... and the anchors are NOT ready", RadArchery.lodgeAnchorsReady, false)
missingScripts["Base.FemaleBody"] = nil
runRegistrar()
check("... restored: ready again", RadArchery.lodgeAnchorsReady, true)

require "RadArcheryRecovery"

-- The engine fires OnGameBoot after the scripts parse; the custom anchors are the default path.
registered.OnGameBoot()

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

-- ---------------------------------------------------------------------------------------
-- LODGING BY BODY PART (2026-10-07-arrow-lodging-by-body-part-plan.md). The engine tells the
-- zombie where it was shot by setting a reaction string in processHit (CombatManager.java:
-- 2999-3005, :3412-3455), and that string is readable in OnHitZombie on the recovery host. These
-- are the ENGINE's 17 Shot* names, restated here as engine facts -- not our locations -- so a
-- typo in the registry's map is caught rather than copied.
-- ---------------------------------------------------------------------------------------
print("Reaction mapping (pure):")
local ENGINE_REACTIONS = {
    ShotHeadFwd = "Head", ShotHeadFwd02 = "Head", ShotHeadBwd = "Head",
    ShotChest = "Torso_Upper", ShotChestL = "Torso_Upper", ShotChestR = "Torso_Upper",
    ShotChestStepL = "Torso_Upper", ShotChestStepR = "Torso_Upper",
    ShotBelly = "Torso_Lower", ShotBellyStep = "Torso_Lower", ShotBellyStepBehind = "Torso_Lower",
    ShotShoulderL = "LeftArm", ShotShoulderStepL = "LeftArm",
    ShotShoulderR = "RightArm", ShotShoulderStepR = "RightArm",
    ShotLegL = "LeftLeg", ShotLegR = "RightLeg",
}
local mappingZr = 0
local zombRandBeforeMapping = ZombRand
function ZombRand(n)
    mappingZr = mappingZr + 1
    return zombRandBeforeMapping(n)
end
local engineCount = 0
for reaction, want in pairs(ENGINE_REACTIONS) do
    engineCount = engineCount + 1
    local category, source = RadArchery.lodgeCategory(reaction, "Torso_Lower")
    check(reaction .. " -> " .. want, category .. ":" .. source, want .. ":reaction")
end
check("the engine table restates exactly 17 Shot* strings", engineCount, 17)
local mapCount = 0
for _ in pairs(RadArchery.LodgeReactionCategory) do mapCount = mapCount + 1 end
check("the registry maps exactly those 17, nothing more", mapCount, 17)
-- The contributor's four names do not exist in the engine; they must never be mapped.
for _, phantom in ipairs({ "ShotShoulderStepBehindL", "ShotShoulderStepBehindR",
                           "ShotLegBehindL", "ShotLegBehindR" }) do
    check("phantom " .. phantom .. " is a fallback",
        select(2, RadArchery.lodgeCategory(phantom, "Torso_Upper")), "fallback")
end
local nonShot = { "", "Eating", "OnKnees", "Floor", "GettingUpFront", "HeadLeft", "Uppercut" }
check("a nil reaction is a fallback", select(2, RadArchery.lodgeCategory(nil, "Torso_Upper")),
    "fallback")
for _, name in ipairs(nonShot) do
    check("reaction \"" .. name .. "\" is a fallback",
        select(2, RadArchery.lodgeCategory(name, "Torso_Upper")), "fallback")
end
-- The event's Head is a random roll, so it is coerced to the torso -- it NEVER yields Head.
check("fallback, bodyPart Head -> Torso_Upper", RadArchery.lodgeCategory(nil, "Head"), "Torso_Upper")
check("fallback, bodyPart Torso_Upper -> Torso_Upper",
    RadArchery.lodgeCategory(nil, "Torso_Upper"), "Torso_Upper")
check("fallback, bodyPart Torso_Lower -> Torso_Lower",
    RadArchery.lodgeCategory(nil, "Torso_Lower"), "Torso_Lower")
check("fallback, bodyPart nil -> Torso_Upper", RadArchery.lodgeCategory(nil, nil), "Torso_Upper")
check("fallback, an unmapped reaction with bodyPart Head -> Torso_Upper",
    RadArchery.lodgeCategory("Eating", "Head"), "Torso_Upper")
check("lodgeCategory never called ZombRand", mappingZr, 0)
ZombRand = zombRandBeforeMapping

print("Lodge data shape:")
local anchorByLocation = {}
check("24 anchors", #RadArchery.LodgeAnchors, 24)
local namesOk, bindingOk = true, true
for _, a in ipairs(RadArchery.LodgeAnchors) do
    anchorByLocation[a.location] = a
    if a.location:sub(1, 10) ~= "zRadArrow " or a.attachment:sub(1, 10) ~= "zradarrow_" then
        namesOk = false
        print("  *** bad prefix: " .. tostring(a.attachment) .. " / " .. tostring(a.location))
    end
    -- A name typed on one layer only is THE bug; the two must be the same word.
    if a.attachment ~= a.location:gsub(" ", "_"):lower() then
        bindingOk = false
        print("  *** unbound pair: " .. a.attachment .. " / " .. a.location)
    end
end
check("every location starts \"zRadArrow \", every attachment \"zradarrow_\"", namesOk, true)
check("every attachment is lower(location with the space as _)", bindingOk, true)
local listedOk, inList, customUnion = true, {}, 0
local categoryCount = 0
for category, list in pairs(RadArchery.LodgeLocations) do
    categoryCount = categoryCount + 1
    for _, location in ipairs(list) do
        if not anchorByLocation[location] then
            listedOk = false
            print("  *** " .. category .. " asks for an unknown anchor " .. location)
        end
        if not inList[location] then
            inList[location] = true
            customUnion = customUnion + 1
        end
    end
end
check("seven try-order categories", categoryCount, 7)
check("every try-order name is some anchor's location", listedOk, true)
local orphan = {}
for _, a in ipairs(RadArchery.LodgeAnchors) do
    if not inList[a.location] then orphan[#orphan + 1] = a.location end
end
check("every anchor is in at least one try-order", table.concat(orphan, ", "), "")
check("custom try-order union within 20..24", customUnion >= 20 and customUnion <= 24, true)
local vanillaSeen, vanillaUnion = {}, 0
for _, list in pairs(RadArchery.LodgeVanillaLocations) do
    for _, location in ipairs(list) do
        if not vanillaSeen[location] then
            vanillaSeen[location] = true
            vanillaUnion = vanillaUnion + 1
        end
    end
end
check("vanilla fallback union within 5..8", vanillaUnion >= 5 and vanillaUnion <= 8, true)
print(string.format("      %-58s %d / %d", "union sizes (custom / vanilla)", customUnion, vanillaUnion))

-- The try-orders live in the registry since 2026-10-07, so they are read from the module's own
-- data rather than restated here -- restating them is how a re-audition of the attach locations
-- silently desyncs the test.
local LODGE   = RadArchery.LodgeLocations
local VANILLA = RadArchery.LodgeVanillaLocations
local UPPER   = LODGE.Torso_Upper
local LOWER   = LODGE.Torso_Lower

-- Fires one hit and reports what came into existence:
--   "attached:<location>:<item>"  -- a NEW location key appeared in attachedItems
--   "ground:<item>"               -- the all-occupied fallback
--   "none"                        -- the roll lost, or a guard rejected the hit
local function fire(wielder, weapon, roll, part, occupied, reaction)
    local z = zombie(reaction)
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
check("Head bodyPart with no reaction lodges in the TORSO, never the head",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, HEAD),
    "attached:" .. tostring(UPPER[1]) .. ":" .. HUNTING)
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
-- union of the try-orders -- the one part of "a handful of arrows before they hit the ground"
-- that can be checked without a zombie. Rendering at each anchor cannot be, and is not.
-- The band was 10..15 until the 2026-09-20 audition dropped the back, shoulder and jaw mounts
-- for looking strapped-on rather than shot in, then 5..8 for those 7 vanilla anchors. On
-- 2026-10-07 the 24 mod-owned anchors (head, arms, legs, torso) widened it to 20..24 -- a band,
-- not an exact number, so a re-audition can drop a mount without editing this. The 7 vanilla
-- anchors stay as the guarded fallback and keep their own 5..8 band.
-- ---------------------------------------------------------------------------------------
print("The simultaneous-arrow cap:")
local function unionOf(lists)
    local seenNames, size = {}, 0
    for _, list in pairs(lists) do
        for _, location in ipairs(list) do
            if not seenNames[location] then
                seenNames[location] = true
                size = size + 1
            end
        end
    end
    return seenNames, size
end
local function band(label, size, low, high)
    if size < low or size > high then
        print(string.format("  *** %-58s got %d, want %d..%d", label, size, low, high))
        failures = failures + 1
    else
        print(string.format("      %-58s %d", label, size))
    end
end
local seen, unionSize = unionOf(LODGE)
band("union of the seven custom try-orders", unionSize, 20, 24)
local _, vanillaUnionSize = unionOf(VANILLA)
band("union of the vanilla fallback try-orders", vanillaUnionSize, 5, 8)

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
-- THE CROSSBOW (2026-10-18-crossbow-plan.md). Not a bow: it joins recovery through
-- RadArchery.Launchers, and its bolts are a PARALLEL table. A hit must lodge a BOLT, and a lost
-- roll the Broken BOLT, down the identical path and into the identical slot as an arrow.
-- ---------------------------------------------------------------------------------------
local CROSSBOW_TYPE = next(RadArchery.Crossbows)
local function crossbow(boltItem)
    return {
        getType    = function() return CROSSBOW_TYPE end,
        getModData = function() return { RadArchery_loadedArrow = boltItem } end,
    }
end
local BOLT        = RadArchery.CrossbowBolts.fletched.item
local BOLT_BROKEN = RadArchery.CrossbowBolts.fletched.broken

print("Crossbow -- a zombie hit, in all three deployments:")
asSinglePlayer()
check("SP: winning roll lodges the Fletched BOLT",
    fire(player{ localPlayer = true }, crossbow(BOLT), 0), FIRST .. BOLT)
check("SP: losing roll lodges the BROKEN bolt in the same slot",
    fire(player{ localPlayer = true }, crossbow(BOLT), 99), FIRST .. BOLT_BROKEN)
check("SP: an unresolved crossbow lodges a BOLT, never an arrow",
    fire(player{ localPlayer = true }, crossbow(nil), 0), FIRST .. BOLT)
check("SP: a shove with a crossbow recovers nothing",
    fire(player{ localPlayer = true, shove = true }, crossbow(BOLT), 0), "none")
check("SP: regression -- an arrow-nocked BOW is unchanged",
    fire(player{ localPlayer = true }, bow(HUNTING), 0), FIRST .. HUNTING)
asMpServer()
check("MP server: winning roll lodges the BOLT",
    fire(player{ localPlayer = false }, crossbow(BOLT), 0), FIRST .. BOLT)
check("MP server: losing roll lodges the BROKEN bolt",
    fire(player{ localPlayer = false }, crossbow(BOLT), 99), FIRST .. BOLT_BROKEN)
check("MP server: a shove recovers nothing",
    fire(player{ localPlayer = false, shove = true }, crossbow(BOLT), 0), "none")
fire(player{ localPlayer = false }, crossbow(BOLT), 0)
check("MP server: the bolt's attach is broadcast exactly once", #sentAttach, 1)
asMpClient()
check("MP client: a crossbow hit defers to the server",
    fire(player{ localPlayer = true }, crossbow(BOLT), 0), "none")
check("MP client: and broadcasts nothing", #sentAttach, 0)
asSinglePlayer()

-- ---------------------------------------------------------------------------------------
-- THE SLINGSHOT (2026-10-22-slingshot-plan.md). It joins recovery through Launchers, and its
-- marble is groundOnly: kept or lost on ONE roll, then dropped at the feet -- never attached.
-- ---------------------------------------------------------------------------------------
local SLING_TYPE = next(RadArchery.Slingshots)
local MARBLE = RadArchery.SlingshotAmmo.marble.item
local function slingshot(ammoItem)
    return {
        getType    = function() return SLING_TYPE end,
        getModData = function() return { RadArchery_loadedArrow = ammoItem } end,
    }
end
local slingZr = 0
local zombRandBeforeSling = ZombRand
function ZombRand(n)
    slingZr = slingZr + 1
    return zombRandBeforeSling(n)
end
local function slingFire(wielder, weapon, roll)
    slingZr = 0
    return fire(wielder, weapon, roll)
end
local function groundContract(label)
    local g = lastGround
    check(label .. ": the drop passes the INSTANCE (a table), never a string",
        g ~= nil and type(g.item) == "table" and g.item.itemKey, MARBLE)
    check(label .. ": x offset in [0, 1]", g ~= nil and g.x >= 0.0 and g.x <= 1.0, true)
    check(label .. ": y offset in [0, 1]", g ~= nil and g.y >= 0.0 and g.y <= 1.0, true)
    check(label .. ": z is 0.0", g ~= nil and g.z, 0.0)
end

print("Slingshot -- a zombie hit drops the marble on the ground, in all three deployments:")
for _, dep in ipairs({ { "SP", asSinglePlayer, true }, { "MP server", asMpServer, false } }) do
    local name, set, localFlag = dep[1], dep[2], dep[3]
    set()
    check(name .. ": a kept roll drops the marble, attaches nothing",
        slingFire(player{ localPlayer = localFlag }, slingshot(MARBLE), 0), "ground:" .. MARBLE)
    groundContract(name)
    check(name .. ": ... and broadcasts no attach", #sentAttach, 0)
    check(name .. ": a kept hit is ONE roll plus the two offsets", slingZr, 3)
    check(name .. ": roll 79 still keeps it",
        slingFire(player{ localPlayer = localFlag }, slingshot(MARBLE), 79), "ground:" .. MARBLE)
    check(name .. ": roll 80 loses it -- nothing attached, nothing dropped",
        slingFire(player{ localPlayer = localFlag }, slingshot(MARBLE), 80), "none")
    check(name .. ": ... and nothing reached the ground call", lastGround, nil)
    check(name .. ": a lost hit consumes exactly one ZombRand", slingZr, 1)
    check(name .. ": roll 99 loses it",
        slingFire(player{ localPlayer = localFlag }, slingshot(MARBLE), 99), "none")
    check(name .. ": an unresolved slingshot still drops a MARBLE",
        slingFire(player{ localPlayer = localFlag }, slingshot(nil), 0), "ground:" .. MARBLE)
    check(name .. ": a shove with a slingshot recovers nothing",
        slingFire(player{ localPlayer = localFlag, shove = true }, slingshot(MARBLE), 0), "none")
    check(name .. ": regression -- a bow's fletched arrow still lodges",
        slingFire(player{ localPlayer = localFlag }, bow(RadArchery.BowArrows.fletched.item), 0),
        FIRST .. RadArchery.BowArrows.fletched.item)
end
asMpClient()
check("MP client: a slingshot hit defers to the server",
    slingFire(player{ localPlayer = true }, slingshot(MARBLE), 0), "none")
check("MP client: ... nothing dropped", lastGround, nil)
check("MP client: ... and no roll consumed", slingZr, 0)
asSinglePlayer()

-- The BEARING and the ROCK (2026-10-26-slingshot-ammo-tiers-plan.md): the same handler, each
-- row's OWN chance on the one roll -- 90 and 60, literals on purpose. No handler names either.
local TIER = {
    { key = "bearing", item = RadArchery.SlingshotAmmo.bearing.item, chance = 90 },
    { key = "rock", item = RadArchery.SlingshotAmmo.rock.item, chance = 60 },
}
print("Slingshot -- a zombie hit drops a bearing or a rock by its own chance:")
for _, dep in ipairs({ { "SP", asSinglePlayer, true }, { "MP server", asMpServer, false } }) do
    local name, set, localFlag = dep[1], dep[2], dep[3]
    set()
    for _, r in ipairs(TIER) do
        local tag = name .. " " .. r.key
        check(tag .. ": roll 0 drops it, attaches nothing",
            slingFire(player{ localPlayer = localFlag }, slingshot(r.item), 0), "ground:" .. r.item)
        local g = lastGround
        check(tag .. ": the drop passes the INSTANCE (a table), never a string",
            g ~= nil and type(g.item) == "table" and g.item.itemKey, r.item)
        check(tag .. ": x offset in [0, 1]", g ~= nil and g.x >= 0.0 and g.x <= 1.0, true)
        check(tag .. ": y offset in [0, 1]", g ~= nil and g.y >= 0.0 and g.y <= 1.0, true)
        check(tag .. ": z is 0.0", g ~= nil and g.z, 0.0)
        check(tag .. ": ... and broadcasts no attach", #sentAttach, 0)
        check(tag .. ": a kept hit is ONE roll plus the two offsets", slingZr, 3)
        check(tag .. ": roll " .. (r.chance - 1) .. " still keeps it",
            slingFire(player{ localPlayer = localFlag }, slingshot(r.item), r.chance - 1),
            "ground:" .. r.item)
        check(tag .. ": roll " .. r.chance .. " loses it",
            slingFire(player{ localPlayer = localFlag }, slingshot(r.item), r.chance), "none")
        check(tag .. ": ... and nothing reached the ground call", lastGround, nil)
        check(tag .. ": a lost hit consumes exactly one ZombRand", slingZr, 1)
        check(tag .. ": roll 99 loses it",
            slingFire(player{ localPlayer = localFlag }, slingshot(r.item), 99), "none")
        check(tag .. ": a shove recovers nothing",
            slingFire(player{ localPlayer = localFlag, shove = true }, slingshot(r.item), 0), "none")
    end
    check(name .. ": an unresolved slingshot still drops a MARBLE, not a new round",
        slingFire(player{ localPlayer = localFlag }, slingshot(nil), 0), "ground:" .. MARBLE)
end
asMpClient()
for _, r in ipairs(TIER) do
    check("MP client: a " .. r.key .. " hit defers to the server",
        slingFire(player{ localPlayer = true }, slingshot(r.item), 0), "none")
    check("MP client: ... nothing dropped", lastGround, nil)
    check("MP client: ... and no roll consumed", slingZr, 0)
end
asSinglePlayer()
ZombRand = zombRandBeforeSling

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
-- LODGING BY HIT REACTION (2026-10-07-arrow-lodging-by-body-part-plan.md). processHit sets the
-- zombie's reaction before Hit fires OnHitZombie -- in SP directly, on a server from the
-- PlayerHitZombie packet (network/fields/hit/Character.java:84) -- so the listener reads THIS
-- shot's reaction and lodges at that part's first free anchor. The client never attaches.
-- ---------------------------------------------------------------------------------------
local function at(location, item) return "attached:" .. tostring(location) .. ":" .. item end
local REACTION_CASES = {
    { "ShotHeadFwd",       LODGE.Head[1] },
    { "ShotChestL",        LODGE.Torso_Upper[1] },
    { "ShotBellyStep",     LODGE.Torso_Lower[1] },
    { "ShotShoulderL",     LODGE.LeftArm[1] },
    { "ShotShoulderStepR", LODGE.RightArm[1] },
    { "ShotLegL",          LODGE.LeftLeg[1] },
    { "ShotLegR",          LODGE.RightLeg[1] },
}
print("Lodging by hit reaction (single player):")
asSinglePlayer()
for _, case in ipairs(REACTION_CASES) do
    check(case[1] .. " lodges at " .. tostring(case[2]),
        fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, nil, case[1]),
        at(case[2], HUNTING))
end
check("a LOST roll with ShotHeadFwd lodges the BROKEN arrow at the same head slot",
    fire(player{ localPlayer = true }, bow(HUNTING), 99, TORSO_UPPER, nil, "ShotHeadFwd"),
    at(LODGE.Head[1], HUNTING_BROKEN))
check("first head slot occupied -> the second",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, { LODGE.Head[1] },
        "ShotHeadFwd"),
    at(LODGE.Head[2], HUNTING))
check("all four head slots occupied -> the ground, never another part",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, LODGE.Head, "ShotHeadFwd"),
    "ground:" .. HUNTING)
for _, limb in ipairs({ { "ShotShoulderL", "LeftArm" }, { "ShotShoulderR", "RightArm" },
                        { "ShotLegL", "LeftLeg" }, { "ShotLegR", "RightLeg" } }) do
    check(limb[2] .. ": slot 1 taken -> slot 2 (fixed order)",
        fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, { LODGE[limb[2]][1] },
            limb[1]),
        at(LODGE[limb[2]][2], HUNTING))
end
check("Head bodyPart with reaction \"\" -> the torso",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, HEAD, nil, ""), at(UPPER[1], HUNTING))
check("Head bodyPart with reaction \"Eating\" -> the torso",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, HEAD, nil, "Eating"), at(UPPER[1], HUNTING))
for _, phantom in ipairs({ "ShotShoulderStepBehindL", "ShotShoulderStepBehindR",
                           "ShotLegBehindL", "ShotLegBehindR" }) do
    check("never-emitted " .. phantom .. " -> the torso",
        fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, nil, phantom),
        at(UPPER[1], HUNTING))
end
check("single player never broadcasts, even after a reaction attach", #sentAttach, 0)

print("Lodging by hit reaction (MP server, reaction from the packet):")
asMpServer()
for _, case in ipairs(REACTION_CASES) do
    local got = fire(player{ localPlayer = false }, bow(HUNTING), 0, TORSO_UPPER, nil, case[1])
    check(case[1] .. " lodges at " .. tostring(case[2]), got, at(case[2], HUNTING))
    check("... broadcast once, naming that location",
        #sentAttach == 1 and sentAttach[1].location, case[2])
end
check("a LOST roll with ShotHeadFwd lodges the BROKEN arrow at the same head slot",
    fire(player{ localPlayer = false }, bow(HUNTING), 99, TORSO_UPPER, nil, "ShotHeadFwd"),
    at(LODGE.Head[1], HUNTING_BROKEN))

print("Lodging by hit reaction (MP client attaches nothing):")
asMpClient()
for _, case in ipairs(REACTION_CASES) do
    check(case[1] .. " -> nothing",
        fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, nil, case[1]), "none")
end
check("MP client broadcast nothing", #sentAttach, 0)

-- ---------------------------------------------------------------------------------------
-- GUARDS. A throw inside lodgeArrow aborts recovery outright -- Event.trigger catches it at the
-- boundary and the arrow is neither attached nor dropped. So the reaction read and every
-- custom-location get/set are pcall'd, and any failure hands the hit to the 7 vanilla anchors.
-- ---------------------------------------------------------------------------------------
print("Guards:")
asSinglePlayer()
local ok, got = pcall(fire, player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, nil,
    function() error("getHitReaction exploded") end)
check("a THROWING getHitReaction escapes nothing", ok, true)
check("... and lodges in the torso fallback", got, at(UPPER[1], HUNTING))

RadArchery.lodgeAnchorsReady = false
local vanillaOk = true
for _, case in ipairs(REACTION_CASES) do
    ok, got = pcall(fire, player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, nil, case[1])
    if not ok or got ~= at(VANILLA.Torso_Upper[1], HUNTING) then
        vanillaOk = false
        print("  *** not ready, " .. case[1] .. ": " .. tostring(got))
    end
end
check("anchors not ready: every part lodges on the VANILLA list, nothing throws", vanillaOk, true)
check("... Torso_Lower takes the vanilla Torso_Lower order",
    fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_LOWER, nil, "ShotHeadFwd"),
    at(VANILLA.Torso_Lower[1], HUNTING))
runRegistrar()
check("... a registrar run makes them ready again", RadArchery.lodgeAnchorsReady, true)

local warnLines, realPrint = {}, print
local function capturePrint() print = function(line) warnLines[#warnLines + 1] = tostring(line) end end
zombieMissing[LODGE.Head[1]] = true
capturePrint()
ok, got = pcall(fire, player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, nil,
    "ShotHeadFwd")
print = realPrint
check("a custom location NOT registered on the zombie escapes nothing", ok, true)
check("... the hit still attaches, on the vanilla list", got, at(VANILLA.Torso_Upper[1], HUNTING))
check("... and the anchors are flagged not ready", RadArchery.lodgeAnchorsReady, false)
capturePrint()
for _ = 1, 3 do
    RadArchery.lodgeAnchorsReady = true
    fire(player{ localPlayer = true }, bow(HUNTING), 0, TORSO_UPPER, nil, "ShotHeadFwd")
end
print = realPrint
local warnCount = 0
for _, line in ipairs(warnLines) do
    if line:find("custom anchor failed", 1, true) then warnCount = warnCount + 1 end
end
check("the fallback warning printed ONCE across four failures", warnCount, 1)
zombieMissing[LODGE.Head[1]] = nil
runRegistrar()
check("... restored: ready again", RadArchery.lodgeAnchorsReady, true)

-- ---------------------------------------------------------------------------------------
-- THE BINDING LAYER. AttachedLocation and ModelAttachment are two separate registries, and
-- AttachedLocationGroup.checkValid THROWS on a location the group does not know
-- (AttachedLocationGroup.java:64-76). So every name a try-order asks for must be a bound
-- location AND its bound attachment must exist on BOTH body scripts -- else the server throws
-- every time that part comes up, and a client fails to render the corpse.
-- ---------------------------------------------------------------------------------------
print("Every anchor asked for is one the registrar binds, and vice versa:")
local unbound, unused = {}, {}
for name in pairs(seen) do
    local loc = humanGroup.locations[name]
    local att = loc and loc:getAttachmentName()
    if not (att and fakeScripts["Base.MaleBody"].byId[att]
            and fakeScripts["Base.FemaleBody"].byId[att]) then
        unbound[#unbound + 1] = name
    end
end
for _, anchor in ipairs(RadArchery.LodgeAnchors) do
    if not seen[anchor.location] then unused[#unused + 1] = anchor.location end
end
table.sort(unbound)
table.sort(unused)
check("no try-order names a location not bound to an attachment on both bodies",
    table.concat(unbound, ", "), "")
check("no registered anchor is unreachable from every try-order", table.concat(unused, ", "), "")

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

print("Crossbow -- a missed bolt lands, through launcherRange:")
check("effectiveBowRange has no crossbow row (why launcherRange exists)",
    RadArchery.effectiveBowRange(CROSSBOW_TYPE, 0, 1.0), nil)
check("launcherRange gives the crossbow its own range",
    RadArchery.launcherRange(CROSSBOW_TYPE, 0, 1.0), RadArchery.CrossbowRange[CROSSBOW_TYPE])
check("launcherRange still folds a bow exactly as effectiveBowRange",
    RadArchery.launcherRange(bowType, 3, 1.1), RadArchery.effectiveBowRange(bowType, 3, 1.1))
check("launcherRange of an unknown type is nil", RadArchery.launcherRange("NotALauncher", 0, 1.0), nil)
resetWorld()
bandRoll, breakRoll = 1000, RadArchery.MissBreakChanceDefault
result, drop, count = land(archer(), crossbow(BOLT))
check("an open line lands exactly one bolt (the range is not nil)", count, 1)
check("... the whole BOLT on a roll at the break chance", drop and drop.item.itemKey, BOLT)
local xbSteps = math.ceil(RadArchery.launcherRange(CROSSBOW_TYPE, 0, 1.0)
    * RadArchery.MissStepsPerTile)
check("... out at the crossbow's own range, not a bow's",
    drop and drop.square:getX(), stepX(100.5, xbSteps))
resetWorld()
breakRoll = 0
result, drop = land(archer(), crossbow(BOLT))
check("a roll below MissedArrowBreakChance lands the BROKEN bolt",
    drop and drop.item.itemKey, BOLT_BROKEN)
check("... reported as broken", result, "landed:broken")
resetWorld()
asMpClient()
ok = pcall(RadArchery.landMissedArrow, archer(), crossbow(BOLT))
check("MP client: the mutator still refuses for a crossbow", ok, false)
check("... and placed nothing", #world.placed, 0)
asSinglePlayer()
breakRoll = 99

-- The marble's miss: its OWN fixed chance on ZombRand(100), never MissedArrowBreakChance.
print("Slingshot -- a missed marble lands by its own 80%, whatever the arrow break slider:")
for _, sliderValue in ipairs({ 0, 100 }) do
    SandboxVars = { RadArchery = { MissedArrowBreakChance = sliderValue } }
    local tag = "slider " .. sliderValue
    resetWorld()
    bandRoll, breakRoll = 1000, 0
    result, drop, count = land(archer(), slingshot(MARBLE))
    check(tag .. ": roll 0 lands the WHOLE marble", result .. ":" .. count, "landed:whole:1")
    check(tag .. ": ... the INSTANCE, never a string",
        drop and type(drop.item) == "table" and drop.item.itemKey, MARBLE)
    check(tag .. ": ... x sub-tile [0.01, 0.99]", drop and drop.x >= 0.01 and drop.x <= 0.99, true)
    check(tag .. ": ... y sub-tile [0.01, 0.99]", drop and drop.y >= 0.01 and drop.y <= 0.99, true)
    check(tag .. ": ... z is 0.0", drop and drop.z, 0.0)
    resetWorld()
    breakRoll = 79
    result, _, count = land(archer(), slingshot(MARBLE))
    check(tag .. ": roll 79 still lands it", result .. ":" .. count, "landed:whole:1")
    resetWorld()
    breakRoll = 80
    result, _, count = land(archer(), slingshot(MARBLE))
    check(tag .. ": roll 80 loses it, nothing placed", result .. ":" .. count, "lost:0")
end
-- Control: the SAME two slider values DO move an arrow, so the marble's stillness is real.
SandboxVars = { RadArchery = { MissedArrowBreakChance = 0 } }
resetWorld()
breakRoll = 0
result = land(archer())
check("control: slider 0, roll 0 -> the arrow lands whole", result, "landed:whole")
SandboxVars = { RadArchery = { MissedArrowBreakChance = 100 } }
resetWorld()
result = land(archer())
check("control: slider 100, roll 0 -> the arrow lands broken", result, "landed:broken")
SandboxVars = nil
resetWorld()
asMpClient()
ok = pcall(RadArchery.landMissedArrow, archer(), slingshot(MARBLE))
check("MP client: the mutator refuses for a slingshot", ok, false)
check("... and placed nothing", #world.placed, 0)
asSinglePlayer()
breakRoll = 99

-- The bearing's and the rock's misses: each row's own chance, never MissedArrowBreakChance.
print("Slingshot -- a missed bearing or rock lands by its own chance, whatever the slider:")
for _, dep in ipairs({ { "SP", asSinglePlayer }, { "MP server", asMpServer } }) do
    dep[2]()
    for _, sliderValue in ipairs({ 0, 100 }) do
        SandboxVars = { RadArchery = { MissedArrowBreakChance = sliderValue } }
        for _, r in ipairs(TIER) do
            local tag = dep[1] .. " slider " .. sliderValue .. " " .. r.key
            resetWorld()
            bandRoll, breakRoll = 1000, r.chance - 1
            result, drop, count = land(archer(), slingshot(r.item))
            check(tag .. ": roll " .. (r.chance - 1) .. " lands it WHOLE",
                result .. ":" .. count, "landed:whole:1")
            check(tag .. ": ... the INSTANCE, never a string",
                drop and type(drop.item) == "table" and drop.item.itemKey, r.item)
            check(tag .. ": ... x sub-tile [0.01, 0.99]",
                drop and drop.x >= 0.01 and drop.x <= 0.99, true)
            check(tag .. ": ... y sub-tile [0.01, 0.99]",
                drop and drop.y >= 0.01 and drop.y <= 0.99, true)
            check(tag .. ": ... z is 0.0", drop and drop.z, 0.0)
            resetWorld()
            breakRoll = r.chance
            result, _, count = land(archer(), slingshot(r.item))
            check(tag .. ": roll " .. r.chance .. " loses it, nothing placed",
                result .. ":" .. count, "lost:0")
        end
    end
end
SandboxVars = nil
asSinglePlayer()
resetWorld()
asMpClient()
for _, r in ipairs(TIER) do
    ok = pcall(RadArchery.landMissedArrow, archer(), slingshot(r.item))
    check("MP client: the mutator refuses a " .. r.key, ok, false)
    check("... and placed nothing", #world.placed, 0)
end
asSinglePlayer()
breakRoll = 99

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
-- FIRECRACKER ARROW (2026-10-06-firecracker-arrow-plan.md). The engine glue: each deployment
-- must build the trap the way vanilla does on that host. A bare triggerExplosion on an unplaced
-- trap is SILENT on a dedicated server, and place() is not what SP's thrown firecracker does --
-- so the SHAPE is asserted per deployment, plus the one spend and the dud.
-- ---------------------------------------------------------------------------------------
ItemTag = { LIGHTER = { "base:lighter" } }
local fc = { newCalls = {}, traps = {}, order = {}, nilInstance = false }
local realInstanceItem = instanceItem
function instanceItem(key)
    if key == RadArchery.FirecrackerItem then
        table.insert(fc.order, "instance")
        if fc.nilInstance then return nil end
    end
    return realInstanceItem(key)
end
IsoTrap = {
    new = function(...)
        local t = { placed = 0, triggered = 0 }
        t.place = function() t.placed = t.placed + 1 end
        -- A firecracker: instant, not reusable, no duration (IsoTrap.shouldPlaceInWorldAfterThrowing).
        t.shouldPlaceInWorldAfterThrowing = function() return false end
        t.isInstantExplosion = function() return true end
        t.triggerExplosion = function(_, ...)
            if select("#", ...) > 0 then error("triggerExplosion(boolean) is the deprecated no-op") end
            t.triggered = t.triggered + 1
        end
        table.insert(fc.newCalls, { n = select("#", ...), args = { ... } })
        table.insert(fc.traps, t)
        table.insert(fc.order, "new")
        return t
    end,
}

local function fcItem(fullType, lighterTag, uses)
    local it = { used = 0, uses = uses }
    it.getFullType = function() return fullType end
    it.hasTag = function(_, tag)
        if tag ~= ItemTag.LIGHTER then error("hasTag must be passed ItemTag.LIGHTER") end
        return lighterTag == true
    end
    it.getCurrentUses = function() return it.uses end
    it.UseAndSync = function()
        it.used, it.uses = it.used + 1, it.uses - 1
        table.insert(fc.order, "use")
    end
    return it
end
-- A list entry with .nested is a bag; getFirstEvalRecurse searches into it, as the engine does.
local function fcInventory(items)
    local function walk(list, fn)
        for _, it in ipairs(list) do
            if it.nested then
                local found = walk(it.nested, fn)
                if found then return found end
            elseif fn(it) then
                return it
            end
        end
        return nil
    end
    return { getFirstEvalRecurse = function(_, fn) return walk(items, fn) end }
end
local FC_CELL = {}
local function fcSquare()
    local sq = { added = 0 }
    sq.getX = function() return 7 end
    sq.getY = function() return 8 end
    sq.getZ = function() return 0 end
    sq.getCell = function() return FC_CELL end
    sq.AddTileObject = function(_, ...)
        if select("#", ...) ~= 1 then error("AddTileObject: the one-argument form only") end
        sq.added = sq.added + 1
    end
    return sq
end
local function fcShooter(items, opts)
    opts = opts or {}
    return {
        getInventory  = function() return fcInventory(items) end,
        isLocalPlayer = function() return opts.localPlayer ~= false end,
        isDoShove     = function() return opts.shove == true end,
    }
end
local function fcReset()
    fc.newCalls, fc.traps, fc.order, fc.nilInstance = {}, {}, {}, false
end

require "RadArcheryFirecracker"

print("Firecracker: single player builds IsoMolotovCocktail.Explode's shape:")
asSinglePlayer()
fcReset()
local lighter = fcItem("Base.Lighter", true, 5)
local fcPlayer, fcSq = fcShooter({ lighter }), fcSquare()
check("returns detonated", RadArchery.detonateFirecracker(fcPlayer, fcSq), "detonated")
local nc = fc.newCalls[1]
check("IsoTrap.new called exactly once", #fc.newCalls, 1)
check("... with FOUR arguments", nc and nc.n, 4)
check("... the player first", nc and nc.args[1], fcPlayer)
check("... then the vanilla firecracker", nc and nc.args[2] and nc.args[2].itemKey, RadArchery.FirecrackerItem)
check("... then the square's cell", nc and nc.args[3], FC_CELL)
check("... then the square", nc and nc.args[4], fcSq)
check("place() is NOT called in SP", fc.traps[1] and fc.traps[1].placed, 0)
check("a firecracker is never AddTileObject'd in SP", fcSq.added, 0)
check("triggerExplosion() called once", fc.traps[1] and fc.traps[1].triggered, 1)
check("the lighter spent exactly one use", lighter.used, 1)

print("Firecracker: the MP server builds ISPlaceTrap's shape (place()):")
asMpServer()
fcReset()
lighter = fcItem("Base.Lighter", true, 5)
fcSq = fcSquare()
check("returns detonated", RadArchery.detonateFirecracker(fcShooter({ lighter }), fcSq), "detonated")
check("place() called exactly once", fc.traps[1] and fc.traps[1].placed, 1)
check("triggerExplosion is left to the engine's place()", fc.traps[1] and fc.traps[1].triggered, 0)
check("we never AddTileObject on the server ourselves", fcSq.added, 0)
check("the lighter spent exactly one use", lighter.used, 1)

print("Firecracker: an MP client refuses:")
asMpClient()
fcReset()
lighter = fcItem("Base.Lighter", true, 5)
check("isClient() true raises",
    pcall(RadArchery.detonateFirecracker, fcShooter({ lighter }), fcSquare()), false)
check("... nothing constructed", #fc.newCalls, 0)
check("... nothing spent", lighter.used, 0)
asSinglePlayer()

print("Firecracker: no igniter is a dud:")
fcReset()
local spent = fcItem("Base.Lighter", true, 0)
local candle = fcItem("Base.CandleLit", false, 9)
check("returns dud", RadArchery.detonateFirecracker(fcShooter({ spent, candle }), fcSquare()), "dud")
check("... IsoTrap.new never called", #fc.newCalls, 0)
check("... nothing spent", spent.used + candle.used, 0)
check("... no firecracker instanced", #fc.order, 0)
check("nil player -> no target", RadArchery.detonateFirecracker(nil, fcSquare()), "no target")
check("nil square -> no target", RadArchery.detonateFirecracker(fcShooter({ lighter }), nil), "no target")

print("Firecracker: which items light it:")
local matchbox = fcItem("Base.Matchbox", false, 3)
check("a 0-use lighter is skipped for a matchbox with 3",
    RadArchery.findIgniter(fcInventory({ spent, matchbox })), matchbox)
local matches = fcItem("Base.Matches", false, 2)
check("Base.Matches (untagged) is accepted", RadArchery.findIgniter(fcInventory({ matches })), matches)
check("a startfire-only item (a candle) is not an igniter",
    RadArchery.findIgniter(fcInventory({ candle })), nil)
local bagLighter = fcItem("Base.LighterDisposable", true, 1)
check("a lighter in a nested bag is found",
    RadArchery.findIgniter(fcInventory({ candle, { nested = { { nested = { bagLighter } } } } })),
    bagLighter)
check("hasIgniter(nil) is false", RadArchery.hasIgniter(nil), false)
check("hasIgniter with matches is true", RadArchery.hasIgniter(fcShooter({ matches })), true)
check("hasIgniter with only a candle is false", RadArchery.hasIgniter(fcShooter({ candle })), false)

print("Firecracker: the firecracker is instanced BEFORE the spend:")
fcReset()
lighter = fcItem("Base.Lighter", true, 5)
RadArchery.detonateFirecracker(fcShooter({ lighter }), fcSquare())
check("order is instance, use, new", table.concat(fc.order, ","), "instance,use,new")
fcReset()
fc.nilInstance = true
check("a nil instance -> no item",
    RadArchery.detonateFirecracker(fcShooter({ lighter }), fcSquare()), "no item")
check("... and spent nothing more (still the one use above)", lighter.used, 1)
check("... and built no trap", #fc.newCalls, 0)
fcReset()

-- ---------------------------------------------------------------------------------------
-- SHOTGUN PRIMER glue (2026-10-25-shotgun-primers-plan.md). The same trap shape per deployment
-- as the firecracker (placeAndTrigger is shared), but no igniter and nothing spent: the primer
-- player's getInventory errors, so a single look in the inventory fails the test.
-- ---------------------------------------------------------------------------------------
local instanceBeforePrimer = instanceItem
function instanceItem(key)
    if key == RadArchery.PrimerBangItem then
        table.insert(fc.order, "instance")
        if fc.nilInstance then return nil end
    end
    return instanceBeforePrimer(key)
end
local function primerPlayer()
    return { getInventory = function() error("bangPrimer must never look in the inventory") end }
end

print("Primer: single player builds IsoMolotovCocktail.Explode's shape:")
asSinglePlayer()
fcReset()
local pPlayer, pSq = primerPlayer(), fcSquare()
check("returns banged", RadArchery.bangPrimer(pPlayer, pSq), "banged")
nc = fc.newCalls[1]
check("IsoTrap.new called exactly once", #fc.newCalls, 1)
check("... with FOUR arguments", nc and nc.n, 4)
check("... the player first", nc and nc.args[1], pPlayer)
check("... then the bang profile", nc and nc.args[2] and nc.args[2].itemKey, RadArchery.PrimerBangItem)
check("... then the square's cell", nc and nc.args[3], FC_CELL)
check("... then the square", nc and nc.args[4], pSq)
check("place() is NOT called in SP", fc.traps[1] and fc.traps[1].placed, 0)
check("the bang is never AddTileObject'd in SP", pSq.added, 0)
check("triggerExplosion() called once", fc.traps[1] and fc.traps[1].triggered, 1)
check("order is instance, new -- no igniter, no use", table.concat(fc.order, ","), "instance,new")

print("Primer: the MP server builds ISPlaceTrap's shape (place()):")
asMpServer()
fcReset()
pSq = fcSquare()
check("returns banged", RadArchery.bangPrimer(primerPlayer(), pSq), "banged")
check("IsoTrap.new called exactly once", #fc.newCalls, 1)
check("place() called exactly once", fc.traps[1] and fc.traps[1].placed, 1)
check("triggerExplosion is left to the engine's place()", fc.traps[1] and fc.traps[1].triggered, 0)
check("we never AddTileObject on the server ourselves", pSq.added, 0)

print("Primer: an MP client refuses:")
asMpClient()
fcReset()
check("isClient() true raises", pcall(RadArchery.bangPrimer, primerPlayer(), fcSquare()), false)
check("... and builds nothing", #fc.newCalls, 0)

print("Primer: no target and no item build nothing:")
asSinglePlayer()
fcReset()
check("nil player -> no target", RadArchery.bangPrimer(nil, fcSquare()), "no target")
check("nil square -> no target", RadArchery.bangPrimer(primerPlayer(), nil), "no target")
check("... and built no trap", #fc.newCalls, 0)
fcReset()
fc.nilInstance = true
check("a nil instance -> no item", RadArchery.bangPrimer(primerPlayer(), fcSquare()), "no item")
check("... and built no trap", #fc.newCalls, 0)
fcReset()

-- ---------------------------------------------------------------------------------------
-- FIRECRACKER ARROW at the three stop points. A shot reaches exactly one of them, once (the
-- decide step below), so each must lodge the Broken twin with NO roll and detonate exactly once
-- -- and a plain arrow through the same harness must build no trap at all.
-- ---------------------------------------------------------------------------------------
local FC_ARROW  = RadArchery.BowArrows.firecracker.item
local FC_BROKEN = RadArchery.BowArrows.firecracker.broken
local zr = { total = 0, hundred = 0 }
local zombRandBeforeFc = ZombRand
function ZombRand(n)
    zr.total = zr.total + 1
    if n == 100 then zr.hundred = zr.hundred + 1 end
    return zombRandBeforeFc(n)
end
local function zrReset() zr.total, zr.hundred = 0, 0 end

local function fcZombie()
    local z = { attached = {}, sq = fcSquare() }
    z.getAttachedItem = function(_, location) return z.attached[location] end
    z.setAttachedItem = function(_, location, item) z.attached[location] = item end
    z.getSquare = function() return z.sq end
    return z
end
local function lodgedKeys(z)
    local keys = {}
    for location, item in pairs(z.attached) do keys[#keys + 1] = location .. ":" .. tostring(item.itemKey) end
    return table.concat(keys, ",")
end

print("Firecracker: a zombie hit lodges the Broken twin, no roll, one bang (single player):")
asSinglePlayer()
fcReset(); zrReset()
lighter = fcItem("Base.Lighter", true, 5)
local fz = fcZombie()
hook(fz, fcShooter({ lighter }), TORSO_UPPER, bow(FC_ARROW))
check("no ZombRand at all across the listener", zr.total, 0)
check("the Broken twin takes the slot a won roll would", lodgedKeys(fz), tostring(UPPER[1]) .. ":" .. FC_BROKEN)
check("the whole Firecracker Arrow is never lodged", lodgedKeys(fz):find(FC_ARROW, 1, true), nil)
check("one trap, at the zombie's square", #fc.newCalls == 1 and fc.newCalls[1].args[4], fz.sq)
check("one igniter use", lighter.used, 1)
fcReset(); zrReset()
fz = fcZombie()
fz.getHitReaction = function() return "ShotHeadFwd" end
hook(fz, fcShooter({ fcItem("Base.Lighter", true, 5) }), TORSO_UPPER, bow(FC_ARROW))
check("a head shot lodges the Broken twin at the head", lodgedKeys(fz),
    tostring(RadArchery.LodgeLocations.Head[1]) .. ":" .. FC_BROKEN)
check("... and consumes no ZombRand", zr.total, 0)
fcReset()
breakRoll = 0
fz = fcZombie()
hook(fz, fcShooter({ lighter }), TORSO_UPPER, bow(HUNTING))
check("a plain arrow in the same harness builds no trap", #fc.newCalls, 0)
check("... still lodges as before", lodgedKeys(fz), tostring(UPPER[1]) .. ":" .. HUNTING)
check("... and spends nothing", lighter.used, 1)
breakRoll = 99

print("Firecracker: a zombie hit on the MP server:")
asMpServer()
fcReset(); zrReset()
lighter = fcItem("Base.Lighter", true, 5)
fz = fcZombie()
hook(fz, fcShooter({ lighter }, { localPlayer = false }), TORSO_UPPER, bow(FC_ARROW))
check("no ZombRand", zr.total, 0)
check("the Broken twin is lodged", lodgedKeys(fz), tostring(UPPER[1]) .. ":" .. FC_BROKEN)
check("place() once, at the zombie's square",
    #fc.newCalls == 1 and fc.traps[1].placed == 1 and fc.newCalls[1].args[4], fz.sq)
check("one igniter use", lighter.used, 1)

print("Firecracker: an MP client's hit and a shove do nothing:")
asMpClient()
fcReset()
lighter = fcItem("Base.Lighter", true, 5)
fz = fcZombie()
hook(fz, fcShooter({ lighter }), TORSO_UPPER, bow(FC_ARROW))
check("MP client: nothing lodged", lodgedKeys(fz), "")
check("MP client: nothing constructed or spent", #fc.newCalls + lighter.used, 0)
asSinglePlayer()
fz = fcZombie()
hook(fz, fcShooter({ lighter }, { shove = true }), TORSO_UPPER, bow(FC_ARROW))
check("shove: nothing lodged", lodgedKeys(fz), "")
check("shove: nothing constructed or spent", #fc.newCalls + lighter.used, 0)

print("Firecracker: no igniter at impact is a dud on a zombie:")
fcReset()
fz = fcZombie()
hook(fz, fcShooter({ candle }), TORSO_UPPER, bow(FC_ARROW))
check("the Broken twin is still lodged", lodgedKeys(fz), tostring(UPPER[1]) .. ":" .. FC_BROKEN)
check("no trap, nothing spent", #fc.newCalls + candle.used, 0)

-- The miss squares come from makeSquare, which has no getCell; give them one for this block only.
local baseGetGridSquare = CELL.getGridSquare
CELL.getGridSquare = function(self, x, y, z)
    local sq = baseGetGridSquare(self, x, y, z)
    if sq and not sq.getCell then sq.getCell = function() return CELL end end
    return sq
end
local function fcArcher(items)
    local a = archer()
    a.getInventory = function() return fcInventory(items) end
    return a
end

print("Firecracker: a miss lands the Broken twin and goes off there:")
asSinglePlayer()
resetWorld()
fcReset(); zrReset()
bandRoll = 1000
SandboxVars = { RadArchery = { MissedArrowBreakChance = 0 } }
lighter = fcItem("Base.Lighter", true, 5)
result, drop, count = land(fcArcher({ lighter }), bow(FC_ARROW))
check("reported as broken and detonated", result, "landed:broken+detonated")
check("break chance 0 still lands the Broken twin", drop and drop.item.itemKey, FC_BROKEN)
check("no ZombRand(100) break roll consumed", zr.hundred, 0)
check("one trap, on the square the Broken twin was placed on",
    #fc.newCalls == 1 and drop and fc.newCalls[1].args[4] == drop.square, true)
check("one igniter use", lighter.used, 1)
fcReset()
result, drop = land(fcArcher({ lighter }), bow(HUNTING))
check("a plain arrow's miss builds no trap", #fc.newCalls, 0)
check("... and, at break chance 0, lands whole as before", drop and drop.item.itemKey, HUNTING)
fcReset()
result, drop = land(fcArcher({ candle }), bow(FC_ARROW))
check("no igniter: a dud, the Broken twin still lands", result .. ":" .. tostring(drop and drop.item.itemKey),
    "landed:broken+dud:" .. FC_BROKEN)
check("... no trap, nothing spent", #fc.newCalls + candle.used, 0)
resetWorld()
fcReset()
-- The firecracker flies Fletched range (rangeMulti 0.7), so its far edge is not the carbon one.
local fcSteps = math.ceil(RadArchery.effectiveBowRange(bowType, 0,
    RadArchery.BowArrows.firecracker.rangeMulti) * RadArchery.MissStepsPerTile)
world.noFloor[stepX(100.5, fcSteps) .. ",100,0"] = true
result, _, count = land(fcArcher({ lighter }), bow(FC_ARROW))
check("no floor: nothing placed and no bang", result .. ":" .. count .. ":" .. #fc.newCalls, "no floor:0:0")
SandboxVars = nil
CELL.getGridSquare = baseGetGridSquare

-- The real resolveTargetHit, still unstubbed here. The world-object surface it touches is small
-- enough to fake: no target object (facing "N"), Perks absent (no XP), a placed-item list.
print("Firecracker: an Archery Target hit lodges the Broken twin and goes off there:")
local instanceBeforeTarget = instanceItem
function instanceItem(key)
    local base = instanceBeforeTarget(key)
    if base == nil then return nil end
    local md = {}
    base.getModData = function() return md end
    base.hasModData = function() return true end
    base.getWorldItem = function()
        return { setExtendedPlacement = function() end, syncExtendedPlacement = function() end }
    end
    base.setWorldXRotation = function() end
    base.setWorldZRotation = function() end
    return base
end
local function targetSquare()
    local sq = fcSquare()
    sq.placed = {}
    sq.getObjects = function() return { size = function() return 0 end } end
    sq.getWorldObjects = function()
        return { size = function() return #sq.placed end,
                 get = function(_, i) local it = sq.placed[i + 1]
                     return { getItem = function() return it end } end }
    end
    sq.AddWorldInventoryItem = function(_, item) table.insert(sq.placed, item) end
    return sq
end
local realResolve = RadArchery.resolveTargetHit
asSinglePlayer()
fcReset(); zrReset()
lighter = fcItem("Base.Lighter", true, 5)
local tsq = targetSquare()
check("returns face+detonated", realResolve(fcShooter({ lighter }), bow(FC_ARROW), tsq), "face+detonated")
check("the Broken twin is lodged", tsq.placed[1] and tsq.placed[1].itemKey, FC_BROKEN)
check("... marked as a lodged target arrow",
    tsq.placed[1] and tsq.placed[1]:getModData()[RadArchery.TargetLodgedModDataKey], true)
check("no ZombRand(100) recovery roll consumed", zr.hundred, 0)
check("one trap, on the target's square", #fc.newCalls == 1 and fc.newCalls[1].args[4], tsq)
check("one igniter use", lighter.used, 1)
fcReset()
breakRoll = 0
tsq = targetSquare()
check("a plain arrow on the target is unchanged", realResolve(fcShooter({ lighter }), bow(HUNTING), tsq), "face")
check("... lodges itself", tsq.placed[1] and tsq.placed[1].itemKey, HUNTING)
check("... and builds no trap", #fc.newCalls, 0)
breakRoll = 99
fcReset()
tsq = targetSquare()
check("no igniter: face+dud", realResolve(fcShooter({ candle }), bow(FC_ARROW), tsq), "face+dud")
check("... no trap, nothing spent", #fc.newCalls + candle.used, 0)

-- Archery is a BOW skill: a crossbow target hit credits and lodges, and must award none of it.
print("Crossbow -- with the option off, a target hit lodges the bolt and awards NO Archery XP:")
local xpCalls = {}
local savedPerks, savedAddXp = Perks, addXp
Perks = { Archery = "Archery" }
function addXp(_, perk, amount) table.insert(xpCalls, { perk = perk, amount = amount }) end
local function xpShooter()
    local s = fcShooter({})
    s.getPerkLevel = function() return 0 end
    s.getXp = function()
        return { getPerkBoost = function() return 1 end, getXP = function() return 0 end }
    end
    return s
end
fcReset()
breakRoll = 0
tsq = targetSquare()
check("a crossbow target hit lodges in the face", realResolve(xpShooter(), crossbow(BOLT), tsq),
    "face")
check("... the Fletched BOLT", tsq.placed[1] and tsq.placed[1].itemKey, BOLT)
check("... and addXp is never called", #xpCalls, 0)
tsq = targetSquare()
check("regression: a bow target hit still lodges", realResolve(xpShooter(), bow(HUNTING), tsq),
    "face")
check("... and awards Archery XP exactly once",
    #xpCalls == 1 and xpCalls[1].perk, "Archery")

-- CrossbowUsesArchery ON: the same crossbow target hit now trains Archery, exactly once.
print("Crossbow -- with CrossbowUsesArchery on, a target hit awards Archery XP:")
SandboxVars = { RadArchery = { CrossbowUsesArchery = true } }
xpCalls = {}
tsq = targetSquare()
check("option ON: a crossbow target hit still lodges", realResolve(xpShooter(), crossbow(BOLT), tsq),
    "face")
check("... and now awards Archery XP exactly once",
    #xpCalls == 1 and xpCalls[1].perk, "Archery")
SandboxVars = nil
xpCalls = {}

-- A marble on the Archery Target drops FLAT on its square: no face slot, no lodged flag.
print("Slingshot -- a target hit drops the marble flat and awards Archery (option off) like a bow:")
local function marbleTargetSquare()
    local sq = targetSquare()
    sq.calls = {}
    sq.AddWorldInventoryItem = function(_, item, x, y, z)
        table.insert(sq.placed, item)
        table.insert(sq.calls, { item = item, x = x, y = y, z = z })
    end
    return sq
end
local extendedCalls = 0
local instanceBeforeMarble = instanceItem
function instanceItem(key)
    local base = instanceBeforeMarble(key)
    if base == nil then return nil end
    base.getWorldItem = function()
        return { setExtendedPlacement = function() extendedCalls = extendedCalls + 1 end,
                 syncExtendedPlacement = function() end }
    end
    return base
end
fcReset()
breakRoll = 0
extendedCalls = 0
tsq = marbleTargetSquare()
check("a kept marble on the target returns ground",
    realResolve(xpShooter(), slingshot(MARBLE), tsq), "ground")
local tcall = tsq.calls[1]
check("... AddWorldInventoryItem called once", #tsq.calls, 1)
check("... with the INSTANCE, never a string",
    tcall and type(tcall.item) == "table" and tcall.item.itemKey, MARBLE)
check("... x in [0, 1]", tcall ~= nil and tcall.x >= 0.0 and tcall.x <= 1.0, true)
check("... y in [0, 1]", tcall ~= nil and tcall.y >= 0.0 and tcall.y <= 1.0, true)
check("... z is 0.0 (flat at the base)", tcall and tcall.z, 0.0)
check("... setExtendedPlacement never called", extendedCalls, 0)
check("... NO TargetLodged flag, so it takes no face capacity",
    tcall and tcall.item:getModData()[RadArchery.TargetLodgedModDataKey], nil)
check("... and awards Archery XP exactly once (option off)",
    #xpCalls == 1 and xpCalls[1].perk, "Archery")
xpCalls = {}
breakRoll = 99
tsq = marbleTargetSquare()
check("a lost target roll places nothing", realResolve(xpShooter(), slingshot(MARBLE), tsq),
    "not recovered")
check("... nothing placed", #tsq.calls, 0)
check("... XP is still awarded for the hit", #xpCalls, 1)
xpCalls = {}
breakRoll = 0
tsq = targetSquare()
check("regression: a crossbow (option off) still earns no XP",
    realResolve(xpShooter(), crossbow(BOLT), tsq), "face")
check("... addXp never called", #xpCalls, 0)

-- SLINGSHOT USES AIMING (2026-10-23-slingshot-uses-aiming-plan.md): the same target hit trains
-- Aiming at the reduced scale, under the cap counted on AIMING, and never Archery.
print("Slingshot Uses Aiming -- a target hit awards reduced Aiming XP, no Archery:")
local perksBeforeAiming = Perks
Perks = { Archery = "Archery", Aiming = "Aiming" }
local function aimShooter(aimingLevel, archeryLevel)
    local s = xpShooter()
    s.getPerkLevel = function(_, perk)
        if perk == "Aiming" then return aimingLevel end
        return archeryLevel
    end
    return s
end
local function perkCount(perk)
    local n = 0
    for _, c in ipairs(xpCalls) do if c.perk == perk then n = n + 1 end end
    return n
end
local AIM_SCALE = RadArchery.SlingshotAimingXpScale
local function near(got, want)
    return type(got) == "number" and type(want) == "number" and math.abs(got - want) < 1e-9
end
SandboxVars = { RadArchery = { SlingshotUsesAiming = true } }
xpCalls = {}
breakRoll = 0
tsq = marbleTargetSquare()
check("ON, Aiming 0 / Archery 7: the kept marble still returns ground",
    realResolve(aimShooter(0, 7), slingshot(MARBLE), tsq), "ground")
check("... exactly one addXp", #xpCalls, 1)
check("... and it is Aiming", xpCalls[1] and xpCalls[1].perk, "Aiming")
check("... at aimingXpAmount(0, 1, scale) = 1.35", near(xpCalls[1] and xpCalls[1].amount, RadArchery.aimingXpAmount(0, 1, AIM_SCALE)), true)
check("... which is 1.35", near(xpCalls[1] and xpCalls[1].amount, 1.35), true)
check("... and NO Archery call, though Archery is 7", perkCount("Archery"), 0)
xpCalls = {}
tsq = marbleTargetSquare()
realResolve(aimShooter(4, 0), slingshot(MARBLE), tsq)
check("ON, Aiming 4: one Aiming award", #xpCalls == 1 and xpCalls[1].perk, "Aiming")
check("... of 1.35", near(xpCalls[1] and xpCalls[1].amount, 1.35), true)
xpCalls = {}
tsq = marbleTargetSquare()
realResolve(aimShooter(5, 0), slingshot(MARBLE), tsq)
check("ON, Aiming 5 at the default cap 5: capped, no XP", #xpCalls, 0)
SandboxVars = { RadArchery = { SlingshotUsesAiming = true, TargetXpCapLevel = 0 } }
xpCalls = {}
tsq = marbleTargetSquare()
realResolve(aimShooter(5, 0), slingshot(MARBLE), tsq)
check("ON, Aiming 5, cap 0 (no cap): one Aiming award", #xpCalls == 1 and xpCalls[1].perk, "Aiming")
check("... of 0.5", near(xpCalls[1] and xpCalls[1].amount, 0.5), true)
SandboxVars = { RadArchery = { SlingshotUsesAiming = true, TargetXpCapLevel = 8 } }
xpCalls = {}
tsq = marbleTargetSquare()
realResolve(aimShooter(5, 0), slingshot(MARBLE), tsq)
check("ON, Aiming 5, cap 8: one Aiming award", #xpCalls == 1 and xpCalls[1].perk, "Aiming")
check("... of 0.5", near(xpCalls[1] and xpCalls[1].amount, 0.5), true)
SandboxVars = { RadArchery = { SlingshotUsesAiming = true } }
xpCalls = {}
tsq = marbleTargetSquare()
realResolve(aimShooter(0, 10), slingshot(MARBLE), tsq)
check("ON, Archery 10 / Aiming 0: still pays (the cap reads Aiming)",
    #xpCalls == 1 and xpCalls[1].perk, "Aiming")
xpCalls = {}
breakRoll = 99
tsq = marbleTargetSquare()
check("ON, a lost target roll places nothing",
    realResolve(aimShooter(0, 0), slingshot(MARBLE), tsq), "not recovered")
check("... but the Aiming XP is still awarded", #xpCalls == 1 and xpCalls[1].perk, "Aiming")
breakRoll = 0
xpCalls = {}
tsq = targetSquare()
check("regression ON: a bow target hit still lodges",
    realResolve(aimShooter(0, 0), bow(HUNTING), tsq), "face")
check("... and awards Archery once", #xpCalls == 1 and xpCalls[1].perk, "Archery")
check("... and no Aiming", perkCount("Aiming"), 0)
xpCalls = {}
tsq = targetSquare()
check("regression ON: a crossbow (its own option off) still lodges",
    realResolve(aimShooter(0, 0), crossbow(BOLT), tsq), "face")
check("... and awards nothing", #xpCalls, 0)
SandboxVars = { RadArchery = { SlingshotUsesAiming = "true" } }
xpCalls = {}
tsq = marbleTargetSquare()
realResolve(aimShooter(0, 0), slingshot(MARBLE), tsq)
check("the string \"true\" reads OFF: Archery once", #xpCalls == 1 and xpCalls[1].perk, "Archery")
SandboxVars = nil
xpCalls = {}

-- The bearing and the rock on the target: the TARGET slider decides (default 90), never the
-- row's 90 / 60. Pinned on purpose (user, 2026-10-26), so a change here is a deliberate one.
print("Slingshot -- a bearing or rock on the target follows the target slider, not its row:")
for _, r in ipairs(TIER) do
    SandboxVars = nil
    xpCalls = {}
    extendedCalls = 0
    breakRoll = 89
    tsq = marbleTargetSquare()
    check(r.key .. ", default slider, roll 89 -> ground",
        realResolve(xpShooter(), slingshot(r.item), tsq), "ground")
    local tc = tsq.calls[1]
    check("... AddWorldInventoryItem called once", #tsq.calls, 1)
    check("... with the INSTANCE, never a string",
        tc and type(tc.item) == "table" and tc.item.itemKey, r.item)
    check("... x in [0, 1]", tc ~= nil and tc.x >= 0.0 and tc.x <= 1.0, true)
    check("... y in [0, 1]", tc ~= nil and tc.y >= 0.0 and tc.y <= 1.0, true)
    check("... z is 0.0 (flat at the base)", tc and tc.z, 0.0)
    check("... setExtendedPlacement never called", extendedCalls, 0)
    check("... NO TargetLodged flag",
        tc and tc.item:getModData()[RadArchery.TargetLodgedModDataKey], nil)
    check("... and awards Archery XP exactly once (option off)",
        #xpCalls == 1 and xpCalls[1].perk, "Archery")
    breakRoll = 90
    tsq = marbleTargetSquare()
    check(r.key .. ", default slider, roll 90 -> not recovered",
        realResolve(xpShooter(), slingshot(r.item), tsq), "not recovered")
    check("... nothing placed", #tsq.calls, 0)
    SandboxVars = { RadArchery = { TargetArrowRecovery = 0 } }
    breakRoll = 0
    tsq = marbleTargetSquare()
    check(r.key .. ", slider 0, roll 0 -> not recovered",
        realResolve(xpShooter(), slingshot(r.item), tsq), "not recovered")
    SandboxVars = { RadArchery = { TargetArrowRecovery = 100 } }
    breakRoll = 99
    tsq = marbleTargetSquare()
    check(r.key .. ", slider 100, roll 99 -> ground",
        realResolve(xpShooter(), slingshot(r.item), tsq), "ground")
end
SandboxVars = nil

-- Target XP is keyed on the weapon, never the round: the marble's cases, over all three.
print("Slingshot -- target XP is the same for a marble, a bearing and a rock:")
Perks = { Archery = "Archery", Aiming = "Aiming" }
for _, item in ipairs({ MARBLE, TIER[1].item, TIER[2].item }) do
    breakRoll = 0
    SandboxVars = nil
    xpCalls = {}
    tsq = marbleTargetSquare()
    realResolve(aimShooter(0, 0), slingshot(item), tsq)
    check(item .. ", option OFF: Archery once", #xpCalls == 1 and xpCalls[1].perk, "Archery")
    SandboxVars = { RadArchery = { SlingshotUsesAiming = true } }
    xpCalls = {}
    tsq = marbleTargetSquare()
    realResolve(aimShooter(0, 7), slingshot(item), tsq)
    check(item .. ", option ON, Aiming 0: Aiming once", #xpCalls == 1 and xpCalls[1].perk, "Aiming")
    check("... at 1.35", near(xpCalls[1] and xpCalls[1].amount, 1.35), true)
    check("... and no Archery", perkCount("Archery"), 0)
    xpCalls = {}
    tsq = marbleTargetSquare()
    realResolve(aimShooter(5, 0), slingshot(item), tsq)
    check(item .. ", option ON, Aiming 5 at cap 5: no XP", #xpCalls, 0)
end
SandboxVars = nil
xpCalls = {}
Perks = perksBeforeAiming
instanceItem = instanceBeforeMarble
breakRoll = 99
xpCalls = {}

-- FIRECRACKER BOLT: the arrow's three stop points again, through the crossbow. Its twin is the
-- SHARED Broken Fletched Bolt, never a Broken Firecracker anything.
local FC_BOLT        = RadArchery.CrossbowBolts.firecracker.item
local FC_BOLT_BROKEN = RadArchery.CrossbowBolts.firecracker.broken
check("Firecracker Bolt's twin is the Fletched Bolt's", FC_BOLT_BROKEN, BOLT_BROKEN)

print("Firecracker Bolt: a zombie hit lodges the shared twin, no roll, one bang:")
asSinglePlayer()
fcReset(); zrReset()
lighter = fcItem("Base.Lighter", true, 5)
fz = fcZombie()
hook(fz, fcShooter({ lighter }), TORSO_UPPER, crossbow(FC_BOLT))
check("SP: no ZombRand at all across the listener", zr.total, 0)
check("SP: the Broken Fletched Bolt takes the first slot", lodgedKeys(fz),
    tostring(UPPER[1]) .. ":" .. BOLT_BROKEN)
check("SP: the whole Firecracker Bolt is never lodged", lodgedKeys(fz):find(FC_BOLT, 1, true), nil)
check("SP: one trap, at the zombie's square", #fc.newCalls == 1 and fc.newCalls[1].args[4], fz.sq)
check("SP: one igniter use", lighter.used, 1)
asMpServer()
fcReset(); zrReset()
lighter = fcItem("Base.Lighter", true, 5)
fz = fcZombie()
hook(fz, fcShooter({ lighter }, { localPlayer = false }), TORSO_UPPER, crossbow(FC_BOLT))
check("MP server: no ZombRand", zr.total, 0)
check("MP server: the Broken Fletched Bolt is lodged", lodgedKeys(fz),
    tostring(UPPER[1]) .. ":" .. BOLT_BROKEN)
check("MP server: place() once, at the zombie's square",
    #fc.newCalls == 1 and fc.traps[1].placed == 1 and fc.newCalls[1].args[4], fz.sq)
asMpClient()
fcReset()
lighter = fcItem("Base.Lighter", true, 5)
fz = fcZombie()
hook(fz, fcShooter({ lighter }), TORSO_UPPER, crossbow(FC_BOLT))
check("MP client: nothing lodged, constructed or spent",
    lodgedKeys(fz) .. ":" .. (#fc.newCalls + lighter.used), ":0")
asSinglePlayer()
fcReset()
fz = fcZombie()
hook(fz, fcShooter({ candle }), TORSO_UPPER, crossbow(FC_BOLT))
check("no igniter: a dud still lodges the shared twin", lodgedKeys(fz),
    tostring(UPPER[1]) .. ":" .. BOLT_BROKEN)
check("... no trap, nothing spent", #fc.newCalls + candle.used, 0)

print("Firecracker Bolt: a miss lands the shared twin and goes off there:")
CELL.getGridSquare = function(self, x, y, z)
    local sq = baseGetGridSquare(self, x, y, z)
    if sq and not sq.getCell then sq.getCell = function() return CELL end end
    return sq
end
resetWorld()
fcReset(); zrReset()
bandRoll = 1000
SandboxVars = { RadArchery = { MissedArrowBreakChance = 0 } }
lighter = fcItem("Base.Lighter", true, 5)
result, drop = land(fcArcher({ lighter }), crossbow(FC_BOLT))
check("reported as broken and detonated", result, "landed:broken+detonated")
check("break chance 0 still lands the shared twin", drop and drop.item.itemKey, BOLT_BROKEN)
check("no ZombRand(100) break roll consumed", zr.hundred, 0)
check("one trap, on the square the twin was placed on",
    #fc.newCalls == 1 and drop and fc.newCalls[1].args[4] == drop.square, true)
check("one igniter use", lighter.used, 1)
resetWorld()
fcReset()
result, drop = land(fcArcher({ candle }), crossbow(FC_BOLT))
check("no igniter: a dud, the shared twin still lands",
    result .. ":" .. tostring(drop and drop.item.itemKey), "landed:broken+dud:" .. BOLT_BROKEN)
check("... no trap, nothing spent", #fc.newCalls + candle.used, 0)
resetWorld()
asMpClient()
ok = pcall(RadArchery.landMissedArrow, fcArcher({ lighter }), crossbow(FC_BOLT))
check("MP client: the miss mutator refuses a Firecracker Bolt", ok, false)
asSinglePlayer()
SandboxVars = nil
CELL.getGridSquare = baseGetGridSquare

print("Firecracker Bolt: an Archery Target hit lodges the shared twin and goes off there:")
fcReset(); zrReset()
xpCalls = {}
lighter = fcItem("Base.Lighter", true, 5)
tsq = targetSquare()
check("returns face+detonated", realResolve(fcShooter({ lighter }), crossbow(FC_BOLT), tsq),
    "face+detonated")
check("the shared twin is lodged", tsq.placed[1] and tsq.placed[1].itemKey, BOLT_BROKEN)
check("no ZombRand(100) recovery roll consumed", zr.hundred, 0)
check("one trap, on the target's square", #fc.newCalls == 1 and fc.newCalls[1].args[4], tsq)
check("one igniter use", lighter.used, 1)
check("... and no Archery XP", #xpCalls, 0)
fcReset()
tsq = targetSquare()
check("no igniter: face+dud", realResolve(fcShooter({ candle }), crossbow(FC_BOLT), tsq),
    "face+dud")
check("... the shared twin still lodged", tsq.placed[1] and tsq.placed[1].itemKey, BOLT_BROKEN)
check("... no trap, nothing spent", #fc.newCalls + candle.used, 0)
-- ---------------------------------------------------------------------------------------
-- SHOTGUN PRIMER at the three stop points (2026-10-25-shotgun-primers-plan.md). Each bangs
-- exactly once and leaves nothing: no lodge, no drop, no recovery or break roll. Every primer
-- shooter's getInventory errors -- the bang must never look for an igniter.
-- ---------------------------------------------------------------------------------------
-- In a do block: the main chunk is at Lua 5.1's 200-local limit.
do
    local PRIMER = RadArchery.SlingshotAmmo.primer.item
    local function noInventory(s)
        s.getInventory = function() error("bangPrimer must never look in the inventory") end
        return s
    end

    print("Primer: a zombie hit bangs once and leaves nothing, no roll whatever the roll:")
    for _, dep in ipairs({ { "SP", asSinglePlayer, true }, { "MP server", asMpServer, false } }) do
        local name, set, localFlag = dep[1], dep[2], dep[3]
        set()
        for _, roll in ipairs({ 0, 79, 80, 99 }) do
            fcReset(); zrReset()
            sentAttach, lastGround, breakRoll = {}, nil, roll
            fz = fcZombie()
            hook(fz, noInventory(fcShooter({}, { localPlayer = localFlag })), TORSO_UPPER,
                slingshot(PRIMER))
            local label = name .. ", roll " .. roll .. ": "
            check(label .. "exactly one trap, at the zombie's square",
                #fc.traps == 1 and fc.newCalls[1].args[4], fz.sq)
            if localFlag then
                check(label .. "triggered once, never placed",
                    fc.traps[1] and (fc.traps[1].triggered .. ":" .. fc.traps[1].placed), "1:0")
            else
                check(label .. "place() once, never triggered by us",
                    fc.traps[1] and (fc.traps[1].placed .. ":" .. fc.traps[1].triggered), "1:0")
            end
            check(label .. "nothing lodged", lodgedKeys(fz), "")
            check(label .. "no attach broadcast", #sentAttach, 0)
            check(label .. "nothing dropped", lastGround, nil)
            check(label .. "no ZombRand", zr.total, 0)
        end
        fcReset()
        fz = fcZombie()
        hook(fz, noInventory(fcShooter({}, { localPlayer = localFlag, shove = true })), TORSO_UPPER,
            slingshot(PRIMER))
        check(name .. ": a shove builds no trap", #fc.newCalls, 0)
        fcReset()
        breakRoll = 0
        check(name .. ": an unresolved slingshot still drops a MARBLE",
            fire(player{ localPlayer = localFlag }, slingshot(nil), 0), "ground:" .. MARBLE)
        check(name .. ": ... and builds no trap", #fc.newCalls, 0)
    end
    asMpClient()
    fcReset(); zrReset()
    sentAttach, lastGround = {}, nil
    fz = fcZombie()
    hook(fz, noInventory(fcShooter({})), TORSO_UPPER, slingshot(PRIMER))
    check("MP client: a primer hit defers -- no trap", #fc.newCalls, 0)
    check("MP client: ... nothing lodged or dropped", lodgedKeys(fz) .. tostring(lastGround), "nil")
    check("MP client: ... no roll", zr.total, 0)
    asSinglePlayer()

    print("Primer: a miss bangs once on the landing square and places nothing:")
    CELL.getGridSquare = function(self, x, y, z)
        local sq = baseGetGridSquare(self, x, y, z)
        if sq and not sq.getCell then sq.getCell = function() return CELL end end
        return sq
    end
    local primerRolls = {}
    local zombRandBeforePrimer = ZombRand
    function ZombRand(n)
        table.insert(primerRolls, n)
        return zombRandBeforePrimer(n)
    end
    local landedOn
    for _, dep in ipairs({ { "SP", asSinglePlayer }, { "MP server", asMpServer } }) do
        local name, set = dep[1], dep[2]
        set()
        for _, chance in ipairs({ 0, 100 }) do
            resetWorld()
            fcReset()
            primerRolls = {}
            bandRoll = 1000
            SandboxVars = { RadArchery = { MissedArrowBreakChance = chance } }
            local label = name .. ", break chance " .. chance .. ": "
            result, drop, count = land(noInventory(archer()), slingshot(PRIMER))
            check(label .. "outcome banged", result, "banged")
            check(label .. "nothing placed", count, 0)
            check(label .. "exactly one trap", #fc.traps, 1)
            landedOn = fc.newCalls[1] and fc.newCalls[1].args[4]
            check(label .. "... on a real landing square", landedOn ~= nil and landedOn.getX ~= nil, true)
            if name == "SP" then
                check(label .. "triggered once, never placed",
                    fc.traps[1] and (fc.traps[1].triggered .. ":" .. fc.traps[1].placed), "1:0")
            else
                check(label .. "place() once", fc.traps[1] and fc.traps[1].placed, 1)
            end
            check(label .. "the only ZombRand is the landing roll (1001)",
                table.concat(primerRolls, ","), "1001")
        end
        -- The same roll lands on the same square; take its floor away.
        resetWorld()
        fcReset()
        world.noFloor[landedOn:getX() .. "," .. landedOn:getY() .. "," .. landedOn:getZ()] = true
        result, drop, count = land(noInventory(archer()), slingshot(PRIMER))
        check(name .. ": no floor -> no floor, nothing placed, no trap",
            tostring(result) .. ":" .. count .. ":" .. #fc.newCalls, "no floor:0:0")
    end
    resetWorld()
    fcReset()
    asMpClient()
    ok = pcall(RadArchery.landMissedArrow, noInventory(archer()), slingshot(PRIMER))
    check("MP client: the miss mutator refuses a primer", ok, false)
    check("MP client: ... nothing built", #fc.newCalls, 0)
    asSinglePlayer()
    ZombRand = zombRandBeforePrimer
    SandboxVars = nil
    CELL.getGridSquare = baseGetGridSquare

    print("Primer: an Archery Target hit bangs once, leaves nothing, and pays the marble's XP:")
    for _, dep in ipairs({ { "SP", asSinglePlayer }, { "MP server", asMpServer } }) do
        local name, set = dep[1], dep[2]
        set()
        for _, roll in ipairs({ 0, 99 }) do
            fcReset(); zrReset()
            xpCalls, lastGround, breakRoll = {}, nil, roll
            tsq = marbleTargetSquare()
            local label = name .. ", roll " .. roll .. ": "
            check(label .. "returns banged",
                realResolve(noInventory(xpShooter()), slingshot(PRIMER), tsq), "banged")
            check(label .. "nothing dropped or lodged", #tsq.calls + #tsq.placed, 0)
            check(label .. "exactly one trap, on the target's square",
                #fc.traps == 1 and fc.newCalls[1].args[4], tsq)
            check(label .. "no ZombRand", zr.total, 0)
            check(label .. "Archery XP exactly once (option off)",
                #xpCalls == 1 and xpCalls[1].perk, "Archery")
        end
    end
    asSinglePlayer()
    local perksBeforePrimer = Perks
    Perks = { Archery = "Archery", Aiming = "Aiming" }
    SandboxVars = { RadArchery = { SlingshotUsesAiming = true } }
    fcReset()
    xpCalls, breakRoll = {}, 0
    tsq = marbleTargetSquare()
    check("ON, Aiming 0 / Archery 7: a primer target hit returns banged",
        realResolve(noInventory(aimShooter(0, 7)), slingshot(PRIMER), tsq), "banged")
    check("... exactly one addXp, and it is Aiming", #xpCalls == 1 and xpCalls[1].perk, "Aiming")
    check("... at aimingXpAmount(0, 1, scale), as the marble",
        near(xpCalls[1] and xpCalls[1].amount, RadArchery.aimingXpAmount(0, 1, AIM_SCALE)), true)
    check("... and one trap", #fc.traps, 1)
    SandboxVars = nil
    Perks = perksBeforePrimer
    asMpClient()
    fcReset()
    ok = pcall(realResolve, noInventory(xpShooter()), slingshot(PRIMER), marbleTargetSquare())
    check("MP client: the target mutator refuses a primer", ok, false)
    check("MP client: ... nothing built", #fc.newCalls, 0)
    asSinglePlayer()
    fcReset()
    xpCalls = {}
end

Perks, addXp = savedPerks, savedAddXp
breakRoll = 99
instanceItem = instanceBeforeTarget

ZombRand = zombRandBeforeFc
fcReset()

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
