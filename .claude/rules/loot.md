---
paths:
  - "42/media/lua/server/item/**/*.lua"
  - "tools/loot-audit-offline.lua"
---

# Loot distribution

`lua/server/item/RadArcheryLoot.lua` injects into three roots on `OnInitWorld`:

- **`ProceduralDistributions.list[<name>].items`** — container loot. Bows and arrows
  reach hunting cabins (`Hunter`, `HuntingLockers`), ranger stations, gun/pawn retail, sporting
  and camping lists, survivalist and criminal stashes, all five `Garage*` lists at a deliberately
  tiny weight, and generic household shelving.
- **`Distributions[1].all.Outfit_<name>.items`** — the inventory a zombie in that outfit carries,
  which drops with the corpse. This is the only vanilla-supported way to get archery gear out in
  the world rather than inside a container: **there is no distribution hook for spawning an item
  loose on a floor tile or a table top.** Hunter, Ranger, Ghillie, Camper, Backpacker, the
  Survivalist family, Redneck and Farmer carry it.
- **`VehicleDistributions.<part>.items`** — vehicle loot, added 2026-08-26. Keyed by PART table
  (`HunterTruckBed`, `HunterGloveBox`, `RangerTruckBed`, `CamperTruckBed`,
  `SurvivalistTruckBed`), never by vehicle: `VehicleDistributions.Hunter` holds *references*
  — `TruckBed`, `TruckBedOpen` and `TrailerTrunk` all point at the same `HunterTruckBed`
  table — so injecting by vehicle name enters the item three times into one table and trips
  the audit's double-injection check.
**`BagsAndContainers.<name>`** was a fourth root and is not one now. Only the mirrored skill books
ever reached it, so `addBag` went with the mirror on 2026-08-28. If bag loot returns, it is the
one root that is **not** a table of lists — a flat `{name, weight, ...}` array with no `items`
wrapper, needing its own accessor — and `BagsAndContainers.SurvivorItems` is referenced **by**
three bag tables (`SurvivorBag`, `SurvivorBag_Mid` and `SurvivorBag_Late` all set
`items = ...SurvivorItems`), so injecting into the array once covers all three, exactly as
injecting into a vehicle *part* table covers every vehicle referencing it. Injecting per bag
instead enters the same item three times into one array. `RadArcheryLootAudit.lua` still
dispatches the `bag` scope and still requires the file, for its roll-count map.

Rules, all enforced by the audit:

- **A list existing is not a player being able to reach it, and this is the rule that got
  past everything else.** `Distributions.lua` maps each room type to the lists its containers
  roll. Until 2026-08-26 nothing checked that mapping, and two list names that read as
  perfectly chosen were not: **`CampingLockers` is `campworkerdorm` lockers, not a camping
  store**, and **`GunStoreGuns` has exactly two procList references, both in
  `pawnshopoffice`**. The result was that a camping store, a sports store or an
  `outdoorsupply` had a **mathematically zero** chance of yielding anything from this mod,
  and the only bow-bearing list a real gun store drew was `GunStoreRifles`. It was reported
  as "I searched four stores and found two bows"; it was not bad luck. The audit now
  resolves every injected list back to the rooms that reference it and fails on any room in
  `SERVED_ROOMS` that no injected list reaches. **When adding a list, grep
  `Distributions.lua` for `name="<list>"` and read which rooms come back** — the storefront
  lists are `GunStoreRifles/Shotguns/Pistols/Ammunition/MagsAmmo/Accessories`,
  `CampingStoreGear` (the widest in the mod: eight room types, and the counter *and* shelves
  *and* loose containers of every camping and hunting store), `CampingStoreCases`,
  `SportStoreAccessories` and `RangerStorageTraps`.

- **Never verify loot by looting.** Container contents are random and the worst failure mode is
  silent — a misspelled list name makes `addItem` return without an error, so the item spawns
  nowhere with nothing to notice. Run `luajit tools/loot-audit-offline.lua` (no game launch), or
  call `RadArchery.auditLoot()` from the in-game Lua console. Set `RadArchery.Debug = true` in
  `lua/shared/RadArcheryRegistry.lua` to have it run automatically on world load.
- **Pick lists by contents as well as by room.** `GunStoreCases` sounds like a weapon rack; its seven
  entries are all `Bag_RifleCase*` / `PistolCase1` / `Bag_ProtectiveCaseSmall_Pistol1` and it
  holds no weapon of any kind. Bows used to spawn there, which is why the audit fails on any bow
  in it. Nothing in the mod targets it now. Dump a list's items before adding to it.
