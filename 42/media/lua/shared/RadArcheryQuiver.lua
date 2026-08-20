-- Accept function for the quivers: only this mod's arrows, and only up to the quiver's
-- own capacity.
--
-- PZ accept functions return TRUE to ACCEPT (see vanilla lua/server/Items/AcceptItemFunction.lua).
-- Getting this backwards yields a quiver that takes everything EXCEPT arrows, which reads
-- as a broken container rather than an inverted test. Referenced from the item script as:
--   AcceptItemFunction = AcceptItemFunction.RadArchery_Quiver
--
-- lua/shared, NOT lua/server where vanilla keeps its own. ItemContainer.java:300 resolves
-- and calls this on whichever host performs the transfer, which includes the client UI,
-- and lua/server never executes on a dedicated-server client. The quivers cut on
-- 2026-08-07 had this right.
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
-- THE COUNT LIMIT LIVES HERE, NOT IN THE SCRIPT. `Capacity =` is a WEIGHT budget: an arrow
-- weighs 0.025, so any Capacity large enough to be useful admits hundreds. The real number
-- is RadArchery.Quivers[<type>].capacity and is read from the registry, never repeated.

require "RadArcheryRegistry"

AcceptItemFunction = AcceptItemFunction or {}

function AcceptItemFunction.RadArchery_Quiver(container, item)
    if container == nil or item == nil then return false end
    if not item:hasTag(RadArchery.ArrowTag) then return false end

    -- Which quiver is this? getContainingItem() is the quiver item itself; getType() is the
    -- unqualified id ("LeatherQuiver"), which is how RadArchery.Quivers is keyed.
    local owner = container:getContainingItem()
    if owner == nil then return false end

    local quiver = RadArchery.Quivers[owner:getType()]
    -- An unknown container carrying this accept function is a wiring mistake, not a player
    -- action. Refuse rather than fall back to unlimited: a quiver that silently ignores its
    -- own limit is the failure this file exists to prevent.
    if quiver == nil then return false end

    -- ItemContainer has getItemCount(String) and getItemCount(ItemKey), no zero-argument
    -- form (ItemContainer.java:2880-2892). getItems():size() -- ArrayList, not a Lua table,
    -- so :size() and not # -- counts everything actually present, which is the honest
    -- answer to "is there room" since nothing but arrows should ever be in here anyway.
    return container:getItems():size() < quiver.capacity
end
