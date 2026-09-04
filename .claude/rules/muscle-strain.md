---
paths:
  - "42/media/lua/client/RadArcheryStrainShot.lua"
  - "42/media/lua/server/RadArcheryStrainCommand.lua"
  - "42/media/lua/shared/RadArcheryStrain.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
  - "42/media/scripts/bows/**/*.txt"
  - "42/media/sandbox-options.txt"
---

# Bow muscle strain — the engine's, taken over

> **Retired audits.** `bow-strain-audit.py`, `bow-strain-test.lua` were removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Drawing a bow tires the arms. **The engine already did this before the feature existed**, and the
work was taking it over rather than adding it. Added 2026-08-18.

## `StrainModifier = 0` on all 19 bows is the whole lever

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
**19.34 / B shots**. CarvedBow's 1.30 is the **~15-shot reference at Archery 0 / Strength 5**, the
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
60fps; expect it to stretch at lower framerates. Engine behaviour, not a tuning bug. **Every colour of a tier must carry the same base.**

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
CarvedBow at Archery 0 / Strength 5, against a 0.096/s drain. An uncompensated off-hand share is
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

### A maxed archer with a compound feels no strain, and that is intended

`rate = base × StrainHoldScale × letOff × (1 − 0.05·archery) × (15 − strength)/10` bottoms out at
`0.0732/s` for a CompoundBow at Archery 10 / Strength 10 — **below** the `0.096/s` decay, so
neither arm accumulates anything. `CompoundBowHeavy` is the same at `0.0829/s`, and Archery 10 /
Strength 8 is `+0.0065/s`, alive on paper and dead in practice.

**Reviewed and left as-is on 2026-09-03.** A master archer with a let-off bow not tiring is the
right outcome; the alternative was compensating the primary hand too, which would have shortened
every corner in the ladder. Do not "fix" this without re-tuning `BowStrain` alongside it.

The parts are kept as **strings**, resolved to `BodyPartType` at apply time. That is what lets the
pure formula and `bow-strain-test.lua` run outside the game at all — the engine enum does not
exist in a bare `luajit`.

The full base ladder, at Archery 0 / Strength 5, firing continuously:

| bow | base | shots to Pain |
|---|---|---|
| CrudeCarvedBow | 1.15 | ~16.8 |
| CarvedBow | 1.30 | ~14.9 |
| FineCarvedBow | 1.35 | ~14.3 |
| CompoundBow* | 1.50 | ~12.9 |
| CompoundBowHeavy* | 1.70 | ~11.4 |

And the same ladder as **seconds of held aim** to the Pain crossing, which is what the retune
made the primary unit — add the ~9.5 s moodle lag for what a stopwatch sees:

| bow | seconds |
|---|---|
| CrudeCarvedBow | 28.8 |
| CarvedBow | 25.0 |
| FineCarvedBow | 23.9 |
| CompoundBow* | 94.8 |
| CompoundBowHeavy* | 78.7 |

## Deployment split — read before touching either half

| | applies locally | sends command | notes |
|---|---|---|---|
| Single player | ✔ | ✘ | one `BodyDamage`; sending would double it |
| MP client | ✔ | ✔ | local copy drives the moodle the player sees |
| MP server | — | — | `lua/client` never executes here |

- **`lua/client/RadArcheryStrainShot.lua`** detects the shot and applies the local copy. It gates
  the send on `isClient()`.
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
  `RadArchery.BowStrain` is invisible rather than loud. With 19 bows this is the likely mistake.
- **The command module and name live once, in `lua/shared/RadArcheryStrain.lua`.** A client
  sending `bowStrain` to a server listening for `bowstrain` fails on every server forever with
  nothing in `console.txt`. Neither handler may spell the string out; the audit fails on a literal.
- **Strain does NOT feed back into bow performance** — no accuracy or damage penalty. That was
  considered and deliberately left out; it is a separate change, not an oversight.
- **Shot detection is the anim-variable rising edge**, borrowed from `RadArcheryBowFireSound.lua`
  (`RadArcheryFiring` + `RadArcheryBowShot`), **not `OnHitZombie`** — a miss must cost the same as
  a hit. No `isDoShove` guard is needed here, unlike the XP and recovery handlers: a shove never
  plays the release clip, so the edge never arms.

## Audits

`python tools/bow-strain-audit.py` owns the wiring: `StrainModifier = 0` on all 19 bows (and that
it is *exactly* 0), every bow present in `BowStrain`, colour tiers agreeing, body-part names that
resolve, `MuscleStrainFactor` still read, the sandbox option well-formed with its default matching
the registry, the EN translation keys, both handlers referencing the shared command constants
rather than literals, the `isServer()` guard's actual shape, and listener removal before
re-registering. Twelve negative tests were run against it; each check was confirmed to fire.

`luajit tools/bow-strain-test.lua` owns the numbers: the monotonic Archery curve, the strength
curve, perk-level and factor clamping (a negative factor would make `addStiffness` **subtract**),
the tier ladder rising with draw weight, and the shots-to-moodle figure at the corners.

**Neither can see multiplayer.** The client→server command path is new plumbing this mod had none
of before, and it must be exercised on a real server via `RadArcheryMPTest` before release.