- **Watch the sum, not the single weight.** A list receives both compound tiers, the
  Manufactured Recurve, the arrows and their packaging at once. Keep each list at or under a quarter mod content; the audit flags
  anything above 25%.
- **RadGunMod shares 23 of these lists** (21 until the shotgun primers added
  `ArmyStorageAmmunition` and `SWATStorageAmmunition`, 2026-10-25). Neither mod's own audit can see the other's weight,
  so `tools/loot-audit-offline.lua` replays `../RadGunMod`'s loot script too and reports the
  combined share. `PawnShopGuns` is the tightest at **24.8%** since 2026-10-07 (it was ~23.8%
  before the Manufactured Recurve), with `GunStoreRifles` at 24.5%; lower a weight in one of the
  mods before either crosses 25%.
- **Craft-only and render-only items must appear in no list** — 56 as of 2026-10-26, after the slingshot rock and its two new registrars (the audit prints the count): the
  three carved bows, the craft-only `RadSlingshotRock`, all five carved-line arrows (`RadCarvedArrow`, `RadFletchedArrow`,
  `RadStoneTippedArrow`, `RadBoneTippedArrow`, `RadMetalTippedArrow`), `RadBodkinArrow`/`RadBroadheadArrow`,
  the two finished carbon arrows (Bullet Point / Broadhead Carbon) and their two loose manufactured heads, the `RadNockedArrow*` display items
  and the tracer registrars. **Add a registrar here whenever you add an AmmoType** — the
  enumeration is the only thing asserting they stay out of loot.
- **Weight is not supply.** A weight is a per-roll percent chance for *one* spawn of that
  item, so a 12-arrow pack's weight buys twelve times the ammo the same weight of loose
  arrows buys, and a 60-arrow crate sixty times. Packaging weights are therefore derived
  from a supply target, never from how often it feels right to find one: `PACK_LISTS` is
  0.14 × the list's loose arrow weight and `CRATE_LISTS` is pack/12. The audit fails a list
  whose `loose + 12×pack + 60×crate` exceeds **5×** its loose weight, and fails packaging
  that appears in a list carrying no loose arrows.
- **Vanilla ships no loose ammo at all.** `"Bullets9mm",` appears zero times in
  `ProceduralDistributions.lua`; ammo is found only as boxes and cartons, weighted box 30 :
  carton 1 (`:25918-25947`), so the bulk container is 30× rarer and delivers *less* total
  ammo than the boxes. That ratio is where `CRATE_LISTS = pack/12` comes from.
- **`PawnShopGuns` is capped and the cap is not a taste call.** RadGunMod holds 36.2 weight
  there against vanilla's 165.0, so RadArchery's total cannot exceed 18.8 without tripping
  the 25% combined hard failure — and since 2026-10-07 it is **18.3**, leaving 0.5 of headroom. It is the only list where the bow bump is ×1.5 rather than
  ×2, and it carries no crate.
- **`GunStorePistols` carries no bow, for the same reason.** RadGunMod holds 37.6 against
  vanilla's 126.5, which caps this mod at ~4.5 there — one tier of bows alone is 4.5. It
  takes arrows and packs only; the bows reach the same gun-store display case through
  `GunStoreRifles` and `GunStoreShotguns`, which the room draws alongside it.

**Bows: one entry per compound tier, at the whole tier weight** (2026-10-06). Each number in the
bow tables is the normal tier's weight; `addBows`, `addVehicleBows` and `addOutfitBows` inject
`Base.RadCompoundBow` at `× 1` and `Base.RadHeavyCompoundBow` at `× 0.5` (`TIER_SCALE`). The colour is
rolled at spawn, so it is not a loot concern — there is no `COLORS` list and no per-colour weight
(`bow-color-variants.md`). Collapsing eight entries of `w/8` into one of `w` kept every tier total
and combined share unchanged, and the expected bows per roll identical; because a weight is an
independent per-roll percent (below), the chance of **at least one** compound per roll rose by a
second-order amount — about +5% relative at weight 12, less elsewhere. Derived, not traced;
accepted, do not compensate.

**The Manufactured Recurve: one entry per list at `MANUFACTURED_SHARE = 0.75` of the light
compound's weight** (2026-10-07, `2026-10-07-manufactured-recurve-single-item-plan.md`).
`addManufactured` injects `MANUFACTURED_ID` into the same three roots as the compounds (container
`BOW_LISTS`, `VEHICLE_BOWS`, `OUTFIT_BOWS`) under the `"bows"` category, so `LootBows` and
`LootGeneral` scale it. Its four colours share that one roll, exactly as the compounds' eight do.
It is deliberately **not** a third `TIER_SCALE` / `TIER_PREFIX` tier: its share and its caps are
its own, and folding it in would couple three unrelated numbers.

