-- Custom AmmoType registrations for RadArchery. Runs at mod-load before scripts parse.
-- Namespaced id -> loose-rounds item key. base: namespace is blocked for mod types.
AmmoType.register("radarchery:carved_arrow", "Base.CarvedArrow")
AmmoType.register("radarchery:tipped_carved_arrow", "Base.TippedCarvedArrow")
AmmoType.register("radarchery:hunting_arrow", "Base.CarbonHuntingArrow")
AmmoType.register("radarchery:fine_carved_arrow", "Base.FineCarvedArrow")
AmmoType.register("radarchery:stone_tipped_arrow", "Base.StoneTippedArrow")
AmmoType.register("radarchery:bone_tipped_arrow", "Base.BoneTippedArrow")

-- Custom ItemTag registrations. Same slot, same reason: ModRegistries.init() runs this file
-- before ScriptManager.Load(), so a tag registered here exists by the time an item script's
-- `Tags =` field is read. Item.doParam resolves that field with ItemTag.get (Item.java:2829),
-- a plain registry lookup that returns NULL for an unregistered name -- and HashSet.add takes
-- the null without a word. An unregistered tag is not an error, it is an item holding a null
-- tag: hasTag() false forever, and an NPE in ItemFilterScript.java:201 whenever a tag-based
-- item filter iterates it. The base: namespace is refused for mods (RegistryReset throws), so
-- the id must stay namespaced here AND in every Tags field that names it -- a bare `arrow`
-- resolves to base:arrow, which is nothing.
--
-- This tag replaced base:ammo on the six arrows. That tag's ONLY consumer game-wide is vanilla
-- craftRecipe GatherGunpowder, which takes `item 1 tags[base:ammo] mode:destroy` -- so every
-- arrow in the mod could be turned into gunpowder by anyone holding pliers. Nothing else reads
-- base:ammo: ItemTag.AMMO has no engine consumer at all. tools/item-tag-audit.py guards both
-- halves of this.
ItemTag.register("radarchery:arrow")
