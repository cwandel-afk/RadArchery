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
`ISReloadWeaponAction.setReloadSpeed` writes it from `0.8 + Perks.Reloading * 0.10` (`:75-114`).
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

## Audits

| Audit | Owns |
|---|---|
| `python tools/bow-reload-audit.py` | the table — roster, colour tiers, agreement with the `BowStrain` ladder, constants, and that the derived speed stays inside `SPEED_BAND` |
| `luajit tools/bow-reload-test.lua` | the curve's arithmetic, the two corners, and **the round trip** — that `clipMs/speed - blendMs` returns the target it started from |
| `python tools/reload-timing-audit.py` | the wiring — the `getReloadTime` ban, an `initVars` on both classes, `serverStart` reading `self.nockMs`, `NockClipMs` / `NockBlendOutMs` re-derived from the `.glb` and the node files, and that `BowActionEndMs` has not been resurrected |

**A negative test anchored on a balance number breaks silently when that number changes.** Both
audits' fixture helpers (`_sub`, `_set_lua`) therefore raise on an anchor they cannot find, rather
than replacing nothing and letting the case pass. Three cases hit this during tuning, and the
harness caught them only because it checks that every case provokes a defect.

**None of them can see multiplayer.** They prove the client and the server compute the same number
from the same inputs; they cannot prove the packet arrives. Verify on a real server via
`RadArcheryMPTest`, with a second player watching.

Related: [[arrow-nocking]], [[animation-clips]], [[animation-variable-sync]], [[muscle-strain]],
[[archery-skill-aiming]].
