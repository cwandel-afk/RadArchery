# CLAUDE.md — RadArchery

Standalone Build 42 archery mod (id: `RadArchery`), extracted from RadGunMod on 2026-07-27.
No dependency on RadGunMod. Item IDs stay in `module Base`.

## Contents
**Seventeen bow items, but only five distinct bows** -- the two compound tiers each ship in seven
colors. Plus three arrows and two arrow-only quivers.

Three bows are the **carved line** -- Crude Carved Bow, Carved Bow, Fine Carved Bow -- crafted
with the vanilla **Carving** skill at levels 1 / 4 / 9 and craft-only, in no loot table. The other
two are the **compound line** -- Compound Bow and Heavy Compound Bow -- loot-only, and the only
lootable bows. Each compound tier exists in Red, Blue, Green, Tan, White, Black and Yellow
(`CompoundBow<Color>` and `CompoundBowHeavy<Color>`, added 2026-08-07). **The colors are purely
cosmetic** -- every color within a tier is mechanically identical, sharing one mesh and differing
only by texture. When rebalancing a tier, change every one of its seven scripts and seven registry
rows together; the audit fails on any you miss.

**The compound line was rebuilt on 2026-08-06.** `DiamondEdge320` and `HoytCarbonRX7` were
removed entirely; they were stat blocks wearing the crossbow's art because no compound-bow mesh
existed. Their replacements sit on real meshes and are structured for cosmetic **color
variants**: one mesh per tier, one texture per color. Existing saves holding either removed item
lose it -- accepted.

The carved line replaced the single `MakeshiftBow` on
2026-08-06, along with `WoodenArrow` -> `CarvedArrow` and the AmmoType rename
`radarchery:wooden_arrow` -> `radarchery:carved_arrow`. The carved curve trades power for
durability: Fine outlasts the mid compound bow (~400 shots vs ~360) while staying under it on
damage, range and accuracy. Data-driven by `RadArchery.Bows` /
`RadArchery.BowArrows` / `RadArchery.BowArrowPreference` / `RadArchery.BowReloadAnim` in
`lua/shared/RadArcheryRegistry.lua`. AmmoTypes registered in `42/media/registries.lua` under the
`radarchery:` namespace.

**The crossbow was removed on 2026-08-03** to return later as its own update. Gone with it: the
`Crossbow` and `CrossbowBolt` items, `Load`/`UnloadCrossbow.xml`, `Bob_Reload_Crossbow.glb`, the
three `RadArcheryCrossbow*.lua` handlers, `RadArchery.Crossbows`, the `radarchery:crossbow_bolt`
AmmoType, the bolt recipe, its loot and tooltips, and the `CrossbowFire` sound event. Its **art
stayed**, because the bows and arrows borrow it — see the model note below.

## Key mechanics
- **The quiver whitelist is a hardcoded parallel list.** `RadArcheryQuiver.lua`'s `ALLOWED` table
  names arrow types directly, with nothing tying it to `RadArchery.BowArrows`. Renaming an arrow
  and missing it is silent and total — `AcceptItemFunction` returning false just makes both
  quivers refuse the arrow, logging nothing. `tools/nocked-arrow-audit.py` now cross-checks the
  two; that check exists because the rename on 2026-08-06 nearly shipped this bug.
- **`Recipes.json` is load-bearing for the crafting menu.** `CraftRecipe.Load` resolves a recipe's
  display name via `Translator.getRecipeName` at parse time (`CraftRecipe.java:363`), which
  returns the raw key on a miss (`Translator.java:560-571`). The mod shipped without the file
  until 2026-08-06, so its recipes read as `MakeMakeshiftBow` in-game. Add a key for every new
  recipe.
- **No carve recipe uses `RecipeCodeOnCreate.minorCondition`.** Its `max(ConditionMax *
  (condPerc/100), ConditionMax/2)` floor (`RecipeCodeOnCreate.java:1061-1064`) dominates at low
  skill and silently capped a level-1 Crude Carved Bow at 2/3 condition and a level-4 Carved Bow
  at 3-4/5, both well under the shot counts this line is designed around. Do not add it back for
  "vanilla flavour" — durability is the carved line's whole identity.
