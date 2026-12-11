---
paths:
  - "42/media/lua/client/RadArcheryAiming.lua"
  - "42/media/scripts/bows/**/*.txt"
  - "42/media/scripts/slingshots/**/*.txt"
---

# Archery skill — half (2), the per-weapon Aiming replacement

> **Retired audits.** `archery-skill-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

`lua/client/RadArcheryAiming.lua` zeroes the bow's four `AimingPerk*` fields and folds an
Archery-scaled bonus into `HitChance` / `CriticalChance` / `MaxRange` instead. Half (1) is
`archery-skill-xp.md`. The crossbow has its own branch, live only behind the sandbox option
`RadArchery.CrossbowUsesArchery` (default off) -- see *The crossbow* below. The slingshot is folded
as a bow unless `RadArchery.SlingshotUsesAiming` (default off) is on -- see *The slingshot* below.

Only those three Aiming effects route through per-weapon fields (`CombatManager.java:2648`,
`IsoPlayer.java:3854`, `HandWeapon.java:966`); recoil, sway and the wind penalty read Aiming off
the **character** with no weapon field in between, so a rifle-trained character still holds a bow
marginally steadier — accepted, not a bug. Sight range is different: its base is a weapon field
this file writes, and the engine's Aiming factor stacks on top (*Sight range: Archery writes the
band*, below).

## The `MaxRange` fold leaks into target ACQUISITION — deliberately

**A user-approved divergence from vanilla, not a bug to "fix" later.** Vanilla's
`AimingPerkRangeModifier` only ever enters play through the owner-aware
`HandWeapon.getMaxRange(owner)` overload used when actually firing (`CombatManager.java:3584`);
the candidate-target list `CombatManager` rebuilds every tick instead multiplies the raw, no-arg
`weapon.getMaxRange()` by `weapon.getRangeMod(owner)` (`CombatManager.java:1404`), and
`getRangeMod` (`HandWeapon.java:516-529`) returns `1.0` for anything but a high-level
Blunt/Axe/Spear melee weapon — always `1.0` for a bow. Because we fold the Archery bonus into the
base `MaxRange` field itself instead of leaving it in `AimingPerkRangeModifier`, that raw
`getMaxRange()` sees the scaled value too, so Archery extends how far a bow can *acquire* targets,
not just how far it can fire once aiming. **Do not route the range bonus back through
`AimingPerkRangeModifier` to "match vanilla"** — the buff is intentional and has been reviewed.

## Aiming effects that still apply to bows

All of these read the perk off the **character**, with no weapon field in between, so none is
reachable from Lua. A rifle-trained character therefore holds a bow marginally steadier than a pure
archer, and kills animals with it faster too. Known and accepted.

- Recoil variance (`IsoGameCharacter.java:1246`) and recoil delay (`HandWeapon.java:1576`).
- Aim sway (`IsoGameCharacter.java:11792`) — and `updateAimingDelay` reads Aiming **twice**, the
  sway term plus a second, distinct one earlier in the same function
  (`IsoGameCharacter.java:11784`) scaling the recoil-delay threshold aiming must clear before the
  delay starts counting down.
- The wind penalty (`CombatManager.java:2592`) and the `(aiming + nimble) / 40` hit-chance penalty
  scale (`CombatManager.java:2536`).
- A PvP ranged critical-hit term (`CombatManager.java:3312`).
- Animals shot with a bow bleed out faster (`IsoAnimal.java:1155` —
  `dropDeadTimer /= 1 + perkLevel(Aiming) / 10`).

**`muscleStrainMod` is no longer on this list — it was resolved on 2026-08-18** by shipping
`StrainModifier = 0` on every bow and replacing the engine's contribution outright
(`muscle-strain.md`). Strain is not one of the three per-weapon fields this file writes, so **do
not add it here**. The old entry recorded it as an accepted limitation on the reasoning that
`StrainModifier` scales the whole term and so cannot cancel just the skill factor — true, and the
wrong thing to want.

`AimingPerkMinAngleModifier` is zeroed but is cosmetic either way: only
`IsoGameCharacter.java:8643-8644` reads it, to draw the aim outline, while real target selection
uses raw `getMinAngle()` (`CombatManager.java:1407`, `:1585`; `IsoLivingCharacter.java:107`).
Zeroing it just stops the drawn cone widening with a skill that no longer applies to bows.
**`MinAngle` itself stays at its script value** — changing that would be a real targeting buff
vanilla never grants.

## Crit and range bonuses come from two shared LADDERS, not a per-bow term

Since the 2026-09-18 balance pass, the Archery crit and range bonuses are **flat per-level lookups
shared by every bow**, replacing the old per-bow `critPerLevel` / `rangePerLevel` linear terms
(those fields no longer exist on `BowArcheryScaling`):

```lua
RadArchery.ArcheryRangeLadder = { 1, 2, 3, 4, 5, 7, 9, 11, 13, 15 }
RadArchery.ArcheryCritLadder  = { 2, 4, 6, 8, 12, 15, 18, 21, 25, 30 }
```

Index is Archery **1..10**; **level 0 is always +0**, handled in the helpers rather than by a
zeroth entry. Range additionally takes the nocked arrow's `rangeMulti` *before* the ladder bonus,
then caps at 40 tiles — `RadArchery.effectiveBowRange` is the one copy of that fold, and it lives
in `lua/shared` because the Archery Target's range check needs it too. `hitChance` /
`hitChancePerLevel` are **unchanged** and remain per-bow.

**The engine clamps crit chance to `[10, 90]`** (`PZMath.clamp(var14, 10.0F, 90.0F)`,
`IsoPlayer.java:3918`), so the top of the crit ladder is partly absorbed on the compound bows —
expected, not a bug. Full model in `bow-damage-model.md`.

## Why `BowArcheryScaling` duplicates the bow scripts' numbers

`scripting/objects/Item.java` — the **script** object — declares `hitChance` and the three
`aimingPerk*` fields as **bare public fields** (`:214-218`) with no getters; `criticalChance` is
declared separately, also with no getter, at `:88`. None of those specific fields are readable as
public fields from Kahlua either, and that combination — no getter, not Kahlua-visible — is why the
values are duplicated in the registry rather than read live.

**The instance is different: `HandWeapon` has a getter for every one of them** (`getHitChance`
`HandWeapon.java:1543`, `getCriticalChance :1499`, `getAimingPerkCritModifier :1527`,
`getAimingPerkRangeModifier :1535`, `getAimingPerkHitChanceModifier :1551`,
`getAimingPerkMinAngleModifier :1559`). They are no use as a base: they return whatever this file
last wrote, and a fold computed from its own output accumulates. The script's value is the base,
and only the script object hides it.

**This is not a blanket "Item has no getters" situation.** `Item.getMaxRange()` does exist
(`:790-798`), and `RadArcheryBow.lua` reads `getMinDamage()` / `getMaxDamage()` straight off
`getScriptItem()` for the damage bonuses. Only these five fields need the copy.

**Drift is silent, and nothing checks it for you** — `archery-skill-audit.py` was retired
2026-09-01 — so **verify by hand** after editing either the table or a bow script, and **add every
new bow**. Each compound tier is one item with one row here and one script since 2026-10-06 —
its eight colours are model blocks, not items (`bow-color-variants.md`) — so a tier's balance is
one row and one script.

## Hit chance caps at 95

`CombatManager.java:2647-2648` clamps `min(getHitChance(), 95)` — `MAXIMUM_START_TO_HIT_CHANCE`,
`combat/CombatConfigKey.java:28` — *before* adding the perk modifier, so a base-folded bonus
saturates where vanilla's would not. Since the 2026-11-04 raise (*Animals take the roll*, below),
RadFineCarvedBow and RadRecurveBow reach it at Archery 8, and RadManufacturedRecurveBow,
RadHornBow, RadCompoundBow and RadHeavyCompoundBow at Archery 7; the Crude and plain Carved bows
never do (90 and 94 at Archery 10, before an arrow's `hitBonus`). Each stops improving there while
crit and range keep climbing. `getHitChance()` still reads the raw `114` (`HandWeapon.java:1543`)
for a maxed RadHeavyCompoundBow, which is expected, not a bug to fix.

## Animals take the roll; zombies do not

Found and fixed 2026-11-04 (`2026-11-04-animal-hit-chance-plan.md`). **Verified in single player
only; MP animal hits are unverified** (the last bullet).

Every ranged target is rolled, `Rand.Next(100) <= hitChance` in `CombatManager.getHitData`
(`CombatManager.java:680`). What a failed roll does is decided by the sandbox option
`FirearmUseDamageChance` (`CombatManager.java:682-683`):

```java
if (firearmUseDamageChance != 3
    && (firearmUseDamageChance != 2 || !(hitObject instanceof IsoZombie))) return null;
