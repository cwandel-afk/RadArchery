# Bow nock speed — taking over `ReloadSpeed`

Date: 2026-08-27
Status: approved, not yet implemented

Nocking an arrow currently takes about two thirds of a second and is driven by the **Reloading**
perk — a firearms skill this mod otherwise has nothing to do with. This replaces both: a nock
becomes a 1.5–2.5 second act, keyed to draw weight and the Archery skill.

It is not a new mechanism. The engine already scales the whole action off one anim variable; the
work is taking that variable over, the same way `muscle-strain.md` took over
`addCombatMuscleStrain` rather than fighting it.

## What changes

| | before | after |
|---|---|---|
| Slowest nock (calm, no quiver) | 634 ms | 2500 ms |
| Fastest nock (best case each system) | 171 ms | 1301 ms |
| Driving skill | Reloading | **Archery** |
| Bow tier effect | none | 1.31× across the roster |
| Quiver effect | none | ×1.15 while worn |
| Panic effect | −0.05/level, flat | ×(1 − 0.05/level) |
| SP and MP agree | **no**, at any speed but 1.0 | **yes**, by construction |
| `Bob_RadReload_Bow` | 20 frames, 0.667 s | 61 frames, 2.033 s |
| Sandbox slider | — | none (deliberate) |

## The two defects this fixes

### 1. The wrong skill

`ISReloadWeaponAction.setReloadSpeed` computes `0.8 + Perks.Reloading × 0.10` (`:81`). A
character who has never touched a bow but maxed Reloading nocks arrows at speed 1.8; a maxed
archer who never fired a rifle nocks at 0.8. **The gun-trained character is 2.25× faster.**

This is the same shape of defect `archery-skill-aiming.md` fixed for accuracy, arriving through a
different door. Bows keep `WeaponReloadType = handgun` on the item script so the reload *logic*
stays vanilla (see `RadArcheryNockAction:start`), and that decision quietly carried the Reloading
perk along with it.

### 2. SP and MP disagree, and always have

The engine fires the clip's end event at `clipMs/speed − blendMs` in real time.
`AnimationTrack.tickCurrentTimeInternal` computes
`earlyBlendOutAtTime = endDuration − earlyBlendOutTime × speedDelta` (`:425-431`) — the blend is
scaled by the speed in *track* time, and therefore **constant** in real time.

`serverStart` emulates at `getReloadTime(char, BowActionEndMs)` = `(clipMs − blendMs)/speed`
(`ISReloadWeaponAction.getReloadTime`, `:69-72`). The two agree only at speed 1.0:

| Reloading | `ReloadSpeed` | SP (clip end) | MP (server timer) | gap |
|---|---|---|---|---|
| 0 | 0.80 | 634 ms | 584 ms | +50 ms |
| 5 | 1.30 | 313 ms | 359 ms | −46 ms |
| 10 | 1.80 | **171 ms** | 259 ms | −88 ms |

The gap is `blendMs × (1/speed − 1)`, and it **changes sign** either side of speed 1.0. At
Reloading 10 the nock completes in 171 ms against a clip that plays for 371 ms — the action ends
before the animation is halfway through.

Both defects are live today. Slowing the reload down without fixing the second would widen its
first row proportionally.

## The curve

Two decisions fix everything else:

- **Corners.** 2.50 s at the slowest point (heavy compound, Archery 0), 1.50 s at the fastest
  (crude carved, Archery 10). A 1.67× total span.
- **Direction.** Heavier draw = slower nock, matching `BowStrain`. One physical property — draw
  weight — explains both costs, and the carved bows get a real niche instead of being a stepping
  stone. `BowStrain`'s own header calls the old `RecoilDelay`-driven ladder a **defect** precisely
  because it inverted this; repeating that inversion here would earn the same verdict.

The span is split evenly between the two levers: tier 1.31×, skill 1.27×.

### Target durations, in milliseconds

| tier | Archery 0 | Archery 5 | Archery 10 | A10 + quiver | A0 + panic 4 |
|---|---|---|---|---|---|
| Crude carved | 1900 | 1674 | 1496 | 1301 | 2375 |
| Carved | 2070 | 1824 | 1630 | 1417 | 2588 |
| Fine carved | 2130 | 1877 | 1677 | 1458 | 2663 |
| Compound ×8 | 2290 | 2018 | 1803 | 1568 | 2863 |
| Heavy compound ×8 | 2500 | 2203 | 1969 | 1712 | 3125 |

