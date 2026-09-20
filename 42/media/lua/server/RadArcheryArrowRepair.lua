-- Repairing a broken arrow: a Fletching roll in the recipe's own OnCreate hook, which cannot
-- veto a craft -- so a failed roll REMOVES the arrow the engine already created and added to
-- the crafter's inventory. See arrow-crafting.md and arrow-recovery.md.

require "RadArcheryRegistry"

-- NO isClient() guard: luaCallOnCreate already runs only under the gate recoveryRunsHere() uses.
function RadArchery.repairArrowOnCreate(data, character)
    if data == nil or data.getFirstCreatedItem == nil then return end
    local created = data:getFirstCreatedItem()
    if created == nil then return end

    -- luaCallOnCreate() passes NO character (CraftRecipeData.java:460 -> the null overload); only
    -- the unattended workstation systems take that path, but fall back rather than roll at 0.
    if character == nil and data.getCharacter ~= nil then character = data:getCharacter() end

    local fletching = 0
    if character and character.getPerkLevel and Perks and Perks.Fletching then
        fletching = character:getPerkLevel(Perks.Fletching)
    end

    local chance = RadArchery.arrowRepairChance(fletching)
    -- ZombRand(100) is 0..99, matching the recovery roll: 0 never succeeds, 100 always does.
    if ZombRand(100) >= chance then
        -- The broken arrow and the cordage were already spent; a failure leaves nothing behind.
        created:Remove()
    end
end
