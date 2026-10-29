---
paths:
  - "42/media/lua/shared/TimedActions/**/*.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
  - "42/media/AnimSets/player/actions/LoadBow.xml"
  - "42/media/AnimSets/player/actions/UnloadBow.xml"
  - "tools/bow-reload-audit.py"
  - "tools/bow-reload-test.lua"
  - "tools/reload-timing-audit.py"
---

# Nock speed — how long drawing an arrow takes, and why the table is in milliseconds

Nocking is keyed to the **Archery** perk and the bow's draw weight, not to vanilla's Reloading
firearms perk. 1550 ms for a heavy compound at Archery 0, down to 622 ms for a crude bow at
Archery 10. Built 2026-08-27, replacing `RadArchery.BowActionEndMs`.

## `ReloadSpeed` is the lever, and it is vanilla's

`LoadBow.xml` and `UnloadBow.xml` both declare `<m_SpeedScale>ReloadSpeed</m_SpeedScale>`. That
field is a **String**, not a float (`AnimNode.java:79-80`): `getSpeedScale` returns the parsed
float if the string parses as one, and otherwise reads it as the name of an **anim variable**
(`:200-202`). So the node plays at whatever `ReloadSpeed` the character carries.

This is not a mod invention. Every vanilla firearm reload node does the same — `LoadHandgun.xml`,
`LoadRifle.xml`, `LoadShotgun.xml`, `InsertBullets.xml` and the rest all name `ReloadSpeed` — and
`ISReloadWeaponAction.setReloadSpeed` writes it from `0.8 + Perks.Reloading * 0.10` when loading
(minus 0.05 per Panic level) and `0.8 + Perks.Reloading * 0.04` when racking -- the crossbow cock
racks (`:75-114`).
**This mod takes the variable over rather than adding a mechanism**, which is why the whole
feature is one `setVariable` call.

**The variable is sampled when the track STARTS, not continuously**
(`AnimLayer.startLiveNodeTracks:913`). It must therefore be written before `setActionAnim`.
`initVars` is the correct hook and the only one that runs on both sides: vanilla's `start()`
calls `self:initVars()` and then `self:setActionAnim(...)`, in that order, and `serverStart()`
calls `initVars` too. Writing the speed anywhere later is a no-op that looks like a write.

## Why the table stores milliseconds and derives the speed

`RadArchery.BowNockMs` holds **target durations**. `RadArchery.bowNockSpeed` turns one into an
anim speed:

```
speed = NockClipMs / (targetMs + NockBlendOutMs)
```

This is the inverse of the obvious design, and the inversion is the point.

**The engine and the server's emulator disagree about where the blend goes.** The client's clip
fires its end event at `clipMs/speed - blendMs`, because `AnimationTrack.tickCurrentTimeInternal`
computes `earlyBlendOutAtTime = endDuration - earlyBlendOutTime * speedDelta` in **track** time
(`:425-431`) — which makes the blend constant in **real** time. The old model pre-subtracted the
blend into a single constant and passed it through `ISReloadWeaponAction.getReloadTime`, giving
the server `(clipMs - blendMs)/speed`.

`(clip - blend)/speed` and `clip/speed - blend` agree **only at speed 1.0**, and diverge with
**opposite sign** either side of it. That shipped: single player and multiplayer disagreed at
every Reloading level, by up to 88 ms in both directions, and single player was always the
correct one — so it could not be found by playing alone.

Storing the target and deriving the speed cancels the term algebraically:

```
client ends at  clipMs/speed - blendMs = (targetMs + blendMs) - blendMs = targetMs
server emits    targetMs
```

Both sides land on the same instant by construction, at every skill level, with no constant to
keep in sync.

## Never pass a duration through `getReloadTime`

`ISReloadWeaponAction.getReloadTime(char, base)` returns `base / ReloadSpeed` (`:69-72`).
`bowNockMs` already returns the **real** duration, so putting it through `getReloadTime` divides
by the speed a second time and roughly halves every nock.