```

The `instanceof` is false for every animal. At the engine default **2**, which the game labels
"Zombies only" (`Sandbox.json:1015`), a failed roll on a **zombie** sets `isMiss` (`:689`) and
still calls `Hit` with full damage: `attackCollisionCheck` hands `Hit` only
`hitData.isIgnoreDamage()` (`:1149`), which is the shove-only `isIgnoreHitCountDamage` (`:678`),
and reads `isMiss` once, to skip `OnWeaponHitXp` (`:1157`). On an **animal** it returns null: no
hit, no reaction, no damage, and nothing logged.

**That is 42.23 RC4, and it is a build fork.** The paragraph above is the jar the decompile is
regenerated from (`42.23.0-RC4 (07fd1381b1)`), the build the 2026-12-11 sight-range verification
ran on. On **42.22** a failed zombie roll at option 2 set `isIgnoreDamage` and `Hit` skipped the
damage: the arrow lodged and the zombie reacted, unhurt
(`2026-11-25-ranged-hit-chance-balance-plan.md`, proven then on the 42.22 decompile and jar; not
re-verifiable now, with one jar installed). With the 0 / 0 sight band (*Sight range*, below) that
was the player report "no damage past about five tiles". On 42.23 RC4 the same failed rolls show
instead as the crit floor, no `OnWeaponHitXp`, and lost animal hits.

| `FirearmUseDamageChance` | Animals | Zombies |
|---|---|---|
| 1 ("Disabled") | rolled | **also rolled**: a failed roll skips them, so a higher `HitChance` hits them more often too (accepted) |
| 2 ("Zombies only", default) | rolled | damage is unconditional on 42.23 RC4 (zeroed on 42.22, above); `HitChance` changes nothing |
| 3 ("All types of target") | a failed roll never skips | a failed roll never skips |

**So at the default, on 42.23 RC4, our `HitChance` decides damage only against animals**, which is how the old 26-55
bases went unnoticed: zombies masked them, and a deer shot with a weak bow almost never took a hit.
**The discriminator is `Character.Debug.AlwaysHitTarget`** (debug menu, Options, Character, Debug),
which forces `chance` to 100: with it on, one arrow killed the deer outright (2026-11-04). If animal
hits ever vanish again, try it first. If it brings them back, the cause is the roll; a muzzle or
geometry fault would stop zombie hits too (`muzzle-attachment.md`).

**The target is vanilla parity.** The vanilla Pistol and Hunting Rifle are `HitChance 50` with
`AimingPerkHitChanceModifier 4`, so 50 / 70 / 90 at Aiming 0 / 5 / 10
(`media/scripts/generated/items/weapon.txt`). Each base was raised to `50 + floor((old - 26) / 2)`
with every `hitChancePerLevel` unchanged, so the Crude bow is exactly a vanilla gun, every other bow
sits above it, and the tier order (the Horn = light Compound tie, the Manufactured Recurve strictly
between Recurve and Compound) is kept. `hit = min(95, base + slope x Archery)`, before the arrow's
`hitBonus` (0-5; marble, bearing and rock 2; bolts 0):

| Weapon | base / slope | Archery 0 / 5 / 10 (raw above 95 in brackets) |
|---|---|---|
| RadCrudeCarvedBow | 50 / 4 | 50 / 70 / 90 |
| RadCarvedBow | 54 / 4 | 54 / 74 / 94 |
| RadFineCarvedBow | 57 / 5 | 57 / 82 / 95 [107] |
| RadRecurveBow | 59 / 5 | 59 / 84 / 95 [109] |
| RadManufacturedRecurveBow | 60 / 5 | 60 / 85 / 95 [110] |
| RadHornBow | 62 / 5 | 62 / 87 / 95 [112] |
| RadCompoundBow | 62 / 5 | 62 / 87 / 95 [112] |
| RadHeavyCompoundBow | 64 / 5 | 64 / 89 / 95 [114] |
| RadSlingshot (the level is Aiming with `SlingshotUsesAiming` on) | 51 / 4 | 51 / 71 / 91 (with a marble 53 / 73 / 93) |
| RadCrossbow (unchanged; Aiming with `CrossbowUsesArchery` off) | 50 / 4 | 50 / 70 / 90 |

- **The crossbow is not raised.** It already is a vanilla gun: its stats are copied from vanilla
  `MSR7T_Rifle` (`Crossbow_Standard.txt:29`) and `bow-balance-test.lua` pins them to that rifle.
  Raising it would break the copy for no parity gain.
- **Script and registry must agree.** A dedicated server never runs `lua/client`
  (`GameServer.java:1453`), so its weapon copy carries the **script** `HitChance` plus 4 x the
  shooter's Aiming. `bow-balance-test.lua` pins each bow's script `HitChance` to
  `BowArcheryScaling` (since 2026-11-04; the slingshot was already pinned).
- **XP.** Archery XP rides `OnHitZombie` (`RadArcheryXP.lua`), which fires inside `Hit` whatever
  the roll, so it did not move. With `SlingshotUsesAiming` on, the slingshot's vanilla Aiming XP
  rides `OnWeaponHitXp`, which a failed zombie roll skips, so more zombie hits now pay it.
- **An animal hit is still a miss to the recovery code.** `RadArcheryTargetShot.lua:72` treats only
  `OnHitZombie` as a hit, so the arrow lands downrange. Accepted, out of scope.
- **A shot right after raising the bow is worse than a Pistol's.** The aim-delay penalty is
  0.75-0.875 x the current delay, which starts at `AimingTime` (bows 31-42, Pistol 25) and decays
  only while aiming and not nocking (`IsoGameCharacter.java:11755-11768`). Not changed.
- **Observed, SP, 2026-11-04, `AlwaysHitTarget` off.** A Compound bow with Bodkin arrows at
  Archery 0 read back **66** through `Say(getHitChance())` (62 plus the bodkin's 4; the old build
  read 54). Against a standing deer at about 4 tiles: 1 hit in 7 with the aim not held; with the aim
  held, the hit rate matched the prediction (count not recorded). The slingshot and the crossbow
  both hit the deer, both option toggles still work, and zombies still take hits. Beside a vanilla
  Pistol at the same spot the mod's weapons felt a little more accurate, which is expected (every
  bow but the Crude sits above 50) and was accepted. The Crude, Heavy and slingshot values were not
  read back in game.
- **MP is unverified.** In MP the jar's `attackCollisionCheck` routes through `processClientHit` /
  `TargetHitList` (bytecode ~3673-3858), which the decompile does not show, so where the animal
  roll runs and which weapon copy it reads is not established. Raising the script values covers
  both (the client folds to the same base at Archery 0; the server copy is the script). **No
  dedicated-server test has been run.**

## The crossbow: Archery mirrors Aiming, behind `CrossbowUsesArchery`

Added 2026-10-21, **verified in SP and on a dedicated server**
(`2026-10-21-crossbow-uses-archery-plan.md`, its `## Verification` section). `scaleBow` dispatches
a type with no `BowArcheryScaling` row that is in `RadArchery.Crossbows` to `scaleCrossbow`,
**before** the `Perks.Archery == nil` guard, so a crossbow is restored even when the perk failed to
parse. The numbers come from the pure `RadArchery.crossbowAimingStats(type, level, on)`.

