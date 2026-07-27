-- Custom AmmoType registrations for RadGunMod. Runs at mod-load before scripts parse.
-- Namespaced id -> loose-rounds item key. base: namespace is blocked for mod types.
AmmoType.register("radgunmod:crossbow_bolt", "Base.CrossbowBolt")
AmmoType.register("radgunmod:wooden_arrow", "Base.WoodenArrow")
AmmoType.register("radgunmod:hunting_arrow", "Base.CarbonHuntingArrow")