This is the natural edit for someone matching vanilla's shape, so `reload-timing-audit.py` **bans
the call outright** in both action classes. The ban strips Lua comments before matching — the
comment explaining the ban has to name the function it bans.

## Derive the duration once, in `initVars`

`initVars` calls `RadArchery.setBowNockSpeed`, which returns the duration it just computed, and
stores it on `self.nockMs`. `serverStart` uses that value. It must not re-derive it:

- re-deriving reads `Perks.Archery` raw, outside `setBowNockSpeed`'s nil-perk guard. A malformed
  `42/media/perks.txt` is dropped at startup with only a debug-log warning
  (`CustomPerks.java:98-123`), after which `getPerkLevel(nil)` **throws**;
- it restates the whole four-argument call in both action classes;
- it loses the unknown-bow fallback, passing `bowNockMs`'s `nil` into `emulateAnimEvent`.

All three shipped in the first cut of this feature. The audit now scopes its check to
`serverStart`'s own body **and** to code with comments stripped — `initVars` also assigns
`self.nockMs`, and the comment explaining the reuse names it in prose, so a whole-file search
passed while the server emulated at a hardcoded figure.

**The un-nock needs its own `initVars`.** Without one it inherits vanilla's single line and nocks
at the Reloading perk's speed, silently. It had no override for months.

**The vanilla fallback announces itself.** A weapon absent from `BowNockMs` falls back to
`setReloadSpeed`, and that print is deliberately not behind `RadArchery.Debug`: a bow nocking on
the wrong perk looks exactly like a feature that does not work.

## `m_BlendTime` is inert visually and load-bearing for timing

`LoadBow.xml`'s header says the first half: the action-anim system's entry/exit blend is
engine-fixed and is **not** governed by `m_BlendTime` / `m_BlendOutTime`, so raising them does
nothing to a visible snap — that is a pose discontinuity and must be fixed in the clip.

Both are true at once, and a reader who knows only the first will delete the field. `m_BlendTime`
still feeds `AnimNode.getBlendOutTime` (`:256-261`, the fallback when `m_BlendOutTime` is unset),
which is the `blendMs` in the algebra above. `reload-timing-audit.py` re-derives `NockBlendOutMs`
from the node files and fails if they stop agreeing.

## The clip length is derived from the curve, not chosen

`Bob_RadReload_Bow` is 34 frames / 30 fps = 1133 ms. That number is not a preference:

```
clip = sqrt((slowestTargetMs + blendMs) * (fastestTargetMs + blendMs))
```

which centres speed 1.0 geometrically on the curve, so the clip is slowed and quickened by
matched factors at the two ends rather than pushed one way everywhere.

**When the curve moves far enough to fail `SPEED_BAND`, re-derive the clip — do not widen the
band.** That happened once, on 2026-08-27: the curve was retuned under a 2033 ms clip that could
only reach the fast end at 2.1x–2.7x, the ceiling was held open at 2.8 for two commits, and the
check passed numbers it was written to reject. The re-export closed it. Widening the band is what
the debt looks like.

Re-exporting is a **multiplayer** change, not an art one: `reload-timing-audit.py` re-derives
`NockClipMs` from the `.glb` and fails if the constant is left behind.

## Where the numbers came from

Designed at 2.50 s / 1.50 s with a "balanced" split — draw weight 1.31×, skill 1.27× — and all
three figures moved in playtesting:

| round | change | why |
|---|---|---|
| 1 | 2500 → 2200 | Archery 0 felt *and looked* slow; 2500 stretched the clip to `ReloadSpeed` 0.75 |
| 2 | `NockArcheryPerLevel` 0.027 → 0.12 | ten levels bought 1.27×, a 428 ms spread that measured real and felt like nothing |
| 3 | slowest 1800 → 1550 | still slow at the bottom; the fast end was already good |

Round 2 is the one worth remembering. The report was "it does not speed up at Archery 10", which
has two causes needing **opposite** fixes — the level is not reaching the arithmetic, or it is and
the lever is too small — and nothing on screen tells them apart. `console.txt` settled it in one
line: Archery 0 at 2015 ms, Archery 10 at 1587 ms, same bow. The mechanism was never in doubt;
only the size of the lever. **The `RadArchery.Debug` line in `setBowNockSpeed` exists for exactly
that question** and should not be removed.