A maxed archer with a heavy compound (1969 ms) still nocks slower than a novice with a crude bow
(1900 ms). That is intended: the bow you carry is a real commitment, not a strictly-better upgrade.

### Panic is multiplicative here, unlike vanilla

Vanilla subtracts `0.05 × panicLevel` from the speed *flat* (`:82`). Our speed band is narrower
than vanilla's 0.8–1.8, so a flat −0.20 would cost the slowest bow 26% and the fastest 15% — an
asymmetry with no design behind it. Multiplying costs every tier the same 20% at panic 4.

Panic levels run 0–4 (`Moodle.MoodleLevel`, `MinMoodleLevel`…`MaxMoodleLevel`).

### The quiver bonus

×1.15 while a `RadArchery.Quivers` item is worn, reusing `RadArchery.wornQuiver`
(`RadArcheryQuiverStow.lua:78-84`). This fills the slot vanilla's ammo strap occupies — the strap
check keys off `RELOAD_FAST_BULLETS` / `RELOAD_FAST_SHELLS` and a magazine-or-shell test
(`:88-105`) that **no arrow can satisfy**, so for bows it is dead code today.

This supersedes one line of `2026-08-19-leather-quiver-design.md`, which specified "no nock-speed
or bow-stat change" and deferred any modifier to a separate change. This is that change.

## The timing model

The registry stores **target durations in milliseconds**, and `ReloadSpeed` is derived from them.
This inverts the obvious design, and the inversion is the point.

```
speed = NockClipMs / (targetMs + NockBlendOutMs)

client ends at  clipMs/speed − blendMs = (targetMs + blendMs) − blendMs = targetMs   ✓
server emits    targetMs                                                             ✓
```

Exact at every speed, every level, every bow — the blend-out error cancels algebraically rather
than being tolerated. Three consequences:

- **`RadArchery.BowActionEndMs` is deleted.** It pre-subtracted the blend into a single constant,
  which is exactly what hid the error. Two independently derivable facts replace it.
- **`serverStart` must NOT call `getReloadTime`.** The ms figure is already the real duration;
  dividing by `ReloadSpeed` again would halve it. That is the natural thing for a future editor to
  "restore", so it gets an explicit audit check.
- **Milliseconds are what gets reviewed.** "Is a heavy compound 2.5 s?" is answerable by reading
  the table. And if the exported clip comes back a different length, only `NockClipMs` changes —
  every target duration stays exactly as designed.

## Registry

`lua/shared/RadArcheryRegistry.lua`:

```lua
-- Target nock duration in MILLISECONDS at Archery 0, calm, no quiver.
-- Ladder follows BowStrain's spacing: heavier draw = slower nock = more strain.
-- EVERY COLOUR OF A TIER MUST CARRY THE SAME NUMBER. ADD EVERY NEW BOW.
RadArchery.BowNockMs = {
    CrudeCarvedBow           = 1900,
    CarvedBow                = 2070,
    FineCarvedBow            = 2130,
    CompoundBow<colour>      = 2290,   -- x8
    CompoundBowHeavy<colour> = 2500,   -- x8
}

RadArchery.NockClipMs          = 2033  -- Bob_RadReload_Bow length; audited against the .glb
RadArchery.NockBlendOutMs      = 200   -- LoadBow/UnloadBow blend-out; audited against the XML
RadArchery.NockArcheryPerLevel = 0.027
RadArchery.NockPanicPerLevel   = 0.05
RadArchery.NockQuiverBonus     = 1.15
RadArchery.NockFactorFloor     = 0.25  -- floor on the COMPOSITE factor, see below
```

The composite factor is the product of the three modifiers, and it is what the floor clamps:

```
factor = (1 + NockArcheryPerLevel × archery)    -- archery clamped to 0..10
       × (1 − NockPanicPerLevel   × panic)      -- panic   clamped to 0..4
       × (hasQuiver and NockQuiverBonus or 1)

targetMs = BowNockMs[bowType] / max(factor, NockFactorFloor)
```

Two pure functions and one impure adapter — the same split as `RadArchery.strainPerShot`, and for
the same reason: a wrong coefficient here plays identically to a right one, so the numbers must be
assertable offline.

```lua
-- PURE. ms, or nil for an unknown bow. Perk and panic levels are CLAMPED.
RadArchery.bowNockMs(bowType, archery, panic, hasQuiver)

-- PURE. The ReloadSpeed that lands the clip's end event on that millisecond.
RadArchery.bowNockSpeed(ms)

-- Reads the character, writes ReloadSpeed, returns ms (nil for an unknown bow).
RadArchery.setBowNockSpeed(character, gun)
```