**`MANUFACTURED_CAPS = { PawnShopGuns = 3.0, GunStoreRifles = 3.75 }` are absolute weights, not a
share.** RadGunMod crowds both lists: at `0.75 ×` the light compound's 6, `PawnShopGuns` would reach
25.4% combined and fail, and `GunStoreRifles` would sit at ~24.8%. As built, the combined shares are
**`PawnShopGuns` 24.8% and `GunStoreRifles` 24.5%**, the worst across all shared lists (21 then, 23 since the primers of 2026-10-25) 24.8%; no
cap was changed in testing. On `PawnShopGuns` 3.0 is half the light compound's 6, so the bow is
exactly as rare there as the Heavy Compound. **The order is therefore asserted on the whole-mod
total, not per list:** `RadArcheryLootAudit.lua` fails unless heavy < manufactured < normal, which
is **77.475 < 113.963 < 154.950** as shipped. If a list ever goes over 25%, lower its cap — never
raise a number to make the audit pass, and never touch RadGunMod.

`tools/loot-audit-offline.lua` proves that ordering check has teeth with a negative test that adds
60 weight of the bow to **`CrateTools`**. It cannot use `CrateRandomJunk`, the roomy list the plan
first named: that list is in `BOW_LISTS`, so the mutation would also trip the double-injection
check and the test could pass for the wrong reason. `tools/loot-sandbox-scaling-test.lua`'s `bows`
pattern is a list of two (the compounds and the recurve), each required to match at baseline, which
puts **`bows 177 entries at baseline`** (118 + 59 injection sites).

## The manufactured tip chain — and the pricing trap that shipped twice

**Added 2026-09-21** (`2026-09-21-arrow-tip-packs-plan.md`). Four sealed tip cases, one
`RadCarbonArrowShaftPack` and loose `RadCarbonArrowShaft` inject on **`CRATE_LISTS`' own 18-list set**,
reused verbatim because every one of those lists is already a subset of `ARROW_LISTS` — so
packaging always rides alongside loose arrows and the audit's "packaging with no loose arrows"
check is satisfied without inventing a loose-manufactured-head entry. **No loose manufactured head and neither
finished carbon arrow is ever injected**; all four are in `NEVER_LOOTABLE`, and a head is reachable
only by opening a case.

**`ARROW_PAYLOAD` in `RadArcheryLootAudit.lua` must gain a row for every new packaging item**
(tip cases 5/10, `RadCarbonArrowShaftPack` 12). Miss it and the item counts as supply **zero** — the
5× ceiling check goes blind to it and passes while the list is genuinely over-stocked.

**The trap, which cost two passes to get right:** *"Weight is not supply"* above says packaging
weights are derived from a supply target. The tip packs were first priced off `CRATE_LISTS`
(0.02–0.08) because they looked like a bulk container — but a **crate weight is `pack/12`
precisely because a crate holds 60 arrows**, and a tip case holds 5 or 10 heads. Pricing a 5-head
case as if it were a 60-arrow crate made it ~12× too rare for its contents, and a real store run
turned up **none**. Re-derived as **half `PACK_LISTS`' weight** on the same list-set, which lifted
all four cases combined in `Hunter` from 0.49% to ~2.75% per container against `RadPinpointCarbonArrowPack`'s
2.14%.

**A second, quieter version of the same mistake:** the shaft was first weighted "well above the
packs" by comparing *spawn rate*, which is meaningless across different payloads. A case yields
5–10 heads at once and a shaft is one shaft, so heads arrived ~1.7× faster and **shafts capped
arrow output** — the reverse of the intent written beside the table. **Compare payload, not
weight:** `loose shaft + 12 × shaft pack` must exceed `Σ (case weight × head count)`.

**The audit checks only UPPER bounds** — mod share and the 5× ceiling. An item too rare to ever
spawn passes every check cleanly, which is exactly how the first pass shipped green. "Findable"
is not a question `auditLoot()` can answer; only looting can, and only in buildings generated
*after* the change, since container loot rolls once when the container is first created.

## Skill books are placed by hand, and were mirrored from vanilla until 2026-08-28

The Archery books spawn in **camping, fishing and hunting stores and in libraries**. The list is
`BOOK_LISTS` in `RadArcheryLoot.lua`, authored in the same terms as `BOW_LISTS`.

