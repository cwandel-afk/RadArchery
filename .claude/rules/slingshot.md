---
paths:
  - "42/media/scripts/slingshots/**"
  - "42/media/scripts/ammo/Marble*.txt"
  - "42/media/scripts/ammo/Pack_Marble.txt"
  - "42/media/scripts/ammo/Primer_*.txt"
  - "42/media/scripts/ammo/Pack_Primer.txt"
  - "42/media/scripts/ammo/Bearing_*.txt"
  - "42/media/scripts/ammo/Pack_Bearing.txt"
  - "42/media/scripts/ammo/Rock_Slingshot.txt"
  - "42/media/scripts/crafting/RadArcherySlingshotRecipes.txt"
  - "42/media/lua/client/RadArcherySlingshotHolster.lua"
---

# The slingshot and its marbles

`Base.RadSlingshot` (loot-only) fires `Base.RadMarble` (loot-only, packed 20 to a
`Base.RadMarblePouch`), since 2026-10-25 the loot-only shotgun primer (`shotgun-primer.md`), and
since 2026-10-26 a loot-only steel ball bearing and a craft-only rock, one tier either side of the
marble (below).
**It is a parallel family on the bow path, not a bow**: it reuses the bow's
nock action, animations, strain, Archery scaling and hit XP by table key, and never enters
`RadArchery.Bows`. Verified in SP and on a dedicated server with a second player watching,
2026-10-23. Plans: `2026-10-22-slingshot-plan.md`, `2026-10-22-two-mesh-slingshot-plan.md`,
`2026-10-23-slingshot-aim-pose-plan.md`. The held mesh's Rest/Drawn swap is
`slingshot-drawn-look.md`; its own aim poses are in `animation-nodes.md`.

## The family: `Slingshots`, never `Bows`

`RadArchery.Slingshots = { RadSlingshot = true }` is in `RadArchery.Launchers` (so the shot,
recovery, miss, target, muzzle-flash and client-spend handlers serve it with no code of their own)
and in `RadArchery.BowLike` (= `Bows` + `Slingshots`). **`isBowLike` / `isBowLikeType` is the
predicate for the bow *path***: the nock, anim-type writer, off-hand display, strain, prone and
vehicle blocks, rack, reload and unequip doors and the fire sound all switched to it, and the three
server command handlers (`Prone`, `Strain`, `Vehicle`) validate the wire's type with
`isBowLikeType`. **Kept bow-only on purpose:** the Handbook's Bows page and tier rosters,
`StrainBowFamilyStems`/`StrainLetOffFamilies`, the balance test's bow loop and
`handbook-tier-test.lua`'s `Bows` count of 8.

- **The script lives in `scripts/slingshots/`, never `scripts/bows/`.** `arrow-selection-audit.py`
  requires every script in `bows/` to declare the carved-arrow AmmoType, and several tools glob
  `bows/` for bow-only facts. The core audits that must see the slingshot (`bow-reload-audit.py`,
  `shot-ammo-sync-audit.py`) read both directories; `muzzle-attachment-audit.py` `rglob`s every
  script and classes anything outside `crossbows/` as a bow (-Z), so it covers it unedited.
- **Every bow table it needs is one row**: `BowReloadAnim` (`"bownock"`), `BowNockMs` (1118 ms),
  `BowStrain` (0.58, half the crude bow), `BowArcheryScaling` (hit 51 + 4/level, crit 4, range 12).
  `BowArcheryScaling` duplicates the script and `bow-balance-test.lua` pins the drift.