Skill is now the dominant lever (2.2×) and draw weight the trim (1.13×) — the reverse of the
original split, chosen deliberately after seeing the original in motion. Holding the fast end
while pulling the slow end in comes out of the spread between them; that is what shrank the bow
ladder, and it is the lever to reach for if bow choice should matter more.

**`RadManufacturedRecurveBow` nocks in 1474 ms** (2026-10-07), in its own group in `BowNockMs`
between the crafted `RadRecurveBow` (1460) and the light `RadCompoundBow` (1486) — the same place
its 1.46 draw weight sits on the `BowStrain` ladder (1.42 / 1.50), which is the pairwise
nock-against-strain order `bow-reload-audit.py` checks. `RadHornBow` (1500, strain 1.55) is slower
than all three. The audit derives its roster from the bow scripts, so it needed no edit.

## The composite factor, term by term

`bowNockMs` is `base / factor`, where the factor is built from three terms and then floored:

- **`NockArcheryPerLevel` = 0.12** — Archery's payoff, +12% speed per level, so 2.2x at level 10.
- **`NockPanicPerLevel` = 0.05, and it is MULTIPLICATIVE**, unlike vanilla's flat subtraction
  (`:82`). Our speed band is narrower than vanilla's 0.8..1.8, so a flat −0.20 would cost the
  slowest bow 26% and the fastest 15% — an asymmetry with no design behind it. Panic levels run
  0..4 (`Moodle.MoodleLevel`, `MinMoodleLevel..MaxMoodleLevel`).
- **`NockQuiverBonus` = 1.15** — a worn quiver, filling the slot vanilla's ammo strap occupies.
  That strap check keys off `RELOAD_FAST_BULLETS` / `RELOAD_FAST_SHELLS` and a magazine-or-shell
  test (`:88-105`) that **no arrow can satisfy**, so for bows vanilla's own bonus is dead code.
- **`NockFactorFloor` = 0.25** — unreachable through clamped inputs, **which is not a reason to
  drop it**. A zero factor makes the duration infinite and a negative one makes it negative, and
  `emulateAnimEvent` with a non-positive duration fires **every server tick** rather than once
  (`AnimEventEmulator.update`; `LuaManager.java:10173-10178` passes `isOnce = false`). Another mod
  writing these coefficients can produce one.

`bowNockMs` returns **nil** for an unknown bow rather than a default — the callers fall back to
vanilla's `setReloadSpeed`, which is inert-and-wrong rather than confidently-wrong. It is pure
(numbers in, number out, no engine objects) so `bow-reload-test.lua` can assert the whole curve
offline; a nock that takes 2.2 s instead of 2.5 plays identically to the eye.

`setBowNockSpeed` resolves `RadArchery.wornQuiver` **at call time** rather than requiring it at
file scope, because `RadArcheryQuiverStow.lua` requires the registry — a require there would be a
cycle. Both files assign into the same `RadArchery` global, so by the time an action runs it is
there. `MoodleType.PANIC` is read unguarded: it is vanilla and always present, exactly as
`setReloadSpeed`'s own moodle read is (`:82`). Only the `Perks.Archery` read needs the nil guard.

## `UnnockReturnMs` = 100

`UnloadBow.xml` puts its `playReloadSound` event at `m_Time = Start`, so single player returns the
arrow as the animation *begins*; this constant is the server's stand-in for that. It only has to
beat the **shortest** nock the curve can produce, because `ISUnloadBulletsFromFirearm:animEvent`
sets `unloadFinished` only once the count has reached zero (`:88-94`) — fire them in the wrong
order and the un-nock waits a whole extra cycle.

Emulated events **repeat** every duration until the action ends (`AnimEventEmulator.update`,
`isOnce = false`), which is how vanilla empties a shotgun one shell per fire. Harmless at
`MaxAmmo = 1`: the second fire finds the bow already empty and returns at the un-nock action's own
count guard. **Do not set this to 0** — that fires it every server tick.