The first cut did something else: it read vanilla's own `BookAiming` placement out of the loaded
tables at world init and copied it — 23 procedural lists, 8 vehicle part tables and one bag array,
weights and all — on the brief that the Archery books should spawn exactly where the Aiming and
Reloading books do.

**That mirror was not broken, and it is worth knowing why it was replaced anyway.** It injected
correctly at correct weights; measured against the shipped game it gave an army-surplus literature
shelf a 39% chance of an Archery book per container, gun-store literature 27%, and the university
military-history shelf 30%. What it could not do was put a book anywhere an archer looks. Vanilla
stocks firearm manuals where **firearm** manuals belong, so a camping store, a fishing store and a
hunting store got nothing at all from the mirror, there is no general library list in its set, and
the placements it did make ran down to living-room shelves at 0.007% — a number that is not a
placement so much as a rounding artefact of one. Every bow, arrow and quiver in this mod waits in
the hunting lodge; the manual was in the army surplus two towns over.

**A report of "the books do not spawn" is therefore not necessarily an injection failure**, and
that distinction cost an investigation. Rule out the two cheaper explanations first: container
loot rolls **once, when the container is first generated**, so a mod added to an existing save
puts nothing into any building already visited; and `ItemPickerJava.Parse()` runs *after*
`OnInitWorld` — `OnInitWorld` at `IsoWorld.java:1892`, `SandboxOptions.load()` at `:1895`,
`Parse()` at `:1900` — so the injection timing is sound and is not the suspect it looks like.
(That `SandboxOptions.load()` sitting *between* the two is not incidental; it is the whole
subject of "The five sandbox loot sliders" below.)

- **One number per list, thinned across tiers by vanilla's own ratio.** Every vanilla list
  carrying a full set thins the same way — `CampingStoreBooks` gives `BookTrapping` 10/8/6/4/2,
  `FishingStoreGear` gives `BookFishing` the same, `BookstoreBooks` runs 1/0.8/0.6/0.4/0.2 — so
  the entry is the tier-1 weight and `BOOK_TIER_SCALE` reproduces the curve. Five numbers per
  list would be five chances to drift from that shape, and a flat five would put Archery V
  wherever Archery I is.
- **10 is vanilla's storefront skill-book weight**, which is why `CampingStoreBooks` and
  `LibraryOutdoors` carry it: a list at 10 reads as a shelf the base game would have stocked.
- **`CampingStoreBooks` is the single best entry in the table** and one to protect. It is the
  camping store's own book shelf, and the `camping`, `fishingstorage` and `hunting` rooms all
  draw from it — one list serving all three of the shop types this feature is named for.
- **The library is reached through its sections, not through a "library" list.** `LibraryOutdoors`
  is the hunting/fishing/nature shelf and `LibrarySports` the sports shelf; the university has no
  outdoors section, so `UniversityLibrarySports` carries that weight instead.
- **Those names were read out of the LOADED tables, not grepped.** A regex over
  `ProceduralDistributions.lua` gets this wrong — the file mixes tab and four-space indentation,
  and a name-matching pass once attributed `HuntingLockers`' books to a neighbouring list.
- **The three Bowyer recipe magazines ride `BOOK_LISTS` too**, at `MAGAZINE_SHARE = 0.02` of each
  list's tier-1 weight under the `"books"` slider. That share is set by the 25% cap, not by taste:
  `CampingStoreBooks` sits at exactly 25.0%, so nothing more fits there. **A new magazine divides
  the existing total rather than adding to it** — the third (2026-10-06) took every share from 0.03
  to 0.02, three × 0.02 being the old two × 0.03, applied uniformly rather than special-cased per
  magazine. `bowyer-magazines.md`, `firecracker-arrow.md`.
- **The Firecracker Arrow is never loot-injected**: craft-only, with no pack. It and its registrar
  `RadTracerFirecracker` are in `NEVER_LOOTABLE`; its off-hand display is the reused Fletched one,
  so no display entry was added.
- **The books are container-only.** The vehicle and bag roots carried them under the mirror and
  do not now; `RadArcheryLoot.lua` no longer defines `addBag` or requires
  `Distribution_BagsAndContainers` at all, and that require moved to `RadArcheryLootAudit.lua`,
  which still reads the global for its roll-count map.

Related: [[skill-books]].

## The crossbow field guide rides the crossbow, not the books