- **On: a mirror, not a bow row.** The four `AimingPerk*` are zeroed and the crossbow's **own**
  script terms are folded into the base: `HitChance = 50 + 4N`, `CriticalChance = 35 + 6N`, so
  Archery N gives exactly what Aiming N gives with the option off. Observed: Archery 0 / 5 / 10 →
  hit 50 / 70 / 90, crit 35 / 65 / 95, perk modifiers 0, range 40.
- **The 95 cap does not bite.** `min(HitChance, 95)` is taken before the modifier
  (`CombatManager.java:2647-2648`, `MAXIMUM_START_TO_HIT_CHANCE`, `combat/CombatConfigKey.java:28`);
  the folded base tops out at 90 < 95, so the clamp is the identity and the mirror is exact.
  `bow-balance-test.lua` fails if a retune pushes `HitChance + 10 × AimingPerkHitChanceModifier`
  past 95. Crit reaches 95 at N = 10 and the engine clamps it to 90 (`IsoPlayer.java:3918`), as it
  does for Aiming 10.
- **Range: zero bonus, and `MaxRange` is never written.** The crossbow's
  `AimingPerkRangeModifier` is 0 and its `MaxRange 40` is already the cap, so the mirror is zero;
  range keeps going through `launcherRange` (`crossbow.md`). The test pins the range modifier at 0,
  so a script that gains one fails until the fold grows a range term.
