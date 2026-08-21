-- Accept function for the quivers: this mod's arrows, and nothing else.
--
-- PZ accept functions return TRUE to ACCEPT (see vanilla lua/server/Items/AcceptItemFunction.lua).
-- Getting this backwards yields a quiver that takes everything EXCEPT arrows, which reads
-- as a broken container rather than an inverted test. Referenced from the item script as:
--   AcceptItemFunction = AcceptItemFunction.RadArchery_Quiver
--
-- lua/server, NOT lua/shared, AND THE REASON IS NOT THE OBVIOUS ONE. Vanilla's
-- media/lua/server/Items/AcceptItemFunction.lua opens with `AcceptItemFunction = {}` -- a
-- plain assignment that REPLACES the global table, not a merge. LuaManager.LoadDirBase
-- runs "shared" at boot (LuaManager.java:1232) and "server" only at world load
-- (GameLoadingState.java:150 for SP and the MP client, GameServer.java:1454 for the
-- dedicated server), and inside each pass the vanilla files are concatenated ahead of the
-- mod files (LuaManager.java:1180-1182). A definition made from lua/shared is therefore
-- WIPED before the world exists. That shipped: the quiver accepted everything and
-- console.txt filled with
--   no such function "AcceptItemFunction.RadArchery_Quiver"
-- once per attempted transfer. Moving the definition into lua/server puts it after
-- vanilla's reset in the same pass, which is where vanilla puts its own.
--
-- This costs nothing in reach. ItemContainer.isItemAllowed resolves the name through
-- LuaManager.getFunctionObject on whichever host runs the check, and lua/server executes
-- in ALL THREE deployments -- single player, MP client and MP server -- per the two call
-- sites above. It is lua/CLIENT that a dedicated server never runs, not lua/server.
--
-- MATCHED BY TAG, NOT BY AN ITEM LIST. radarchery:arrow sits on exactly the six items in
-- RadArchery.BowArrows and exists as this interop seam (see .claude/rules/item-tags.md), so
-- an arrow added later is accepted with no change here. The off-hand display arrows must
-- never carry the tag, and do not.
--
-- THE TAG IS AN OBJECT, NOT A STRING. InventoryItem.hasTag has exactly two overloads --
-- hasTag(ItemTag...) and hasTag(ItemTag) (InventoryItem.java:3180,3184) -- neither takes a
-- String, and every vanilla Lua call site (e.g. item:hasTag(ItemTag.CHOP_TREE)) passes the
-- constant, not its name. A mod tag has no such constant; RadArchery.ArrowTag, set in
-- registries.lua to the object ItemTag.register("radarchery:arrow") returns, is the only
-- handle to it. Passing the string "radarchery:arrow" here instead would not raise an
-- error and would not match anything -- the quiver would silently refuse every arrow with
-- nothing in console.txt. Do not "simplify" this back to a string.
--
-- THERE IS NO COUNT LIMIT HERE, AND THAT IS DELIBERATE. This function used to end in
-- `container:getItems():size() < quiver.capacity`, a fifteen-arrow cap read from
-- RadArchery.Quivers. It was removed on 2026-08-21 because IT COULD NOT BE ENFORCED IN
-- MULTIPLAYER AND ITS ONE-SIDED ENFORCEMENT WAS ITSELF THE BUG:
--
--   ISInventoryTransferAction:isValid() opens its multiplayer branch with `if isClient()`
--   and RETURNS TRUE at :75 -- ahead of the hasRoomFor call at :110 and the isItemAllowed
--   call at :117. So on an MP client a drag NEVER consults this function at all, and the
--   quiver quietly filled past its own cap (a real session reached 20 arrows).
--
--   RadArchery.stowArrow, meanwhile, runs under `if not isClient()` and DOES consult it. So
--   the un-nock path honoured a cap the drag path ignored: once a quiver was overfilled by
--   dragging, every returned arrow was refused and went to the main inventory instead --
--   which is exactly the symptom the quiver was built to remove.
--
-- Capacity is now the container's own `Capacity =` weight budget, which the engine applies
-- on every path that respects any limit at all, so no rule of ours can be half-applied. The
-- number that results is in LeatherQuiver.txt. RadArchery.Quivers remains the registry of
-- WHICH worn items are quivers; it no longer carries a count.

require "RadArcheryRegistry"

AcceptItemFunction = AcceptItemFunction or {}

function AcceptItemFunction.RadArchery_Quiver(container, item)
    if container == nil or item == nil then return false end
    return item:hasTag(RadArchery.ArrowTag)
end