`Base.RadMagazineUnidentifiedFlyingBolts` (2026-10-21, `crossbow.md`) is injected by its own
`injectCrossbowMagazine()`, **not** through `MAGAZINES` / `BOOK_LISTS`: `CampingStoreBooks` is at
exactly 25.0%, and a fourth magazine there breaks the cap (`bowyer-magazines.md`). Container scope
only, category `"books"`, so `LootBooks` and `LootGeneral` scale it.

| Where | Weight | Per container (audit) |
|---|---|---|
| the 22 `CROSSBOW_LISTS` | crossbow weight × `UFO_SHARE_OF_CROSSBOW` (0.5) | best 3.55% (`Hunter`, `HuntingLockers`, weight 1.5) |
| `BookstoreOutdoors` | 0.3 | 0.72% |
| `MagazineRackMixed` | 0.1 | 0.24% |

- **Half the crossbow's own weight**, so the magazine never out-drops the thing it improves, and
  it inherits the crossbow's exclusions (never shelving, garages, `PawnShopGuns` or
  `GunStoreRifles`).
- **The two shop lists are vanilla's**, disjoint from `CROSSBOW_LISTS`, so there is no double
  injection. `BookstoreOutdoors` is the `bookstore` room's outdoors shelf (vanilla's own comment
  calls it the hunting-focus magazine shelf); `MagazineRackMixed` is the magazine rack in
  convenience, corner, gas and general stores.
- **Shares after it, from `loot-audit-offline.lua`:** `Hunter` 21.3%, `CampingStoreCases` 22.8%;
  combined with RadGunMod `RangerLockers` 22.2% and `GunStoreGuns` 24.4%. The worst combined share
  is still `PawnShopGuns` at 24.8%, which the field guide does not enter. Average over its 24 lists
  1.24% per container.
- **If a list ever goes over 25%, lower `UFO_SHARE_OF_CROSSBOW` uniformly** -- never special-case
  one list.
- `checkFieldGuide()` in `tools/loot-audit-offline.lua` asserts, with lists written out: absent from
  every crossbow-never list, present in every list holding the crossbow, present in both shop
  lists, at most once per list. Two negative cases (put on household shelving, lost from a crossbow
  list). `loot-sandbox-scaling-test.lua`'s `books` pattern is a list of two (the Archery books and
  the field guide); the three Bowyer magazines are still not in it.

## The five sandbox loot sliders

`sandbox-options.txt` ships five integer options on the `RadArchery` page — `LootGeneral`,
`LootBows`, `LootArrows`, `LootQuiver`, `LootBooks` — each `0..1000`, default `100`, read as a
percent. `RadArchery.LootCategories` in `lua/shared/RadArcheryRegistry.lua` maps a category string
to its shortName and default in ONE place; no handler spells `"LootBows"` twice.

**Effective weight = base × `LootGeneral`% × `<category>`%.** Multiplicative, not additive.
`RadArchery.scaledLootWeight(baseWeight, category)` is the only function that computes it, and
the three chokepoints (`addItem`, `addOutfit`, `addVehicle`) each call it before inserting.

- **`nil`, never `0`, is the contract.** At either factor 0, `scaledLootWeight` returns `nil` and
  the chokepoint skips the `table.insert` *and* the `record` call entirely. It must not insert a
  weight of 0: `ItemPickerJava.getActualSpawnChance` (`ItemPickerJava.java:2119-2139`) computes
  `(baseChance * 100 * lootModifier + zombieDensity) * overTimeModifier`, so a 0-weight entry
  still spawns wherever zombie density is nonzero — a "0%" that occasionally spawns is exactly
  the silent no-op this project is built against.
- **An unknown category errors loudly.** `getLootCategoryPercent` calls `error()` on a category
  not in the table. A typo'd category is this mod's bug, not a player choice, and must fail on the
  first `injectLoot()` rather than silently behave as some percentage nobody chose.
- **Absent or non-numeric falls back to the registry default (100), never to 0.** Same shape as
  `getBowStrainFactor`. This is what lets `RadArcheryLootAudit.lua` and `tools/loot-audit-offline.lua`
  keep asserting the unscaled base table with no `SandboxVars` set at all — do NOT make either
  sandbox-aware.
- **The defaults are duplicated** between `RadArchery.LootCategories` and the option blocks in
  `sandbox-options.txt`, and **nothing checks that they agree.**
  `tools/loot-sandbox-scaling-test.lua` exercises the registry side only. Change one, change both.
- **Zeroing a category makes the self-audit report failures.** It asserts the 100% base table, so
  the zeroed items read as "appears in no list at all", and zeroing `LootBooks` additionally trips
  the library reachability check (every library list this mod injects into is a book list). That
  is the audit working, not a regression.