- **Off: the script's values are written back, every tick.** Reset-then-apply, as for bows:
  `HitChance 50`, `CriticalChance 35`, `AimingPerk*` 4 / 6 / 0 / 0.01. **This is load-bearing, not
  tidiness.** `HandWeapon.save`/`load` persist `hitChance`, `maxRange` and `minAngle` but neither
  `criticalChance` nor any `aimingPerk*` (checked in the jar). A crossbow folded to 90 keeps 90
  across save/load while its perk modifiers come back from the script, so with the option turned
  off and nothing restoring it the player would get 90 **plus** 4 × Aiming. Observed 2026-10-21:
  after an ON → OFF flip on a save, the crossbow read 50 again once equipped; OFF → ON mirrored
  within a tick.
- **What the fold cannot reach** is the same character-side list as for bows (above): an
  Aiming-trained character keeps its recoil, sway, sight-range and wind terms on the crossbow.
- **Client only, like the bow fold.** `SyncHandWeaponFieldsPacket` can carry the server's
  `hitChance` (50) to the owner after a cock or load (`SyncHandWeaponFieldsPacket.java:40-62`);
  the next tick re-applies the fold. On a
  dedicated server the client's hit chance mirrored Archery, so it reads the server's option.

**Reading the numbers in game:** `print` from the debug Lua console showed nothing on 2026-10-21;
an on-screen `getPlayer():Say(...)` of e.g. `getPrimaryHandItem():getHitChance()` is what worked.

