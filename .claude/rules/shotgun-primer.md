---
paths:
  - "42/media/scripts/ammo/Primer_*.txt"
  - "42/media/scripts/ammo/Pack_Primer.txt"
---

# The shotgun primer: a slingshot round that goes off where it stops

`Base.RadShotgunPrimer` (loot-only, packed 20 to a `Base.RadShotgunPrimerPack`) is the slingshot's
second round. It does next to no damage, and wherever the shot stops -- in a zombie, in an Archery
Target, or on the square a missed shot lands on -- it goes off with one bang (noise range 30,
zombies come) and **leaves nothing behind**. Verified in SP and on a dedicated server with a second
player watching, 2026-10-25 and 2026-10-26 (`2026-10-25-shotgun-primers-plan.md`, its
`## Verification` section). The slingshot side is `slingshot.md`; the trap it borrows is
`firecracker-arrow.md`.

## The bang is a hidden `HandWeapon`, built into an `IsoTrap`

`new IsoTrap(attacker, weapon, cell, sq)` copies `NoiseRange`, `ExplosionSound` and every other
trap field straight off the weapon (`IsoTrap.java:100-129`). `triggerExplosion()` plays the sound
and raises `WorldSoundManager.addSound(..., noiseRange, ...)` when `noiseRange > 0`
(`IsoTrap.java:418-428`), and draws fire/explosion/smoke circles only for those ranges above 0,
which default to 0. **So a noise-only bang is a weapon script with `NoiseRange = 30`, an
`ExplosionSound`, and every other trap field left unset.** `isInstantExplosion()` is derived from
the timer, sensor and remote fields (`HandWeapon.java:2623-2625`); there is no script key for it,
so leaving them unset makes it instant.

That weapon is `Base.RadPrimerBang` (`Primer_Bang.txt`, `RadArchery.PrimerBangItem`): `Type =
Weapon`, `NoiseRange = 30`, `ExplosionSound = RadPrimerBang`, `Icon = ShotgunAmmo`, `Hidden =
TRUE`, `FireRange = 0`, **no model block, no `WeaponSprite`, no `Ranged` line** -- it is never
held, and `IsoTrap.initSprite` falls back to a stock sprite. It is in no loot list and in
`NEVER_LOOTABLE`; `Hidden` keeps it off the admin item viewer.

- **Never `OBSOLETE = TRUE`, and no "disabled" or "debug only" key.** `ScriptBucket.java:207-210`
  skips an obsolete script at load (`getObsolete()` -> `continue`). The item would never register,
  `instanceItem` would return nil, and `bangPrimer` would answer `"no item"` forever: no bang, no
  error. `bow-balance-test.lua` asserts the script carries none of `OBSOLETE`, a timer, sensor,
  remote, range, duration, `CanBeReused`, `PlacedSprite` or `NoiseDuration`, and that it declares
  `item RadPrimerBang` with `NoiseRange = 30`.
- **The constant has a capital `I`** (`PrimerBangItem`), exactly as `FirecrackerItem`, so
  `arrow-selection-audit.py`'s `item = "Base.X"` regex does not collect it; the balance test's
  script block is what guards its declaration.
- **`NoiseDuration` is left unset on purpose.** On a server `playExplosionSound`
  (`IsoTrap.java:472-502`) takes the `noiseRange > 0 && noiseDuration > 0` branch only when a
  duration is set; with it unset the placed trap plays through
  `PlayWorldSoundServer(sound, false, square, 0, 50, 1, false)` -- the by-name path the firecracker
  verified on a dedicated server, and the one the primer was verified on too.

## One trap builder, two callers

`RadArcheryFirecracker.lua` builds both traps through one file-local
`placeAndTrigger(player, weapon, square)`: the four-argument `IsoTrap.new`, then `place()` on a
server, else the `IsoMolotovCocktail.Explode` shape (`AddTileObject` only if
`shouldPlaceInWorldAfterThrowing`, `triggerExplosion()` with no argument if instant). The
per-deployment reasoning is the firecracker's and is not repeated here (`firecracker-arrow.md`).

`RadArchery.bangPrimer(player, square)` is the primer's caller: an MP client `error()`s (the
server's `AddExplosiveTrap` packet already builds the trap on every client); a nil player or
square returns `"no target"`; a nil `instanceItem(RadArchery.PrimerBangItem)` returns `"no item"`;
otherwise `placeAndTrigger` and `"banged"`. **No igniter, nothing spent -- the shot is the spend.**
It never reads the player's inventory. In game the SP console read `primer: ... via explode`, the
server `via place`, as designed.

