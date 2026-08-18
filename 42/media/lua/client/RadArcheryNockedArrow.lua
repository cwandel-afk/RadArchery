-- Nocked arrow in the off-hand.
--
-- While a bow has an arrow nocked, show that arrow in the character's off-hand so it tracks the
-- Bip01_Prop2 bone through every animation. The displayed arrow matches the loaded one.
--
-- WHY THIS TAKES A HAND SLOT RATHER THAN A MODEL OVERRIDE:
-- ModelManager draws the secondary hand only when getSecondaryHandItem() is non-null AND a
-- DIFFERENT OBJECT from the primary (ModelManager.java:707). With a bow equipped, vanilla puts the
-- same bow instance in both hands, so Bip01_Prop2 is never drawn. IsoGameCharacter has
-- overrideSecondaryHandModel, which would do this render-only with no equip state involved, but it
-- is a public field with no setter and PZ's Lua exposer binds methods only; the reflection globals
-- that could reach it (getClassField / getClassFieldVal) all throw unless Core.debug
-- (LuaManager.java:6588-6610). That door is closed -- do not go looking for it again.
--
-- WHY THE Weapon VARIABLE IS FORCED:
-- WeaponType.getWeaponType returns FIREARM only when `inv1 == inv2 && inv1.isTwoHandWeapon()`
-- (WeaponType.java:105-109) -- an IDENTITY check. The instant our arrow occupies the off-hand the
-- bow evaluates to HANDGUN and the "Weapon" anim variable becomes "handgun", at which point ALL 16
-- bow nodes fail their `Weapon == firearm` gate and the whole Bob_RadBow_* suite silently reverts
-- to vanilla handgun animations. Forcing it back works because "Weapon" is a bound variable backed
-- by the plain field weaponT (IsoPlayer.java:3812-3818); the engine recomputes it only on hand-item
-- changes, BaseAction start/stop, save load and teleport -- never per tick. Same "let vanilla set
-- it, then override" lever RadArcheryBowReload.lua uses for WeaponReloadType.
--
-- Known, accepted: direct WeaponType.getWeaponType() callers still see HANDGUN. Only two matter --
-- calculateCombatSpeed() x0.77 (IsoGameCharacter.java:10340, melee path only, so it applies solely
-- if you melee with the bow) and retained vehicle steering while aiming (IsoPlayer.java:4372).
--
-- This file is the SOLE owner of the off-hand slot and of the "Weapon" variable. Nothing else in
-- the mod touches either. Data-driven by RadArchery.BowArrows[*].nockedDisplay; a third arrow needs
-- no change HERE -- this file is mesh-agnostic. (If its mesh origin differs from the existing two,
-- it may need its own attachment Bip01_Prop2 tuning on its model block in
-- RadArcheryNockedArrows.txt; that is a script-side concern this handler never touches.) Run
-- tools/nocked-arrow-audit.py after editing the registry -- a bad name here fails silently.

require "RadArcheryRegistry"
require "RadArcheryAnimVars"

-- Debug: set true to trace off-hand swaps in console.txt; false for release.
local DEBUG = false

local FIRING_VAR = "RadArcheryFiring"
local SHOT_VAR   = "RadArcheryBowShot"
local WEAPON_VAR = RadArchery.AnimVars.Weapon
local WEAPON_BOW = "firearm"

