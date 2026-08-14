---
paths:
  - "42/media/lua/server/item/**/*.lua"
  - "tools/loot-audit-offline.lua"
---

# Loot distribution

`lua/server/item/RadArcheryLoot.lua` injects into two roots on `OnInitWorld`:

- **`ProceduralDistributions.list[<name>].items`** — container loot. Bows and arrows
  reach hunting cabins (`Hunter`, `HuntingLockers`), ranger stations, gun/pawn retail, sporting
  and camping lists, survivalist and criminal stashes, all five `Garage*` lists at a deliberately
  tiny weight, and generic household shelving.
- **`Distributions[1].all.Outfit_<name>.items`** — the inventory a zombie in that outfit carries,
  which drops with the corpse. This is the only vanilla-supported way to get archery gear out in
  the world rather than inside a container: **there is no distribution hook for spawning an item
  loose on a floor tile or a table top.** Hunter, Ranger, Ghillie, Camper, Backpacker, the
  Survivalist family, Redneck and Farmer carry it.

Rules, all enforced by the audit:

- **Never verify loot by looting.** Container contents are random and the worst failure mode is
  silent — a misspelled list name makes `addItem` return without an error, so the item spawns
  nowhere with nothing to notice. Run `luajit tools/loot-audit-offline.lua` (no game launch), or
  call `RadArchery.auditLoot()` from the in-game Lua console. Set `RadArchery.Debug = true` in
  `lua/shared/RadArcheryRegistry.lua` to have it run automatically on world load.
- **Pick lists by contents, not by name.** `GunStoreCases` sounds like a weapon rack; its seven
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

Bow color weights are fractional and split per tier — see `bow-color-variants.md` before adding
a color.

## Audit

`luajit tools/loot-audit-offline.lua` replays the loot injection against the real vanilla
distribution tables without launching the game, then breaks those tables ten ways to confirm each
defect class is still detected.