`nil` for an unknown bow means the caller falls back to vanilla `setReloadSpeed` — inert rather
than wrong, matching the reasoning behind `strainPerShot` returning 0. The audit catches the
omission; the runtime does not try to.

**The floor clamp is not defensive noise.** A zero composite factor makes `bowNockMs` infinite; a
negative one makes it negative, and `emulateAnimEvent` with a non-positive duration repeats every
server tick — the same failure the current `UnnockReturnMs = 0` check already guards
(`AnimEventEmulator.update`; `LuaManager.java:10173-10178` passes `isOnce = false`). The settings
UI cannot produce one, but another mod writing the table can.

## Wiring

Four edits, no new Lua files.

| file | change |
|---|---|
| `RadArcheryNockAction:initVars` | `setReloadSpeed(char, false)` → `RadArchery.setBowNockSpeed(char, self.gun)`, falling back to vanilla on nil |
| `RadArcheryNockAction:serverStart` | `getReloadTime(char, BowActionEndMs)` → `RadArchery.bowNockMs(...)` |
| `RadArcheryUnnockAction:initVars` | **new override** |
| `RadArcheryUnnockAction:serverStart` | same substitution, both `emulateAnimEvent` calls |

**The un-nock override is the silent one.** `RadArcheryUnnockAction` has no `initVars` today, so it
inherits `ISUnloadBulletsFromFirearm:initVars`, which is exactly `setReloadSpeed(char, false)`
(`:33-35`). Without the override the un-nock keeps vanilla's Reloading-perk speed while the nock
uses the new curve, the two nodes fall out of step, and nothing is logged.

Un-nocking uses the **same** target as nocking. `UnloadBow.xml` already plays the same clip
reversed off the same `ReloadSpeed` variable, so this costs no extra constant.

`RadArchery.UnnockReturnMs = 100` stays. Its guard changes from a comparison against a fixed
constant to a comparison against the **computed minimum** `bowNockMs` over the whole curve
(1301 ms), because the constant it used to be checked against no longer exists.

### Why the ordering already works

`initVars` runs on both sides — from `start()` on the client, from `serverStart()` on the server —
so each host computes from its own copy, and the inputs agree because perk levels and worn items
are synced. `initVars` writes `ReloadSpeed` before `setActionAnim`
(`ISReloadWeaponAction:start`, `:56-57`), and `AnimLayer.startLiveNodeTracks` samples the variable
when the track starts (`:913`). Our own `setAnimVariable("WeaponReloadType", ...)` runs after the
base `start()`, later still — so `LoadBow` cannot be selected before `ReloadSpeed` exists.

`m_SpeedScale` is a **String** (`AnimNode.java:79-80`, default `"1.00"`), and
`AnimNode.getSpeedScale` returns the parsed float only if it parses, otherwise reads the string as
an anim variable (`:200-202`). `<m_SpeedScale>ReloadSpeed</m_SpeedScale>` takes the second branch.

## Multiplayer

**Finding: reload anim variables are not networked, and observers appear to render no reload
animation at all.** Verified in the decompile; needs a jar check.

- `BaseAction.setAnimVariable` is `chr.setVariable(key, val)` with no send (`:236-250`), and
  `PerformingAction` goes through that same method (`:273`).
- `VariableSyncPacket.syncedVariables` starts **empty** (`:24`), and vanilla Lua never calls
  `addVariableToSyncList` outside a debug UI (`ISAnimDebugMonitor.lua:260`).
- `NetTimedActionPacket.processServer` replies only to the originating connection (`:61-86`) — it
  never broadcasts the action to observers.
- `IsoPlayer.checkReloading` (`:3506-3519`), which writes `WeaponReloadType`, is input-driven and
  therefore local-player only.

So `ReloadSpeed` needs no registration, and this change carries no observer-side risk.

**This is provisional.** It is a negative claim drawn from a decompile that `CLAUDE.md` says is
older than the install. Confirm with `javap -c -cp projectzomboid.jar` on `BaseAction` and
`VariableSyncPacket`, and with a **second player watching** in `RadArcheryMPTest`.