-- "Our display arrow is in the off-hand THIS TICK." Read only by the two masking-layer
-- shadow nodes, maskingleft/offhandmask_bow.xml and maskingright/primaryhandmask_bow.xml, which
-- exist to stop another mod's hand mask from re-posing Bip01_Prop1/Bip01_Prop2 -- the bones
-- the bow and the arrow hang from. See those files for the full mechanism.
--
-- It is deliberately NOT the same thing as RadArcheryRangedType == bow. That says "a bow is
-- in the primary hand", which is also true when the player has put something else entirely
-- in the off-hand (Fancy Handwork's Ctrl+hotbar does exactly that). In that case sync()
-- below leaves the slot alone -- it is not ours -- and the other mod's grip for that item is
-- its own business, so the shadow nodes must not fire. This variable is true only while we
-- actually hold the slot, which is precisely when the pose belongs to us.
--
-- A STRING, not a BOOL, matching RadArcheryBowAnim.lua's RadArcheryRangedType. setVariable is
-- overloaded on (String,String), (String,boolean) and (String,float) at the same arity, and
-- the string form is the one proven in this codebase; this mod has been bitten twice by
-- Kahlua picking the wrong overload silently (ItemContainer.AddItem, IsoPlayer.isLocalPlayer).
local NOCKED_VAR = RadArchery.AnimVars.Nocked

-- Set of display item full types, for "is this ours?" tests.
local isDisplayType = {}

for _, e in pairs(RadArchery.BowArrows) do
    if e.nockedDisplay then
        isDisplayType[e.nockedDisplay] = true
    end
end

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function isDisplayItem(item)
    return item ~= nil and item.getFullType ~= nil and isDisplayType[item:getFullType()] == true
end

-- The display item the bow's nocked arrow calls for, or nil. Reads the arrow through the shared
-- resolver rather than off the weapon's AmmoType, which no longer identifies anything.
local function wantedDisplayType(weapon)
    local arrow = RadArchery.loadedArrow(weapon)
    return arrow and arrow.nockedDisplay or nil
end

-- True across the release frame. RadArcheryBowFireSound.lua reads the same two variables: the fire
-- node sets RadArcheryBowShot at TimePc 0.15, the same frame as its AttackCollisionCheck. Hiding on
-- this cue rather than on ammo reaching 0 makes the arrow leave the hand on the frame the projectile
-- spawns instead of a tick later. If you retune the shot frame, that node moves both this and the
-- thwip together.
local function isMidRelease(player)
    return player:getVariableString(FIRING_VAR) == "true"
       and player:getVariableString(SHOT_VAR) == "true"
end

local function sync(player)
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary   = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    local ours      = isDisplayItem(secondary)

    local wantType = nil
    if isBow(primary) and primary:getCurrentAmmoCount() > 0 and not isMidRelease(player) then
        wantType = wantedDisplayType(primary)
    end

    -- The off-hand is ours to claim only when it holds the bow itself (the vanilla two-hand grip),
    -- is empty, or already holds one of our display arrows. If anything else owns that slot -- another
    -- mod, some path we did not foresee -- leave it completely alone, including the Weapon override,
    -- which would be both meaningless and rude there.
    local claimable = ours or secondary == nil or secondary == primary

    if wantType and claimable then
        if not ours or secondary:getFullType() ~= wantType then
            local display = instanceItem(wantType)
            if display then
                player:setSecondaryHandItem(display)
                if DEBUG then print("[RadArchery] off-hand arrow -> " .. wantType) end
            end
        end
        -- setSecondaryHandItem ENDS by writing Weapon from WeaponType.getWeaponType
        -- (IsoGameCharacter.java:4155), which reports "handgun" while our arrow holds the slot.
        -- Compare-then-set, never an unconditional per-tick write -- same discipline as
        -- RadArcheryBowAnim.lua's lastSet cache.
        if player:getVariableString(WEAPON_VAR) ~= WEAPON_BOW then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] forced " .. WEAPON_VAR .. " -> " .. WEAPON_BOW) end
        end
    elseif ours then
        -- Restore the true grip. With the bow still in hand this re-establishes the vanilla
        -- two-hand hold; once it has been unequipped primary is nil and this clears the slot.
        -- Either way setSecondaryHandItem recomputes Weapon correctly on its own, so we do NOT
        -- force it here. It also calls resetEquippedHandsModels() (IsoGameCharacter.java:4154),
        -- which is why this handler never calls that itself.
        player:setSecondaryHandItem(primary)
        if DEBUG then print("[RadArchery] off-hand arrow cleared") end
    end

    -- Published AFTER the branches and read back off the character rather than inferred from
    -- wantType/claimable, so it states what is actually in the slot and cannot drift from it
    -- if instanceItem() returned nil above. Compare-then-set, same discipline as WEAPON_VAR.
    local nocked = isDisplayItem(player:getSecondaryHandItem()) and "true" or "false"
    if player:getVariableString(NOCKED_VAR) ~= nocked then
        player:setVariable(NOCKED_VAR, nocked)
        if DEBUG then print("[RadArchery] " .. NOCKED_VAR .. " -> " .. nocked) end
    end
end

local function onEquip(player, item)
    sync(player)
end

local function onPlayerUpdate(player)
    sync(player)
end

-- Leak guard. dropHandItems() (IsoGameCharacter.java:12003) force-drops BOTH hand items into the
-- world and would strand a display arrow on the ground as a pickup-able fake item. It is reachable
-- from a fall above a light one (IsoGameCharacter.java:2508), tripping over a fence (:14522), a
-- botched sprint-vault landing (ClimbOverFenceState.java:359) and death (IsoPlayer.java:6607).
-- Every dropped item fires onItemFall, so catch ours there and delete the world item. The next
-- sync() re-creates a fresh one if the bow is somehow still nocked -- after a fence trip it will
-- not be, because the bow was dropped too.
local function onItemFall(item)
    if not isDisplayItem(item) then return end
    local world = item:getWorldItem()
    if world then
        local square = world:getSquare()
        if square then square:transmitRemoveItemFromSquare(world) end
    end
    if DEBUG then print("[RadArchery] discarded dropped off-hand arrow") end
end

Events.onItemFall.Add(onItemFall)

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