- **Dynamic arrow binding:** `lua/client/RadArcheryBow.lua` binds an AmmoType to the bow from
  inventory (prefers the hunting arrow) and applies the hunting-arrow damage bonus (reset-then-apply).
- **Nocked arrow in the off-hand:** `lua/client/RadArcheryNockedArrow.lua` puts a display-only
  `Type = Weapon` arrow (`Base.NockedArrow{Wooden,Hunting}`, mapped by
  `RadArchery.BowArrows[*].nockedDisplay`) into the SECONDARY hand while a bow has ammo, because
  `ModelManager` draws `Bip01_Prop2` only when the secondary item is a different object from the
  primary (`ModelManager.java:707`) and renders a non-weapon there only under `overrideHandModels`
  (`:746`). `overrideSecondaryHandModel` cannot be reached from Lua — public field, no setter, and
  every reflection global is `Core.debug`-gated (`LuaManager.java:6588`). **Occupying the off-hand
  breaks `WeaponType`'s `inv1 == inv2` identity check and demotes the bow to `HANDGUN`
  (`WeaponType.java:105-109`), which fails the `Weapon == firearm` gate on all 16 bow nodes**, so
  the handler compares and, only when it has drifted, sets `Weapon` back to `firearm` (never an
  unconditional per-tick write); that holds because the variable is
  backed by the stored field `weaponT` and is recomputed only on hand-item changes, `BaseAction`
  start/stop, save load and teleport (`IsoPlayer.java:3812`). Accepted side effects: melee
  `calculateCombatSpeed()` ×0.77 and retained vehicle steering while aiming. The arrow hides on the
  `RadArcheryBowShot` release cue, not on ammo count, so it leaves the hand on the frame the
  projectile spawns. `Events.onItemFall` deletes the display item if `dropHandItems()` ever throws
  it on the ground. **`Type = Weapon` items need `WeaponSprite`, not just `StaticModel`:**
  `HandWeapon.getStaticModel()` is `staticModel != null ? staticModel : weaponSprite`, but
  `HandWeapon.staticModel` is never assigned anywhere in the class — `Item.java`'s weapon-creation
  block calls `setWeaponSprite(...)` but never `setStaticModel(...)`. Omitting `WeaponSprite` makes
  `getStaticModel()` return null, which NPEs every frame inside `ModelManager.addStatic` →
  `ScriptManager.getItemName(null)` and makes the game unusable — this crashed the game during
  testing before `WeaponSprite` was added. `tools/nocked-arrow-audit.py` now enforces `WeaponSprite`
  on both nocked-arrow items. **Alignment is done in the animation clips, not the attachment:** the
  arrow's `attachment Bip01_Prop2` block in `RadArcheryNockedArrows.txt` is intentionally all zeros
  — the 18 `Bob_Rad*_Bow` clips were re-exported so the hand meets the arrow at the bone origin
  instead. This is a deliberate exception to the workspace's usual "fix fit on the attachment,
  never by re-exporting" rule: a static offset can't fit idle, aim and run at once when the hand's
  position relative to the bone moves throughout the clip, so only re-exporting the clips could fix
  it. Do not "correct" those zeros back toward tuned values for these two arrows. (A future third
  arrow with a different mesh origin is the one case where a non-zero `Bip01_Prop2` is correct —
  tune it on that arrow's own model block, which cannot disturb these two.) Run `python tools/nocked-arrow-audit.py`
  after touching the registry — a bad `nockedDisplay` name fails silently. MULTIPLAYER UNVERIFIED.
- **Recovery:** arrows/bolts have a per-hit `recoverChance`; the recovered item is the same one fired.
- **Quivers:** worn on `base:fannypackback` (coexists with a backpack), restricted to arrows via
  `AcceptItemFunction.RadArchery_Arrows` in `lua/shared/RadArcheryQuiver.lua`.
- **Anim redirects:** bows keep `WeaponReloadType = handgun` on the item script; the reload/unload
  handlers force `WeaponReloadType = bownock`, which selects `AnimSets/player/actions/LoadBow.xml`
  and `UnloadBow.xml` (the unload plays the reload clip reversed via `m_AnimReverse`).
- **Shared art keeps crossbow names:** `model Crossbow` and `model CrossbowBolt` live in
  `scripts/models/RadArcheryModels.txt`, moved there when the crossbow items were deleted.
  `model Crossbow` is no longer referenced by any item as of 2026-08-06 -- the two compound bows
  that used it were removed -- and is kept only for the crossbow's return. `model CrossbowBolt`
  is still live: `CarbonHuntingArrow` uses it, and both arrows use the `Item_CrossbowBolt` icon.
  They are art identifiers now, not evidence a crossbow exists. When the crossbow returns, reuse
  those blocks — redefining them in its own script would collide. The three carved bows are the
  exception: they carry their own meshes (`CarvedBow_Crude` / `CarvedBow` / `CarvedBow_Fine`) and,
  since 2026-08-06, their own icons. `Icon = X` resolves to `textures/Item_X.png`, so
  `Icon = CarvedBow_Crude` reads `Item_CarvedBow_Crude.png` — the `Item_` prefix belongs to the
  filename only and must never appear in the field. A missing icon file is silent: the item shows
  a blank slot, no error.
- **Compound bow color variants are separate items, one script file each.** `ModelScript` holds a
  single `textureName` (`scripting/objects/ModelScript.java:27`) -- there is no texture-choice
  list -- so one color means one `model` block, and one `model` block means one `item`. Colors
  within a tier share a mesh and differ only by texture, and are mechanically identical;
  **`tools/archery-skill-audit.py` requires each bow's script file to be named `<ItemID>.txt`**
  (it globs `scripts/bows/*.txt` and fails on any stem missing from `RadArchery.Bows`, :380-387),
  so never put two bow items in one file. Naming: item `CompoundBow[Heavy]<Color>`, mesh
  `CompoundBow[_Heavy]`, texture `CompoundBow[_Heavy]_<Color>`, icon field the same as the
  texture, display name "`<Color>` \[Heavy\] Compound Bow". Seven colors ship per tier: Red,
  Blue, Green, Tan, White, Black, Yellow. **Adding a color:** drop the two PNGs, copy the tier's
  existing script file and change the item name, display name, icon and texture, add one row to
  each of `RadArchery.Bows` / `BowReloadAnim` / `BowArcheryScaling`, add ONE translation key
  (`ItemName_Base.<ItemID>`), and add ONE loot line. Copy the tuned attachment offsets from the
  tier's existing variant; do not re-derive them.
  - **Tooltips are shared per tier, not per item.** All seven normal colors set
    `Tooltip = Tooltip_CompoundBow` and all seven heavy colors `Tooltip = Tooltip_CompoundBowHeavy`.
    The engine only requires the field to match *some* key in `Tooltip.json` — the key need not be
    named after the item — and the colors are mechanically identical, so per-color tooltips would
    be fourteen copies of two sentences waiting to drift. Do not "fix" this to match the
    `Tooltip_<ItemName>` convention the other items use.
  - **Loot weights cannot be split between colors — put each color in ONE list instead.** A weight
    is an integer with a floor of 1: `ItemPickerJava.java:437` reads `weightChance` via
    `rawgetInt` (so `2/7` truncates to `0`) and `:764` clamps anything `<= 0` back up to `1`. Every
    color therefore costs a whole weight point, and the only lever left is *which* list it appears
    in. Each color is in exactly one of `PawnShopGuns` (Red, Green, Tan, Black) or `GunStoreCases`
    (Blue, White, Yellow); adding a color to both doubles it against every other color and inflates
    the tier. Normal stays weight 2 and heavy weight 1, which preserves the 2:1 ratio making the
    heavy bow the rarer find. An earlier version of this file told you to split the weights — that
    advice was impossible to follow and has been removed.
- **Bow node names shadow vanilla:** every bow node under `AnimSets/player/` (idle, walk, run,
  sprint, the four sneak states, both strafe nodes, aim, aim-strafe and both fire nodes) sets
  `<m_Name>` to the **exact** vanilla node name it shadows — `IdleRifle`, `walkrifle`, `runRifle`,
  `strafeRifle`, `FirearmSingle` and so on — while keeping its own `*_bow.xml` **filename**. This is
  required, not cosmetic: `AnimNode.findTransitionTo` matches a transition's `m_Target` against the
  **destination node's `m_Name`** (`AnimNode.java:224`), not against a state or a folder. A bow node
  with a unique name would never be the target of any transition, so every state change into it
  would silently degrade to a raw crossfade at `m_BlendTime` and each transition's clip, blend times
  and speed scale would be discarded. Sharing the name is safe because node identity is
  `parentState` + `name` (vanilla itself reuses `aim_rifle` in both `aim/` and `aim-strafe/`), and
  selection is priority then condition count (`AnimNode.compareSelectionConditions`), so `m_Priority
  10` + `RadArcheryRangedType == bow` wins for bows and the vanilla node stays the fallback for
  every other firearm. When adding a bow node, read the target `<m_Name>` out of the vanilla XML —
  several vanilla names differ in case from their filename. The `actions/` reload nodes are the
  exception: they are picked by a `WeaponReloadType` condition, never by a transition target, so
  their distinct names (`LoadBow`, `UnloadBow`, …) are load-bearing and must stay unique.
- **Anim state variables:** `RadArcheryRangedType` (set by `RadArcheryBowAnim.lua`, gates every bow
  node: idle, walk, run, sprint, the four sneak states, both strafe nodes, aim and fire),
  `RadArcheryFiring` and `RadArcheryBowShot` (fire bracket + release cue, both read by
  `RadArcheryBowFireSound.lua`). Each is set in the AnimSets XML and read in Lua — rename in both
  places together if ever changed.
- **Anim clips:** the `Bob_Rad*` set in `42/media/anims_X/Bob/`. The engine resolves a clip by its
  INTERNAL action name, not its filename, and merges every clip in a `.glb` into one global map — so
  internal name must equal filename on every export. `RadArcheryBowFireLock.lua` was deleted on
  2026-08-03 when the fire node moved to an upper-body mask. Run `python tools/anim-audit.py` to
  check every node reference resolves without launching the game; it also verifies each mod clip's
  internal name and duration.
- **Never export a held pose as a single keyframe.** A zero-duration clip breaks any blend space it
  sits in: `AnimLayer.findSyncTrack` (`AnimLayer.java:1047`) picks the highest-weight track as the
  sync track without checking duration, `getCurrentTimeFraction()` then returns `0/0 = NaN`, and
  `AnimLayer.java:340` forces every other looping track in the layer to that NaN time — the skeleton
  collapses. Give a static pose two identical keyframes spanning the usual 0.667s. `Bob_RadBow_Aim`
  shipped with one keyframe and collapsed the character's upper body when strafing while aiming;
  `tools/anim-audit.py` now fails on any zero-duration clip.
- **Sound quirk:** custom `file=` clips must be played with `player:playSoundLocal()`, never the
  world-emitter `playSound()` path, which does not reliably resolve mod clips. That is why every bow
  sets `SwingSound = null` and routes its thwip through `RadArcheryBowFireSound.lua` instead — the
  engine would also fire `SwingSound` at the animation's start rather than a chosen frame. Sounds
  live in `scripts/sounds/radarchery_sounds.txt`: `BowRelease` → `media/sound/BowReleaseSound.ogg`.
- **Archery skill:** a custom ten-level perk declared in `42/media/perks.txt`, the only entry
  point the engine offers (`CustomPerks.init` reads `<mod>/<version>/media/perks.txt`,
  `CustomPerks.java:25-42`, then publishes it to the Lua `Perks` table, `:64-71`). `parent =
  Firearm` is what groups it beside Aiming and Reloading — `ISCharacterInfo.loadPerk` buckets
  by `getParent()`. XP persists by perk id with no save code (`IsoGameCharacter.java:18316`).
  **It fully replaces Aiming for bows**, in two halves. (1) `lua/server/RadArcheryXP.lua`
  removes vanilla's `xpUpdate.onWeaponHitXp` listener and registers a wrapper: bows award
  Archery, everything else is delegated to the original function untouched. Vanilla awards
  ranged XP from **Lua**, not Java — `XP.AddXP(HandWeapon, int)` is `@Deprecated` and empty
  (`IsoGameCharacter.java:18309`) — which is the only reason this is interceptable. Do not
  "simplify" it to subtracting the Aiming XP back: vanilla's award can cross a level
  threshold and fire `LevelPerk` plus the level-up sound (`:18239-18250`), so a compensating
  negative award produces a phantom Aiming level-up on every bow hit near a threshold.
  Removal is by stored reference (`RadArchery._xpWrapper`), never a boolean guard, because
  reloading vanilla's `XpUpdate.lua` re-adds its listener — a guard that made us skip would
  leave both registered and double every gun's Aiming XP. (Reloading it takes
  `/reloadlua "XpUpdate.lua"`; a bare `/reloadlua` cannot do this — see Testing below.) (2)
  `lua/client/RadArcheryAiming.lua` zeroes the bow's four `AimingPerk*` fields and folds an
  Archery-scaled bonus into `HitChance` / `CriticalChance` / `MaxRange` instead. Only those
  three Aiming effects route through per-weapon fields (`CombatManager.java:2652`,
  `IsoPlayer.java:3854`, `HandWeapon.java:966`); recoil, sway, sight range and the wind
  penalty read Aiming off the **character** and cannot be reached from Lua, so a
  rifle-trained character still holds a bow marginally steadier — accepted, not a bug.
  **The `MaxRange` fold also leaks into target ACQUISITION, not just firing range — a
  deliberate, user-approved divergence from vanilla, not a bug to "fix" later.** Vanilla's
  `AimingPerkRangeModifier` only ever enters play through the owner-aware
  `HandWeapon.getMaxRange(owner)` overload used when actually firing
  (`CombatManager.java:3584`); the candidate-target list `CombatManager` rebuilds every tick
  instead multiplies the raw, no-arg `weapon.getMaxRange()` by `weapon.getRangeMod(owner)`
  (`CombatManager.java:1404`), and `getRangeMod` (`HandWeapon.java:516-529`) returns `1.0` for
  anything but a high-level Blunt/Axe/Spear melee weapon — always `1.0` for a bow. Because we
  fold the Archery bonus into the base `MaxRange` field itself instead of leaving it in
  `AimingPerkRangeModifier`, that raw `getMaxRange()` sees the scaled value too, so Archery
  extends how far a bow can *acquire* targets, not just how far it can fire once aiming. Do
  not route the range bonus back through `AimingPerkRangeModifier` to "match vanilla" — the
  buff is intentional and has been reviewed. Additional Aiming effects that still apply to
  bows, unreachable from Lua for the same reason as above: `muscleStrainMod` still reduces arm
  strain from bow use (`HandWeapon.java:820`, consumed at `IsoGameCharacter.java:16990` inside
  the `isAimedFirearm()` branch every bow sets true — there is no per-weapon lever, the perk
  comes from `weaponCategories`); `updateAimingDelay` reads Aiming twice, not once — the sway
  reduction already covered above plus a second, distinct term earlier in the same function
  (`IsoGameCharacter.java:11784`) that scales the recoil-delay threshold aiming has to clear
  before the delay starts counting down; animals shot with a bow bleed out faster
  (`IsoAnimal.java:1166`); and a PvP ranged critical-hit term (`CombatManager.java:3312`).
  `AimingPerkMinAngleModifier` is zeroed but is cosmetic either way: only
  `IsoGameCharacter.java:8643-8644` reads it, to draw the aim outline, while real target selection
  uses raw `getMinAngle()` (`CombatManager.java:1407`). **Hit chance caps at 95** —
  `CombatManager.java:2651` clamps `min(getHitChance(), 95)` *before* adding the perk
  modifier, so a base-folded bonus saturates where vanilla's would not; CompoundBowRed reaches
  it at Archery 9 and CompoundBowHeavyRed reaches it at Archery 8. `getHitChance()` still reads
  the raw `105` (`HandWeapon.java:1543`) for a maxed CompoundBowHeavyRed, which is expected, not
  a bug to fix. **`42/media/sandbox-options.txt` is load-bearing:** `AddXP`
  dereferences `getOptionByName("MultiplierConfig." + perk)` with no null check
  (`IsoGameCharacter.java:18212`), so without a `MultiplierConfig.Archery` option every
  Archery XP award NPEs on a game with the global XP multiplier toggle off. That option's
  **`page = Character` is separately load-bearing, for the UI rather than the crash**:
  `ServerSettingsScreen.lua:5135` adds a custom option to the settings screen only when
  `getPageName()` is non-nil, so a page-less option registers fine — NPE closed, nothing
  crashes — while rendering no slider at all. `Character` is the vanilla page holding the XP
  multipliers (`:4966-5036`), and custom options append, so Archery lands after Glassmaking.
  Its label resolves through `Translator.getText("Sandbox_" + shortName)`
  (`SandboxOptions.java:1367`) where `shortName` is the segment after the dot (`:1341-1342`),
  hence `Sandbox_Archery` in `Translate/EN/Sandbox.json`. Custom perks also
  always train at 0.25× — `AddXP` applies that to any perk absent from the character's
  XP-boost map (`:18169`), which only professions populate (`SurvivorDesc.java:151`) — the
  same rate Aiming trains at for a character with no firearm profession. **Interaction with the
  nocked arrow, checked:** when `RadArcheryNockedArrow.lua` puts the display arrow in the
  off-hand, that also fires `OnEquipSecondary`, so `RadArcheryAiming.lua`'s handler runs
  `scaleBow` on the arrow item too — but `RadArchery.BowArcheryScaling[item:getType()]` is nil
  for `NockedArrow{Wooden,Hunting}`, so it returns before touching any field, and
  `onPlayerUpdate` only ever reads `getPrimaryHandItem()`, never the off-hand. `RadArcheryAiming.lua`
  and `RadArcheryBow.lua` write disjoint weapon fields (accuracy vs. damage/ammo), which is why
  both can tick every frame on the same bow instance without interfering.

