---
paths:
  - "42/media/lua/shared/RadArcheryRegistry.lua"
  - "42/media/lua/client/RadArcheryBow.lua"
  - "42/media/lua/client/RadArcheryAiming.lua"
  - "42/media/lua/shared/RadArcheryTarget.lua"
  - "42/media/scripts/bows/**/*.txt"
  - "tools/bow-balance-test.lua"
---

# Bow damage model — the arrow multiplies the bow's roll

Shipped 2026-09-18 on `feat/bow-balancing`. Before this, an arrow added a flat `minBonus`/
`maxBonus` to the bow's roll; now it **multiplies** it. The design intent is that a crude bow
shooting a carbon arrow beats a heavy compound shooting a bare fletched shaft, that a headless
fletched arrow is for practice, and that levelling Archery buys **range and crits, not harder
hits**.

## The whole model in one place

```
sheetRoll  = Rand.Next(MinDamage, MaxDamage) x 100     -- continuous uniform
damage     = sheetRoll x damageMulti x K x grip x critFactor
critFactor = 1 + c x (max(2.0, critMulti) - 1)
c          = (CriticalChance + ArcheryCritLadder[level]) / 100
K          = 0.45     -- 1.5 NON_PLAYER_RECEIVED x 0.3 BASE_WEAPON
grip       = 0.5      -- PERMANENT, see below
```

**The roll is continuous uniform, not integral.** `CombatManager.java:930` calls
`Rand.Next(min, max)`, which resolves to the float overload at `Rand.java:24` and then
`RandAbstract.java:89` — `min + nextFloat() * (max - min)`. Every stage after it is a fixed
multiplier, so **damage itself is uniform**, and one-shot odds are a straight line:
`P(kill) = clamp((Dmax - HP) / (Dmax - Dmin), 0, 1)`. No integral is needed. The vault's balance
sheet uses exactly this.

**Three melee-only terms do NOT apply to bows**, all guarded behind `!weapon.isRanged()`: the
two-hander `-min` at `CombatManager.java:935`, the skill `getDamageMod`, and Strength's
`getHittingMod`. Do not add them to the model.

## `grip = 0.5` — every bow shot is permanently halved

**This is a constant of this mod, not an open bug.** `applyOneHandedDamagePenalty`
(`IsoGameCharacter.java:6920`) applies `0.5F` when `isTwoHandWeapon() && !isItemInBothHands(weapon)`,
and `isItemInBothHands` (`IsoGameCharacter.java:4180`) requires **the same item object in both hand
slots**. `RadArcheryNockedArrow.lua:113` puts the display arrow in the secondary slot, so the grip
test fails on every shot.

`RequiresEquippedBothHands = TRUE` does **not** satisfy it — that field only governs whether the
game lets you equip the weapon. The effective constant is therefore **0.225**, not 0.45. Decided
2026-09-18 that the visible nocked arrow is worth more than the damage: **do not re-propose moving
the arrow off the hand slot.** Balance against 0.225. See `nocked-arrow-display.md`.

## `RadArchery.shotsToKill` knowingly models a simpler game

The offline formula in the registry is the design sheet's predictive model, **not** a copy of the
damage pipeline, and it currently omits three things the engine does:

| omitted | engine truth | effect on the estimate |
|---|---|---|
| the `grip` x0.5 | `IsoGameCharacter.java:6920` | shots-to-kill reads **2x optimistic** |
| the crit-chance clamp | `PZMath.clamp(var14, 10.0F, 90.0F)`, `IsoPlayer.java:3918` | a sub-10 or over-90 crit chance is modelled unclamped |
| the distance term on crit | `IsoPlayer.java:3849-3850`, the hit chance's own sight-band term | `c` is distance-free; in game a shot inside the band gains up to +15 points at its centre and loses points past its edge |

