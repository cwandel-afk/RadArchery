# Movement Animation Fixes

_Date: 2026-08-24 · Branch: `main` · Status: spec, pre-implementation_

Bow movement is faster than vanilla. Not a stat, not a Lua bug, not a speed field — the bow
locomotion nodes were built by pointing **every corner of every blend space at one full-speed
clip**, and in Project Zomboid the clip's root motion *is* the character's ground speed.

Ordinary running is the only gait that is correct. Sprint, all four sneak/crouch gaits, walking at
low speed and two of the six limps are all wrong.

This document is the authoring spec (clips to make, with target root-travel numbers) plus the
wiring contract (which node slots each clip fills). Clips first; the XML is mechanical once they
exist.

---

## 1. Why the clip is the speed

PZ does not pick a movement speed in code and then play a matching animation. It reads how far the
clip's root bone slid this frame and physically moves the character that far:

- `AnimationTrack.appendDeferredValues` (`:290-317`) diffs the **`Translation_Data`** bone between
  the previous and current animation time. That bone name and its `Y` axis are the engine defaults
  (`AnimNode.java:57-60`); `Bip01` is *not* what gets sampled for movement.
- `AnimationPlayer.calculateDeferredMovementAccumInternal` (`:1084-1116`) sums that diff across the
  active blend tracks, weighted, then scales by `AdvancedAnimator.motionScale` (a global `0.76F`,
  `AdvancedAnimator.java:46`).
- `IsoGameCharacter.doDeferredMovement` (`:1592-1686`) hands the result to `moveUnmodded`
  (`:1678`).

So a locomotion node is a small grid of clips the engine mixes between, and **the mix is the
speed**. The axes are declared on the node: `m_Scalar` = `WalkInjury` (X), `m_Scalar2` =
`WalkSpeed` (Y).

`WalkSpeed` is not a constant. `IsoGameCharacter.calculateWalkSpeed` (`:10509-10596`) derives it
from base speed, then `runSpeed -= 0.15F` (`:10541`), adds `Sprinting/20`, subtracts foot injury,
clamps to `1.0` (`:10565`), and multiplies by encumbrance, tree-slow and thermoregulation. In
ordinary play it sits around **0.85 while sprinting** and drops from there.

**Vanilla parks a slower clip on the low-`WalkSpeed` and injured corners.** As the player slows,
the blend moves toward a clip that covers less ground, and the character actually slows down. The
mod put the same full-speed bow clip on every corner, so there is nothing to blend down into.

> **Trap for later.** The per-slot `<m_SpeedScale>0.80</m_SpeedScale>` inside `<m_2DBlends>` is
> **ignored** by the engine. `AnimLayer.startLiveNodeTracks` (`:911-950`) reads the *node's*
> `m_SpeedScale` once (`:913`) and passes that same value to every blend track it starts. Do not
> try to fix speed by editing blend-slot speed scales; it does nothing.

> **Also ignored as a lever:** every `m_SpeedScale` in this mod is already byte-identical to
> vanilla (walk/run `1.04`, sprint `0.96`, sneak-run `0.92`, all blend slots `0.80`), and every
> clip on both sides is exactly **0.6667s**. Neither is the cause and neither should be changed.

_Engine line numbers are from the decompile at
`~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid`, which is older than the install. Nothing
here was re-checked against the jar with `javap`; the behaviour was confirmed by measurement
instead (section 2)._

---

## 2. Measured evidence

Per-cycle root travel of the `Translation_Data` bone. Vanilla `.X` clips are in metres; the mod's
`.glb` clips are in centimetres — a consistent ~100x convention every existing bow clip follows
(all within 0.3%). Vanilla figures below are shown in metres, mod figures divided by 100 so they
compare directly.

| Node (file) | Fast corner | Slow / injured corners | Worst case |
|---|---|---|---|
| **Sprint** `sprint/sprint_bow.xml` | ok — 2.757 vs 2.756 | 4 corners at **2.757**, vanilla **2.094** | **+32%** |
| **Sneak-run** `run/sneakRunRifle_bow.xml` | ok — 1.737 vs 1.732 | 5 at **1.737** vs **1.339**; 2 at **0.787** vs **0.591** | **+33%** |
| **Crouch-run** `run/sneakRunLowRifle_bow.xml` | ok — 1.494 vs 1.496 | 5 at **1.494** vs **1.063**; 2 at **0.592** vs **0.472** | **+41%** |
| **Sneak-walk** `movement/sneakWalkRifle_bow.xml` | ok — 0.787 vs 0.787 | 5 at **0.787** vs **0.591** | **+33%** |
| **Crouch-walk** `movement/sneakWalkLowRifle_bow.xml` | **short** — 0.592 vs 0.669 | 5 at **0.592** vs **0.472** | **+25%** |
| **Walk** `movement/walk_bow.xml` | ok — 0.948 vs 0.945 | 1 at **0.948** vs **0.591** | **+60%** |
| **Run** `run/run_bow.xml` | ok — 2.090 vs 2.094 | ok — 0.948 vs 0.945 | **clean** |