If observers *do* play `LoadBow`, they would play it at `ReloadSpeed` 1.0 — 2.03 s against the
archer's 2.5 s — and the node would then be re-enterable, which is the double-play failure
`RadArcheryNockAction:animEvent` exists to stop. The mitigation is one line, adding `ReloadSpeed`
to `RadArchery.SyncedAnimVars`, with the caveat from `animation-variable-sync.md` that registering
a **vanilla** key makes `GameServer.setCustomVariables` (`GameServer.java:2866-2872`) rebroadcast
it for every weapon in the game, not just bows.

**Panic may be muted in MP.** The server computes the duration from its own copy of the character,
and whether `getMoodles()` is populated server-side for a remote player is unverified. Vanilla has
the identical exposure — its `serverStart` also calls `initVars` → `setReloadSpeed` — so this is
parity, not a regression. Measure it in MPTest; if panic does not survive, the options are to drop
it or accept an SP-only flavour, and that is a decision for after the measurement.

## Animation

**`Bob_RadReload_Bow` re-exported at 61 frames / 30 fps = 2.033 s**, replacing today's 20-frame
0.667 s clip.

61 is chosen rather than rounded: it centres the derived speed band geometrically on 1.0, so the
animator authors and previews at the speed the middle of the curve actually plays.

| | `ReloadSpeed` |
|---|---|
| heavy compound, Archery 0 | 0.75 |
| carved, Archery 5 | 1.00 |
| crude carved, Archery 10 + quiver | 1.35 |
| heavy compound, Archery 0, panic 4 | 0.61 |

### A 2 s clip is allowed, and the repo currently says otherwise

`anim-audit.py:141` states *"Every PZ clip is 3200 ticks at 4800 ticks/sec — vanilla and this mod
alike."* That is true of the locomotion set and **false of vanilla's action clips**, measured from
the shipped `.x` files:

| clip | length |
|---|---|
| `Bob_Reload_Shotgun_Load` | 0.700 s |
| `Bob_Reload_Handgun_Load` | 1.500 s |
| `Bob_Reload_Rifle_Load` | 1.733 s |
| `Bob_Reload_DBShotgun_Load` | 2.133 s |
| `Bob_Reload_Shotgun` | 4.000 s |

The 0.6667 s rule is a **blend-space** rule: `AnimLayer` forces every looping track in a layer to
the sync track's time fraction (`:328/:340`), so only a clip sharing a blend space with a
*different* clip can be forced out of phase. `anim-audit.py` already derives that exemption
correctly, and `LoadBow`/`UnloadBow` declare no `m_2DBlends`, so the new length passes as a note
rather than a defect. **The comment must be corrected**, or a future reader will conclude this
change is impossible.

Every vanilla length above is a multiple of 1/30 s; clips are authored at 30 fps.

### Authoring constraints

All pre-existing, and all already recorded in `LoadBow.xml`'s header:

- **Starts and ends on the resting bow-hold pose.** The action-anim entry/exit blend is
  engine-fixed and not governed by `m_BlendTime` / `m_BlendOutTime`, so any snap is a pose
  discontinuity — not something blend fields can fix.
- **Must read correctly reversed**, because `UnloadBow.xml` plays this clip with `m_AnimReverse`.
  Two seconds gives room for a real draw, and the reverse of a real draw is a real un-draw.
- **Zero root travel.** It is an action clip; travel would move the character.
- **`Dummy01` / `Translation_Data` intact** — a second rig in the Blender scene renames them, and
  the archer then renders enormous and crawls in place.
- **Internal action name stays `Bob_RadReload_Bow`.** The engine keys clips by internal name, and
  a name that does not resolve **hangs the player**: `AnimationPlayer.play()` returns null
  (`:427`), no track means `LiveAnimNode` fires no callbacks (`:519`), so `loadFinished` never
  arrives and the action waits forever.
- **`playReloadSound` at `m_TimePc 0.3` needs re-placing** — it lands at 200 ms today and 610 ms on
  the new clip. Move it to wherever the arrow seats. The `m_Time = Start` cues need no change.
- **`m_BlendTime = 0.20` stays, and is load-bearing for TIMING** even though `LoadBow.xml`'s note
  correctly says it does nothing visually on the action-anim path. It feeds
  `AnimNode.getBlendOutTime` (`:256-261`) → `LiveAnimNode.addMainTrack` (`:351-359`) →
  `track.earlyBlendOutTime`. Deleting it moves the End event to the last frame and shifts every
  duration by 200 ms.

## Audits and tests

### `tools/reload-timing-audit.py` — rewritten

