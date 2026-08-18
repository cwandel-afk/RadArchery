-- Arrow recovery: on a zombie hit, roll the fired arrow's recoverChance and lodge that arrow in
-- the zombie, so it is found on the corpse when the body is looted and a zombie that survives
-- the shot walks off still carrying it.
--
-- THIS FILE LIVES IN lua/server FOR A REASON. It was in lua/client until 2026-08-17, which made
-- recovery a dead feature on every multiplayer server -- 0% at any sandbox setting, carbon
-- hunting arrows included. Three engine facts stack, and not one of them logs anything:
--
--   * lua/client IS NOT EXECUTED ON A DEDICATED SERVER. GameServer loads it as
--     LuaManager.LoadDirBase("client", true) (GameServer.java:1453) -- onlyChecksum = true, so
--     the files are hashed for the client integrity check and never run. The roll simply never
--     happened on the server.
--   * On the MP client the handler DID run: CombatManager calls hitObject.Hit(...) locally when
--     the owner is the local player (CombatManager.java:1099-1101), and IsoZombie.Hit triggers
--     OnHitZombie at its first statement (:1363). But onKilled() runs DoZombieInventory() only
--     under `!GameClient.client` (:5466-5468), so the client never even consumes its own
--     itemsToSpawnAtDeath list.
--   * The corpse the player loots comes from the server, and it does not merge. On death the
--     server sends DeadZombiePacket, and DeadCharacterPacket.parseCharacterInventory clears the
--     character's container, inventory, worn items AND attached items before reading the
--     server's list in. Whatever the client lodged is destroyed on the way to the corpse.
--
-- So the roll ran only where its result could not survive, and was skipped on the one host whose
-- copy of the zombie becomes the corpse. Same shape as the Archery XP bug fixed the same day
-- (lua/server/RadArcheryXP.lua), one layer further out: there the award was a silent no-op, here
-- the item was created and then thrown away.
--
-- lua/server runs in ALL THREE deployments -- GameLoadingState.java:150 calls
-- LuaManager.LoadDirBase("server") unconditionally, MP clients included, and GameServer.java:1454
-- loads it on the server -- so recoveryRunsHere() below is what actually picks the host.
--
-- The damage/hit-bonus half of bow behaviour stays in lua/client/RadArcheryBow.lua. Only
-- recovery moved, because only recovery creates an item that has to survive.
--
-- Data-driven by RadArchery.Bows / .BowArrows in RadArcheryRegistry.lua.

require "RadArcheryRegistry"

