-- The anim variables this mod's nodes are selected on, and the addVariableToSyncList calls that
-- make them exist on OTHER players' screens at all. lua/shared, because the SERVER must register
-- them too. The names live here so no handler can misspell one. See animation-variable-sync.md.

require "RadArcheryRegistry"

RadArchery.AnimVars = {
    -- "bow" while a bow-like item (RadArchery.BowLike) is in the primary hand, else "none".
    RangedType = "RadArcheryRangedType",
    -- Vanilla's weapon-class key: "firearm" for the grip, ProneWeaponValue while prone.
    Weapon     = "Weapon",
    -- "true" while OUR display arrow is the off-hand item. Read only by the masking shadow nodes.
    Nocked     = "RadArcheryNocked",
    -- The crossbow's LOOK index as a string; observers map it to a model index and a rail bolt.
    CrossbowLook = "RadArcheryCrossbowLook",
    -- The slingshot's held look as "0" (Rest) or "1" (Drawn); "" with no slingshot in hand.
    -- Nodes aim_/sneakAim_/strafeRifle_slingshot.xml, FirearmEmptySingle_Slingshot.xml gate on it
    -- STRNEQ "" (slingshot in hand): keep it non-empty while one is held; rename in those XML too.
    SlingshotLook = "RadArcherySlingshotLook",
}

-- Registered in a fixed order so the audit can assert the list rather than a set.
RadArchery.SyncedAnimVars = {
    RadArchery.AnimVars.RangedType,
    RadArchery.AnimVars.Weapon,
    RadArchery.AnimVars.Nocked,
    RadArchery.AnimVars.CrossbowLook,
    RadArchery.AnimVars.SlingshotLook,
}

-- Unguarded and at load, both deliberately (animation-variable-sync.md).
for _, key in ipairs(RadArchery.SyncedAnimVars) do
    addVariableToSyncList(key)
end