Blend-space geometry is not the problem: `m_XPos`/`m_YPos` and all `m_2DBlendTri` entries match
vanilla exactly in every node checked. Only the clip assigned to each corner differs.

**Sprint worked example.** Vanilla's sprint node has the sprint clip at Y=1 and the *run* clip at
Y=0.5 and Y=0. At `WalkSpeed` 0.85 that blends to about 2.558; the mod delivers 2.757 (**+8%**). At
`WalkSpeed` at or below 0.5, vanilla is fully on the run clip at 2.094 against the mod's 2.757
(**+32%**).

---

## 3. The two broken limps — different problems, different fixes

No limp clip is missing from the roster. Four of six are correct. Two are wrong, and not in the
same way.

### `Bob_RadWalkLightLimpL_Bow.glb` — wrong animation entirely

The file is a **byte-for-byte duplicate of `Bob_RadRunLightLimpL_Bow.glb`**: all 2622 channels
identical, same root track, 118.13 units of travel. The run limp was exported under the walk name.
So there is a file at that name but no walk-light-limp-left animation in the mod — a character
walking with a hurt left leg plays a *running* limp and moves at 1.5x vanilla.

**Needs authoring.** Nothing to salvage.

### `Bob_RadWalkLightLimpR_Bow.glb` — right animation, wrong root motion

This one is a genuine, distinct gait. Comparing its 42 moving curves (the 21-key ones; the 2-key
static curves are identical across all clips and tell you nothing) against every other clip in the
mod gives only 11–12 matches each — the same low overlap any two unrelated clips show. It is not a
copy of anything.

Its root track advances **39.41** where a walk light limp should advance **78.74**. Exactly half.
The pose is a walk limp; the character glides at half speed with the feet skating.

**Root-motion fix, not a re-animation** — unless the leg cycle was timed against that short root,
in which case re-authoring so the feet plant at the correct distance is cleaner. Worth opening in
Blender to decide which.

### Current visible symptom

Limping on the **left** leg gives 1.5x vanilla speed. Limping on the **right** gives 0.5x. A hurt
left leg currently makes the character *faster* than a healthy one at low `WalkSpeed`.

### The four that are fine

`Bob_RadWalkHeavyLimpL_Bow`, `Bob_RadWalkHeavyLimpR_Bow` (39.41 against a 39.48 target) and
`Bob_RadRunLightLimpL_Bow`, `Bob_RadRunLightLimpR_Bow` (118.13 against 118.44). Within 0.2%. Leave
them alone.

---

## 4. Clips to author

**Root travel target = the vanilla clip's distance x 100.** Every existing bow clip in the mod sits
within 0.3% of that factor, so it is the established convention. Match the axis and sign your
existing clips use (`Translation_Data` translating on **+Z**).

### 4.1 Five new slow-gait clips

| New clip | Mirror this vanilla clip | Root travel | Fills |
|---|---|---|---|
| `Bob_RadWalkSlow_Bow` | `Bob_WalkSlow_Rifle` | **59.06** | `movement/walk_bow.xml` slot 6 |
| `Bob_RadRunSneakSlow_Bow` | `Bob_RunSneak_Shotgun_Slow` | **133.86** | `run/sneakRunRifle_bow.xml` slots 1, 3, 4, 5, 6 |
| `Bob_RadWalkSneakSlow_Bow` | `Bob_WalkSneak_Shotgun_Slow` | **59.06** | `movement/sneakWalkRifle_bow.xml` slots 1, 3, 4, 5, 6 **and** `run/sneakRunRifle_bow.xml` slots 7, 8 |
| `Bob_RadRunLowSneakSlow_Bow` | `Bob_RunLowSneak_Slow_Rifle` | **106.30** | `run/sneakRunLowRifle_bow.xml` slots 1, 3, 4, 5, 6 |
| `Bob_RadWalkLowSneakSlow_Bow` | `Bob_WalkLowSneak_Slow_Shotgun` | **47.24** | `movement/sneakWalkLowRifle_bow.xml` slots 1, 3, 4, 5, 6 **and** `run/sneakRunLowRifle_bow.xml` slots 7, 8 |