-- Debug: set true to log recovery rolls, the resolved arrow and the lodge result (including the
-- container's item count before and after) to console.txt. Ships false. This is the only
-- practical way to tell "the roll lost" apart from "the roll won and the arrow vanished" --
-- recovery is rare enough that eyeballing it in game proves nothing either way.
--
-- On a dedicated server this output lands in the server's console.txt, not the client's, and
-- only once a world is loaded: lua/server does not run at the main menu.
local DEBUG = false

local function isBow(weapon)
    return weapon ~= nil and weapon.getType ~= nil and RadArchery.Bows[weapon:getType()] ~= nil
end

-- WHICH HOST IS ALLOWED TO RECOVER, and it is not "wherever the hook fires". The hook fires on
-- the MP client too, but that client's zombie is a throwaway copy (see the header). The host
-- whose zombie becomes the looted corpse is the one where DoZombieInventory runs, and that is
-- gated `!GameClient.client` (IsoZombie.java:5466) -- which `not isClient()` mirrors exactly,
-- since isClient()/isServer() return GameClient.client / GameServer.server verbatim
-- (LuaManager.java:3921-3934).
--
-- This also stops the roll being made twice for one arrow, once per host, with only the loser
-- visible to the player.
local function recoveryRunsHere()
    return not isClient()
end

-- The wielder guard, which cannot be `isLocalPlayer()` alone.
--
-- IsoPlayer.isLocalPlayer() opens with `if (GameServer.server) return false;`
-- (IsoPlayer.java:6538-6540), so on a dedicated server it is false for EVERY player -- there is
-- no local player there to be. Guarding on it alone is precisely how this feature and the XP
-- award both came to run only where they could do nothing.
--
-- What it is still needed for: presence of the arity-0 instance method IS the "is this an
-- IsoPlayer" test, because isLocalPlayer() is declared only on IsoPlayer (:6538) and IsoAnimal
-- (:3392) and NOT on IsoGameCharacter -- so a zombie or NPC wielder falls out on the nil check.
-- Never the STATIC IsoPlayer.isLocalPlayer(x): that is overloaded at the same arity on
-- (IsoGameCharacter) (:6552) and (Object) (:6556), the same Kahlua overload shape that made
-- ItemContainer.AddItem silently add nothing here.
--
-- On the server every IsoPlayer passes, an NPC included. That is deliberate: an NPC that lands a
-- bow hit lodging an arrow in the zombie it shot is the correct outcome, not a leak.
local function recoverableWielder(wielder)
    if not (wielder and wielder.isLocalPlayer) then return false end
    if isServer() then return true end
    return wielder:isLocalPlayer()
end

-- Put the recovered arrow INSIDE the zombie rather than on the floor. Returns a short
-- description of where the arrow went, for the debug log.
--
-- THE CRITICAL ENGINE FACT: a live zombie's inventory is a SCRATCH BUFFER, not its loot.
-- IsoZombie.onKilled() calls DoZombieInventory() (IsoZombie.java:5467), whose very first act
-- is `this.getInventory().removeAllItems()` (:3831). It then rebuilds the container from
-- scratch out of the zombie's worn items, its attached items, and -- crucially --
-- `itemsToSpawnAtDeath` (:3851-3863), which it spawns AFTER the wipe. So zombie loot is
-- generated at the moment of death, and anything a mod put in the container while the zombie
-- was alive is destroyed on the way to the corpse.
--
-- That is why we do BOTH:
--   * inv:AddItem(item) -- the zombie genuinely carries the arrow while it is still walking
--     around, and it is the only thing that survives for the two cases DoZombieInventory
--     skips outright (isReanimatedPlayer / wasFakeDead, guarded at :3826).
--   * zombie:addItemToSpawnAtDeath(item) (:4949) -- the engine's own hook for "this zombie
--     must drop this specific item", used by vanilla for story keys and planted weapons. It
--     survives the wipe because it is replayed after it. ORDERING is safe: OnHitZombie fires
--     at IsoZombie.java:1363, before the super.Hit() on the next line that applies damage and
--     can kill, so the registration always lands before onKilled runs.
-- No duplication results: on the normal path removeAllItems drops the AddItem copy (it only
-- nulls item.container and clears the list, ItemContainer.java:2948-2967) and
-- ItemSpawner.spawnItem re-adds that SAME object (ItemSpawner.java:71-86). On the skipped
-- path the wipe never happens and the AddItem copy is the one that stays. Either way: one arrow.
--
-- Two deliberate choices about HOW the item is added, both because the obvious version is
-- unverifiable:
--   * We build the InventoryItem ourselves with instanceItem() and hand AddItem an object,
--     instead of passing the type string. ItemContainer overloads AddItem on BOTH
--     InventoryItem and String at the same arity, and Kahlua's overload dispatch across a
--     single argument is not something to bet a feature on.
--   * We confirm the add by COUNTING the container before and after, rather than trusting
--     AddItem's return value. A non-nil return that did not actually land would make the
--     ground fallback unreachable and lose the arrow silently -- which is exactly the
--     failure mode that is impossible to notice while playing.
local function lodgeArrow(zombie, arrow)
    local inv = zombie and zombie:getInventory()
    if inv then
        local item = instanceItem(arrow.item)
        if item then
            local items = inv:getItems()
            local before = items and items:size() or 0
            inv:AddItem(item)
            items = inv:getItems()
            local after = items and items:size() or 0

            -- Register with the engine's death-loot list so the arrow survives the
            -- removeAllItems() that DoZombieInventory does when this zombie is killed.
            local staged = false
            if zombie.addItemToSpawnAtDeath then
                zombie:addItemToSpawnAtDeath(item)
                staged = true
            end

            if DEBUG then
                print(("[RadArchery] lodge: container=%s cap=%s items %d -> %d, spawnAtDeath=%s")
                    :format(tostring(inv:getType()), tostring(inv:getCapacity()),
                            before, after, tostring(staged)))
            end
            if after > before then
                return "lodged in the zombie"
            end
        elseif DEBUG then
            print("[RadArchery] lodge: instanceItem returned nil for " .. tostring(arrow.item))
        end
    elseif DEBUG then
        print("[RadArchery] lodge: zombie has no inventory container")
    end

    -- Fallback: a zombie with no container, or an add that did not land, still drops the
    -- arrow where it stood rather than silently destroying it. This was the behaviour of
    -- every recovery before lodging.
    local square = zombie and zombie:getSquare()
    if not square then return nil end
    square:AddWorldInventoryItem(arrow.item, square:getX(), square:getY(), square:getZ())
    return "dropped on the ground"
end

-- ARGUMENT ORDER: OnHitZombie passes (zombie, wielder, bodyPart, weapon) -- the ZOMBIE FIRST.
-- Transcribing another event's order onto it fails silently: isBow(bodyPart) just returns false
-- and nothing ever recovers, with nothing in console.txt.
local function onHitZombie(zombie, wielder, bodyPart, weapon)
    if not isBow(weapon) then return end
    -- Both guards are documented at their definitions and both are load-bearing in DIFFERENT
    -- deployments: recoveryRunsHere() keeps the MP client from creating an arrow that the
    -- server's DeadZombiePacket will delete, while recoverableWielder() is what lets the
    -- server recover at all.
    if not recoveryRunsHere() then return end
    if not recoverableWielder(wielder) then return end
    -- A SHOVE IS NOT A SHOT, AND WITHOUT THIS IT MINTS ARROWS. Shoving with a bow in hand still
    -- routes through Hit() with the bow as the weapon (CombatManager.java:1179-1181), so this
    -- event fires with a bow the player never fired -- and recovery would then create an arrow
    -- out of nothing, repeatable at will, with the loaded-arrow key naming whichever arrow was
    -- nocked last. RadArcheryXP.lua carries the same guard for the same reason.
    --
    -- isDoShove() is trustworthy on the server as well as locally: PlayerHit.preProcess() runs
    -- wielder.process() (PlayerHit.java:84-86), which applies the packet's shove flag through
    -- setDoShove (network/fields/hit/Player.java:105), before process() calls hit.process() and
    -- hence before IsoZombie.Hit fires this event.
    if wielder.isDoShove and wielder:isDoShove() then return end

    -- On the server the weapon is the server's copy of the bow, and RadArchery_loadedArrow is
    -- there to read: RadArcheryNockAction:loadAmmo writes the key server-side, in the same
    -- breath as the ammo count, because vanilla gates the insert `if not isClient()`.
    --
    -- The key is never cleared, so it still names the arrow that was just fired even though the
    -- bow is now empty. That is the whole reason no swing snapshot is needed.
    local arrow = RadArchery.loadedArrow(weapon)
    if DEBUG then
        print(("[RadArchery] bow hit: weapon=%s arrow=%s")
            :format(weapon:getType(), tostring(arrow and arrow.item)))
    end
    if not arrow then return end

    -- Player-configurable per arrow; falls back to arrow.recoverChance when the sandbox
    -- option cannot be read. See RadArchery.getRecoverChance in RadArcheryRegistry.lua.
    -- On a server this reads the SERVER's SandboxVars, which is the authoritative copy.
    local chance = RadArchery.getRecoverChance(arrow)
    if DEBUG then
        -- Report WHICH source won. "recovery feels wrong" is unanswerable otherwise: a
        -- dropped option and a deliberately low setting look identical from the roll alone.
        local vars = SandboxVars and SandboxVars.RadArchery
        local raw = vars and arrow.sandboxKey and vars[arrow.sandboxKey]
        print(("[RadArchery] bow hit: %s recovery chance %d%% (from %s)")
            :format(arrow.item, chance,
                    type(raw) == "number" and "sandbox option" or "registry default"))
    end

    -- ZombRand(100) yields 0..99, so chance = 0 never recovers and chance = 100 always
    -- does. Both extremes mean exactly what a player expects; no special-casing needed.
    local roll = ZombRand(100)
    if roll >= chance then
        if DEBUG then
            print(("[RadArchery] bow hit: not recovered (rolled %d, needed < %d)")
                :format(roll, chance))
        end
        return
    end

    local where = lodgeArrow(zombie, arrow)
    if DEBUG then
        print("[RadArchery] bow hit: " .. arrow.item .. " " .. (where or "lost -- no container and no square"))
    end
end

-- Removal is by stored reference rather than a boolean guard, so /reloadlua on this file
-- replaces the listener instead of registering a second one that would double every recovery.
-- Remove on an unregistered listener is a no-op.
if RadArchery._recoveryHook then
    Events.OnHitZombie.Remove(RadArchery._recoveryHook)
end
RadArchery._recoveryHook = onHitZombie
Events.OnHitZombie.Add(RadArchery._recoveryHook)
