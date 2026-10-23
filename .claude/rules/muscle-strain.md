---
paths:
  - "42/media/lua/client/RadArcheryStrainDraw.lua"
  - "42/media/lua/server/RadArcheryStrainCommand.lua"
  - "42/media/lua/shared/RadArcheryStrain.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
  - "42/media/scripts/bows/**/*.txt"
  - "42/media/sandbox-options.txt"
---

# Bow muscle strain — the engine's, taken over

> **Retired audits.** `bow-strain-audit.py`, `bow-strain-test.lua` were retired on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`), and **the files themselves were deleted on 2026-10-02** by the Reforged naming cleanup rather than renamed along with every id they hard-coded. Every mention of either below is history: neither can be run. Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Drawing a bow tires the arms. **The engine already did this before the feature existed**, and the
work was taking it over rather than adding it. Added 2026-08-18.

## `StrainModifier = 0` on every bow is the whole lever

Every bow ships `IsAimedFirearm = TRUE`, so each shot ran the firearm branch of
`IsoGameCharacter.addCombatMuscleStrain` (`:16987-17002`) and added arm stiffness unprompted. Two
defects, neither tunable from a script field:

- **It scaled off Aiming — the one skill this mod removed from bows.** Both terms read it:
  `HandWeapon.getRecoilDelay(owner)` (`:1571-1578`, the `1 - Aiming/40` factor) and
  `HandWeapon.muscleStrainMod` (`:820-825`, the `1 - Aiming * 0.075` factor). A pure archer got no
  relief; a rifle-trained character holding a bow for the first time did.
- **The ladder ran backwards.** Strain was driven by `RecoilDelay`, a *handling* stat that
  descends with bow quality here (crude 25 → heavy compound 18), so the 2.5 kg heavy compound was
  the **least** tiring bow in the mod — 0.47 pain per shot against the crude bow's 0.65.

`muscleStrainMod` ends in `* getStrainModifier()` (`HandWeapon.java:824`), so **`StrainModifier = 0`
makes the whole product 0, and the branch guards its application behind `if (value != 0.0F)`
(`:16997)`** — the engine then does literally nothing for a bow, no stiffness and no call.
`Item.strainModifier` has **exactly one consumer engine-wide** (`InventoryItem.java:4761` →
`HandWeapon.java:824`), and that method's only other call site is the melee branch at `:17034`,
which additionally requires `!weapon.isRanged()` and is structurally unreachable for a bow. So
zeroing it has no other effect anywhere.

`RadArcheryAiming.lua` carried this for months as an accepted limitation, concluding no value of
`StrainModifier` could cancel just the skill factor "without also changing the base strain rate".
True — and the wrong thing to want. **Do not "restore" `StrainModifier` to 1.**

**The crossbow ships `StrainModifier = 0` for a different reason** (2026-10-20): it is not a bow
and its strain is the **cock**, applied inside `RadArcheryCrossbowCockAction` on both copies --
`CrossbowCockStrain.RadCrossbow = 4.2` through `RadArchery.strainCockImpulse` with Archery passed as
0, on the **left** arm (`CrossbowStrainParts`) with the 0.1 share on the right, about 10 cocks to
the Pain moodle at Strength 5. Left at 1, vanilla's per-shot firearm strain would land on top.
It is in none of `BowStrain`, `StrainBowFamilyStems`, the draw/hold drain or the strain command
(`crossbow.md`).

## Where the numbers live

`RadArchery.BowStrain` in `RadArcheryRegistry.lua` — base stiffness per shot per primary arm part,
keyed to **draw weight**, deliberately not to `RecoilDelay`. `RadArchery.strainPerShot` is pure
(numbers in, number out, no engine objects) so `luajit tools/bow-strain-test.lua` can assert the
whole curve offline; that purity is the point, because arm stiffness is invisible for ~15 shots
and a wrong coefficient plays identically to a right one.

```
strain = base × (1 − Archery × 0.05) × ((15 − Strength)/10) × MuscleStrainFactor × BowStrainFactor/100
```

The `(15 − Strength)/10` term is vanilla's own, verbatim from every site in
`addCombatMuscleStrain`. **`MuscleStrainFactor` is obeyed non-negotiably** — every strain site in
the engine is gated on it (`:16996`, `:17057`, `:17067`, `:17084`), so ignoring it would make bows
the one weapon still tiring the player on a no-strain server. Its fallback when unreadable is
**1.0, never 0**.

**The only perceivable unit is shots-to-Pain-moodle**, because arm stiffness has no other effect
in B42: tracing every consumer of `getAdditionalPain(true)`, arms feed the Pain moodle and nothing
else — run speed reads `UpperLeg_L` (`:10271`), the crawler-lunge term reads `Torso_Lower`
(`:14760`). Through the engine's constants — `stiffness/3.5` (`BodyPart.java:1110`), the per-part
pain modifiers (hand 0.5, forearm 0.6, upper arm 0.6) and the moodle's level-1 threshold of 10
(`MoodleStat.java:20`) — a shot at base *B* costs `B × 1.81/3.5` pain, so the moodle lands after
**19.34 / B shots**. RadCarvedBow's 1.30 is the **~15-shot reference at Archery 0 / Strength 5**, the
figure the feature was specified against.

**The 1.81 is 1.70 + 1.10 × `StrainOffHandRatio`** — the three primary parts plus the two
off-hand ones at their tenth share — and it is **only valid while the off hand actually
accumulates**. It did not until 2026-09-03, and during that window the honest figure was the
primary-only `35/1.70 = 20.59`. Decay-compensating the off hand made the original derivation true
again, so 19.34 came back. **Remove the off-hand share or change its ratio and this number moves
with it.**

Those counts **ignore decay and so are the floor**: stiffness bleeds off at `0.002 ×` the frame
multiplier per tick (`BodyPart.java:467-474`). The moodle also **lags its own trigger** — pain
rises toward its target at `(target − current)/500` per tick but drops to it instantly
(`BodyDamage.java:2366-2370`) — so the crossing shot sets it up and it fades in over a few
seconds. Measured over one unbroken 103-second hold on 2026-09-03: level 1 appeared **10.3 s**
after the crossing, at a contribution of 12.6 rather than 10.0; level 2 appeared **8.9 s** after
its own, at 22.2 against 20.0. `(target − current)/500` is a **500-update time constant**, so a
target ramping at *r* settles `500 × r` behind it — the overshoot grows with the bow's rate but
the delay in seconds does not, which is why both levels lag by about the same. Roughly 8.3 s at
60fps; expect it to stretch at lower framerates. Engine behaviour, not a tuning bug.

## Which body parts, and why exactly these

`RadArchery.StrainParts` is copied from the engine's firearm branch
(`IsoGameCharacter.java:16998-17002`): full strain to the **right** hand, forearm and upper arm,
and **a tenth** of it to the left hand and forearm. The engine gates that off-hand share behind
`getSecondaryHandItem() == weapon`, which is always true for a bow — every bow ships
`RequiresEquippedBothHands = TRUE` and `TwoHandWeapon = TRUE` — so it is unconditional here.

**Do not "simplify" this to both arms equally.** This replaces the firearm branch rather than
sitting beside it, so a bow straining a different arm than every gun in the game would read as a
bug to any player who noticed.

### The off hand is decay-compensated, and must be

`0.1 × rate` is **under `EngineStiffnessDecayPerSecond`** for the entire roster — 0.085/s for a
RadCarvedBow at Archery 0 / Strength 5, against a 0.096/s drain. An uncompensated off-hand share is
therefore not merely small, it **never accumulates at all**: console probing on 2026-09-03 read
`Hand_L` pinned at 0.00 through a 103-second hold and through a whole session of held aim, one
frame applied and wiped before the next.

`RadArchery.strainHoldOffHandPerSecond` adds the decay back, so the off hand rises **net at a
tenth of what the primary hand actually gains** — `0.1 × (rate − decay)`, not `0.1 × rate`.

**Scale it off the net, never the gross.** A tenth of the raw rate beats the primary's whole net
once `rate` falls below ~0.107/s, which is where a compound sits at high Archery — and the console
caught exactly that on 2026-09-03: at `rate=0.1025` the **left arm reached 18.09 stiffness while
the drawing arm was still on 11.64**, and at `0.0512` the left climbed while the right sat flat.
An archer whose off hand tires faster than the hand on the string reads as broken to anyone who
opens the health panel. Scaling off the net holds both arms at a clean 1:10 everywhere and makes
the off hand stop when the primary stops.

Consequences worth knowing:

- **The ratio stays 0.1**, the engine's own figure, and `bow-strain-audit.py` pins it there.
  Retune how fast the off hand aches by changing the **ratio**, never the compensation.
- **Only the hold paths compensate.** The draw impulse passes no off-hand amount and falls back
  to the plain ratio — a one-off spike has no ongoing drain to out-run.
- **The primary hand is deliberately not compensated.** Its corners are calibrated with decay
  subtracted, and it clears the floor on its own for every bow that matters.
- **Where the primary is dead, the off hand is dead too** — deliberately. At Archery 10 /
  Strength 10 a compound's rate falls under the decay and neither arm accumulates; that is the
  balance call recorded below, not a bug to route around.
- `bow-strain-test.lua` sweeps **every bow × Archery 0-10 × Strength 1-15** asserting the ratio is
  exactly `StrainOffHandRatio` wherever the primary gains, and that the off hand never leads it.
  That sweep exists because both halves of this shipped invisibly.

### A maxed archer with a compound feels no strain — RETIRED 2026-09-19

**This property no longer holds.** It was true while `StrainHoldScale` was `0.6505`: the rate
bottomed out at `0.0732/s` for a CompoundBow at Archery 10 / Strength 10, **below** the `0.096/s`
decay, so neither arm accumulated anything, and `CompoundBowHeavy` was the same at `0.0829/s`.
Reviewed and deliberately kept on 2026-09-03.

The 2026-09-19 retune to `3.5587` lifted both clear of the decay floor:

```
CompoundBow:      1.50 × 3.5587 × 0.30 × 0.25 = 0.4004/s   (was 0.0732/s)
CompoundBowHeavy: 1.70 × 3.5587 × 0.30 × 0.25 = 0.4537/s   (was 0.0829/s)
```

So a maxed archer with a compound **does** now accumulate stiffness, just slowly — reaching the
level-1 stiffness crossing at ≈63.0 s and ≈53.5 s respectively, where before it was literally
infinite at any duration. `rate = base × StrainHoldScale × letOff × (1 − 0.05·archery) ×
(15 − strength)/10` is unchanged; only the coefficient moved.

**This section is kept rather than deleted** so a future reader can see the property was reviewed
and deliberately changed, not silently invalidated. Do not re-tune `BowStrain` to restore it
without re-reading the 2026-09-19 plan doc first.

The parts are kept as **strings**, resolved to `BodyPartType` at apply time. That is what lets the
pure formula and `bow-strain-test.lua` run outside the game at all — the engine enum does not
exist in a bare `luajit`.

The full base ladder, at Archery 0 / Strength 5, firing continuously:

| bow | base | shots to Pain |
|---|---|---|
| RadCrudeCarvedBow | 1.15 | ~16.8 |
| RadCarvedBow | 1.30 | ~14.9 |
| RadFineCarvedBow | 1.35 | ~14.3 |
| RadRecurveBow | 1.42 | ~13.6 |
| RadManufacturedRecurveBow | 1.46 | ~13.2 |
| RadCompoundBow | 1.50 | ~12.9 |
| RadHornBow | 1.55 | ~12.5 |
| RadHeavyCompoundBow | 1.70 | ~11.4 |

**`RadManufacturedRecurveBow` (2026-10-07) draws 1.46 and has NO let-off**, so holding it costs
**1.46 × 3.5587 = 5.196/s** (Archery 0 / Strength 5) — close to `RadHornBow`'s 5.516/s and more than
three times the light compound's 1.601/s. That is deliberate: it ties the compound on damage, and
the arms are where it pays (`bow-damage-model.md`). It is absent from `StrainLetOffFamilies`, and
`bow-balance-test.lua` asserts its family resolves to no let-off. Its strain felt as planned in
game on 2026-10-07; no hold time was measured.

### Seconds of held aim — TWO different numbers, and the difference is not small

**Retuned 2026-09-19** (`StrainHoldScale` 0.6505 → 3.5587). Holding a drawn bow is no longer free.
The old single column here (28.8 / 25.0 / 23.9 / 94.8 / 78.7) is gone; it quoted the *crossing*
while reading like a stopwatch figure, and that is exactly how the feature came to be recalibrated
off the wrong unit once already.

| bow | stiffness crossing | **moodle visible on screen** |
|---|---|---|
| RadCrudeCarvedBow | 4.71 s | ~14.3 s |
| RadCarvedBow | 4.14 s | ~13.2 s |
| RadFineCarvedBow | 3.98 s | **~12.5 s (measured)** |
| RadCompoundBow | 12.39 s | ~28.1 s |
| RadHeavyCompoundBow | 10.80 s | **~25.5 s (measured)** |

**The left column is what `bow-strain-test.lua` asserts. The right column is what a player
experiences.** They differ by 8-16 s, so quoting the left one as "seconds to Pain" understates the
feature roughly threefold. A reader who sees only one number will recalibrate off the wrong one.

**Only the two bold figures were observed** (single player, 60 fps, god mode off, Archery 0 /
Strength 5, 2026-09-19). The other three are extrapolated from them and are **not** measurements.

**These are 60 fps figures.** A player at a lower framerate sees the icon *later*, because the
delay is the moodle's own render-frame-based lag — pain chases its target at `(target − current)/500`
**per render frame** (`BodyDamage.java:2366-2370`), a time constant of `500/fps` seconds — and not
this mod's strain rate, which is framerate-independent by construction (see below).

### The model over-predicts by ~1.56x, and it is not understood

**Measured 2026-09-19 against a derivation that expected 9.8 s and 18.2 s for these two bows.**
Both readings came in ~28% and ~40% late at a confirmed 60 fps. Fitting the two candidate stories
to both readings:

| hypothesis | predicts | residual |
|---|---|---|
| the pain integrator runs slower than 60 Hz | 13.84 / 24.67 s | 1.58 s — poor |
| **accumulation runs at 0.641x the modelled rate** | 12.87 / 25.35 s | **0.40 s — good** |

So `tau = 500/60` is most likely right and **the error is upstream, in how fast stiffness accrues**
— real accumulation is about **64% of what `RadArchery.strainHoldPerSecond` returns**.

**First place to look, unproven:** `StrainMultiplierPerSecond = 48` converts a per-second rate to
a per-frame one assuming `GameTime.getMultiplier()` sums to exactly 48 per real second. It sums to
**48 × `multiplierBias`** (see that constant's row below). A `multiplierBias` below 1.0 would scale
every per-second figure in this feature by exactly this shape of constant factor, hit both bows
equally, and be **invisible to every offline test** — `bow-strain-test.lua` asserts the formula,
not the engine.

**Do not "fix" this by moving `StrainHoldScale`.** Hitting the original 10 s design target would
need ≈5.34, which tunes a constant to cancel an unexplained factor rather than finding it. The
shipped 3.5587 was play-tested and accepted at the timings in the table above. The discrepancy is
recorded here as an open finding, not a defect to paper over.

### The recovery tail is long, and it is ACCEPTED

Lowering the bow does not stop the pain rising. At the moment of lowering, displayed pain is still
chasing a target set by the stiffness already banked, through the same ~8.3 s lag — so it **keeps
climbing for roughly half a minute afterwards**, then bleeds off at the engine's `0.096/s`
stiffness decay.

| hold | peaks at | when | back under Pain level 1 |
|---|---|---|---|
| 10 s, then lowered | ~22.3 (level 2) | ~29 s after lowering | ~4.75 min |
| 20 s, then lowered | ~45.6 (level 2) | ~31 s after lowering | ~12.6 min |

A hold of ~22 s saturates the 100 stiffness cap (`addStiffness` clamps at
`BodyPart.java:1942-1943`), past which the pain target itself caps at `0.517143 × 100 = 51.71`;
a hold pushed to full saturation settles higher and longer than either row.

**This is a deliberate design decision, not a defect.** It was accepted when the retune was
specified. **Do not add a cap, a mitigation, or a faster-recovery mechanism** — if the tail ever
needs to change, that is a new design conversation, not a bug fix.

**Caveat: these figures are derived from the same model that over-predicts by ~1.56x above, and
none of them was measured.** Treat the *shape* as real (pain keeps rising after lowering; clearing
takes minutes) and the *digits* as provisional. The 10 s and 20 s hold durations are also the
model's own, so on the shipped build they correspond to somewhat longer real holds.

## The draw impulse and the hold drain

**Retuned 2026-09-02.** `RadArcheryStrainShot.lua` charged a discrete amount on the release cue,
which made snap-shooting the expensive thing and holding a bead free. `RadArcheryStrainDraw.lua`
replaced it — same `OnPlayerUpdate` handler slot, not a ninth handler — and charges:

- a one-off **draw impulse** on the rising edge of `isAiming()` with a bow in hand, and
- a per-second **hold drain** for as long as the aim is held.

So waiting is what tires the arms, and a compound bow's mechanical let-off makes it the bow you can
afford to wait with. `RadArchery.applyBowStrain`'s signature and return contract were left unchanged
by the retune so the server command handler did not have to change with it.

**The gate is `isAiming()` with a bow in hand, regardless of nocked state.** This reads as an
omission next to every other handler in this mod, all of which check `RadArchery.loadedArrow`
first — it is not one. Aiming an empty bow costs strain on purpose: the arms hold the bow up either
way, and gating on the arrow would let a player park an un-nocked bow at full aim indefinitely for
free.

**Prone archers are exempt for free.** `isAiming()` returns false whenever `isIgnoringAimingInput()`
is set (`IsoGameCharacter.java:14441-14449`), which is exactly the lever `RadArcheryProneBlock.lua`
already pulls — both the impulse and the drain switch themselves off with no special-casing
(`lethal-stealth.md`).

### The hold drain is framerate-independent by construction

`localHoldTick` uses `GameTime.getMultiplier()` directly rather than any elapsed-ms figure, because
`OnPlayerUpdate` fires **once per render frame** (`IsoPlayer.java:2312`) — counting invocations
would tire a 144fps player 2.4× faster than a 60fps one. Nothing in the local tick needs throttling;
only the network report costs a packet.

### Two commands, and only the hold carries a duration

`RadArchery.StrainHoldCommandName` (`bowStrainHold`) is the only command in this mod that carries a
client-supplied duration. It has to: a dedicated server never runs `lua/client`
(`GameServer.java:1453`), so it has no clock on when this player's aim started, and unlike a
discrete shot there is no single moment for it to react to. Wire shape is
`{ bow = <type>, elapsedMs = <clamped server-side> }`.

**The clamp lives once, inside `RadArchery.strainHoldAmount`** — not in the client, not in the
server handler, not in `applyBowStrainHold`. An unclamped **negative** elapsed time is a *self-heal*
exploit rather than merely self-harm, so the two bounds must not be able to disagree. Read that
function before touching either branch.

**Flush the remainder before clearing the edge.** Without it a hold shorter than
`StrainHoldReportMs` is never reported at all, so a player who only taps aim pays the hold drain
locally and nothing on the server — a visible-versus-persisted inconsistency rather than a security
issue, but still a bug.

### State is keyed per player

`aimingBow`, `holdReportedAt` and the probe's own tables are keyed **per player**, not held as bare
values: two local split-screen players can be aiming on the same tick, and shared state would have
one player's edge suppress the other's. `aimingBow` holds the bow type while aiming and nil
otherwise, so it doubles as the edge flag.

**Accepted limitation, not an oversight:** a player who swaps to a *different* bow mid-aim without
the aim ever dropping keeps the old bow's rate for the remainder of the current report window.
Equipping a new primary-hand item cancels aiming, so ordinary play cannot reach it, and engineering
around it would cost a per-frame type comparison for a case that does not occur.

### The server trusts nothing from the wire

`validatedBow` is on **both** command branches and neither may skip it. It checks the named bow
against `RadArchery.Bows` — `strainDrawImpulse` would return 0 for an unknown type anyway, but
validating makes a modified or out-of-date client *visible in the log* instead of silently
strain-free — and then checks the player is actually holding it. What the second check buys is
consistency rather than security (lying would earn the attacker *more* fatigue); it also drops the
genuine case of a command arriving a tick after a weapon swap.

**Perk levels are never sent.** They are read off the character passed in, so the server scores the
draw with its own authoritative view of Archery and Strength. The commands carry only which bow,
and for the hold, how long.

### Listener removal is by stored reference

`RadArchery._strainCommandHook`, never a boolean "already installed" guard. `/reloadlua` re-runs the
file, and a guard that made us skip would leave the previous closure registered alongside the new
one — every report would then strain twice, **on the server only**, which is precisely the kind of
defect that survives single-player testing. `Remove` on an unregistered listener is a no-op, so it
is safe on first load. `/reloadlua` takes a filename (`CLAUDE.md`), and the server's install line
reaches `console.txt` only once a world is loaded — look for it among the `WorldGen` warnings.

## The temporary calibration probe — remove before release

`RadArcheryStrainDraw.lua` still ships the diagnostic probe added 2026-09-03, and `DEBUG = true`
with it. **Its question is settled** — the findings are folded into this page above (god mode was
pinning the readings; the off-hand share sat under the decay floor; the modifier sum was 1.81, not
1.70) — so it is scaffolding awaiting deletion, not live instrumentation.

**To remove:** delete the probe block, the `probeStartedAt` / `probedAt` state, `localHoldTick`'s
`return` statement, the four probe calls in `onPlayerUpdate`, and set `DEBUG` back to `false`.

`PROBE_PARTS` duplicates each part's `painModifier` from `BodyPartType.java`'s enum table (field 7
of the constructor) rather than reading it from the engine, deliberately: a probe that derives its
expectation from the same call it is checking proves nothing. The pain arithmetic it reproduces is
`getAdditionalPain(true)` adding `stiffness / 3.5` (`BodyPart.java:1110`), weighted per part by
`painModifier` before summing (`BodyDamage.java:2362-2363`).

## The constants, and what each one is for

All in `RadArcheryRegistry.lua`, never re-spelled as literals. `RadArchery.BowStrain` is the single
ladder; **everything below derives from it**, so there is one set of numbers to retune rather than
two that can drift.

| Constant | Value | Why |
|---|---|---|
| `StrainImpulseScale` | 0.4615 | Fraction of a `BowStrain` value charged once when the draw starts. Calibrated so a RadCarvedBow draw costs 0.60 — under half the 1.30 the old per-shot charge cost, which is exactly what makes snap-shooting cheap. |
| `StrainHoldScale` | 3.5587 | Fraction drained per second of held aim, before the let-off. **Retuned 2026-09-19** from 0.6505, so holding a drawn bow is no longer free. Measured at ~12.5 s to a visible Pain moodle on a RadFineCarvedBow (60 fps, Archery 0 / Strength 5) — **not** the ~10 s the derivation targeted; see the ~1.56x model gap above before touching it. |
| `StrainCompoundLetOff` | 0.30 | Past full draw a compound's cams carry most of the weight, so holding one costs 30% of what its draw weight alone implies. **This is the whole point of the feature.** |
| `StrainMultiplierPerSecond` | 48 | `GameTime.getMultiplier()` sums to 48 × `multiplierBias` per real second — the method's own doc comment says "Also multiplied by 48 for some reason" (`GameTime.java:1295-1312`). Dividing by it turns a per-second rate into a per-frame one. |
| `StrainHoldReportMs` | 1000 | How often an MP client reports held aim. `OnPlayerUpdate` is per render frame, so an unthrottled report is a packet per frame per aiming player — a flood on a populated server. **Only the report is throttled; the local drain still runs every frame.** |
| `StrainHoldMaxReportMs` | 3000 | Three report windows, so a lagging client still pays in full. It is the *upper* half of the clamp; the lower half is the security boundary below. |
| `PainMoodleThresholdStiffness` | 19.34 | Named so the test asserts the calibration against its derivation rather than a magic number of its own. |
| `EngineStiffnessDecayPerSecond` | 0.096 | 0.002 a frame × the frame multiplier (`BodyPart.java:467-474`) × the 48 above. Named so the test never hardcodes it. |
| `StrainArcheryPerLevel` | 0.05 | Ten levels halve the cost — the "subtle, nothing crazy" the feature was asked for. Vanilla's own term is steeper (`1 − skill × 0.075`) *and* stacks a second reduction through `getRecoilDelay`. |
| `BowStrainFactorDefault` | 100 | Mirrors the `default` in `sandbox-options.txt`; same drift contract as `BowArrows[*].recoverChance`. |

### The family stems are longest-first — keep it that way

`StrainLetOffFamilies` is keyed by **family stem** rather than item type. Since 2026-10-06 each
compound tier is one item whose type equals its stem, so the two entries match exactly; a colour is
a `model` block, not an item, and adding one needs no edit here (`bow-color-variants.md`). `RadArchery.strainBowFamily`
walks `StrainBowFamilyStems` in order and returns the first stem that **prefixes** the item type.
Under the old ids that order was load-bearing — `"CompoundBowHeavyRed"` also has `"CompoundBow"` as
a prefix, so a shortest-first scan filed every heavy compound under the light tier, *silently*,
because both tiers get a let-off and only its magnitude would be wrong. **Since the 2026-10-02
rename no stem prefixes another** (`RadHeavyCompoundBow` does not start with `RadCompoundBow`), so
the order is a safeguard rather than a live dependency. Keep it longest-first anyway: the next
family added may reintroduce a prefix pair, and nothing would report it.

**`"RadManufacturedRecurveBow"` is the first stem since 2026-10-07** — at 25 characters the
longest. It is harmless: both consumers (`strainHoldPerSecond` and the handbook's strain rows) use
the family only to look up a let-off, and it is not a key of `StrainLetOffFamilies`, so the bow gets
no let-off with the stem exactly as it would without one. It is there so the list stays a complete
roster of every family. No existing stem prefixes it (`RadRecurveBow` diverges at the fourth
character) and it prefixes no other id, so "no stem prefixes another" still holds.

**These stems are bare strings matched by prefix**, so an id rename that misses them changes no
script and raises no error — the bow simply falls out of its strain family.

### The three formulas, and what each deliberately does not do

- **`strainDrawImpulse` applies no let-off.** The cams only carry the weight once the draw is
  *complete*, so pulling a compound back to full draw costs what its draw weight says.
- **`strainHoldPerSecond` is deliberately NOT monotonic** against the full bow ladder: a compound's
  hold rate is *lower* than a fine carved bow's despite the heavier draw weight, because that is the
  "bow you can wait with". It is monotonic within the carved family and within the compound tiers on
  their own. **Do not "fix" the inversion** — the test asserts it on purpose.
- **`strainHoldOffHandPerSecond` returns 0 below the floor, which is not the same as returning the
  decay.** Below it the primary does not merely stall, it actively *sheds* stiffness. Paying exactly
  the decay would **pin** the off hand at whatever the draw impulse left there while the drawing arm
  sank past it — the console read a frozen 0.08 against a falling 0.03 on 2026-09-03, the same
  inversion in miniature. Applying nothing lets both arms decay together, and since the off hand's
  impulse is a tenth of the primary's it stays underneath the whole way down.
- **`strainHoldOffHandAmount` delegates to `strainHoldAmount` rather than re-clamping.** The
  clamped duration is recovered by dividing the amount back out by the rate that produced it, so
  that function never sees `elapsedMs` at all.
- **`strainScale` is file-local on purpose.** The draw impulse and the hold drain must scale
  identically, and two copies of that arithmetic is precisely how they come to disagree after one
  is retuned.

### The clamps are sign guards, not paranoia

Every one of them exists because a **negative** value makes `addStiffness` *subtract*
(`BodyPart.java:1942-1944` clamps the part to 0..100 but happily accepts a negative delta), turning
the bow into something that cures fatigue from every other source.

- **Perk levels are clamped 0..10.** Strength above 10 makes `(15 − Strength)/10` negative. The
  debug menu, another mod, or a hand-edited save can all produce one.
- **`getBowStrainFactor` clamps to 0..1000**, and the *type check* is load-bearing rather than
  defensive noise: a non-numeric value compared with `<` against a number is a hard error in Lua,
  and this runs on every shot. The settings UI cannot produce an out-of-range value —
  `IntegerConfigOption.setValue` logs and keeps the previous one, and `initSandboxVars` normalises
  at load — but a hand-edited `<server>_SandboxVars.lua` or another mod writing the table can.
- **`strainHoldAmount`'s `elapsedMs` clamp is this feature's security boundary**, and it lives there
  rather than in the command handler so no future caller can disagree about the bound. A dedicated
  server never runs `lua/client` (`GameServer.java:1453`), so it cannot observe aiming and depends
  entirely on the client's report. **Under-reporting only cheats the client** — strain is a pure
  downside with nothing to gain by minimising it. A **negative** report is the real exploit: the
  amount goes negative and the archer grinds arm-pain relief on demand, faster than rest. Rejecting
  `<= 0` closes that; the ceiling closes the mirror-image over-report.

## Deployment split — read before touching either half

| | applies locally | sends command | notes |
|---|---|---|---|
| Single player | ✔ | ✘ | one `BodyDamage`; sending would double it |
| MP client | ✔ | ✔ | local copy drives the moodle the player sees |
| MP server | — | — | `lua/client` never executes here |

- **`lua/client/RadArcheryStrainDraw.lua`** detects the draw and the hold and applies the local
  copy. It gates the send on `isClient()`.
- **`lua/server/RadArcheryStrainCommand.lua`** applies the server's copy. `lua/server` runs in all
  three deployments (`GameLoadingState.java:150`, `GameServer.java:1454`), hence its
  `if not isServer() then return end` guard.
- **`sendClientCommand` LOOPS BACK in single player** — the player-aware overload routes through
  `SinglePlayerClient` → `SinglePlayerServer`, which triggers `OnClientCommand` locally
  (`SinglePlayerServer.java:198`). That is why the client must not send in SP, and why the server
  handler guards anyway. Two locks on one door, deliberately.
- **Both sides applying is not double-counting.** They are separate `BodyDamage` objects on
  separate hosts, and the path that reconciles them (`PlayerDamagePacket` → `BodyDamage.load`)
  **replaces the table wholesale rather than merging**. A dropped packet drifts them by a shot or
  two and the next sync settles it. The client copy is what the player *sees* —
  `BodyDamage.Update` returns early for non-local players on a client (`:2115-2118`) — and the
  server copy is what **persists**, since a dedicated server saves its own `IsoPlayer` and hands
  those bytes back at the next login.
- **Four arguments to `sendClientCommand` selects the player-aware overload**
  (`LuaManager.java:7592` vs `:7613`). The three-argument form associates the command with no
  player and the server would have nobody to strain.
- **Only the bow type crosses the wire.** Perk levels are read server-side from the server's own
  copy, so a modified client cannot dictate its own strain.

## Traps

- **`BodyPartType.FromString` returns the `MAX` sentinel for an unknown name, never nil**
  (`BodyPartType.java:254-256`). A typo in `RadArchery.StrainParts` does not throw — the strain
  just lands nowhere. `applyBowStrain` compares against `MAX` explicitly; the audit checks it does.
- **Use the raw `addStiffness`, as the firearm branch does — never `addArmMuscleStrain`.** That
  helper multiplies by 2.5 and re-applies `MuscleStrainFactor` (`:17083-17090`), which would both
  double-count the sandbox factor and inflate every base by 2.5×.
- **A missing bow strains nothing, silently.** `strainPerShot` returns 0 for an unknown type by
  design (inert beats straining the player on every axe swing), so a bow left out of
  `RadArchery.BowStrain` is invisible rather than loud. With one table row per bow item this is the likely mistake.
- **The command module and name live once, in `lua/shared/RadArcheryStrain.lua`.** A client
  sending `bowStrain` to a server listening for `bowstrain` fails on every server forever with
  nothing in `console.txt`. Neither handler may spell the string out; the audit fails on a literal.
- **Strain does NOT feed back into bow performance** — no accuracy or damage penalty. That was
  considered and deliberately left out; it is a separate change, not an oversight.
- **A shove is not a draw, and needs no `isDoShove` guard** — for a reason that changed with the
  retune. The old shot-based file was safe because shoving never plays the release clip; this one
  is safe because shoving never sets `isAiming()`. Both are worth stating, because the absence of
  that guard next to two sibling handlers that carry one otherwise reads as an omission.
- **`Perks.Archery` may be nil.** `42/media/perks.txt` parses at startup and a malformed block is
  **dropped with only a debug-log warning** (`CustomPerks.java:98-123`). `strainPerkLevels` treats
  that as Archery 0 rather than bailing: the bow should still tire the arms on a game where the
  skill failed to register, just without the skill relief. `getPerkLevel(nil)` would error.
  `Perks.Strength` is read unguarded — a vanilla perk is always present.
- **`addStiffness(BodyPartType, float)` is declared exactly once** (`IsoGameCharacter.java:17108`),
  so there is no same-arity overload for Kahlua to pick wrongly between. Worth stating only because
  that dispatch has cost this mod two releases elsewhere.
- **`addStiffness` is never probed for existence.** A missing engine method has to fail loudly
  rather than degrade into a strain-free bow nobody notices. The `type(amount) ~= "number"` check
  above it is a bug tripwire on the registry formulas, not a guard on an engine call.
- **Zero is a legitimate, player-chosen outcome.** `MuscleStrainFactor 0` and `BowStrainFactor 0`
  both mean "no bow strain", so returning early on `amount <= 0` is correct rather than suspicious.
- **God mode pins every stiffness reading at one frame's worth.** It calls `RestoreToFullHealth()`
  on *every* `BodyDamage.Update` (`BodyDamage.java:2126-2128`) and that zeroes stiffness
  (`BodyPart.java:627`) — the only thing in the engine that wipes it every tick in single player.
  A strain test taken with god mode on reads as a dead formula. Turn it off before measuring.

## Audits (retired, then deleted)

Both tools below are gone (see the banner at the top). This is what they used to check, kept as
the list of things to **verify by hand** after a strain change.

`python tools/bow-strain-audit.py` owned the wiring: `StrainModifier = 0` on all 19 bows (and that
it is *exactly* 0), every bow present in `BowStrain`, colour tiers agreeing, body-part names that
resolve, `MuscleStrainFactor` still read, the sandbox option well-formed with its default matching
the registry, the EN translation keys, both handlers referencing the shared command constants
rather than literals, the `isServer()` guard's actual shape, and listener removal before
re-registering. Twelve negative tests were run against it; each check was confirmed to fire.

`luajit tools/bow-strain-test.lua` owned the numbers: the monotonic Archery curve, the strength
curve, perk-level and factor clamping (a negative factor would make `addStiffness` **subtract**),
the tier ladder rising with draw weight, and the shots-to-moodle figure at the corners.

**Neither could see multiplayer.** The client→server command path is new plumbing this mod had none
of before, and it must be exercised on a real server via `RadArcheryMPTest` before release.

## The slingshot

`BowStrain.RadSlingshot = 0.58`, half the crude bow's 1.15 (2026-10-22), on the same draw/hold
formulas. It is absent from `StrainBowFamilyStems` and `StrainLetOffFamilies` on purpose:
`strainBowFamily` returns nil, so no let-off. The strain command validates it with
`isBowLikeType` (`slingshot.md`).