`RadArchery.nockWatchdogExpired` is likewise pure, so its corners are asserted offline. Its
`expectedMs` may be **nil** — `self.nockMs` is nil for a bow absent from `BowNockMs` — and 1000 is
used as the floor there, so an unlisted weapon still gets a bounded watchdog rather than none.

## The watchdog — bounding a missing-clip freeze

**Nothing in the engine time-bounds a nock on a single-player client, so this mod bounds its
own.** `RadArcheryNockAction` and `RadArcheryUnnockAction` each record `getTimestampMs()` in
`start()` and override `update()` to `forceStop()` themselves once
`(self.nockMs or 1000) + RadArchery.NockWatchdogMarginMs` has elapsed with `isLoading` /
`isUnloading` still set.

**What it guards against.** `AnimationPlayer.play()` returns null for a clip absent from
`skinningData.animationClips` (`AnimationPlayer.java:427,430-432`), so no `AnimationTrack` is
created, so `LiveAnimNode` never delivers `onAnimStarted` / `onNonLoopedAnimFinished`
(`LiveAnimNode.java:519`), so the `loadFinished` event `LoadBow.xml` schedules at `m_Time = End`
never fires. `ISReloadWeaponAction:animEvent` acts on nothing else and `getDuration()` is
permanently `-1`, so `BaseAction.finished()` can never become true on its own — the action sits in
`characterActions[0]` for the rest of the session and the character cannot act. `LoadBow.xml`'s own
header has documented this chain since the node was written; the watchdog is what stops it being
permanent. A mod's clips register **once per client process and are never retried**
(`ModelManager.java:1696-1698`), which is why a clip that misses its first load stays missing.

**It is deliberately cause-agnostic.** It does not know *why* `loadFinished` did not arrive, and
must not be narrowed to one cause — it is a backstop against a documented engine failure mode, not
a patch for one trigger of it. On MP it also tightens the engine's own ceiling, which is
`AnimEventEmulator.getDurationMax()` — hardcoded to 1,800,000 ms, or **30 minutes**
(`AnimEventEmulator.java:20-22`, reached via `ActionManager.java:115-125`). Thirty minutes reads as
permanent to any real player.

**`forceStop`, never `forceComplete`.** Both routes reach `BaseAction.stopTimedActionAnim()` and
both clear `WeaponReloadType` / `isLoading` correctly, so this is a semantics choice, not a safety
one: the nock **failed**, and no arrow should appear to have been spent.

**`RadArchery.NockWatchdogMarginMs = 3000`**, in `RadArcheryRegistry.lua` — never re-spelled as a
literal in either action class; `reload-timing-audit.py` fails the build if it is. 3000 ms on top
of the slowest bow in `RadArchery.BowNockMs` (`RadHeavyCompoundBow`, 1550 ms) leaves room for an MP
client waiting on the server's real completion. **Do not lower it without re-checking that entry.**

**Accepted MP timing difference.** The watchdog ends only the client's local action bookkeeping. If
the server's `emulateAnimEvent` completes normally a moment later, the ammo still arrives through
`syncHandWeaponFields`. That is harmless and is not something to reach across the network to fix.

**Verified 2026-09-04, both halves.** On a real dedicated server, all five bow tiers, nock/fire/
un-nock via the radial and unequip: no misfire. Then, in single player with
`Bob_RadReload_Bow.glb` deliberately renamed away, the whole chain was observed in one
`console.txt` — `Failed to load asset: bob/bob_radreload_bow.glb` at frame 0, then
`Anim Clip not found: Bob_RadReload_Bow`, then `nock watchdog fired for CarvedBow ... within
4420 ms` (= 1420 + 3000, exactly). **That is the watchdog recovering a genuinely frozen character,
and deleting a clip is the cheapest way to reproduce this whole class of bug.**