## The slingshot: its script's Aiming terms back, behind `SlingshotUsesAiming`

Added 2026-10-23, **verified in SP and on a dedicated server**
(`2026-10-23-slingshot-uses-aiming-plan.md`, its `## Verification` section). The slingshot has a
`BowArcheryScaling` row, so with the option **off** it takes the bow body above: perks zeroed,
Archery folded into the base. With it **on**, `scaleBow` sends it to `scaleSlingshotAiming` right
after the row lookup and **before** the `Perks.Archery == nil` guard (the branch needs no Archery
at all). The test is `Slingshots[type]` first, then `not RadArchery.weaponUsesArchery(weapon)`, so
the option is read only for a slingshot and the fold cannot disagree with the XP hook. The numbers
come from the pure `RadArchery.slingshotAimingStats(type, hitBonus, rangeMulti)`.

- **On writes no level-dependent term**: HitChance 53 (`BowArcheryScaling` 51 plus the loaded
  marble's `hitBonus` 2; 51 with nothing loaded), CriticalChance 4, MaxRange 12.0 (through
  `effectiveBowRange(type, 0, rangeMulti)`), and `AimingPerk*` hit / crit / range / min-angle
  4 / 6 / 1 / 0.05 from `RadArchery.SlingshotAimingPerk`. The engine then adds Aiming as for a
  firearm (`CombatManager.java:2647-2648`, `IsoPlayer.java:3906-3907`, `HandWeapon.java:965-967`).
  Observed: those seven values at Aiming 0 / 5 / 10, unmoved by raising Archery; and in MP the
  client wrote them from the **server's** option.
- **`MaxRange` IS written here, unlike the crossbow's branch.** The bow body writes `maxRange`
  every tick and it persists across save/load, so a slingshot flipped OFF -> ON would otherwise
  keep its Archery-ladder range.
- **Both flip directions are covered by writing every field under both branches** (reset-then-
  apply). `hitChance` and `maxRange` persist, `criticalChance` and `aimingPerk*` do not (the
  crossbow section above), so a stashed slingshot shows the last mode's numbers until it is
  equipped. Observed: flipping the option on a save swapped the numbers on equip, in both
  directions.
- **The 95 cap does not bite.** 53 + 10 × 4 = 93 < 95, so `min(HitChance, 95)` is the identity;
  `bow-balance-test.lua` fails if a retune pushes `HitChance + 10 × AimingPerkHitChanceModifier`
  past 95.
- **What the player gets, by level N** (engine arithmetic on the written fields; the Archery column
  is the option off at Archery N):

| N | On: hit | On: crit (clamped 10..90) | On: range | Off: hit | Off: crit | Off: range |
|---|---|---|---|---|---|---|
| 0 | 53 | 4 -> 10 | 12.0 | 53 | 4 -> 10 | 12.0 |
| 5 | 73 | 34 | 14.5 | 73 | 16 | 17.0 |
| 10 | 93 | 64 | 17.0 | 93 | 34 | 27.0 |

  Hit chance matches level for level; crit is higher and range lower at the top -- the
  consequence of "like a vanilla firearm", accepted, not tuned.