**The distance term is live since 2026-12-11.** Before then every bow had a 0 / 0 sight band, so
crit chance sat on the engine's 10 floor past about 5 tiles and the Archery crit ladder did nothing
at range. With the band written (`archery-skill-aiming.md`, *Sight range*), crit returns to the
registry value plus the engine's in-band bonus (`OPTIMAL_RANGE_TO_HIT_MAXIMUM_BONUS` 15.0), so a
mid-range shot can sit up to 15 points **above** this model's `c`: e.g. a Heavy Compound at Archery
10 reads 60% at 10 tiles by the decompile's arithmetic, against the model's 46%. Accepted by the
planner as the ladder finally applying; the user judged crit in game, not from a log.

All three are deliberate for now and **flagged, not hidden**: `tools/bow-balance-test.lua` asserts the
model as written, so adding any of them is a change to the test's expectations too. Treat the
function as a *relative* tier-ordering tool, which is what the test actually pins.

## Arrow fields

`damageMulti` multiplies the bow's sheet roll. `critMulti` becomes the weapon's crit damage
multiplier for that shot. `rangeMulti` scales the bow's `maxRange` **before** the flat Archery
bonus is added.

| arrow | damageMulti | critMulti | rangeMulti |
|---|---|---|---|
| `carved` | 0.1 | 2.0 | 0.5 |
| `fletched` | 0.4 | 2.0 | 0.7 |
| `firecracker` | 0.4 | 2.0 | 0.7 |
| `metalTipped` | 1.0 | 2.2 | 1.0 |
| `stoneTipped` | 1.4 | 2.4 | 1.0 |
| `boneTipped` | 1.4 | 2.4 | 1.0 |
| `bodkin` | 1.8 | 2.6 | 1.0 |
| `broadhead` | 2.0 | 2.6 | 1.0 |
| `pinpointCarbon` | 2.0 | 2.6 | 1.1 |
| `bulletPointCarbon` | 2.1 | 2.6 | 1.1 |
| `broadheadCarbon` | 2.2 | 2.6 | 1.1 |

`stoneTipped` and `boneTipped` are a deliberate **shared tier** — same numbers, two recipes gated on what the
world gives you. `tools/bow-balance-test.lua` asserts their equality, so changing one alone fails.

**`firecracker` ties `fletched` on all four of `damageMulti`, `critMulti`, `rangeMulti` and
`hitBonus`** (2026-10-06, user-fixed: "normal Fletched Arrow damage"). It is a Fletched Arrow with
a firecracker taped on; its value is the noise where it stops, not the hit (`firecracker-arrow.md`).
The test asserts the tie on all four fields, so retuning `fletched` alone fails — move both or
neither. The handbook lists it right after `fletched`.

**`pinpointCarbon` was nerfed from 2.2/2.8 on 2026-09-21** to make room above it for the two
manufactured arrows (`2026-09-21-arrow-tip-packs-plan.md`). That left `broadhead` and `pinpointCarbon`
with **identical damage and crit** — a second shared tier, reached by two completely different
routes: `broadhead` is forge-and-Blacksmithing, `pinpointCarbon` is loot. The test asserts this tie
explicitly and **drops `pinpointCarbon` from its strict rising-tier list**, because a tie fails a
`shots >= prevShots` check that is now correct rather than a bug. Do not "restore" the old
numbers to break the tie.

**`bulletPointCarbon`/`broadheadCarbon` are the strongest arrows in the mod, and rarity is their only
balance lever.** Damage and recovery are both fixed, and the crafted chain is infinite while
these are loot-finite, so supply is all that is left — see `loot.md`.

**`carved` is the weakest row in the table, not a mirror of `fletched`.** It is kept for old-save
compatibility and as the last *plain* arrow in the auto-pick order (special arrows follow it). Under the old flat model `carved` was the 0.0
baseline every bow's damage was designed against; **that is no longer true** — 0.0 was inert, but a
0.1x multiplier is not.