## `bang`, never `detonates` or `groundOnly`

The row is `SlingshotAmmo.primer`: `ammoType "radarchery:shotgun_primer"`, `recoverChance 0`,
`damageMulti 0.06`, `critMulti 2.0`, `rangeMulti 1.0`, `hitBonus 2`, `nockedDisplay
Base.RadNockedMarble` (reused), `launcher "slingshot"`, `bang = true`, and **no `broken`,
`sandboxKey`, `detonates` or `groundOnly`**. `RadArchery.ammoBangs(entry)` is the only reader, and
only the three stop points ask it.

- **Not `detonates`:** that flag also drives the igniter gate at nock, the radial's blocked rows,
  the always-break with a Broken twin, the repair-map skip and the handbook's Ignition line. Every
  one of those would be wrong; with no `detonates` key they all behave as for a marble.
- **Not `groundOnly`:** one flag, one meaning. `recover-chance-test.lua` asserts exactly one
  ground-only row (the marble) and exactly one bang row, in `SlingshotAmmo`.
- **`arrow-selection-audit.py` skips `bang = true` lines in the broken-twin pairing**, as it skips
  `groundOnly = true`; the flag must be spelled literally. Dropping it from a row with no `broken`
  fails the audit (its negative fixture).
- **Its own AmmoType and registrar** (`RadTracerShotgunPrimer`, `ammo-types.md`): a shared
  `radarchery:marble` would make `loadedArrow`'s AmmoType fallback resolve a primer to the marble.
  The slingshot script's `AmmoType` stays the marble's; a primer load is named by modData.

## Branch order at the three stop points