### Why the injection needs `OnPreDistributionMerge`

`RadArcheryLoot.lua` registers a second handler that calls `getSandboxOptions():load()`, guarded
`if isServer() then return end`. Without it, **the sliders silently read back as 100% on every
continued single-player save after the character's first spawn.**

`MainScreen:setDefaultSandboxVars()` (`MainScreen.lua:938-941`) calls `resetToDefault()` +
`toLua()`, and the "Continue" flow (`MainScreen.lua:1292-1298`) calls it **unconditionally** for
every Sandbox save before checking whether a character exists. The true per-save values only
arrive via `SandboxOptions.load()` at `IsoWorld.java:1895` — one event *after* `OnInitWorld`
(`:1892`), where `injectLoot()` runs, and `ItemPickerJava.Parse()` (`:1900`) snapshots the tables
once and never re-reads them (`ItemPickerJava.java:302-312`). So the injection would read
defaults. Front-running the engine's own call at `OnPreDistributionMerge` (`:1885`) closes it;
`SandboxOptions.load()` (`SandboxOptions.java:968`) is safe to call a second time because
`applySettings()` (`:456-473`) is pure deterministic setters, and a brand-new save's
`FileNotFoundException` is swallowed at `:988`.

**The `isServer()` guard is load-bearing, not defensive.** `GameServer.doMinimumInit()` already
reads `<servername>_SandboxVars.lua` into `SandboxVars` before `IsoWorld.instance.init()` is
called (`GameServer.java:1467-1481` from `:768`, versus `:782`). Running the fix unconditionally
would make a dedicated-server **restart** pick up the frozen `map_sand.bin` snapshot from world
creation instead of the operator's current config — a regression from what already shipped. Both
halves were verified on a real Linux server: see `2026-09-08-sandbox-loot-settings-plan.md` for
the four-deployment verification record and the derivation.

Related: [[skill-books]], [[quiver]].

## The in-game self-audit

`lua/server/item/RadArcheryLootAudit.lua` reads the live distribution tables back rather than
looking for loot. `RadArchery.Debug = true` runs it on world init; `RadArchery.auditLoot()` runs it
from the in-game console at any time, with no restart. It replays `RadArchery.lootLog`, the
injection log `RadArcheryLoot.lua` fills (once per Lua state, behind `RadArchery.lootDone`); a
missing log fails the audit with "no injection log". Read the results with
`Get-Content "$env:USERPROFILE\Zomboid\console.txt" -Wait -Tail 200 | Select-String "RadArchery"`.

**Every expectation in it is written out, never imported from `RadArcheryLoot.lua`.** A check that
reads its expectations from the code under test passes no matter what that code does. The
duplication is the point; do not "DRY" it.

- **A weight is a literal percent chance per roll, independent of every other item in the list.**
  `getActualSpawnChance` (`ItemPickerJava.java:2118`) computes
  `(weight * 100 * lootModifier + zombieDensity) * overTimeModifier` against `Rand.Next(10000)`, so
  weight 8 at the default modifier is a 4.8% chance per roll. **The list's total weight does not
  divide into it** — a big list is not a worse place to be, it just holds more stuff.
  `lootModifier` is the per-category sandbox setting: `getLootType` (`:1563`) sorts a bow into
  `RangedWeapon` and the carbon arrow into `Ammo`, both defaulting to 0.6
  (`SandboxOptions.java:89-95`).
- **Crowding is reported as two different numbers, both wanted.** "Mod share" is mod weight over
  the list's total — since every item rolls independently, that ratio is the expected fraction of
  what spawns here that is mod content. "Any mod item" is the probability a container yields at
  least one, which comes from the per-roll chances, not the ratio.
- **`table.sort` throws outright on a mixed-type comparison, and `VehicleDistributions` mixes
  string part names with numeric indices.** The audit sorts by `tostring`; a plain `table.sort`
  crashes the whole run the moment vehicles are walked.
- **Nothing is exempt from the reachability failure, and the one exemption that existed is gone.**
  While the books were mirrored they were excused from it, because the check asks whether *this
  mod* picked a list name that reads right and goes nowhere — a question with no meaning for a
  placement copied from vanilla. (`LockerArmyBedroomHome` is defined in `ProceduralDistributions`,
  referenced by no room's `procList` anywhere in the game, and holds vanilla's own Aiming and
  Reloading books, which cannot spawn there either.) Every list in the file is now a placement
  this mod chose, so **do not reintroduce the exemption**: it was the narrowest one that worked
  and it is still one more way a dead list can pass.
