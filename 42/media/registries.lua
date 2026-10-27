-- Custom AmmoType registrations for RadArchery. Runs at mod-load before scripts parse.
-- Namespaced id -> loose-rounds item key. base: namespace is blocked for mod types.
AmmoType.register("radarchery:carved_arrow", "Base.RadCarvedArrow")
AmmoType.register("radarchery:metal_tipped_arrow", "Base.RadMetalTippedArrow")
AmmoType.register("radarchery:pinpoint_carbon_arrow", "Base.RadPinpointCarbonArrow")
AmmoType.register("radarchery:fletched_arrow", "Base.RadFletchedArrow")
AmmoType.register("radarchery:stone_tipped_arrow", "Base.RadStoneTippedArrow")
AmmoType.register("radarchery:bone_tipped_arrow", "Base.RadBoneTippedArrow")
AmmoType.register("radarchery:bodkin_arrow", "Base.RadBodkinArrow")
AmmoType.register("radarchery:broadhead_arrow", "Base.RadBroadheadArrow")
AmmoType.register("radarchery:bullet_point_carbon_arrow", "Base.RadBulletPointCarbonArrow")
AmmoType.register("radarchery:broadhead_carbon_arrow", "Base.RadBroadheadCarbonArrow")
AmmoType.register("radarchery:firecracker_arrow", "Base.RadFirecrackerArrow")
AmmoType.register("radarchery:crossbow_bolt", "Base.RadFletchedBolt")
AmmoType.register("radarchery:marble", "Base.RadMarble")
AmmoType.register("radarchery:shotgun_primer", "Base.RadShotgunPrimer")
AmmoType.register("radarchery:ball_bearing", "Base.RadBallBearing")
AmmoType.register("radarchery:slingshot_rock", "Base.RadSlingshotRock")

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
--
-- The returned object is kept, not just the id: InventoryItem.hasTag takes an ItemTag object,
-- not a String -- both overloads are hasTag(ItemTag...) and hasTag(ItemTag)
-- (InventoryItem.java:3180,3184) -- and every vanilla Lua call site passes an ItemTag constant.
-- A mod tag has no such constant, so the object register() returns is the only handle to it.
-- Same reason the body location below keeps its returned object.
RadArchery = RadArchery or {}
RadArchery.ArrowTag = ItemTag.register("radarchery:arrow")

-- Custom body location for the quiver's display arrows. Same slot and the same lifecycle
-- as the AmmoType and ItemTag registrations above: ModRegistries.init() runs this file
-- through LuaManager.RunLua before ScriptManager.Load() parses item scripts, so the
-- location exists by the time a `BodyLocation =` field names it.
--
-- THIS IS THE ONLY PLACE THIS MAY BE CALLED. Registry.register throws
-- IllegalArgumentException on a duplicate id (Registry.java:36-40), so a second
-- registration anywhere would be a hard crash at boot rather than a warning.
--
-- The returned OBJECT is kept, not just the string: BodyLocationGroup.getOrCreateLocation,
-- IsoGameCharacter.getWornItem and setWornItem all take an ItemBodyLocation, and there is
-- no string lookup reachable from Lua. RadArcheryRegistry.lua opens with the same
-- `RadArchery = RadArchery or {}`, so load order between the two files does not matter.
--
-- Namespaced for the same reason the tag above is: RegistryReset refuses the base
-- namespace for mods, and a bare name silently becomes base:<name>, which is nothing.
-- Never guarded -- a missing engine method must fail loudly.
RadArchery.QuiverBodyLocationId = "radarchery:quiverarrows"
RadArchery.QuiverBodyLocation = ItemBodyLocation.register("radarchery:quiverarrows")

-- The two character-creation traits (scripts/characters/RadArcheryTraits.txt). A trait script
-- names its trait with `CharacterTrait = <id>`, which CharacterTraitDefinitionScript resolves
-- with Registries.CHARACTER_TRAIT.get -- a plain map get that returns NULL for an unregistered
-- id. CharacterTraitDefinition.<init> then calls getName() on that null: an NPE at script
-- parse, and the trait never exists. Registering here prevents it: ModRegistries.init() runs
-- this file before ScriptManager.Load() on both the client and the dedicated server, and the
-- server must know the ids to resolve the ones CreatePlayerPacket sends, or applyTraits skips
-- them silently and the character spawns with no boost.
--
-- Namespaced because the register call goes through RegistryReset.createLocation, which
-- refuses the base namespace for mods (registerBase is private). THIS IS THE ONLY PLACE THESE
-- MAY BE CALLED -- Registry.register throws on a duplicate id. Never guarded.
--
-- The script cannot read these constants, so RadArcheryTraits.txt spells the same two strings;
-- change both or neither. Each trait sets Texture to a vanilla icon: the default lookup would
-- be media/ui/Traits/trait_<id path>.png, which the mod does not ship.
RadArchery.AmateurArcherTraitId = "radarchery:amateur_archer"
RadArchery.AmateurArcherTrait = CharacterTrait.register(RadArchery.AmateurArcherTraitId)
RadArchery.BowyerTraitId = "radarchery:bowyer"
RadArchery.BowyerTrait = CharacterTrait.register(RadArchery.BowyerTraitId)