Each asks `ammoBangs` **before** every branch that could drop, roll or return early. A shot reaches
one stop point once (`arrow-recovery.md`'s decide step), so it bangs exactly once.

| Stop point | Where | What a bang row skips |
|---|---|---|
| Zombie | `onHitZombie` (`RadArcheryRecovery.lua`), after the `detonates` block, before the ground-only block; bangs at `zombie:getSquare()` | lodge, `ZombRand`, drop. The guards above it (`recoveryRunsHere`, the shove check) stay, so an MP client and a shove never bang |
| Miss | `landMissedArrow` (`RadArcheryMissedArrow.lua`), after the landing walk and the floor resolution, before `local detonates` | the marble's kept roll, the break roll and `instanceItem`. The landing roll `ZombRand(1001)` is the only one used. **No floor means `"no floor"` and no bang**, as for the firecracker |
| Archery Target | `resolveTargetHit` (`RadArcheryTarget.lua`), after the XP block, before the recovery roll | the recovery roll, `instanceItem`, the face/base lodge and the drop. Target XP is paid exactly as for a marble (keyed on the weapon) |

## The sound: a `file =` clip through the trap's emitter works

`sound RadPrimerBang` (`radarchery_sounds.txt`) plays `media/sound/RadPrimerBang.ogg` (the user's
clip; Vorbis, stereo, 44.1 kHz, same format as the other three) with `category = Item`,
`maxInstancesPerEmitter = 2`, `volume = 0.35`, `distanceMax = 60`. **Verified:** it plays in SP at
all three stop points, once per shot, not cut off; on the server the watcher heard it and it
**never played twice** (the `AddExplosiveTrap` packet plus the relay do not double it). Task 13's
name-only fallback was not needed.

- **The clip's `volume` IS applied.** At 1.0 it was too loud; 0.35 was set by ear and audibly
  changed the level. That is the opposite of what the file's header note says of world-emitter
  playback of mod clips (`animation-clips.md`): through `IsoTrap`'s `playSoundImpl` a `file =` clip
  resolves and honours `volume`.
- **Audible distance was NOT measured** -- judged fine by ear in SP and on the server; there was no
  reliable way to measure it. Whether `distanceMax = 60` acts on a file clip is unknown; do not
  quote a hearing range from it. Zombies converge from about 30 tiles, which is `NoiseRange`.
- Until Task 13 the script used vanilla `FireCrackerExplode`; the code half was verified on that
  first, so the mechanism never depended on the custom clip.

## Damage: next to none

`damageMulti = 0.06`, kept by the user knowing the real counts. The engine has no minimum-damage
gate, so the hit still registers, `OnHitZombie` still fires and the bang still happens. With the
slingshot's real script damage **0.22 / 0.27** (`slingshot.md`) and the head-shot model
(`headShotsToKill`, mean hp 195), the mean is **~189 head shots at Archery 0 and ~147 at Archery
10** (best case, max roll at hp 180: ~158 / ~123), as `bow-balance-test.lua` prints. The plan's
table assumed the pre-nerf 0.36 / 0.44 and is stale. The literal "1/20 of the marble", 0.105,
would read about 108 / 84 by the same model (linear in `damageMulti`). The test pins mean >= 140,
best >= 115 at every level (A10's 146.7 / 122.8 are the floor) and `damageMulti * 20 <= marble`. The Handbook's head-shot row stays the
marble's.

**XP:** hit XP is a flat per-hit award keyed on the weapon (`archery-skill-xp.md`), so a primer
hit pays what a marble hit pays, and a load pays nothing (as for every slingshot load). Primers
being loot-only is the limit. Accepted.

## Items, art, recipes

- **No `Tags` line on the primer or the pack**: the quiver refuses them (they return to the main
  inventory) and no recipe can match them (`item-tags.md`). No Broken twin, no recovery option, no
  crafting recipe.
- `Primer_Shotgun.txt` (weight 0.005) and `Pack_Primer.txt` (0.075 against 20 loose at 0.1;
  packed is lighter, `mod-inventory.md`), both with the user's art at `scale = 0.01` and world
  attachments set in the attachment viewer (which strips comments; re-add them).
  `Primer_Shotgun.png` is **1024x1024**, not the usual 256: it loads fine and was left as is by
  decision. `Pack_Primer.png` is 256x256; both icons are 32x32.
- `RadArcheryOpenPrimerPack` (`OpenAmmoBox`, double-click) and `RadArcheryPackPrimers`
  (`PackingBox`, 20 `mode:destroy`) in `RadArcheryPackingRecipes.txt`, copied from the marble
  pouch pair, no gate.
- Handbook: the Slingshot page lists it from `SlingshotAmmoPreference` (`marble`, then `primer`)
  with Damage and `Goes off where it stops: Yes`, no Recovery and no Lands-on-the-ground line, and
  the pack under Packs (`archery-handbook.md`). Tap-R prefers the marble, then is sticky.

## Loot: where guns and gun ammo are

Category `arrows`, container scope only, never vehicles or outfits. Loose weights:
`GunStoreAmmunition 3`, `GunStoreMagsAmmo 2`, `ArmyStorageAmmunition 2`, `GunStoreShotguns 1.5`,
`SWATStorageAmmunition 1`, `FirearmWeapons_Late 1`, `Hunter 1`, `HuntingLockers 1`,
`FirearmWeapons_Mid 0.8`, `GarageFirearms 0.8`, `FirearmWeapons 0.6`; every list also rolls the
pack at `PRIMER_PACK_SHARE = 0.1` of that weight (its own constant, so retuning marbles never moves
primers). Details and the combined shares are in `loot.md`.

**Deliberately absent:** `PawnShopGuns`, `GunStoreRifles`, `GunStoreGuns`, `GunStorePistols`
(RadGunMod already holds them at 23.8-24.8% combined); `PoliceStorageAmmunition` (no room draws
it); every toy and sport list (the slingshot's own); `GunStoreCases` (no weapons).

## Accepted ceiling

A client holding a loaded slingshot can claim misses without shooting, rate-limited to the nock
floor (`arrow-recovery.md`). For a primer each false claim is a free bang; the marble and the
firecracker share the same ceiling. Not fixed.

## Testing

`arrow-recovery-test.lua` pins `bangPrimer` per deployment (SP builds once and triggers once, the
server calls `place()`, a client errors with nothing built, never reads the inventory) and the
three stop points (one trap each, nothing lodged or dropped, no `ZombRand` but the landing roll, no
bang without a floor, target XP as for a marble). `recover-chance-test.lua`, `loaded-arrow-test.lua`
(`ammoRowFor` exclusivity, the AmmoType fallback), `bow-balance-test.lua` (row, head shots, bang
script), `handbook-tier-test.lua` (routing) and `loot-audit-offline.lua` (the primer clause) cover
the rest. The sound and its loudness are verifiable only in game.

Related: [[slingshot]], [[firecracker-arrow]], [[arrow-recovery]], [[loot]], [[ammo-types]].
