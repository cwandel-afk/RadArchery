-- Custom AmmoType registrations for RadArchery. Runs at mod-load before scripts parse.
-- Namespaced id -> loose-rounds item key. base: namespace is blocked for mod types.
AmmoType.register("radarchery:crossbow_bolt", "Base.CrossbowBolt")
AmmoType.register("radarchery:wooden_arrow", "Base.WoodenArrow")
AmmoType.register("radarchery:hunting_arrow", "Base.CarbonHuntingArrow")