- **`BagsAndContainers` is deliberately absent from the two-root sweep.** That sweep feeds only the
  per-tier presence and tier-ratio checks, and no bow is injected into a bag; both walk
  `sub.items`, which a flat bag array does not have, so adding the root would contribute nothing
  while reading as coverage. The bag scope is checked where it is used, in the replay and crowding
  passes.
- **A bag array's roll count is not a property of the array.** Three bag tables set
  `items = BagsAndContainers.SurvivorItems` and each carries its own `rolls`, so the audit reports
  the **maximum** over every bag referencing it — not the first found, which would depend on
  `pairs()` order and make the printed chance vary between runs.
- The audit's handler runs after the injection's because PZ loads the directory alphabetically
  (`...Loot.lua` before `...LootAudit.lua`) and handlers fire in registration order. If that ever
  changes, the manual console call still works.

## The slingshot, marbles and the marble pouch

Toy and sport containers only, never `GunStoreCases` (`slingshot.md`). The slingshot rides
category `bows`, the marble and the pouch `arrows`. **The pouch is priced by payload, like the
arrow packs:** every marble list also rolls `Base.RadMarblePouch` at `MARBLE_POUCH_SHARE = 0.1` of
its loose-marble weight; 20 to a pouch, that roughly doubles the list's marble supply. They are not
in `ARROW_PAYLOAD` (marbles are not arrows). `loot-audit-offline.lua` fails a slingshot list with no
marbles, a marble list with no pouch, and a pouch list with no loose marbles; the in-game audit's
`SLINGSHOT_LOOTABLE` requires all three findable.

## The shotgun primers ride the gun and ammo lists, not the slingshot's

`Base.RadShotgunPrimer` is found only where guns and gun ammo are (`shotgun-primer.md`):
`PRIMER_LISTS` in `RadArcheryLoot.lua`, loose weight per roll before the sliders --
`GunStoreAmmunition 3`, `GunStoreMagsAmmo 2`, `ArmyStorageAmmunition 2`, `GunStoreShotguns 1.5`,
`SWATStorageAmmunition 1`, `FirearmWeapons_Late 1`, `Hunter 1`, `HuntingLockers 1`,
`FirearmWeapons_Mid 0.8`, `GarageFirearms 0.8`, `FirearmWeapons 0.6`. Category `arrows`, container
scope only. **Every primer list also rolls `Base.RadShotgunPrimerPack` at `PRIMER_PACK_SHARE =
0.1`** of its loose weight -- its own constant, not `MARBLE_POUCH_SHARE`, so retuning marbles never
moves primers.

- **Deliberately absent:** `PawnShopGuns`, `GunStoreRifles`, `GunStoreGuns`, `GunStorePistols`
  (RadGunMod already crowds them to 23.8-24.8% combined, the reason `MANUFACTURED_CAPS` exists);
  `PoliceStorageAmmunition` (no room's `procList` draws it, so the reachability check would fail
  it); every toy and sport list; `GunStoreCases`.
- **As built** (offline audit and the in-game `RadArchery.auditLoot()`, which agreed): primer in 11
  lists, average 3.05%, best 7.01% (`GunStoreAmmunition`) per container; pack average 0.31%, best
  0.72%. `GunStoreShotguns` mod share 22.1% -> 23.3%. Combined with RadGunMod: `FirearmWeapons`
  20.2%, `FirearmWeapons_Mid` 18.2%, `FirearmWeapons_Late` 19.7%, `GarageFirearms` 13.7%,
  `ArmyStorageAmmunition` 10.1%, `GunStoreMagsAmmo` 8.6%, `GunStoreAmmunition` 6.7%,
  `SWATStorageAmmunition` 6.0%. **The worst combined share is unchanged at 24.8%
  (`PawnShopGuns`)**, across 23 shared lists.
- **The audit clause:** `checkPrimers()` in `loot-audit-offline.lua`, every expectation written
  out -- neither item in the toy/sport lists or `GunStoreCases`, the slingshot in no primer list,
  primers only in the 11 allowed lists, a pack wherever there is a loose primer and vice versa,
  primers somewhere, and less total weight than the marble. Four negatives (primer in a toy crate,
  primer in `GunStoreCases`, pack lost from one list, primer lost from every list). The in-game
  audit's `PRIMER_LOOTABLE` requires both findable, and `NEVER_LOOTABLE` carries the registrar
  `RadTracerShotgunPrimer` and the hidden bang profile `RadPrimerBang`.