**Every `critMulti` must stay at or above 2.0.** The engine floors it —
`damage *= Math.max(2.0F, weapon.getCriticalDamageMultiplier())` (`IsoGameCharacter.java:6916`) —
so a value below 2.0 is silently ignored and the tier you *think* you tuned does nothing. The test
checks this on the function, not on today's data.

**`CritDmgMultiplier` in the bow scripts is now DEAD.** The bows still ship the field (3.0, 3.5, 4.0),
but `RadArcheryBow.lua` overwrites it every tick via `HandWeapon.setCriticalDamageMultiplier`
(`HandWeapon.java:2252`, exactly one overload — no Kahlua same-arity hazard). Tuning the script
field changes nothing. Its getter scales by sharpness when the weapon `hasSharpness()`
(`HandWeapon.java:2248`), but no bow declares `Sharpness`, so that never engages.

## The craftable ladder, and the deliberate Horn/Compound tie

Added 2026-09-22 (`2026-09-21-craftable-bow-ladder-plan.md`). Shots to kill a 150 HP zombie with a
`fletched` arrow at Archery 0, pinned by `tools/bow-balance-test.lua`'s bow-tier block:

| bow | MinDmg | MaxDmg | MaxRange | HitChance | Crit | ConditionMax | shots to kill |
|---|---|---|---|---|---|---|---|
| RadCrudeCarvedBow | 0.30 | 0.50 | 15.0 | 50 | 4 | 3 | 20.03 |
| RadCarvedBow | 0.40 | 0.65 | 18.0 | 54 | 8 | 5 | 14.70 |
| RadFineCarvedBow | 0.50 | 0.65 | 19.0 | 57 | 12 | 8 | 12.94 |
| **RadRecurveBow** | 0.60 | 0.80 | 21.0 | 59 | 14 | 8 | **10.44** |
| **RadManufacturedRecurveBow** | 0.70 | 1.00 | 22.0 | 60 | 15 | 8 | **8.53** |
| RadCompoundBow (light) | 0.70 | 1.00 | 23.0 | 62 | 16 | 8 | 8.45 |
| **RadHornBow** | 0.70 | 1.00 | 23.0 | 62 | 16 | **7** | **8.45 (tie)** |
| RadHeavyCompoundBow | 1.00 | 1.40 | 28.0 | 64 | 16 | 9 | 5.99 |

**`RadHornBow` ties the light Compound on every offensive number on purpose** — the mod's
established pattern for a designed tie reached by two different routes, already shipped once for
`broadhead`/`pinpointCarbon`. The cost that keeps the loot compound worth finding is **not on the damage
line**, and this is the part to not "fix":

- **No let-off.** `RadArchery.StrainLetOffFamilies` contains only `RadCompoundBow` and
  `RadHeavyCompoundBow` (`RadArcheryRegistry.lua`). `RadHornBow` is deliberately absent, so
  `strainHoldPerSecond` charges it the full `BowStrain x StrainHoldScale` with no x0.30 multiplier:
  **5.516/s against the compound's 1.601/s at the shipped `StrainHoldScale = 3.5587`.** More than
  three times the tiring cost for identical damage. This omission is the entire mechanism — adding
  either new bow to that set collapses the design into "strictly better than the loot bow".
- **`ConditionMax` 7 against 8**, and a slower nock (1500 ms against 1486).

