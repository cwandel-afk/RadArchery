-- Custom AmmoType registrations for RadArchery. Runs at mod-load before scripts parse.
-- Namespaced id -> loose-rounds item key. base: namespace is blocked for mod types.
AmmoType.register("radarchery:carved_arrow", "Base.CarvedArrow")
AmmoType.register("radarchery:tipped_carved_arrow", "Base.TippedCarvedArrow")
AmmoType.register("radarchery:hunting_arrow", "Base.CarbonHuntingArrow")