### 4.2 One clip to re-author

| Clip | Mirror | Root travel | Currently | Fills |
|---|---|---|---|---|
| `Bob_RadWalkLightLimpL_Bow` | `Bob_WalkLightLimpL_Rifle` | **78.74** | 118.13 — is the run limp | `movement/walk_bow.xml` slot 2, `run/run_bow.xml` slot 3 |

### 4.3 Two root-motion corrections

| Clip | Current | Target | Why |
|---|---|---|---|
| `Bob_RadWalkLightLimpR_Bow` | 39.41 | **78.74** | half distance, feet skate |
| `Bob_RadWalkLowSneak_Bow` | 59.19 | **66.93** | fast crouch-walk is 12% short of vanilla |

### 4.4 No clip needed for sprint

The single biggest offender needs **zero** animation work. Vanilla's sprint node puts `Bob_Run` on
its four low-speed corners — not a slow sprint clip. `sprint/sprint_bow.xml` slots 2, 3, 4, 5 just
repoint to `Bob_RadRun_Bow`, which already ships at the correct distance (208.97 raw, 2.090
converted).

---

## 5. Authoring rules

- **Length: exactly 0.6667s.** Every PZ clip is 3200 ticks at 4800 ticks/sec — vanilla and this mod
  alike, all 30 existing clips included. 16 frames at 24 fps or 20 at 30 fps. Never vary it; the 2D
  blends depend on the uniformity.
- **Root motion on `Translation_Data`**, 21 keys, linear — matching both vanilla and the mod's
  existing clips. This is the bone the engine samples for movement.
- **Loop cleanly** — last frame flows back into frame 0.
- **Do not build these by retiming the fast clip.** Vanilla's `_Slow` clips are genuinely separate
  animations: comparing them bone by bone against their fast counterparts, only 7–23 of 35–45
  bones' rotation curves match. The reason is foot contact — the leg cycle has to plant at the
  distance the root actually travels, or the feet skate at exactly the moments the player is most
  likely to notice (hurt, encumbered, exhausted).
- **Foot contacts** at roughly 20% and 65% of the cycle for walk and run so the `Footstep` events in
  the node line up.
- **Action name = `.glb` filename = the exact name in the tables above.**
- Export via the batch script (`PY-BobBatchExportGLB`) so CTRL to DEF is baked; a plain glTF export
  leaves the DEF bones still and nothing moves.
- Drop in `42/media/anims_X/Bob/`.

See `Documentation/guides/09-custom-animations.md` and the older
`planning/2026-07-10-bow-movement-clips-todo.md` for the original rig and export workflow. Note
that document predates the current naming — its `Bob_Bow*` / `RadGunModRangedType` names are
historical.

---

## 6. Wiring contract

Once the clips are in `42/media/anims_X/Bob/`, the XML is mechanical. Slot numbers are in file
order; `X` is `WalkInjury`, `Y` is `WalkSpeed`.

### `sprint/sprint_bow.xml` — do this one first, needs no new clips

| Slot | X, Y | Currently | Change to |
|---|---|---|---|
| 2 | 0.00, 0.50 | `Bob_RadSprint_Bow` | `Bob_RadRun_Bow` |
| 3 | 0.00, 0.00 | `Bob_RadSprint_Bow` | `Bob_RadRun_Bow` |
| 4 | -0.50, 0.50 | `Bob_RadSprint_Bow` | `Bob_RadRun_Bow` |
| 5 | 0.50, 0.50 | `Bob_RadSprint_Bow` | `Bob_RadRun_Bow` |

Slot 1 (0.00, 1.00) stays `Bob_RadSprint_Bow`.

Side benefit: with all five slots currently equal to `m_AnimName`, `AnimLayer.startLiveNodeTracks`
takes the `equalsIgnoreCase(animName, node.animName)` branch (`:943`) five times and starts five
duplicate **primary** tracks instead of one primary plus four blend tracks. That does not multiply
movement — `calculateDeferredMovementAccumInternal` clamps accumulated weight to 1.0
(`AnimationPlayer.java:1087-1099`) — but it is wasted work, and this change removes it.

