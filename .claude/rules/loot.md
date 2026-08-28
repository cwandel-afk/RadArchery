---
paths:
  - "42/media/lua/server/item/**/*.lua"
  - "tools/loot-audit-offline.lua"
---

# Loot distribution

`lua/server/item/RadArcheryLoot.lua` injects into four roots on `OnInitWorld`:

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
- **`BagsAndContainers.<name>`** — bag loot, and the only root here that is **not** a table of
  lists: it is a flat `{name, weight, ...}` array with no `items` wrapper of its own, so it needs
  its own accessor (`addBag`). `BagsAndContainers.SurvivorItems` is referenced **by** three bag
  tables — `SurvivorBag`, `SurvivorBag_Mid` and `SurvivorBag_Late` all set
  `items = ...SurvivorItems` — so injecting into the array once covers all three, exactly as
  injecting into a vehicle *part* table covers every vehicle referencing it. Injecting per bag
  instead enters the same item three times into one array.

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
- **Watch the sum, not the single weight.** A list receives sixteen bow colors at once. Keep
  each list at or under a quarter mod content; the audit flags anything above 25%.
- **RadGunMod shares twenty of these lists.** Neither mod's own audit can see the other's weight,
  so `tools/loot-audit-offline.lua` replays `../RadGunMod`'s loot script too and reports the
  combined share. `PawnShopGuns` is the tightest at ~23%; lower a weight in one of the mods
  before it crosses 25%.
- **Craft-only and render-only items must appear in no list**: the three carved bows, all five
  carved-line arrows (`CarvedArrow`, `FineCarvedArrow`, `StoneTippedArrow`, `BoneTippedArrow`,
  `TippedCarvedArrow`), the two `NockedArrow*` display items and the six tracer registrars.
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
  the 25% combined hard failure. It is the only list where the bow bump is ×1.5 rather than
  ×2, and it carries no crate.
- **`GunStorePistols` carries no bow, for the same reason.** RadGunMod holds 37.6 against
  vanilla's 126.5, which caps this mod at ~4.5 there — one tier of bows alone is 4.5. It
  takes arrows and packs only; the bows reach the same gun-store display case through
  `GunStoreRifles` and `GunStoreShotguns`, which the room draws alongside it.

Bow color weights are fractional and split per tier — see `bow-color-variants.md` before adding
a color.

## Skill books are MIRRORED from vanilla, not authored

Every other table in `RadArcheryLoot.lua` is a curated placement decision. The book tables are
not. The brief was that the Archery books spawn exactly where the Aiming and Reloading books do,
and those two are byte-identical to each other in all three roots they appear in — 23 procedural
lists, 8 vehicle part tables and one bag array, the same tier weights in every one. So the
implementation reads vanilla's own placement at load and copies it, rather than transcribing 32
tables of numbers that would silently rot the first time the base game retunes a list.

- **`BookAiming` is the twin that is read**, not `BookReloading`. They agree today; if a patch
  splits them this file follows Aiming, and the count assertion is what surfaces the change —
  rather than a wrong number nobody notices.
- **A mirror can find nothing and report success**, which is this codebase's worst failure class,
  so the counts are asserted rather than trusted. A patch renaming the books, or a load-order
  change running this before the distribution tables are populated, drops a count to zero and
  prints. **Do not relax those numbers to quiet a print** — they are measurements of the shipped
  game, and `loot-audit-offline.lua` re-derives them from the same vanilla files. The print is
  deliberately **not** behind `RadArchery.Debug`: in game, books that spawn nowhere are
  indistinguishable from bad luck.
- **Tiers are mirrored individually, never summed and redistributed.** Vanilla thins the higher
  tiers within a list (10/8/6/4/2 on a gun-store literature shelf) and several lists carry only
  tiers 1-3 or only 4-5. That shape *is* the placement; collapsing it to one number per list would
  put Archery V on a living-room shelf where vanilla puts no book above tier 3.
- **The walk is deduped by TABLE IDENTITY, not by name.** Vanilla aliases the same array under
  more than one key — three bag tables share `SurvivorItems`, and the vehicle tables are built
  from references — so a name-keyed walk hands the same array over twice and doubles every weight
  in it. That is invisible afterwards: the list spawns books at twice the intended rate with a log
  that looks correct, because both injections really did land.
