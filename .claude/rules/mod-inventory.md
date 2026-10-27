---
paths:
  - "42/media/scripts/**/*.txt"
  - "42/media/registries.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
---

# Item roster

> **Retired audits.** `archery-skill-audit.py`, `nocked-arrow-audit.py` were removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**Eight bow items, one per distinct bow** -- the two compounds are each one item that rolls one of
eight colours when it spawns, and the Manufactured Recurve (2026-10-07) one of four
(`bow-color-variants.md`). Until 2026-10-06 each compound colour was its own item, twenty-one bow
items in all. Plus **eleven arrows** — ten with a **Broken counterpart** of their own since 2026-09-20,
and the Firecracker Arrow, which shares the Fletched Arrow's — twenty-one arrow items in all.
**Since 2026-10-20, one crossbow and its 21 bolts** (11 bolts, 10 Broken; the Firecracker Bolt
shares the Fletched Bolt's twin) -- 22 more items, in their own tables (`crossbow.md`).
**Since 2026-10-23, one slingshot and its marbles**: `Base.RadSlingshot` (loot-only, two meshes),
`Base.RadMarble`, the 20-marble `Base.RadMarblePouch`, the render-only `Base.RadNockedMarble` and
the registrar `Base.RadTracerMarble`. They live in `RadArchery.Slingshots` and
`RadArchery.SlingshotAmmo` / `MarbleByItemKey`, **never `Bows` or `BowArrows`**; the slingshot
shares the bow path through `RadArchery.BowLike` (`slingshot.md`). No Broken marble, no recipe
beyond packing.
**Since 2026-10-25, the slingshot's second round, the shotgun primer**: `Base.RadShotgunPrimer`
and the 20-primer `Base.RadShotgunPrimerPack` (both loot-only, **no `Tags` line**), the hidden
bang profile `Base.RadPrimerBang` (a `HandWeapon` only ever built into an `IsoTrap`, never
loot, never `OBSOLETE`) and the registrar `Base.RadTracerShotgunPrimer`. Its row is
`SlingshotAmmo.primer` with `bang = true`; it reuses `Base.RadNockedMarble` and has no Broken twin,
no recovery option and no recipe beyond packing (`shotgun-primer.md`).
**Since 2026-10-26, a round either side of the marble**: the loot-only `Base.RadBallBearing` and
its 20-bearing `Base.RadBallBearingPack`, the craft-only `Base.RadSlingshotRock` (chiselled from a
vanilla Stone, `ChiselSlingshotRocks`), and the registrars `Base.RadTracerBallBearing` and
`Base.RadTracerSlingshotRock`. **None carries a `Tags` line.** Their rows are
`SlingshotAmmo.bearing` and `.rock`, both `groundOnly` like the marble, reusing
`Base.RadNockedMarble`, with no Broken twin and no recovery option (`slingshot.md`).

**Every `Base.*` id is prefixed `Rad`** — `Base.RadHornBow`, not `Base.HornBow`. Ids still live in
`module Base`; only the identifier gains the prefix. The reason is that an id collision with
another installed mod is **silent** — no parse error, no warning, just the wrong item or a lost one —
and nothing sweeps for it (`mod-conflict-explorer` only inspects mods you name explicitly).
**2026-10-02 — the Reforged naming cleanup put `Rad` on every id** (until then it applied to items
added from 2026-09-22 on), lifted the `CarbonHuntingArrow` freeze for Reforged, and renamed
`TippedCarvedArrow` to **`RadMetalTippedArrow` / "Metal-Tipped Arrow"** to match the Stone- and
Bone-Tipped pattern — the one display-name change. It was free **only** because Reforged had no
saves yet: a `Base.*` id has no alias, so **any rename after release breaks every save holding the
item**. The frozen 1.9.1 mod keeps its unprefixed ids. **Recipe names are NOT prefixed** —
`CraftHornBow`, not `CraftRadHornBow`. See the invariant at the foot of this page for the full
rename surface, which is wider than it looks.

**Filenames do NOT match item IDs, by design, since 2026-09-23.** Script, mesh, texture and icon
files are named `<Class>_<Identity>[_<Variant>]` — `Bow_Carved_Crude.txt` defines
`Base.RadCrudeCarvedBow`, `Tip_Metal.txt` defines `Base.RadMetalArrowhead`, `Quiver_Leather.txt` defines
`Base.RadLeatherQuiver`. The full convention lives in `models-and-icons.md`. **State this before
touching any tool that walks a script directory**: two audits assumed stem == item ID and broke on
the rename, and a third had to grow an explicit map (`bow-balance-test.lua:54-76`). To go from an
ID to its file, look the mapping up or grep for the `item <Id>` line — never concatenate.

**Nothing about the ID surface below changed.** `model` block names, `StaticModel`,
`WorldStaticModel`, `WeaponSprite`, the `RadArchery.*` registry keys, AmmoType strings,
`craftRecipe` names and `ItemName_Base.*` translation keys all still follow the **item ID**. A
sweep for a renamed filename stem will therefore hit mostly these, and **almost every hit is one to
leave alone** — that is the expected result, not evidence of a missed rename.

**The last two arrived on 2026-09-21** (`2026-09-21-arrow-tip-packs-plan.md`):
`Base.RadBulletPointCarbonArrow` and `Base.RadBroadheadCarbonArrow`, manufactured heads on a manufactured carbon
shaft, and now the strongest arrows in the mod. Neither is craftable from raw material and
**neither is ever loot-injected** — both exist only by fitting a loot-only head to a loot-only
`Base.RadCarbonArrowShaft`. Their `nockedDisplay` is `Base.RadNockedArrowFletched`, **not**
`RadNockedArrowCarved`: the display arrow is chosen by what the shaft is made of, and theirs is
carbon, not wood. That is a material match rather than a family convention, so do not "restore
consistency" with their crafted `bodkin`/`broadhead` cousins — the prop is visible to other
players while nocked (`nocked-arrow-display.md`).

**The Firecracker Arrow** (`Base.RadFirecrackerArrow`, 2026-10-06) is the first **special
arrow**: a Fletched Arrow with a firecracker taped on, crafted by `RigFirecrackerArrow` from the
third magazine only, never loot-injected. Its row is flagged `detonates = true`, has
`recoverChance = 0` and no `sandboxKey`, ties `fletched` on every multiplier, and **reuses**
Fletched's icon, mesh, off-hand display and Broken twin (`Base.RadBrokenFletchedArrow`) — no model
block of its own. See `firecracker-arrow.md` before adding another detonating arrow.

**The ten `Base.RadBroken<Arrow>` items are wreckage, not ammo.** They are what a lost recovery roll
lodges in the zombie instead of destroying the arrow (`arrow-recovery.md`), and the only thing to
do with one is repair it through the Arrow Repair Modal (right-click → Repair,
`arrow-crafting.md`). They carry **no `radarchery:arrow` tag**, so
nothing can nock one and no quiver accepts one; they are **not rows in `RadArchery.BowArrows`** and
not in `ArrowByItemKey` — they appear there only as the `broken` **field** of the whole arrow's
row, read by the loss branch and by `RadArchery.BrokenToArrowKey`, the repair roster. They declare **no model block of their own**: both
`StaticModel` and `WorldStaticModel` point at the whole arrow's model, which is what makes a broken
arrow render lodged exactly as a whole one does. `Type = Normal`, not `Weapon` — there is nothing
to fire. **The ten Broken bolts follow the same rule with bolt blocks** (2026-10-20): each points
both fields at its intact twin's **bolt** block in `RadArcheryBoltModels.txt`, never at an arrow
model, and `Base.RadBrokenFletchedBolt` draws `RadFletchedBolt`, the block the Firecracker Bolt
shares (`crossbow.md`).

Three bows are the **carved line** -- Crude Carved Bow, Carved Bow, Fine Carved Bow -- crafted
with the vanilla **Carving** skill at **no gate / 3 / 5** and craft-only, in no loot table.
**Two more are the craftable line above it** -- `Base.RadRecurveBow` and `Base.RadHornBow`, added
2026-09-22 (`2026-09-21-craftable-bow-ladder-plan.md`), each behind a two-step chain whose final
assembly is gated on **Fletching** (4 and 7) rather than Carving. They are the first non-arrow
payoff Fletching has ever had, and they sit in the **Fletching** crafting tab: `category` on a
`craftRecipe` is a free-form string with no cross-validation against `SkillRequired`
(`CraftRecipe.java:217-219`, `:483-484`), which is the same gap `MakeArrowheadBone` already
exploits. The other three are **loot-only**: the **compound line** -- Compound Bow and Heavy
Compound Bow -- and, since 2026-10-07, the **Manufactured Recurve Bow**. They are the only
lootable bows.

**The two new chains never share materials**, which is the whole point of having two:
`Base.RadFiberglassBowStave` is **loot-sourced** (fiberglass tape + epoxy on a sapling, Carving 3),
while `Base.RadCarvedHornLimb` is **butchery-sourced** (a horn carved off a skull, Carving 5). The
skull row is an **explicit id list** — `Base.Ram_Skull;Base.Bull_Skull;Base.Cow_Skull` — and must
never become `tags[base:animalskull]`: that tag sits on every adult skull including deer, and deer
grow antler, not horn, so the tag would silently accept the wrong material with no error.

**`RadHornBow` deliberately ties the light Compound on every offensive number** and pays for it in
strain rather than damage — see `bow-damage-model.md`. **`RadRecurveBow` is reachable before the
Fine Carved Bow** (Carving 3 + Fletching 4 against Carving 5); that inversion is deliberate and
held in place by material scarcity, since Recurve needs loot-only tape and epoxy while Fine needs
only wood and cordage. Do not "fix" it by raising the stave gate.

**Each compound tier is ONE item that rolls its colour at spawn** — `Base.RadCompoundBow` and
`Base.RadHeavyCompoundBow`, each picking Red, Blue, Green, Tan, White, Black, Yellow or Pink as a
per-instance `modelIndex` (`bow-color-variants.md`). **The colours are purely cosmetic**: one
script, one set of stats, one registry row per table, eight `model` blocks that differ only by
texture. A tier is rebalanced in one script and one row per table. **History:** until 2026-10-06
each colour was its own item — `RadCompoundBow<Color>` and `RadHeavyCompoundBow<Color>`, sixteen
ids, sixteen scripts and eight registry rows per tier per table. Those ids were deleted, not
aliased; it was free only because Reforged had no saves yet
(`2026-10-06-single-item-compound-colours-plan.md`).

**`Base.RadManufacturedRecurveBow` is the factory-made recurve** (2026-10-07,
`2026-10-07-manufactured-recurve-single-item-plan.md`): loot-only, no recipe, no magazine, one item
that rolls **Camo, Carbon, Purple or Yellow** at spawn. Files are `Bow_ManufacturedRecurve.txt`,
`Bow_ManufacturedRecurve.fbx`, `Bow_ManufacturedRecurve_<Colour>.png` and
`Item_Bow_ManufacturedRecurve_<Colour>.png` -- not `RecurveBow_*`, and not to be confused with the
crafted `RadRecurveBow` (`Bow_Recurve.txt`). It **ties Horn and the light Compound on damage**
(0.70/1.00) and sits between the crafted Recurve and the light Compound on everything else
(`bow-damage-model.md`). It has **no let-off**, so it tires the arms like a Horn Bow, not a compound
(`muscle-strain.md`), and it is repaired only by a second Manufactured Recurve (`bow-repair.md`).

The carved curve trades power for durability: Fine outlasts the mid compound bow (~400 shots vs
~360) while staying under it on damage, range and accuracy.

Data-driven by `RadArchery.Bows` / `RadArchery.BowArrows` / `RadArchery.BowArrowPreference` /
`RadArchery.BowReloadAnim` in `lua/shared/RadArcheryRegistry.lua`. AmmoTypes registered in
`42/media/registries.lua` under the `radarchery:` namespace.

**Seven arrowhead crafting materials** -- Stone, Bone and Metal Arrowhead (2026-09-01), plus
Bodkin and Broadhead Arrowhead (2026-09-02), plus the two manufactured heads
`Base.RadBulletPointArrowhead` and `Base.RadBroadheadCarbonArrowhead` (2026-09-21), in
`42/media/scripts/materials/`. They are components, not ammo: never fired, never nocked, absent
from `RadArchery.BowArrows` and from every Lua table, and they carry **no `Tags` line** because
`radarchery:arrow` means exactly the eleven arrows above. Each of the first five is shaped from raw
material at its own skill gate (Flint Knapping / Carving / none for Scrap / Metal Welding /
Blacksmith 2 and 3 at a forge) and then hafted onto a Fine Carved Arrow by the `TipArrow*`
recipes, which no longer take raw material. **Bodkin and Broadhead haft into arrows of their own**
(`Base.RadBodkinArrow`, `Base.RadBroadheadArrow`); the other three all feed `Base.RadMetalTippedArrow`.
See `arrow-crafting.md`.

**The two manufactured heads are shaped by nobody** -- they have no crafting recipe at all, and are
**never injected into loot loose**. The only way to get one is to open a sealed case, which is
the whole point of the feature. `Base.RadCarbonArrowShaft` is the eighth material and the other
half of that recipe: a manufactured shaft that arrives **pre-fletched**, so a tip attaches to it
directly with no `RadArrowShaft`/`FletchShaft` step.

**Five packaging items carry that chain into loot**, all in `NEVER_LOOTABLE`'s shadow rather than
in it -- the packs *are* lootable, the things inside them are not.
`Base.RadBulletPointArrowheadPack5`/`Pack10` and the two Broadhead equivalents hold 5 and 10 heads;
`Base.RadCarbonArrowShaftPack` (2026-09-21) holds 12 shafts and borrows `RadPinpointCarbonArrowPack`'s art by
name. **Four of the five borrow their art rather than shipping any** -- the shaft pack points at
the carbon pack's existing block, and the four tip cases share one block of our own,
`ArrowheadMFDCase_Ground`, which wraps vanilla's case mesh **only to name its texture**: pointing
them straight at vanilla's `ProtectiveCaseSmall_Ground` shipped them untextured
(`models-and-icons.md`). Like the arrow packs, none carries a `Tags` line: a sealed case must
never be offered to the quiver or matched by a recipe as a real arrowhead (`item-tags.md`).

**Three recipe magazines** -- `Base.RadMagazineBowyerNockFletch` and
`Base.RadMagazineBowyerSkipShaft` (2026-09-16), plus `Base.RadMagazineBowyerSpecialArrows`
(2026-10-06, the special arrows), in `42/media/scripts/literature/`. They teach recipe names plus
three synthetic markers the registry's ten `RadArcheryBowyer*Gate` globals read, and those gates
decide which of the 50 slow/Fast/Shortcut Fletching recipes, and the special-arrow recipe, a player
sees. See `bowyer-magazines.md` before touching either the magazines or the gates.

**One standalone field guide** beside them, `Base.RadMagazineUnidentifiedFlyingBolts`
("Unidentified Flying Bolts", 2026-10-21), in
`42/media/scripts/literature/RadArcheryUnidentifiedFlyingBolts.txt`. It teaches no recipe, only
the marker `RadArcheryUnidentifiedFlyingBoltsLearned`, and a reader cocks the crossbow in 0.65x the
time. Vanilla Strange History art by name (`Icon = Magazine_StrangeHistory`, `WorldStaticModel =
ArmorMag6`); the id and the marker are frozen once saves exist. Lootable, never in
`NEVER_LOOTABLE`. See `crossbow.md`.

**One quiver**, the Leather Quiver -- an arrows-only container worn on `base:satchel`, crafted at
Tailoring 2 and lootable. It ships with **seven display-only arrow-bundle props** (`RadQuiverArrows01`, `_02`,
`_03`, `_04`, `_05`, `_07`, `_10`) that are not real items: they never enter an inventory, never
craft and never spawn, and the client handler swaps whichever one matches the arrow count into a
mod-registered body location.

The bundle shown per count is `RadArchery.QuiverArrowTiers`, and **the suffix is the arrow count
that prop's mesh draws** -- `_07` is the seven-arrow bundle and wears `Quiver_Bundle_07.fbx`.
Buckets are 1 / 2 / 3 / 4 / 5-6 / 7-9 / 10+, so only `_07` and `_10` ever show at a count above
their own name. **A new bundle is five files, not one**: the prop item, a
`clothing/clothingItems/` XML, a `fileGuidTable.xml` row, an `ItemName.json` key and a tier row --
miss any of them and the bundle silently renders nothing at exactly the counts it owns.
`RadArchery.Quivers` is the registry of **which worn items are quivers** and nothing more. More
quiver types are planned, so keep both tables the single source.

**How much the quiver holds is the item script's `Capacity =` weight budget, and nothing in Lua.**
`Capacity = 1` against an arrow's 0.05 is twenty arrows, or forty for an Organized character
(`ItemContainer.java:195-208`); 1 is the floor, since `Item.capacity` is an int. It carried a
fifteen-arrow cap in `AcceptItemFunction.RadArchery_Quiver` until 2026-08-21, and **that cap was
a bug, not a feature**: `ISInventoryTransferAction:isValid` returns `true` at `:75` for any MP
client, ahead of its `hasRoomFor` (`:110`) and `isItemAllowed` (`:117`) calls, so **a drag in
multiplayer never consults an accept function at all.** The quiver overfilled by dragging while
un-nocking still honoured the cap, so returned arrows went to the main inventory instead.
**Before adding any count rule to any container, remember that half the paths cannot see it.**

**The bundles are `Type = Clothing`, and `Hidden = TRUE` is not what keeps them out of the
inventory UI** -- never being in an inventory is. `Item.isHidden()` has exactly two consumers
engine-wide and both are wash-blood context menus (`ISWorldObjectContextMenuLogic.java:4602`,
`:4647`). The off-hand nocked arrows must be `Type = Weapon` for the opposite reason; these render
through the `ItemVisuals` / `ClothingItem` path, where that rule does not apply and `WeaponSprite`
is meaningless. See `nocked-arrow-display.md` and `models-and-icons.md`.

**The crossbow is a rebuild.** The original was removed before/around v1, as were the original two
quivers — see `memory-project-history.md` before assuming either can be restored by reverting a
commit. `Base.RadCrossbow` (2026-10-20) and the current quiver are fresh builds, not that code
revived. **Bolts are not rows of `BowArrows`**: they live in `RadArchery.CrossbowBolts`, and the
crossbow is in `RadArchery.Crossbows`, never `Bows` (`crossbow.md`).

## `RadArchery.BowArrows` — what each field means

| field | meaning |
|---|---|
| `ammoType` | the registered AmmoType id (see `registries.lua`) |
| `item` | full item key attached to the zombie on recovery -- visibly stuck in it, then looted off the corpse -- and counted in inventory |
| `recoverChance` | DEFAULT % the fired arrow lodges **whole** rather than broken -- every hit lodges something. Players override it per arrow in sandbox; this is the option's default **and** the fallback when it cannot be read |
| `broken` | the `Base.RadBroken<Arrow>` item lodged when that roll is lost. Read ONLY by the loss branches, the detonating branches and `BrokenToArrowKey`; a nil here falls back to losing the arrow outright |
| `sandboxKey` | shortName of that option — the key under `SandboxVars.RadArchery`. Must match an `option RadArchery.<key>` block in `sandbox-options.txt` |
| `damageMulti` | MULTIPLIES the bow's damage roll while this arrow is bound (it is not added) |
| `critMulti` | the weapon's crit damage multiplier for that shot. **Must be >= 2.0** — the engine floors it at `IsoGameCharacter.java:6916` and silently ignores anything lower |
| `rangeMulti` | scales the bow's `maxRange` **before** the flat Archery range bonus is added |
| `nockedDisplay` | the off-hand display item shown while this arrow is nocked. A typo fails silently — run `nocked-arrow-audit.py` |
| `hitBonus` | flat points added to `HitChance` while bound |
| `detonates` | optional; `true` makes the arrow go off where it stops, always leave its Broken twin with no roll, and need an igniter to nock. Asked only through `RadArchery.arrowDetonates`; a detonating row may share a plain arrow's `broken` because `BrokenToArrowKey` skips it (`firecracker-arrow.md`) |
| `groundOnly` | optional, `SlingshotAmmo` rows only (marble, bearing, rock); `true` means the round never lodges: a won `recoverChance` roll drops it on the ground at a hit or a miss, a lost one leaves nothing, and it has no `broken`. Spelled literally on the row's own line: `arrow-selection-audit.py` skips `groundOnly = true` lines in its broken-twin pairing (`slingshot.md`) |
| `bang` | optional, `SlingshotAmmo` rows only (the primer); `true` makes the round go off where it stops through `RadArchery.bangPrimer` and leave **nothing** -- no lodge, no drop, no roll, no igniter. Asked only through `RadArchery.ammoBangs`, by the three stop points. Never combined with `detonates` or `groundOnly`, and spelled literally: `arrow-selection-audit.py` skips `bang = true` lines in its broken-twin pairing (`shotgun-primer.md`) |

**`hitBonus` is applied by `RadArcheryAiming.lua`, not `RadArcheryBow.lua`.** Both handlers tick
every frame on the same bow and stay compatible only because they write **disjoint** fields —
accuracy versus damage and ammo. Putting an accuracy term in the damage handler would have them
fighting over `HitChance` on alternating ticks. The engine clamps `min(getHitChance(), 95)` before
the perk modifier, so at high Archery the compound bows absorb the bonus in the clamp; expected,
not a bug.

**`carved` is the weakest row in the table, kept for old-save compatibility.** It is *not* a
mirror of `fletched`, and it is no longer a baseline: under the old flat model its 0.0 bonus was inert,
but a `0.1` multiplier is not. Arrows now multiply the bow's roll rather than adding to it, so
there is nothing to make "negative" — rebalance by moving multipliers, and read
`bow-damage-model.md` before touching any of them. `carved` and `metalTipped` deliberately **share** a
`nockedDisplay`: same mesh and texture, and the display item carries no per-arrow behaviour.

`RadArchery.BowArrowPreference` is the order the handler tries when auto-picking an arrow for an
empty bow — first match in inventory wins. **`carved` is the last *plain* arrow; special
(detonating) arrows follow it**, so a bare tap of R never auto-picks a noise arrow over a plain one.
The code treats no entry specially — position alone decides — and every arrow must be in the list
or `Select.carried` never offers it.
`RadArchery.Bows` is every bow item type handled by `RadArcheryBow.lua`, `RadArcheryRecovery.lua`
and `RadArcheryXP.lua`'s `isBow()` — **add every new bow**. `RadArchery.BowReloadAnim` maps a bow
to the `WeaponReloadType` anim-variable value forced during the nock (`bownock` → `LoadBow.xml`);
the bows keep `WeaponReloadType = handgun` on their scripts and this parallel table adds the nock
animation.

## Invariants

- **Renaming an item id touches far more than the `item` line, and every miss is silent.** When the
  `Rad` prefix went on the four 2026-09-22 items the surface was: the `item` declaration, the
  `model` block name plus its `WeaponSprite`/`StaticModel`/`WorldStaticModel` references, every
  `Base.*` in `fixing` `Require` and `craftRecipe` inputs/outputs, **all six
  `RadArcheryRegistry.lua` tables** (they are keyed by item type name), the `StrainBowFamilyStems`
  string literals, `ItemName.json` in all six languages, and `tools/bow-balance-test.lua`'s
  explicit `BOW_FILE` id→filename map. **Recipe names must NOT be renamed** with the id, because
  they contain item names as substrings (`CraftRecurveBow` would become `CraftRadRecurveBow`).
  Anchor any find-replace on word boundaries — `(?<![A-Za-z0-9_])Name(?![A-Za-z0-9_])` — or it
  mangles them.
- **The 2026-10-02 whole-roster rename found the surface wider still**
  (`2026-10-02-reforged-naming-cleanup-plan.md`). Beyond the list above, it also covered:
  - `Tooltip_<Id>` keys (they now follow the id, reversing the rule above for tooltips only);
  - the `RadArchery.BowArrows` row keys (`fine` → `fletched`, `hunting` → `pinpointCarbon`, …) and
    every literal list of them (`BowArrowPreference`, the handbook's `ARROW_ORDER`, four tools);
  - five sandbox keys and five AmmoType strings;
  - the quiver `ClothingItem` XML names and their `fileGuidTable.xml` rows;
  - the twelve MFD recipe names, renamed in `Recipes.json` in **all five** locales that carry them.

  **Two id-shaped strings no word-boundary sweep can find**, because they are built by
  concatenation: the `StrainBowFamilyStems` / `StrainLetOffFamilies` stems (`"RadCompoundBow"`) and
  the loot module's `TIER_PREFIX` and skill-book prefixes (`"RadCompoundBow"`, `"RadBookArchery"`).
  Since 2026-10-06 the two compound stems equal the full compound ids, but they are still matched
  by prefix (`strainBowFamily`) and concatenated (`"Base." .. TIER_PREFIX[tier]`). Since 2026-10-07
  `"RadManufacturedRecurveBow"` is the **first** stem (the longest); it is not a let-off family, so
  the stem changes nothing but keeps the list a complete roster (`muscle-strain.md`). The loot
  module names it through its own `MANUFACTURED_ID`, not `TIER_PREFIX`. Both fail silently — the wrong strain tier, or loot that never spawns. Grep for the bare stem
  after any rename.
- **A packed item weighs less than its loose contents, and that is vanilla's convention, not a
  bonus.** It is the only thing that makes re-packing worth doing: 50x `Bullets9mm` = 1.0 against
  `Bullets9mmBox` 0.8, 100x `Nails` = 5.0 against `NailsBox` 2.0. Twelve loose carbon arrows weigh
  0.60 against `RadPinpointCarbonArrowPack`'s 0.5; sixty weigh 3.00 against the crate's 2.0.
- **The arrow packs carry no `Tags` line on purpose.** `AcceptItemFunction.RadArchery_Quiver`
  admits `radarchery:arrow` and nothing else, so a pack cannot be stuffed into a quiver -- open it
  first. Giving a pack the tag would also offer it to every installed mod's recipes. See
  `item-tags.md`.
- **The carved-line arrows carrying a `MetalValue` (0.2) are exactly the metal-headed ones** --
  `RadMetalTippedArrow`, and since 2026-09-02 `RadBodkinArrow` and `RadBroadheadArrow`, which are
  literally forged from iron or steel. Stone and bone heads have none, and those two are parallel
  options gated on what the world gives you -- flint or carcasses -- not a progression. Damage and recovery live in `RadArchery.BowArrows`.
- Item IDs stay in `module Base`.
- **Every item a player can hold declares an `Icon =`.** A missing icon *file* is a blank slot,
  but a missing `Icon` *field* throws when the item is dropped and destroys it -- the world
  object never finishes constructing, so there is nothing left on the floor to pick up. Only the
  parser-only registrars and the display-only quiver bundles may go without, because neither
  ever reaches an inventory. See `models-and-icons.md`, whose `paths:` glob does **not** cover
  the item scripts this rule is about.
- **Every arrow declares `StaticModel` AND `WorldStaticModel`, at the same value.** An item stuck
  to a character renders from `StaticModel` -- `WorldStaticModel` alone makes it **invisible when
  attached** while still looking perfect on the ground, with no error anywhere. All 8 arrows of the day were
  in exactly that state until 2026-09-08. Nothing audits it. Same cross-link caveat as the icon
  rule above: `models-and-icons.md` carries the mechanism and the vanilla precedent, but its
  `paths:` glob does not cover these files, and `arrow-recovery.md` explains why the attach
  needed it.
- Every bow declares `AmmoType = radarchery:carved_arrow`; per-arrow binding happens at runtime
  through modData, never `setAmmoType`. See `arrow-nocking.md`.
- Every custom AmmoType needs a parser-only registrar item or firing it crashes the game. See
  `ammo-types.md`.
- **A tag you cannot register is a null on the item, and a tag you can is a promise to every
  recipe the player has installed.** All eleven arrows carry `radarchery:arrow`, registered in
  `registries.lua`; they carried `base:ammo` until it turned out vanilla's GatherGunpowder eats
  it. See `item-tags.md`.
- **`MaxHitCount = 1` is what makes an arrow hit ONE zombie, and the engine default is 1000**
  (`HandWeapon.java:62`, confirmed in the shipped jar). `CombatManager.calculateHitInfoList` reads
  it straight into `maxHit` (`:2310`) and breaks the ranged hit loop only at `++hitCount >= maxHit`
  (`:2382`), so without the line one arrow hits every valid target in the cone. Vanilla's
  single-projectile firearms ship `MaxHitCount = 1` too; the shotgun's 9 is the outlier and pairs
  with `ProjectileCount = 9`. **`PiercingBullets` is not the lever** -- it only narrows eligible
  targets to a ~1-degree line from the shooter (`:2371`) and caps nothing. The cap holds in MP as
  well: the server re-checks `hitsPerShot` against `getMaxHitCount()` when it applies a client hit
  (`network/fields/hit/Player.java:136`).
- **A bow's script file is named `Bow_<Identity>[_<Variant>].txt`, never after its item ID**
  (`Bow_ManufacturedRecurve.txt` defines `Base.RadManufacturedRecurveBow`; `models-and-icons.md`).
  The old `<ItemID>.txt` rule died with `archery-skill-audit.py` (retired 2026-09-01) and the
  2026-09-23 filename convention. Map an ID to its file explicitly, as `bow-balance-test.lua`'s
  `BOW_FILE` does; never concatenate one.