The **downstream chain is Proven**; the **upstream trigger is not** — why a clip goes missing on a
real first launch was simulated, never caught in the wild. See
`2026-09-04-bow-nock-freeze-watchdog-plan.md`. The equip-only *locomotion* freeze is a separate
bug with the same upstream cause, and it is now handled and verified — see
`bow-anim-health-check.md`, which detects that this mod's own clips never registered and falls
back to vanilla rifle animations. **The watchdog cannot reach that case**: a locomotion clip never
plays inside any action, so there is no timed action to time-bound. Both ship.

## The crossbow cock: the second takeover, by multiplying vanilla's value

The crossbow's cock is the second place this mod takes `ReloadSpeed` over, and it does it the
other way round from the nock. The nock **derives** the speed from its own millisecond table; the
cock keeps vanilla's racking speed from `setReloadSpeed` and, for a reader of the field guide,
**multiplies** it: `RadArchery.applyCrossbowCockMagazine` divides the variable by
`CrossbowCockMagTimeFactor` (0.65) straight after `setReloadSpeed` and before `initVars` reads it
for `crossbowStepMs` (`crossbow.md`, *The field guide*). Verified in SP and on a dedicated server
with a watcher, 2026-10-21.

- The same two rules hold as for the nock: written in `initVars`, before `setActionAnim`, so the
  track samples it; and the factor goes into the **speed**, upstream of the one division in
  `crossbowStepMs`, never into a second division of the step.
- The clip's play time is exactly 0.65x; the step falls 38-41%, because the blend-out is real
  time (`AnimationTrack.java:425-431`, above).
- `setReloadSpeed`'s absolute write is what makes it safe to re-enter: the multiplier always lands
  on a fresh base.
- **The `RadArchery.Debug` line in the glue is the MP diagnostic.** It prints `read=` and the
  speed before and after, with `server=`. On a dedicated server it is the only way to see whether
  the server's known list holds the marker. Keep it.

## Audits

| Audit | Owns |
|---|---|
| `python tools/bow-reload-audit.py` | the table — roster, agreement with the `BowStrain` ladder, constants, and that the derived speed stays inside `SPEED_BAND` |
| `luajit tools/bow-reload-test.lua` | the curve's arithmetic, the two corners, and **the round trip** — that `clipMs/speed - blendMs` returns the target it started from; plus the crossbow field guide block: the 0.65 pin, `crossbowCockSpeed`'s pass-throughs, the clip at exactly 0.65x, the step corners (2300 -> 1425, 1800 -> 1100, 1466.67 -> 883.33 ms) and the glue against a stub character, including that re-entry cannot compound |
| `python tools/reload-timing-audit.py` | the wiring — the `getReloadTime` ban, an `initVars` on both classes, `serverStart` reading `self.nockMs`, `NockClipMs` / `NockBlendOutMs` re-derived from the `.glb` and the node files, and that `BowActionEndMs` has not been resurrected; for the crossbow, that the cock's `initVars` calls `applyCrossbowCockMagazine(` exactly once, between `setReloadSpeed(` and `crossbowStepMs(`, and that load and unload never call it (three negative cases) |

**A negative test anchored on a balance number breaks silently when that number changes.** Both
audits' fixture helpers (`_sub`, `_set_lua`) therefore raise on an anchor they cannot find, rather
than replacing nothing and letting the case pass. Three cases hit this during tuning, and the
harness caught them only because it checks that every case provokes a defect.

**None of them can see multiplayer.** They prove the client and the server compute the same number
from the same inputs; they cannot prove the packet arrives. Verify on a real server via
`RadArcheryMPTest`, with a second player watching.

**`RadSlingshot` nocks in 1118 ms** (2026-10-22), the fastest the `SPEED_BAND` allows, and
`bowNockMs` gives it **no quiver bonus**, since marbles never go in a quiver; `bow-reload-audit.py`
skips the quiver corner for it only while that guard exists, and `bow-reload-test.lua` pins it.

Related: [[arrow-nocking]], [[animation-clips]], [[animation-variable-sync]], [[muscle-strain]],
[[archery-skill-aiming]], [[crossbow]].