## When the crossbow comes back
It was iron-sighted by design; the firearm scopes it once mounted stayed in RadGunMod. Do not add
`ModelWeaponPart … Scope` lines unless building an archery-native optic system. Give it its own
fire sound rather than reusing `BowRelease`, and reuse the existing `model Crossbow` /
`model CrossbowBolt` blocks instead of redefining them.

## Testing
No build step. Symlink/copy into `ProjectZomboid/mods/`, enable, spawn via the debug spawner (`` ` ``),
check `%USERPROFILE%\Zomboid\console.txt` for parse/Lua errors.

**`/reloadlua` takes a filename and a bare `/reloadlua` is a silent no-op.** It is a server
command declared `@CommandArgs(required = "(\\S+)")` (`commands/serverCommands/ReloadLuaCommand.java`),
which matches one file by suffix against `LuaManager.loaded` and re-runs just that file — so use
`/reloadlua "RadArcheryBow.lua"`. `/reloadalllua` (alias `/reloadluaall`) re-runs everything.
Neither reloads scripts or translations; those load at startup only.

**Server-side Lua does not run at the main menu.** `lua/server/` files (e.g. `RadArcheryXP.lua`)
execute when a world loads, so their `print` output does not reach `console.txt` until you are
in-game — expect it deep in the file, among the `WorldGen` warnings, not near the mod-load lines.

`python tools/nocked-arrow-audit.py` cross-checks each `nockedDisplay` against its item and model
blocks, the `WeaponSprite`/`StaticModel` fields, the `attachment Bip01_Prop2` block, and the
mesh/texture files on disk.

`python tools/archery-skill-audit.py` checks the Archery data files offline: `perks.txt`
parses with all ten XP levels and `parent = Firearm`, `sandbox-options.txt` declares
`MultiplierConfig.Archery` with `page = Character`, `IG_UI.json` has `IGUI_perks_Archery`, and
`Sandbox.json` has `Sandbox_Archery`. Every one of those failures is silent at runtime. Note
`perks.txt`, `sandbox-options.txt` and the translation JSONs load
at startup only — `/reloadlua` does not re-read them. It also fails on any drift between
RadArchery.BowArcheryScaling and the bow scripts' HitChance / CriticalChance / MaxRange /
AimingPerk* fields.
