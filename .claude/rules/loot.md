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
