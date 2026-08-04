-- Shared registry for RadArchery. The archery client handlers read these tables and
-- never need to change when you add a bow or arrow — just edit the data here.
--
-- The crossbow was removed from the mod on 2026-08-03, to return later as its own update.
-- RadArchery.Crossbows and its three client handlers went with it; see that commit for the
-- profile shape (recoverChance / bolt / reloadAnim) if you are restoring it.

RadArchery = RadArchery or {}

-- Bows: arrow types the dynamic-binding handler (lua/client/RadArcheryBow.lua) can load.
--   ammoType      -> the registered AmmoType id (see registries.lua)
--   item          -> full item key dropped on recovery / counted in inventory
--   recoverChance -> % chance the fired arrow is recoverable from a zombie hit
--   minBonus/maxBonus -> flat damage added to the bow's Min/MaxDamage while this arrow is bound
--   nockedDisplay -> display-only Type = Weapon item shown in the OFF-HAND while this arrow is
--                    nocked (lua/client/RadArcheryNockedArrow.lua). Never lootable, never in a
--                    container. A typo here fails silently -- run tools/nocked-arrow-audit.py.
RadArchery.BowArrows = {
    wooden  = { ammoType = "radarchery:wooden_arrow",  item = "Base.WoodenArrow",        recoverChance = 20, minBonus = 0.0, maxBonus = 0.0, nockedDisplay = "Base.NockedArrowWooden" },
    hunting = { ammoType = "radarchery:hunting_arrow", item = "Base.CarbonHuntingArrow", recoverChance = 45, minBonus = 0.3, maxBonus = 0.5, nockedDisplay = "Base.NockedArrowHunting" },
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