- **Not yet checked in game:** primers and packs actually rolling in freshly generated gun-store,
  army and hunting containers (container loot rolls once, at generation).

## Steel ball bearings: the slingshot's lists, mechanics and hunting; the rock never

`Base.RadBallBearing` (`slingshot.md`) is `BEARING_LISTS` in `RadArcheryLoot.lua`, loose weight per
roll before the sliders, category `arrows`, container scope only:

- **The slingshot's seven, each strictly rarer than the marble beside it**: `CrateToys 1.5`,
  `GiftStoreToys 1.2`, `GigamartToys 1.2`, `BedroomSidetableChild 1.0`, `ClosetSportsEquipment 0.4`,
  `CrateSports 0.25`, `SportStoreAccessories 0.25`.
- **Five more, because a steel bearing is a mechanic's and a hunter's part, not only a toy**:
  `MechanicShelfTools 1.5` (room `mechanic` only), `ToolCabinetMechanics 1.0` (`mechanic`,
  `carsupply`, `storageunit`), `GarageMechanics 0.8`, `Hunter 0.5`, `HuntingLockers 0.5`. **Not**
  `MechanicSpecial` (also draws attics, living rooms and halls), `StoreShelfMechanics` (gas and
  convenience stores), `CrateMechanics` (household) or `MechanicShelfMisc` (no room draws it, so the
  reachability check would fail it). The slingshot gained none of these lists.
- **Every bearing list also rolls `Base.RadBallBearingPack` at `BEARING_PACK_SHARE = 0.1`** of its
  loose weight -- its own constant, never `MARBLE_POUCH_SHARE`.
- **As built** (offline audit and the in-game `RadArchery.auditLoot()`, which agreed): bearing in
  12 lists, average 1.96%, best 3.55% per container; pack average 0.20%, best 0.36%; total bearing
  weight 10.1 against the marble's 23.5. `Hunter` mod share 21.5% -> 21.6% and `HuntingLockers`
  19.4% -> 19.5%. **The worst combined share is unchanged at 24.8% (`PawnShopGuns`)**, which bearings
  do not enter. The in-game audit's highest mod share stayed 25.0% `CampingStoreBooks`, as before.
- **The rock is never loot**: craft-only, so `RadSlingshotRock` is in `NEVER_LOOTABLE` with the
  registrars `RadTracerBallBearing` and `RadTracerSlingshotRock`.
- **The audit clause:** `checkBearings()` in `loot-audit-offline.lua`, every expectation written
  out -- neither item in `GunStoreCases` or any list outside the twelve (container root only), a
  pack wherever there is a loose bearing and vice versa, bearings somewhere, the bearing strictly
  rarer than the marble in each of the seven shared lists and in total, the slingshot in none of
  the five mechanics and hunting lists, and the rock in no list of any root. Six negatives (bearing
  in `GunStoreCases`, bearing no rarer than the marble in `CrateSports`, pack lost from one list,
  bearing lost from every list, rock in a toy crate, bearing in a list outside its set). The
  in-game audit's `BEARING_LOOTABLE` requires both findable.

## Audit

`luajit tools/loot-audit-offline.lua` replays the loot injection against the real vanilla
`ProceduralDistributions`, `Distributions` and `VehicleDistributions` tables without launching the
game, then breaks those tables **sixteen** ways for the gear, **nine** more for the books and
**two** for the crossbow field guide, to confirm each defect class is still detected. Three of the gear cases are the reachability net: an
injection into a real, correctly named list that no room draws from; a served room type left
unreachable; and a vehicle part flooded with packaged arrows. Every earlier check passes on all
three.

The book half asks a different question, and the question is the point. It does not compare the
placement against anything vanilla does — there is nothing left to compare it to. It resolves each
book list back through `Distributions.lua` to the rooms that draw it, and **names the room types
the feature promises**: camping store and its back room, outdoor supply and its back room, fishing
store, hunting store and its back room, public library, university library. A room with no book
reachable is reported by name rather than as a count, because a count that still passes while one
shop type yields nothing is the exact failure the mirror had. Two vacuity guards sit under it: one
for the injection stopping altogether, and one for this file's own room map coming back empty,
which would otherwise blame the mod for a change in `Distributions.lua`.

`RADARCHERY_LOOT_DUMP=1 luajit tools/loot-audit-offline.lua` prints the per-container
probabilities the vault's `loot-table.csv` and `loot-table-discord.md` are built from, so those two
files are regenerated rather than hand-computed.