- **What the fold cannot reach** is the bows' character-side list (above); on Aiming those terms
  are simply the skill the slingshot now uses. The Archery Target raycast and a missed marble's
  landing still size the shot with **Archery** (`launcherRange`), a known gap left to a follow-on
  plan (`archery-target.md`).

## Sight range: Archery writes the band

Fixed 2026-12-11 (`2026-12-11-bow-sight-range-plan.md`). **Verified in SP on 42.23 RC4; the
dedicated-server check was waived by the user.**

**The bug: every weapon of ours had a 0 / 0 band.** `Item.InstanceItem` copies the script's
`minSightRange` / `maxSightRange` onto every new `HandWeapon` unconditionally
(`Item.java:1642-1643`; jar `InstanceItem` offsets 1480-1492). Those two `Item` fields have no
initialiser (`Item.java:223-224`), so a script that omits `MinSightRange` / `MaxSightRange` yields
an instance with **both 0**, overwriting `HandWeapon`'s own 2.0 / 6.0. None of our ten weapons set
them. The hit chance adds `max(sightless, sights)` (`CombatManager.java:2724-2737`), where `sights`
is `getDistanceModifier(dist, min, max, prone)` (`:2503`), a penalty measured from the band's far
edge; with the edge at 0 it started at the muzzle and won past about 5.3 tiles, and the clamp to
5..100 (`:2787-2789`) did the rest. **The 0 / 0 reading was never taken in game** (the "before"
readout was not run); the cause rests on the jar, the decompile and the offline mirror below.

**Reachable from Lua**, despite what this page used to say: `HandWeapon.setMinSightRange(float)` /
`setMaxSightRange(float)` are public and single-overload in the jar (no same-arity hazard), and
`HandWeapon` is Lua-exposed (`LuaManager.java:2175`).

**The engine still multiplies the written value by Aiming.** The owner-aware getters
(`HandWeapon.java:1606-1624`) return the field x `(1 - Aiming/30)` for min and x `(1 + Aiming/30)`
(x1.2 more for Eagle Eyed) for max; Short Sighted without glasses gets min as its max. One more
character-side term, like recoil and sway, not divided out.

**The formula** (pure, `RadArcheryRegistry.lua`):

- `RadArchery.bowSightRange(type, level, rangeMulti)`: min `SightRangeMin` 2.0, max
  `SightRangeFraction` 0.4 x `effectiveBowRange(type, level, rangeMulti)`, so the arrow's
  `rangeMulti`, the range ladder and the 40-tile cap all apply, and the 0.4 lands after the cap.
  Anchor: vanilla `Pistol`, `MaxRange 15` / `MinSightRange 2` / `MaxSightRange 6.0`
  (`media/scripts/generated/items/weapon.txt`), so the Crude at Archery 0 with a x1.0 arrow is
  exactly that Pistol. `nil, nil` for a type with no `BowArcheryScaling` row.
- `RadArchery.crossbowSightRange(type, level, on)`: `CrossbowSight.RadCrossbow` 2 / 10 duplicates
  the script, itself vanilla `MSR7T_Rifle`'s. On: min x `(1 - L/30)`, max x `(1 + L/30)`, Archery
  clamped 0..10, Aiming's own formula. Off: 2 / 10 at any level. `nil, nil` for a bow id.

**Every branch of `RadArcheryAiming.lua` writes both fields, every tick** (reset-then-apply):

| branch | band written |
|---|---|
| bow body (bows; the slingshot with `SlingshotUsesAiming` off) | `bowSightRange(type, Archery, arrow rangeMulti)` |
| `scaleSlingshotAiming` (option on) | `bowSightRange(type, 0, rangeMulti)`, no Archery term |
| `scaleCrossbow`, `CrossbowUsesArchery` on | `crossbowSightRange(type, Archery, true)` |
| `scaleCrossbow`, option off | the script's 2 / 10, written back |

**The off branches must write.** `HandWeapon.save` persists either field whenever it differs from
2.0 / 6.0 (`HandWeapon.java:1437-1444`), so a folded band survives save/load; only the next write
restores it after a de-level or an option flip. Same cosmetic staleness as `maxRange`.

