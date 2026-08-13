-- Nock a chosen arrow into a bow -- RadArchery's replacement for vanilla's "load rounds" path.
--
-- WHY THIS CLASS EXISTS. A weapon has exactly one AmmoType, and that field is neither synced
-- (SyncHandWeaponFieldsPacket carries no ammoType, :29-70) nor saved (HandWeapon.save writes
-- none, :1612-1730). RadArchery needs six arrows on one bow. Until 2026-08-13 the mod rebound
-- the LIVE AmmoType from client Lua, which works in single-player and cannot work on a server:
-- ISReloadWeaponAction:serverStart -> initVars looks the ammo up by getAmmoType():getItemKey()
-- (:123-126) against the SERVER's copy of the bow, which still holds the script value, finds
-- nothing, and forceCompletes (:167-169). Only carved arrows ever loaded. Single-player never
-- runs serverStart, which is why it never reproduced locally.
--
-- The chosen arrow rides across as a CONSTRUCTOR PARAMETER instead. NetTimedAction.set walks the
-- named parameters of new() and serialises the same-named field off the action object (:41-52);
-- the server rebuilds the action by calling RadArcheryNockAction.new(...) with them (:150-168).
-- No packet of our own, and no ordering to get wrong.
--
-- THREE THINGS HERE ARE LOAD-BEARING AND EVERY ONE OF THEM FAILS SILENTLY:
--   * This file is in lua/shared/, NOT lua/client/. NetTimedAction.parse resolves the class
--     server-side with LuaManager.get(type) (:150); a client-only class leaves action = null and
--     the reload simply never happens on the server.
--   * The derive() name must match the global name, because NetTimedAction.set reads the type
--     off the metatable's "Type" field (:38), which ISBaseObject:derive is what sets.
--   * new()'s parameter `arrowType` must have the same name as the field `o.arrowType`. The
--     serialiser pairs them BY NAME. Rename one and nil crosses to the server: multiplayer
--     breaks, single-player does not, and nothing is logged.
-- tools/arrow-selection-audit.py checks all three.

require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"

RadArcheryNockAction = ISReloadWeaponAction:derive("RadArcheryNockAction")

function RadArcheryNockAction:new(character, gun, arrowType)
    local o = ISReloadWeaponAction.new(self, character, gun)
    o.arrowType = arrowType
    return o
end

-- Find the CHOSEN arrow rather than the bow's AmmoType. This one substitution is the entire
-- multiplayer fix: both sides hold self.arrowType, so the server's lookup finds the same arrow
-- the player picked. Everything else matches vanilla initVars (ISReloadWeaponAction.lua:118-132)
-- exactly -- same getItemCountRecurse, same getSomeType, same self.bullets / self.ammoCount
-- contract -- so update() and loadAmmo() need no change to their arithmetic.
function RadArcheryNockAction:initVars()
    ISReloadWeaponAction.setReloadSpeed(self.character, false)

    if not self.arrowType then return end

    local inv = self.character:getInventory()
    local ammoCount = math.min(inv:getItemCountRecurse(self.arrowType),
                               self.gun:getMaxAmmo() - self.gun:getCurrentAmmoCount())
    if ammoCount <= 0 then return end

    local bullets = inv:getSomeType(self.arrowType, ammoCount)
    if bullets and not bullets:isEmpty() then
        self.bullets = bullets
        self.ammoCount = ammoCount
    end
end

-- Record WHICH arrow is in the bow, in the same breath as the ammo count.
--
-- ORDER MATTERS: the key is set BEFORE delegating, because the syncHandWeaponFields call inside
-- vanilla's loadAmmo (:244) is what carries modData down to the client
-- (SyncHandWeaponFieldsPacket:97, 219-227). Set it afterwards and the client does not learn what
-- it is holding until the next sync, if one ever comes.
--
-- In multiplayer vanilla gates the insertion `if not isClient()` (:199), so this runs
-- server-side, which is exactly what is wanted -- the server is the side whose modData survives.
-- The key is never cleared; see RadArchery.loadedArrow for the two readings it carries.
function RadArcheryNockAction:loadAmmo()
    if self.arrowType then
        self.gun:getModData().RadArchery_loadedArrow = self.arrowType
    end
    ISReloadWeaponAction.loadAmmo(self)
end

-- Bows keep WeaponReloadType = handgun on the item script so the reload LOGIC stays vanilla;
-- only the anim variable is redirected, which is what selects
-- AnimSets/player/actions/LoadBow.xml. This absorbs what lua/client/RadArcheryBowReload.lua did
-- by wrapping the vanilla action -- unnecessary now that bows have an action class of their own,
-- and better here, where it cannot affect a firearm.
function RadArcheryNockAction:start()
    ISReloadWeaponAction.start(self)
    local anim = RadArchery.BowReloadAnim[self.gun:getType()]
    if anim then
        self:setAnimVariable("WeaponReloadType", anim)
    end
end