- **Each array's length is snapshotted before the walk.** Every caller appends to the same array
  the scan reads, so scanning and injecting in one pass would walk over entries it had just added
  — and since those are `BookArchery` rather than `BookAiming` it would not loop forever, it would
  quietly read past the end of what it meant to examine.
- **Only the flat arrays at the top of `BagsAndContainers` are eligible**, identified by a string
  in slot 1. The bag tables themselves (`{rolls =, items =, junk =}`) are skipped deliberately:
  their `items` is a reference to one of those arrays, so accepting both shapes enters every book
  twice.

### The themed supplement — the one authored half

The mirror is faithful, and that is its limit: vanilla puts firearm books where **firearm** books
belong — gun stores, army surplus, bookshops, police laundry — and touches none of the camping,
hunting, ranger or sport lists this mod is built around. Mirroring alone ships an archery manual
findable only in a gun store while every bow, arrow and quiver waits in the hunting lodge next
door. `BOOK_LISTS` is therefore authored in the same terms as `BOW_LISTS`: chosen by what vanilla
already stocks, checked for room reachability by the audit, kept under the crowding ceiling.

- **One number per list, thinned across tiers by vanilla's own ratio.** Every vanilla list with a
  full set thins the same way (`GunStoreLiterature` 10/8/6/4/2, `BookstoreBooks`
  1/0.8/0.6/0.4/0.2), so the entry is the tier-1 weight and `BOOK_TIER_SCALE` reproduces the
  curve. Five numbers per list would be five chances to drift from that shape.
- **A list may appear in the supplement or in the mirror, never both.** A double injection is the
  one book defect the audit reports as a hard failure, and it is reachable without anyone editing
  the file — a future patch putting `BookAiming` into, say, `Hunter` would make the two collide.
  `injectBooks` resolves it in the mirror's favour and prints, rather than trusting the two tables
  to stay disjoint. `HuntingLockers`, `SurvivalGear` and `Trapper` are therefore **deliberately
  absent** from the supplement: vanilla already carries `BookAiming` in all three. **Do not
  "complete the set"** — `injectBooks` would skip them and print on every world load.
- **Those names were read out of the LOADED tables, not grepped:**
  `RADARCHERY_BOOK_LISTS=1 luajit tools/loot-audit-offline.lua`. A regex over
  `ProceduralDistributions.lua` gets this wrong — the file mixes tab and four-space indentation,
  and a name-matching pass attributed `HuntingLockers`' books to a neighbouring list.

Related: [[skill-books]].

## The in-game self-audit

`lua/server/item/RadArcheryLootAudit.lua` reads the live distribution tables back rather than
looking for loot. `RadArchery.Debug = true` runs it on world init; `RadArchery.auditLoot()` runs it
from the in-game console at any time, with no restart. Read the results with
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
- **Mirrored book lists are exempt from the reachability failure, and only they are.** That check
  asks whether *this mod* picked a list name that reads right and goes nowhere. The question has
  no meaning for the books, whose placement is copied from vanilla — `LockerArmyBedroomHome` is
  defined in `ProceduralDistributions`, referenced by no room's `procList` anywhere in the game,
  and holds vanilla's own Aiming and Reloading books, which cannot spawn there either. **The
  exemption is deliberately the narrowest one that works:** a list is exempt only if *every*
  container injection into it is a book, so the moment a bow, arrow or quiver also lands there the
  failure comes back. It cannot quietly excuse a curated placement mistake.
- **`BagsAndContainers` is deliberately absent from the two-root sweep.** That sweep feeds only the
  bow-colour fairness and tier-ratio checks, and no bow is injected into a bag; both walk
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

## Audit

`luajit tools/loot-audit-offline.lua` replays the loot injection against the real vanilla
`ProceduralDistributions`, `Distributions` and `VehicleDistributions` tables without launching the
game, then breaks those tables **fifteen** ways to confirm each defect class is still detected.
Three of those are the reachability net: an injection into a real, correctly named list that no
room draws from; a served room type left unreachable; and a vehicle part flooded with packaged
arrows. Every earlier check passes on all three.

`RADARCHERY_LOOT_DUMP=1 luajit tools/loot-audit-offline.lua` prints the per-container
probabilities `docs/loot-table.csv` and `docs/loot-table-discord.md` are built from, so those two
files are regenerated rather than hand-computed.