| weapon (min / max, tiles, x1.0 arrow) | script | Archery 0 | 5 | 10 |
|---|---|---|---|---|
| RadCrudeCarvedBow | 2 / 6.0 | 2 / 6.0 | 2 / 8.0 | 2 / 12.0 |
| RadCarvedBow | 2 / 7.2 | 2 / 7.2 | 2 / 9.2 | 2 / 13.2 |
| RadFineCarvedBow | 2 / 7.6 | 2 / 7.6 | 2 / 9.6 | 2 / 13.6 |
| RadRecurveBow | 2 / 8.4 | 2 / 8.4 | 2 / 10.4 | 2 / 14.4 |
| RadManufacturedRecurveBow | 2 / 8.8 | 2 / 8.8 | 2 / 10.8 | 2 / 14.8 |
| RadHornBow, RadCompoundBow | 2 / 9.2 | 2 / 9.2 | 2 / 11.2 | 2 / 15.2 |
| RadHeavyCompoundBow | 2 / 11.2 | 2 / 11.2 | 2 / 13.2 | 2 / 16.0 (40 cap) |
| RadSlingshot, option off (marble) | 2 / 4.8 | 2 / 4.8 | 2 / 6.8 | 2 / 10.8 |
| RadSlingshot, option on | 2 / 4.8 | 2 / 4.8 at any level; the engine adds Aiming | | |
| RadCrossbow, option on | 2 / 10 | 2 / 10 | 1.67 / 11.67 | 1.33 / 13.33 |
| RadCrossbow, option off | 2 / 10 | 2 / 10 at any level; the engine adds Aiming | | |

A carbon arrow (x1.1) widens a bow's band by 10% until the cap; a Carved Arrow (x0.5) halves it.

**An un-nocked bow reads the band for its script `AmmoType`'s arrow, not for "no arrow".**
`RadArchery.loadedArrow` falls back to the weapon's `AmmoType` when nothing is nocked
(`RadArcheryRegistry.lua:107-111`), and the Crude's is `carved_arrow` (x0.5), so an un-nocked Crude
reads `2 / 3` at Archery 0 and `2 / 9` at Archery 10. `setMaxRange` has always read the same
fallback. A shot always has an arrow nocked, so no shot uses this value: expected, not a bug.

