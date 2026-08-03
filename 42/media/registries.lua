-- Custom AmmoType registrations for RadArchery. Runs at mod-load before scripts parse.
-- Namespaced id -> loose-rounds item key. base: namespace is blocked for mod types.
-- radarchery:crossbow_bolt was removed with the crossbow on 2026-08-03; re-register it
-- alongside the item when the crossbow comes back.
AmmoType.register("radarchery:wooden_arrow", "Base.WoodenArrow")
AmmoType.register("radarchery:hunting_arrow", "Base.CarbonHuntingArrow")
