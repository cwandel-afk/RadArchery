-- Shared registry for RadArchery. The archery client handlers read these tables and
-- never need to change when you add a bow/crossbow/arrow — just edit the data here.

RadArchery = RadArchery or {}

-- Crossbows: gun item type (getType()) -> per-crossbow profile.
--   * lua/client/RadArcheryCrossbow.lua rolls bolt recovery on each zombie hit:
--       recoverChance -> % chance the fired bolt is recoverable from that hit
--       bolt          -> full item key of the bolt dropped on recovery
--   * lua/client/RadArcheryCrossbowReload.lua + RadArcheryCrossbowUnload.lua give the
--     crossbow custom reload/unload anims via the "WeaponReloadType" redirect ("crossbow"
--     -> AnimSets/player/actions/LoadCrossbow.xml / UnloadCrossbow.xml).
RadArchery.Crossbows = {
    Crossbow = {
        recoverChance = 35,
        bolt          = "Base.CrossbowBolt",
        reloadAnim    = "crossbow",
    },
}

-- Bows: arrow types the dynamic-binding handler (lua/client/RadArcheryBow.lua) can load.
--   ammoType      -> the registered AmmoType id (see registries.lua)
--   item          -> full item key dropped on recovery / counted in inventory
--   recoverChance -> % chance the fired arrow is recoverable from a zombie hit
--   minBonus/maxBonus -> flat damage added to the bow's Min/MaxDamage while this arrow is bound
RadArchery.BowArrows = {
    wooden  = { ammoType = "radarchery:wooden_arrow",  item = "Base.WoodenArrow",        recoverChance = 20, minBonus = 0.0, maxBonus = 0.0 },
    hunting = { ammoType = "radarchery:hunting_arrow", item = "Base.CarbonHuntingArrow", recoverChance = 45, minBonus = 0.3, maxBonus = 0.5 },
}

-- Order the handler tries when auto-picking which arrow to bind while the bow is empty:
-- first match found in the player's inventory wins. The LAST entry is also the fallback.
RadArchery.BowArrowPreference = { "hunting", "wooden" }

-- All bow item types (getType()) handled by RadArcheryBow.lua. ADD EVERY NEW BOW.
RadArchery.Bows = {
    MakeshiftBow   = true,
    DiamondEdge320 = true,
    HoytCarbonRX7  = true,
}

-- Bow reload animation redirect: bow item type -> the "WeaponReloadType" anim-variable
-- value RadArcheryBowReload.lua forces during reload ("bownock" -> LoadBow.xml). Bows keep
-- WeaponReloadType = handgun on their item script; this parallel table adds the nock anim.
RadArchery.BowReloadAnim = {
    MakeshiftBow   = "bownock",
    DiamondEdge320 = "bownock",
    HoytCarbonRX7  = "bownock",
}