**Why the scripts carry the band too.** A dedicated server never runs `lua/client`
(`GameServer.java:1453`), and it rolls animals and players with its own weapon copy
(`Hit.java:76-83`); `SyncHandWeaponFieldsPacket` carries no sight field. Each script therefore
ships `MinSightRange = 2` and `MaxSightRange` = 0.4 x its `MaxRange` (the crossbow the MSR7T's 10.0),
the Archery-0 band. Zombie hits are rolled on the shooter's client
(`CombatManager.isHitRolledByClient`, `:653-655`), so zombies see the Lua write.

**Crit rides the same term.** `IsoPlayer.calculateCritChance` adds the same distance term to the
crit chance (`IsoPlayer.java:3849-3850`) before the 10..90 clamp (`:3918`). With 0 / 0 the crit
chance sat on the 10 floor past about 5 tiles, so the Archery crit ladder did nothing at range; now
it applies, plus the engine's in-band bonus, up to 15 points at the band's centre
(`OPTIMAL_RANGE_TO_HIT_MAXIMUM_BONUS`, `combat/CombatConfigKey.java:23`). Accepted
(`bow-damage-model.md`).

**The reticle** is evaluated at `dist = getMaxSightRange(player)` with no target
(`CombatManager.java:3577`), the band's edge, where the in-band term is +0.7 for any width; the
band moves where the reticle's number is computed, not the number.

**Observed, SP, 2026-12-11, 42.23 RC4, through `Say` of the arity-0 getters** (the raw fields):
Crude + Metal-Tipped `2 / 6` and `2 / 12` at Archery 0 / 10; Crude + Carved Arrow `2 / 3`; Heavy
Compound + carbon at Archery 10 `2 / 16`; crossbow off `2 / 10`, on at Archery 5 about
`1.67 / 11.67`; slingshot + marble, option off, `2 / 4.8` and `2 / 10.8` at Archery 0 / 10, option
on `2 / 4.8`. All match. **The combat side was judged by the user in game, not read from a log:**
the no-damage repro, hit chance by distance, a deer, and the crit check all behaved as predicted,
but Combat debug logging was off, so `console.txt` holds no `Attacked zombie ... crit:` lines and
no percentage was measured.

**Testing.** `bow-balance-test.lua` pins each script's band to the registry for all ten weapons,
the crossbow's to the MSR7T, the Crude to the Pistol, and carries a **mirror** of the engine's
distance term (`CombatManager.java:2474-2530`, the `CombatConfigKey` defaults) with exact corners:
the 0 / 0 cliff (50 base: 42 / 15 / 5 at 4 / 6 / 8 tiles) and the Crude at Archery 0 now
(65 / 50 / 40 / 29 / 15 / 5 at 4 / 6 / 8 / 10 / 12 / 15). The mirror is of the 42.23 RC4 decompile,
not the engine: re-check it against the jar when the game updates. `recover-chance-test.lua` pins
the two pure functions.

## Writing the three fields

**Reset-then-apply every tick.** `scaleBow` recomputes from the registry base rather than
accumulating, so unequipping, de-levelling or a debug level change always restores cleanly.

`setHitChance` takes an **int** (`HandWeapon.java:1547`), hence the `math.floor`.

**The nocked arrow's flat `hitBonus` is applied here and nowhere else.** It is read fresh every
tick rather than cached, because the player can nock a different arrow at any time. Adding it to
the *base* rather than to a perk modifier puts it under the 95 clamp above, so on a bow already at
the cap it does nothing — expected: it is meant to matter early and on the carved bows. An accuracy
term in `RadArcheryBow.lua` instead would have the two handlers fighting over `HitChance` on
alternating ticks.

### Scaled values persist on the item — known, accepted, cosmetic

`HandWeapon` serialises `maxRange` and `hitChance`, so a bow scaled at Archery 10 keeps e.g. 114 /
31 across save/load and in the inventory until the next `OnEquipPrimary`/`Secondary` or
`OnPlayerUpdate` tick recomputes it. A stashed bow's tooltip can therefore show already-scaled
values, and a nil `Perks.Archery` does **not** leave an already-scaled bow at its base stats — it
freezes at whatever was last applied. This self-corrects the moment the bow is next equipped; no
restore-on-unequip path is planned.

## Interaction with the nocked arrow, checked

When `RadArcheryNockedArrow.lua` puts the display arrow in the off-hand, that also fires
`OnEquipSecondary`, so this handler runs `scaleBow` on the arrow item too — but
`RadArchery.BowArcheryScaling[item:getType()]` is nil for `NockedArrow{Wooden,Hunting}`, so it
returns before touching any field, and `onPlayerUpdate` only ever reads `getPrimaryHandItem()`,
never the off-hand. `RadArcheryAiming.lua` and `RadArcheryBow.lua` write disjoint weapon fields
(accuracy vs. damage/ammo), which is why both can tick every frame on the same bow instance
without interfering.

## What to verify by hand

**`archery-skill-audit.py` was retired on 2026-09-01** (the banner at the top of this page); the
list below was its checklist and is now yours. **Every one of these failures is silent at runtime**,
which is exactly why it is written down.

Drift between `RadArchery.BowArcheryScaling` and the bow scripts' `HitChance` / `CriticalChance` /
`MaxRange` / `AimingPerk*` fields. The crossbow's three duplicates (`CrossbowHitChance`,
`CrossbowCritChance`, `CrossbowAimingPerk`) against `Crossbow_Standard.txt` are **not** manual:
`bow-balance-test.lua` pins all of them, and fails on a crossbow `BowArcheryScaling` row. Nor is
`RadArchery.SlingshotAimingPerk` (the slingshot's four `AimingPerk*` values, written while
`SlingshotUsesAiming` is on) against `Slingshot_Standard.txt`: `bow-balance-test.lua` pins it.
Then check `perks.txt` parses with all ten XP levels and `parent = Firearm`, `sandbox-options.txt`
declares `MultiplierConfig.Archery` with `page = Character`, `IG_UI.json` has both
`IGUI_perks_Archery` (the skill's name in the panel) and `IGUI_perks_Archery_Description` (its
hover tooltip — `ISSkillProgressBar.lua:78` appends it with `getText`, so a missing key prints the
raw key; the optional per-level `..._Description1`..`10` lines use `getTextOrNull` and may be
absent), and `Sandbox.json` has `Sandbox_Archery`. Confirm `RadArcheryXP.lua` does **not** register
on `OnWeaponHitCharacter`, **does** register on `OnHitZombie`, and never calls the ambiguous static
`IsoPlayer.isLocalPlayer(x)`. Finally check each arrow's recovery sandbox option — presence,
`type = integer`, all three of min/max/default, `page = RadArchery`, both translation keys, and
that the option default matches the registry's `recoverChance`.

Note `perks.txt`, `sandbox-options.txt` and the translation JSONs load at startup only —
`/reloadlua` does not re-read them.