### `movement/walk_bow.xml`

| Slot | X, Y | Currently | Change to |
|---|---|---|---|
| 2 | -0.50, 1.00 | `Bob_RadWalkLightLimpL_Bow` | same name, re-authored clip (4.2) |
| 6 | 0.00, 0.00 | `Bob_RadWalk_Bow` | `Bob_RadWalkSlow_Bow` |

Slot 1 keeps `Bob_RadWalkLightLimpR_Bow` (root corrected in place, 4.3).

### `run/run_bow.xml`

No slot changes. Slot 3 picks up the re-authored `Bob_RadWalkLightLimpL_Bow` and slot 2 the
corrected `Bob_RadWalkLightLimpR_Bow` by name.

### `run/sneakRunRifle_bow.xml`

| Slots | X, Y | Currently | Change to |
|---|---|---|---|
| 1, 3, 4, 5, 6 | Y=0, plus (±0.50, 1.00) | `Bob_RadRunSneak_Bow` | `Bob_RadRunSneakSlow_Bow` |
| 7, 8 | ±1.00, 0.00 | `Bob_RadWalkSneak` | `Bob_RadWalkSneakSlow_Bow` |

Slot 2 (0.00, 1.00) stays `Bob_RadRunSneak_Bow`.

### `movement/sneakWalkRifle_bow.xml`

| Slots | Currently | Change to |
|---|---|---|
| 1, 3, 4, 5, 6 | `Bob_RadWalkSneak` | `Bob_RadWalkSneakSlow_Bow` |

Slot 2 (0.00, 1.00) stays `Bob_RadWalkSneak`.

### `run/sneakRunLowRifle_bow.xml`

| Slots | Currently | Change to |
|---|---|---|
| 1, 3, 4, 5, 6 | `Bob_RadRunLowSneak_Bow` | `Bob_RadRunLowSneakSlow_Bow` |
| 7, 8 | `Bob_RadWalkLowSneak_Bow` | `Bob_RadWalkLowSneakSlow_Bow` |

Slot 2 (0.00, 1.00) stays `Bob_RadRunLowSneak_Bow`.

### `movement/sneakWalkLowRifle_bow.xml`

| Slots | Currently | Change to |
|---|---|---|
| 1, 3, 4, 5, 6 | `Bob_RadWalkLowSneak_Bow` | `Bob_RadWalkLowSneakSlow_Bow` |

Slot 2 (0.00, 1.00) stays `Bob_RadWalkLowSneak_Bow` (with its root corrected per 4.3).

---

## 7. Verification

Anim XML parses at **startup only** — `/reloadlua` does not touch it. Every test is a full restart.

**Offline, before launching.** `tools/anim-audit.py` currently checks clip names, presence and
non-zero duration. It should be extended to own this class of bug, because it is otherwise silent —
the character animates correctly and simply travels at the wrong speed:

1. Every clip's `Translation_Data` travel is within tolerance of its vanilla reference x 100.
2. No two clips in `anims_X/Bob/` are byte-identical (this is what would have caught
   `Bob_RadWalkLightLimpL_Bow`). Allow the known-intentional strafe pairs.
3. For every blend node, no corner carries more root travel than the corner vanilla puts there —
   i.e. the speed axis has not been flattened.
4. Every clip is 0.6667s.

**In game.** Sprint encumbered and injured and compare against the same character holding a rifle;
the two should now cover ground identically. Walk with a light limp on each leg in turn — the two
should be symmetric, which is the tell that both limp clips are fixed.

**Multiplayer.** Root motion is computed independently on every client that renders a character, so
a watcher sees whatever *their* copy of the anim variables selects. Per the MPTest-then-port
workflow, verify in `RadArcheryMPTest` with a second player watching before porting, and run
`python tools/parity-audit.py` before starting, not just after.

---

## 8. Loose ends noticed while measuring

- **`Bob_RadWalkSneak.glb` is the one locomotion clip missing the `_Bow` suffix** the other 29 use.
  Cosmetic, but renaming means touching the node files too, so it is a deliberate call either way.
- **`Bob_RadStrafeAimRifle_Left_Bow` and `Bob_RadStrafe_Left_Bow` are byte-identical**, as are the
  Right pair. Both have zero root travel, so this has no movement consequence and is presumably
  intentional — but any duplicate-file check added to the audit needs to allow them explicitly.