Its central check inverts: the old one required the constant, the new one must **forbid** the
division.

- Derive clip ms from the `.glb` and blend-out ms from both node XMLs (reusing the existing
  `node_fields` fallback: `m_BlendOutTime` wins, else `m_BlendTime`, zeroed unless non-looped and
  `m_EarlyTransitionOut`); assert both registry constants match within 5 ms and both nodes still
  end together.
- Assert both `serverStart`s pass a `bowNockMs` result and **do not** call `getReloadTime`.
- Assert `RadArcheryUnnockAction:initVars` exists and calls `setBowNockSpeed`.
- `UnnockReturnMs` < the **computed** minimum `bowNockMs` across the curve.
- Both `clearVariable` checks unchanged — they stop the node replaying and are unrelated to this.
- New negative tests per new check; retire the ones that referenced `BowActionEndMs`.

### `tools/bow-reload-audit.py` — new

Modelled on `bow-strain-audit.py`:

- All 19 bows present in `BowNockMs`; colour tiers carry identical values.
- **The ladder is monotonic against `BowStrain`.** That invariant is what stops the two tables
  drifting apart, and it is the whole justification for the direction chosen above.
- Derived `ReloadSpeed` at every corner of the curve stays inside **[0.5, 1.6]**. Outside that band
  the clip reads as slow motion or fast-forward — a retune that looks fine in the table and wrong
  in game.
- Neither action class calls `ISReloadWeaponAction.setReloadSpeed` on the bow path.
- The floor clamp exists.

### `tools/bow-reload-test.lua` — new

Modelled on `bow-strain-test.lua`:

- Corners land exactly: heavy compound at Archery 0 = 2500 ms, crude carved at Archery 10 = 1496 ms.
- Monotonic in tier and in level; panic and quiver multipliers.
- Clamping: Archery outside 0–10, panic outside 0–4, and the factor floor.
- **The round trip.** `bowNockSpeed(bowNockMs(x))` pushed back through the engine's own
  `clipMs/speed − blendMs` must return `bowNockMs(x)`. That single assertion is the SP/MP
  agreement, and it is the reason the model was inverted.
- An unknown bow returns nil.

## Rollout

The pure curve and its test come first, so the numbers are proven offline before any wiring — the
discipline `strainPerShot` was built with.

**The clip is the long pole and does not block the code.** With `NockClipMs` still pointing at the
0.667 s clip, everything computes correctly; it just plays at speed 0.25 and looks like slow
motion. That is a legitimate intermediate dev state, and the new band check will correctly fail
until the clip lands — a real signal, not a nuisance.

1. `python tools/parity-audit.py` **before starting**, not just after.
2. Registry table and the three functions; `bow-reload-test.lua` green.
3. `bow-reload-audit.py`; wire the four action-class edits.
4. Rewrite `reload-timing-audit.py`; whole suite green except the band check.
5. Re-export the clip; band check green; re-place `playReloadSound`.
6. Port to `RadArcheryMPTest`; real server, **second player watching**.
7. `javap` confirmation of the observer finding.
8. Docs, then port back.

### Verification only a server can do

- SP and MP durations now agree — stopwatch a nock at Archery 0 in each.
- Whether a watcher sees any nock animation at all.
- Whether panic reaches the server's copy of the character.

### Documentation

- New `.claude/rules/reload-speed.md`: the `ReloadSpeed` indirection, the blend-out algebra, why
  `m_BlendTime` is load-bearing for timing but inert visually, the `getReloadTime` double-divide,
  and the observer finding. Cross-linked from `arrow-nocking.md` and `animation-clips.md`.
- `CLAUDE.md`: two audit rows, one rule row.
- `anim-audit.py:141` comment corrected.
- No sandbox option, so no translation keys and no `sandbox-options.txt` change.

## Out of scope

- **A sandbox slider.** Considered and declined: one fewer default to keep in sync between the
  registry and `sandbox-options.txt`, and one fewer clamp path.
- **A separate un-nock speed.** Same target as the nock.
- **Nock speed feeding back into bow performance.** No accuracy or damage coupling, matching the
  same explicit exclusion in `muscle-strain.md`.
- **The vehicle-driver penalty.** Vanilla's ×0.8 while driving is dropped for bows. Whether a
  two-handed bow should be nockable at the wheel at all is a separate question.
- **The silent reload sounds.** No bow script declares an `InsertAmmoSound` family, so the
  `playReloadSound` cues currently play nothing. Worth fixing; not here.