**The Manufactured Recurve (2026-10-07) makes it a three-way damage tie** —
`RadManufacturedRecurveBow` ships the same 0.70/1.00 as Horn and the light Compound, and is
separated from both on everything else: 22.0 range, 60 hit, 15 crit (each strictly between the
crafted Recurve and the light Compound), **no let-off** (5.196/s, close to Horn's 5.516/s, against
the compound's 1.601/s), and a 1474 ms nock. Its 8.53 shots against their 8.45 is the crit step
(15 against 16) alone; the damage tie is exact. Its `CritDmgMultiplier = 3.5` is the dead field
copied from the crafted Recurve and was kept by decision. `tools/bow-balance-test.lua` pins all of
this in its own block: damage equals Horn's, shots-to-kill strictly between the crafted Recurve
and Horn, range/hit/crit/nock/strain strictly between the crafted Recurve and the light Compound,
and no let-off family. In-game damage feel verified 2026-10-07.

The felt step is the point: each craftable rung removes 2–4.5 shots, and Horn lands *exactly* on
Compound's number rather than near it. Verified in game 2026-09-22.

## Range: the ladder, then the 40-tile cap

```
raw       = BowArcheryScaling[bow].maxRange x rangeMulti + ArcheryRangeLadder[level]
effective = min(40, raw)
```

`RadArchery.effectiveBowRange` is **the one copy** of this fold, in `lua/shared` on purpose:
`RadArcheryAiming.lua` is client-only, but the Archery Target's range check is not, and both must
agree.

**No engine clamp exists on `setMaxRange`** (`HandWeapon.java:961-975`) — the 40 is ours alone,
matched to where vanilla `HuntingRifle`/`AssaultRifle` cap.

**The cap is not a corner case.** At Archery 10 it engages for **56** bow/arrow combinations —
every Heavy Compound with any `rangeMulti >= 1.0` arrow (raw 43.0, or 45.8 with Carbon), and every
regular Compound with Carbon (raw 40.3). For Heavy Compound + Carbon it starts biting at **Archery
8** (raw 41.8), not 10. Treat "range stops improving in the eighties and nineties of a compound
archer's career" as intended.

## The two Archery ladders

```lua
RadArchery.ArcheryRangeLadder = { 1, 2, 3, 4, 5, 7, 9, 11, 13, 15 }
RadArchery.ArcheryCritLadder  = { 2, 4, 6, 8, 12, 15, 18, 21, 25, 30 }
```

Index is Archery **1..10**; **level 0 is always +0**, handled by the helpers rather than by a
zeroth entry. They are flat shared lookups, replacing the old per-bow `critPerLevel`/`rangePerLevel`
linear terms. See `archery-skill-aiming.md`.

## The x100 scale convention — the easiest thing to get wrong

**Bow scripts are on a x100 scale versus the design sheet.** `RadCrudeCarvedBow` ships
`MinDamage = 0.30` / `MaxDamage = 0.50`, which is sheet `30`/`50` (confirmed against vanilla
`Pistol2` = 0.9/1.2). `RadArchery.expectedDamagePerShot` does the conversion **itself**.

Feeding it a pre-multiplied value gives a count **100x out** — about 4006 shots for a crude bow,
which is absurd rather than subtly wrong, and that absurdity is the only reason it is catchable.
Worked, at Crude Carved + Fletched, Archery 0, HP 150:

```
avgRoll    = (0.30 + 0.50) / 2 x 100 = 40
c          = (4 + 0) / 100 = 0.04
critFactor = 1 + 0.04 x (2.0 - 1) = 1.04
damage     = 40 x 0.4 x 0.45 x 1.04 = 7.488
shots      = 150 / 7.488 = 20.03
```

**Do not remove or "simplify" the `x 100` term.**

## The nocked-arrow fallback resolves to Fletched

`RadArchery.loadedArrow` returns `BowArrows.fletched` when neither the modData key nor the weapon's
`AmmoType` resolves — **not** the legacy `carved`. Under the flat model `carved`'s 0.0 bonus made a
wrong fallback invisible; under multipliers a wrong fallback silently changes damage, so the
fallback is now the arrow a player most plausibly has. Read the ammo identity through
`getItemKey()`, the stable string — the raw object misses silently every call. See
`arrow-nocking.md`.

Distinct from `RadArchery.BowArrowPreference`, whose **last** entry (`carved`) is the auto-pick
fallback while the bow is empty. Two different fallbacks; do not conflate them.

## This feature is client-authoritative BY DESIGN

`IsoGameCharacter.Hit(..., bRemote)` (`IsoGameCharacter.java:6818`) reads
`float damage = bRemote ? damageSplit : this.processHitDamage(...)`. The server receives
`PlayerHitZombie` and calls `Hit(..., true)` from `WeaponHit.java:71`, taking the `bRemote` branch
— it applies the shooting client's number **verbatim**, skipping `processHitDamage` entirely.

**This is why the damage writes live in `lua/client`, and it is not a desync waiting to happen.**
Do not add a server-side damage component. It also means an MP session tests the nock path, arrow
spend and strain reports — **not** the damage numbers, which cannot differ from SP.

## Hit location multiplies AFTER all of this

`applyRangeHitLocationDamage` (`CombatManager.java:3974-3994`): head **x3.0**, any arm or leg
**x0.05**, spine/pelvis **x1.0**. A limb hit doing 5% is the engine, not a bug.

**The trap:** `processHit` (`CombatManager.java:2976-2986`) picks the damage part from
`BallisticsController.isCameraTarget(id)` plus `getCachedTargetedBodyPart(id)`, falling back to a
direction-based roll. `IsoZombie.Hit` separately rolls its **own** random part
(`IsoZombie.java:1364-1373`), and that is what `OnHitZombie` hands to Lua — it **never affects
damage**. A hit-location debugger built on `OnHitZombie` reports the wrong part. Use the debug
hitbox overlay instead.

## The slingshot's head-shot model, and the HP discrepancy

`RadArchery.headShotsToKill` is the slingshot's predictive model: this chain with the x3.0 head
multiplier and `GripBow` (`slingshot.md`). It reads **~1.28x weaker than play**, cause not found,
so the test pins it at hp 150 where it matches the felt 3-4 head shots. **Separate open item, not
fixed:** this page's `HP = 150` (`bow-balance-test.lua`) disagrees with the engine's
Normal-toughness 180-210 (`IsoZombie.java:4506`, `RadArchery.ZombieHealthNormal`). Change neither
without re-deriving every pinned corner.

## The crossbow's shot model

`RadArchery.crossbowShotsToKill` (2026-10-29) models the crossbow's bolts against a **real**
Normal zombie, `RadArchery.ZombieHealthNormal` 180-210 (`IsoZombie.java:4506`), not the bows'
`HP = 150`, which stays a comparison convention for the bow sheet. Inputs: the MSR7T script roll,
the bolt's `damageMulti`, the hit factor (`HeadHitMultiplier` 3.0 or 1.0) and the facing factor.
**`NotFacingBonus` 1.5** applies whenever the zombie is not facing the shooter (dot > -0.3,
`IsoGameCharacter.java:6905-6906`), which is why a bolt from behind kills about one shot sooner.
Grip is `GripCrossbow = 1.0`: `RequiresEquippedBothHands` puts the crossbow in both hands
(`ISEquipWeaponAction.lua:281`), so `isItemInBothHands` (`IsoGameCharacter.java:4180`) holds and the
one-handed halving never applies. A 1-shot head kill implies 3 body shots or fewer. The per-bolt
table is in `crossbow.md`; the bows' formula is the vault's `shots-to-kill-formula.md`.

## Testing

`luajit tools/bow-balance-test.lua` — pins two hardcoded corners, the rising-tier/falling-shots
ordering invariant, the `stone == bone` equality, and the 2.0 crit floor. **The bow roll is read
out of the real script files, never re-typed**, for the same reason `recover-chance-test.lua` reads
`ARCHERY_XP_PER_HIT`: a third copy of a balance number is not a third opinion, it is one more thing
to forget when the tier is retuned.

**The two corners duplicate the formula on purpose** rather than calling it, so a retune must touch
them by hand — that is the point, not an oversight.

Balance numbers come from the vault's Google Sheet, regenerated by
`Documentation/bow-balance-model-generator.py`. **Do not trust that sheet's `export?format=csv`
endpoint** — it served stale values for seven of eight arrows on 2026-09-18 and was caught only by
the user. Ask for a paste.