- **Archery by default, Aiming behind `RadArchery.SlingshotUsesAiming`** (boolean, default off,
  added 2026-10-23, `2026-10-23-slingshot-uses-aiming-plan.md`). `RadArchery.usesArchery(type,
  crossbowOn, slingshotAimingOn)` counts a `Slingshots` key unless the third flag is a literal
  `true`; `getSlingshotUsesAiming()` is the only place the `SandboxVars` key is spelled.
  `weaponUsesArchery` is called by the XP hit hook, the target hook and the slingshot's branch of
  the aiming fold -- **not** by the nock, and not by the crossbow's fold, which reads
  `getCrossbowUsesArchery()` directly. **Off:** Archery from zombie hits (0.8 landed below
  Archery 5, the bows' rate) and Archery Target hits only. **On:** the XP wrapper hands vanilla's
  own Aiming award `hitCount × SlingshotAimingXpScale` (0.5) and no Archery is paid
  (`archery-skill-xp.md`); the target pays `aimingXpAmount` under the cap counted on **Aiming**
  (`archery-target.md`); the fold writes the script's Aiming terms back -- HitChance 53 (51 plus
  the marble's 2), CriticalChance 4, MaxRange 12.0, `AimingPerk*` 4 / 6 / 1 / 0.05 -- so the
  engine applies Aiming (`archery-skill-aiming.md`). **A marble load never pays XP, in either
  mode** (user, 2026-10-23): the nock skips its 0.25 token for any `Slingshots` type by table key,
  bows keep it. Nock speed and strain follow Archery in both modes. Verified in SP and on a
  dedicated server, 2026-10-23.

## The ammo: a parallel `SlingshotAmmo` table, and exclusivity on the host

`RadArchery.SlingshotAmmo = { marble, bearing, rock, primer }` with `MarbleByItemKey`, joined into
`AmmoByItemKey` (the only table `loadedArrow` reads, so damage, recovery, miss and target all see
the marble). **`MarbleByItemKey` now holds every slingshot round**, the primer included: the name
is a misnomer since 2026-10-25, kept rather than renamed. `SlingshotAmmoPreference` is
`{ "bearing", "marble", "rock", "primer" }`: best first, so a bare tap-R loads the bearing. **Not a `BowArrows` row**: that table feeds the radial, quiver tiers, arrow pages,
repair roster and recovery tests, and a marble there would be offered to every bow.

**`RadArchery.ammoRowFor(launcherType, itemKey)` is the whole exclusivity**: a slingshot resolves
only `MarbleByItemKey`, a bow only `ArrowByItemKey`. `RadArcheryNockAction:initVars` calls it
before `self.bullets` is set, on every host, so "a bow never nocks a marble and a slingshot never
nocks an arrow" is enforced by the server, not the UI. A bow still refuses a marble on a server
(verified).

The marble row: `damageMulti 2.1`, `critMulti 2.0`, `rangeMulti 1.0`, `hitBonus 2`,
`recoverChance 80`, `launcher "slingshot"`, `groundOnly true`, **no `broken`, no `sandboxKey`**.
The bearing and rock rows share that shape and differ only in `damageMulti` and `recoverChance`
(below).

- **No `Tags` line on the marble or the pouch.** The quiver admits `radarchery:arrow` only, so a
  marble falls through `stowArrow` to the main inventory, and no recipe can match an untagged item
  (`item-tags.md`). Marbles never get the quiver nock bonus: `bowNockMs` skips it for a slingshot.
- **Wording follows the family**: `RadArchery.verbKey(launcherType, verb)` over
  `LauncherVerbKeys` gives "Load / Unload / Load in" for a slingshot and the bows' "Nock" keys
  otherwise, at the three call sites in `RadArcheryArrowSelect.lua` (`translations.md`).

## Marbles, bearings and rocks land on the ground, never in a zombie

`groundOnly` is a per-row flag beside `detonates`. On a hit `RadArcheryRecovery.lua` rolls
`RadArchery.groundOnlyKept(entry, ZombRand(100))` once and on a win drops the round at the
zombie's feet with the `InventoryItem`-object overload of `AddWorldInventoryItem`
(`arrow-recovery.md`); a lost roll places nothing. **The chance is the row's own
`recoverChance`** -- 90 bearing, 80 marble, 60 rock -- through `getRecoverChance(entry)`, which
returns the row value when the row has no `sandboxKey`; no handler holds an 80. **A miss uses the
same row chance, not `MissedArrowBreakChance`**, which would lose 90% of missed marbles and make
an arrow slider govern a slingshot round. Deliberately no sandbox option for any of the three.

**The Archery Target does not read the row.** `resolveTargetHit` (`RadArcheryTarget.lua`) rolls
`RadArchery.getTargetRecoverChance()` -- the `TargetArrowRecovery` slider, default 90 -- for every
non-detonating row before the drop, every ground-only round included; only a won roll drops the
round flat on the target's square (no face lodging, no capacity used). So at the default 90 a rock
(row 60) comes back from the target more often than from a zombie: kept by decision (user,
2026-10-26), and `arrow-recovery-test.lua` pins that the target roll ignores the row. Corrected
2026-10-26; this page and `arrow-recovery.md` had said "one fixed 80" there.

A **primer** (`bang = true`) asks `RadArchery.ammoBangs` before all of this at each stop point and
goes off instead: nothing dropped, no roll (`shotgun-primer.md`).

## The invisible loaded marble

A nocked marble sits in the off hand as `Base.RadNockedMarble`, exactly as the display arrow does
for a bow, which is what keeps `Weapon = firearm` and the two-handed grip (`nocked-arrow-display.md`).
It must be a `Type = Weapon` item with a real model, because a secondary `HandWeapon` goes through
`addStatic` and a null model NPEs. **"Not rendered" is a real mesh at `scale = 0.0001`**: vanilla
`WorldItems/GolfBall`. It drew nothing in SP and to a watcher; no fallback was needed. A missing
mesh would not NPE but logs `Model not found` on every reset, which is why it is a real one.

## Damage: the head-shot model and the real zombie health

`RadArchery.headShotsToKill(min, max, crit, archery, damageMulti, critMulti, hp, grip)` is pure:
the bow damage chain (`bow-damage-model.md`) with the x3.0 head multiplier
(`HeadHitMultiplier`, `CombatConfigKey.java:12`) and the permanent `GripBow` 0.5. Script damage
is `0.22 / 0.27` after the first SP pass (the 0.36 / 0.44 design killed in ~2 head shots).

- **The model reads ~1.28x weaker than play, cause not found.** `bow-balance-test.lua` is pinned to
  the model at **hp 150**, typical 4-5 and best/worst 3-5 (4.15 at Archery 0, 3.22 at 10), which is
  the felt 3-4 head shots. `RadArchery.ZombieHealthNormal` (180-210, `IsoZombie.java:4506`) is the
  engine's Normal-toughness health; the bow tests' `HP = 150` is a known separate discrepancy
  (`bow-damage-model.md`).
- Not modelled: crits (a lucky head shot kills in 2), clothing, the x1.5 from behind, and body
  shots (x1.0 torso, about 10 at Archery 0, intended: "lighter, quieter").
- **Noise is a convention, unproven.** `SoundRadius 4 / SoundVolume 3` are half the crude bow's,
  but the only weapon reader traced (`IsoLivingCharacter.java:139`) is melee-only; the consumer
  for a ranged shot was never found.

## The item script

- **`AttachmentType = RadSlingshot`, the mod's own type**, not `HolsterSmall`: vanilla's type is
  admitted by four holster slots (`ISHotbarAttachDefinition.lua`: right, left, shoulder, ankle) and
  the shoulder and ankle made no sense. `RadArcherySlingshotHolster.lua` (client) adds
  `RadArchery.SlingshotAttachmentType` to the `attachments` table of the `HolsterRight` and
  `HolsterLeft` slot definitions only, adding a key rather than replacing the table; only the
  client's `ISHotbar` reads that table. The Rest block carries tuned `holster_right` /
  `holster_left` attachments. Never `Rifle`, so the back slot never takes it.
- **`Tags = Firearm;UseWorldStaticModel`**: the tag makes a hung or dropped slingshot draw its
  world model (always Rest), `slingshot-drawn-look.md`.
- **Repair: three single-fixer blocks** (`bow-repair.md`): the self-donor (50%), `Base.RubberBand=2`
  (35%) and `Base.DuctTape=2` (20%). No `base:repairwithtape` tag.
- **Sight band** (2026-12-11): `MinSightRange = 2`, `MaxSightRange = 4.8`, 0.4 x its `MaxRange`
  as for a bow (the vanilla Pistol's ratio); omitted, the band was 0 / 0. The fold writes
  `RadArchery.bowSightRange` every tick: with `SlingshotUsesAiming` off, at the Archery level and
  the loaded ammo's `rangeMulti` (2 / 4.8 at Archery 0 and 2 / 10.8 at 10 with a marble, observed);
  on, at level 0 (2 / 4.8 at any Archery, observed) and the engine scales it by Aiming
  (`archery-skill-aiming.md`, *Sight range*).
- **Sound**: `SlingshotRelease` (`radarchery_sounds.txt`, volume 0.5, `distanceMax 25`) through
  `RadArchery.SlingshotFireSound`; the dry-fire click stays `BowDryFire`.
- **The in-game attachment viewer strips every comment in the file** and can write back blocks the
  running game still has loaded. Restart before tuning, re-add the comments after, and run
  `comment-audit.py`.

## The pouch

`Base.RadMarblePouch` (`Pack_Marble.txt`) holds 20, weighs 0.15 against 20 loose at 0.2 (packed
is lighter, `mod-inventory.md`), and opens on double-click. It borrows vanilla `DiceBag` art:
`Icon = GemBag` and the `WorldItems/GemBag` mesh, **through its own `RadMarblePouch` block that
names the texture**. Vanilla's `DiceBag` block has no `texture` line (its clothing item picks one),
so pointing at it directly draws untextured (`models-and-icons.md`). Recipes
`RadArcheryOpenMarblePouch` / `RadArcheryPackMarbles` copy the arrow-pack pair and carry no gate
(`arrow-crafting.md`). The Handbook's Slingshot page lists it under Packs.

## Loot

Category `bows` for the slingshot and `arrows` for the marble and pouch, so the existing sliders
govern them. Toy and sport containers only (`CrateToys`, `GiftStoreToys`, `GigamartToys`,
`BedroomSidetableChild`, `ClosetSportsEquipment`, `CrateSports`, `SportStoreAccessories`), marbles
commoner than the slingshot, never in `GunStoreCases`. **Every marble list also rolls a pouch at
`MARBLE_POUCH_SHARE = 0.1` of its loose weight**, which roughly doubles that list's marble payload.
`loot-audit-offline.lua` fails a list holding the slingshot without marbles, marbles without a
pouch, or a pouch without loose marbles (`loot.md`).

## Audits that cover it

`arrow-selection-audit.py` (skips `groundOnly` and `bang` rows in the broken-twin count),
`bow-reload-audit.py` and `shot-ammo-sync-audit.py` (read `scripts/slingshots/`),
`bow-balance-test.lua` (script drift, head shots, lighter than the crude bow),
`loaded-arrow-test.lua` (the marble in `AmmoByItemKey`, `ammoRowFor`'s truth table, the two-mesh
list lengths and the Drawn muzzle), `recover-chance-test.lua` (each ground-only row's chance and
its boundary: 79/80, 89/90, 59/60), `arrow-recovery-test.lua` (hit, miss and target land on the
ground in all three deployments), `loot-audit-offline.lua` and `handbook-tier-test.lua`. The
primer's cases in each are listed in `shotgun-primer.md`; the bearing's and rock's are below.

## The shotgun primer

The second round (2026-10-25): loot-only, found where guns and gun ammo are, never in the toy and
sport lists. Damage `0.06` (~189 / ~147 mean head shots at Archery 0 / 10), and wherever it stops
it bangs through the firecracker's trap builder and leaves nothing. Its own AmmoType, registrar and
pack; the marble's invisible off-hand display. Everything else is `shotgun-primer.md`.

## The bearing and the rock (2026-10-26)

Two more ground-only rounds, one tier either side of the marble. Verified in SP and on a dedicated
server with a second player watching, 2026-10-26: the head-shot order and the ~90% / ~60%
recovery were reported as passing, with no exact shot or recovery counts recorded. Plan:
`2026-10-26-slingshot-ammo-tiers-plan.md`.

| Row | Item, weight | `damageMulti` | `recoverChance` | Source |
|---|---|---|---|---|
| `bearing` | `Base.RadBallBearing`, 0.02 | 2.7 | 90 | loot, loose or `Base.RadBallBearingPack` of 20 (0.3) |
| `marble` | `Base.RadMarble`, 0.01 | 2.1 | 80 | loot |
| `rock` | `Base.RadSlingshotRock`, 0.1 | 1.6 | 60 | craft only |

- **Rows, not handlers.** Both rows are `critMulti 2.0`, `rangeMulti 1.0`, `hitBonus 2`,
  `nockedDisplay "Base.RadNockedMarble"` (the reused invisible display), `launcher "slingshot"`,
  `groundOnly = true`, with no `broken`, `sandboxKey`, `bang` or `detonates`. No handler changed:
  `ammoRowFor`, the radial, the off-hand leak guard, recovery, miss, target and the Handbook all
  read the table. Each row sits on **one line with `groundOnly = true` spelled literally**, since
  `arrow-selection-audit.py` skips the broken-twin pairing only on a line carrying that text.
- **Own AmmoTypes and registrars**: `radarchery:ball_bearing` / `Base.RadTracerBallBearing` and
  `radarchery:slingshot_rock` / `Base.RadTracerSlingshotRock` (`ammo-types.md`). A shared
  `radarchery:marble` would make `loadedArrow`'s AmmoType fallback resolve the marble row. The
  slingshot script's `AmmoType` stays the marble's.
- **Head shots** (the model in `bow-balance-test.lua`, mean hp 195): rock 7.09, marble 5.40,
  bearing 4.20 at Archery 0; 5.50, 4.19, 3.26 at Archery 10. The test pins the `ceil` strictly
  ordered rock > marble > bearing at every level 0..10, with unrounded gaps of at least 1.0 and
  0.5 shots. The marble's own hp-150 pin is untouched.
- **Loads pay no XP**, as for every `Slingshots` launcher (`RadArcheryNockAction.lua`).
- **No `Tags` line on any of the three items**, so the quiver refuses them (`quiver.md`). The rock
  above all must never carry `base:stone` or `base:hammerstone`: vanilla
  `Make_Stone_Block_from_Stone` (the only `tags[base:stone]` consumer) would eat it, and the
  hammer tag would make it a kept hammer in ~13 vanilla recipes (`item-tags.md`).
- **The rock recipe** is `ChiselSlingshotRocks` (`RadArcherySlingshotRecipes.txt`): one
  `Base.Stone2` and any chisel, kept and worn, give five rocks (`time = 200`) under Miscellaneous,
  with no XP and no gate. The chisel row is an any-of `tags[...]` union; the stone is taken by id
  because `base:stone` also tags Limestone and the Flint Nodule (`arrow-crafting.md`). Verified
  with all four chisels, Limestone and Flint refused.
- **Art.** The bearing is the marble's mesh shape with its own texture and icon (`Bearing_Steel`),
  wired exactly as the marble: `scale = 0.01`, world offset `-0.0230`. The pack has its own mesh,
  texture and icon (`Pack_Bearing`) at `scale = 0.01`, its world attachment copied from the primer
  pack (`offset -0.0000 0.0000 0.0044`, `rotate -90.1507 0 0`). The rock has **its own
  `model RadSlingshotRock`** on vanilla's `WorldItems/Stone` mesh and `Stone_ChippedStone` texture
  at `scale = 0.1333` (vanilla `Stone` is 0.5), sized down in two passes in game, and keeps
  vanilla `Icon = Rock`. `bow-balance-test.lua` pins the block on the vanilla Stone mesh.
- **Loot**: bearings and packs in 12 container lists -- the slingshot's seven, each strictly rarer
  than the marble beside it, plus three mechanics and two hunting lists -- with the pack at its
  own `BEARING_PACK_SHARE = 0.1`; the rock is in no list (`loot.md`). The slingshot gained no list.

Related: [[shotgun-primer]], [[slingshot-drawn-look]], [[crossbow]], [[nocked-arrow-display]], [[arrow-recovery]],
[[bow-damage-model]], [[animation-nodes]].
