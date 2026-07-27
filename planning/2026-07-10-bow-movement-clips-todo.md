# Bow Movement Clips — Authoring TODO

_Date: 2026-07-10 · Branch: `bows-and-arrows`_

Asset list for the bow-specific movement animations you're authoring: the **non-aiming** gaits
(walk/run/sprint holding the bow) and the **aim-walk (strafe)** directional set. You author the
clips; I repoint / wire the anim nodes to them.

**Golden rule for every clip below:** it must carry **root motion** matching its vanilla reference
(open the reference clip's `Bip01` root translation as your guide). A clip without root motion
plays on the spot and the character can't move — that's what made `Bob_BowMoving` fail.

---

## 1. Non-aiming movement (walk / run / sprint) — 3 clips

These replace the vanilla DEFAULT clips the bow currently borrows (`walk_bow` / `run_bow` /
`sprint_bow` are pointed at `Bob_Walk` / `Bob_Run` / `Bob_Sprint`). Non-aiming movement is
**forward-only** (the character turns to face travel), so one forward clip per gait, upper body
carrying the bow at the side / low ready.

| Gait | Match vanilla clip's root motion | Clip name to create |
|---|---|---|
| Walk, bow held | `Bob_Walk` | `Bob_BowWalk` |
| Run, bow held | `Bob_Run` | `Bob_BowRun` |
| Sprint, bow held | `Bob_Sprint` | `Bob_BowSprint` |

Note: your existing `Bob_BowMoving` was the walk attempt but is **in-place** (no root motion).
Either re-export it with root motion as `Bob_BowWalk`, or keep that name and I'll point `walk_bow`
at `Bob_BowMoving` — your call, just tell me the final names.

---

## 2. Aim-walk / strafe (hold the drawn bow while moving)

> **ARCHITECTURE — aiming is TWO stacked layers (learned 2026-07-15).** PZ does not put the aim
> pose in the movement clip. While aiming, the engine plays a **base locomotion node** (drives
> legs / head / root) **and layers a masked upper-body "aim" overlay on top** (drives arms + torso
> to point the weapon). The two live in different folders and BOTH need a bow variant:
>
> | Layer | Folder | Drives | Bow node | Gated on |
> |---|---|---|---|---|
> | Base locomotion | `strafe/` | legs, head, root | **none — vanilla `strafeRifle`** | (vanilla) |
> | Aim overlay (masked to upper body) | `aim-strafe/` | **arms + torso** | `aim_bow.xml` → `Bob_BowStrafe` | `Weapon==firearm` + `RadGunModRangedType==bow`, prio 10 |
>
> Stationary aim is its own third node (`aim/aim_bow.xml` → `Bob_BowDraw`). Node names are reused
> across `aim/` and `aim-strafe/` exactly as vanilla reuses `aim_rifle` in both. **Symptom if the
> `aim-strafe` overlay is missing:** legs + head play the vanilla clip but the ARMS show the rifle
> hold (vanilla `aim-strafe/aim_rifle.xml` wins the overlay slot by default). That is NOT a broken export.
>
> **Current decision (2026-07-15):** strafing uses **pure vanilla movement** (no custom `strafe/`
> base node) + the `aim-strafe/aim_bow.xml` overlay for the drawn-bow arms. The overlay uses
> `Bob_BowStrafe` — a strafe-tuned pose distinct from the stationary `Bob_BowDraw`. An earlier
> custom base node (`strafe/strafe_bow.xml`) was **deleted** as redundant once every base slot was
> vanilla; recreate it only if per-direction bow LEG clips are ever wanted. `Bob_WalkAimBow.glb` is
> currently UNUSED. So the per-direction clips below are **optional polish**, not required for a
> correct-looking aim-walk.

The aim-walk base state (`strafe/strafeRifle.xml`) is a 2D blend (`DeltaX` × `DeltaY`) of
**directional** clips, each carrying its own root motion — that's why you can move while aiming. If
you want bow-specific LEGS per direction (vs. borrowing vanilla), each direction needs its own clip;
the upper body is irrelevant here since the overlay owns the arms.

### Core set (4) — REQUIRED

| Move direction | Match vanilla clip's root motion | Blend (DeltaX, DeltaY) | Clip name |
|---|---|---|---|
| Walk forward, aiming | `Bob_WalkAimRifle` | (0, 1) | `Bob_WalkAimBow` |
| Walk backward, aiming | `Bob_WalkBwdAimRifle` | (0, -1) | `Bob_WalkBwdAimBow` |
| Strafe right, aiming | `Bob_StrafeAimRifle_Right` | (1, 0) | `Bob_StrafeAimBow_Right` |
| Strafe left, aiming | `Bob_StrafeAimRifle_Left` | (-1, 0) | `Bob_StrafeAimBow_Left` |

**Center / stationary aim (0,0): reuse existing `Bob_HoldDraw` — no new clip.**

### Optional diagonals (4) — smoother 8-way

Skip and I map the diagonal blend slots to the nearest cardinal (fine, slightly less crisp).

| Direction | Match vanilla clip | Blend (DeltaX, DeltaY) | Clip name |
|---|---|---|---|
| Forward-right | `Bob_WalkAimShotgun_DiagR` | (0.55, 0.55) | `Bob_WalkAimBow_DiagR` |
| Forward-left | `Bob_WalkAimShotgun_DiagL` | (-0.55, 0.55) | `Bob_WalkAimBow_DiagL` |
| Back-right | `Bob_WalkBwdAimShotgun_DiagR` | (0.55, -0.55) | `Bob_WalkBwdAimBow_DiagR` |
| Back-left | `Bob_WalkBwdAimShotgun_DiagL` | (-0.55, -0.55) | `Bob_WalkBwdAimBow_DiagL` |

### Optional transition clips (polish — leave vanilla for now)

Brief blends between states: `Bob_WalkAimRifleToWalk` (lower from aim-walk), `Bob_WalkToWalkAimRifle`
(raise into aim while moving), `Bob_SprintToAimRifle` (sprint -> aim).

---

## 3. Crouch / sneak movement (bow held while crouched AND moving)

> **ARCHITECTURE — crouch has NO free overlay layer (learned 2026-07-16).** We tried the strafe
> trick (play `Bob_BowStrafe` masked to the upper body over the vanilla crouch legs) and it only
> half-works. Why: the `aim-strafe`/`aim-sneak` overlays are built-in engine **layers** that truly
> *composite*. A custom `_bow` node is a **regular priority node** — it does not composite, it
> **replaces** the vanilla crouch node, and every bone it does NOT mask simply **freezes** at its
> last pose. Consequences:
> - **Crouch IDLE (stationary): works** and is DONE — `idle/sneakidleRifle_bow.xml` plays
>   `Bob_BowStrafe` masked to `Bip01_Spine1`+descendants + `Prop1`/`Prop2`. The frozen legs are
>   invisible because you're standing still, so the crouch stance reads correctly.
> - **Crouch MOVING (walk/run): CANNOT be done as an overlay.** The frozen legs never animate and
>   `Bob_BowStrafe` carries no root motion, so the character locks in place. The `sneakWalkRifle_bow`
>   test froze movement and was reverted. So crouch-move needs **full-body clips** with real root
>   motion — exactly like section 1, no masking.
>
> So: crouch-idle bow arms are free (done); crouch-move bow arms require the clips below.

Author these as **full-body** clips (bow arms baked in + root motion), matching the vanilla crouch
reference's root motion. I wire each as a plain full-body node gated `Weapon==firearm` +
`RadGunModRangedType==bow`, priority 10 — **no** `m_SubStateBoneWeights` mask (movement must work).

| Crouch gait | Match vanilla clip's root motion | Clip name to create |
|---|---|---|
| Crouch walk | `Bob_WalkSneak_Shotgun` | `Bob_WalkSneak_Bow` |
| Crouch run | `Bob_RunSneak_Shotgun` | `Bob_RunSneak_Bow` |
| Crouch walk, deep / wall (Low) | `Bob_WalkLowSneak_Shotgun` | `Bob_WalkLowSneak_Bow` |
| Crouch run, deep / wall (Low) | `Bob_RunLowSneak_Shotgun` | `Bob_RunLowSneak_Bow` |

**On "crouch sprinting":** there is no crouch-sprint state in PZ — sprinting stands the character up
into the normal standing sprint, which is already covered by `Bob_BowSprint` (section 1). So the
fastest crouch gait is the crouch **run** above; no separate crouch-sprint clip is needed. The
`Low` variants are only used when crouched tight against a wall; skip them if you don't care about
that case and I'll leave those two states on vanilla rifle arms.

---

## Clip length / timing

Every vanilla locomotion AND aim-walk clip is normalised to the **same length** (4800 ticks/sec ×
3200 ticks = **0.667 s**, one full L+R stride cycle). That uniformity is what keeps the 2D blends in
sync, so match it on every MOVING clip below:

- **Length: 0.667 s** = 16 frames @ 24 fps (the rig guide's rate) or 20 @ 30 fps. Set scene fps +
  frame range to land on 0.667 s.
- **Loop cleanly** — last frame flows back into frame 0.
- **Root-motion distance per cycle** matches the vanilla reference (walk short, run longer, sprint
  longest); the engine speed-scales to actual movement, but matching reads natural.
- **Foot contacts** ~20% and ~65% of the cycle for walk/run (15%/60% for sprint) so footstep events
  line up.
- Held-pose clips are exempt: `Bob_HoldDraw` (aim hold) and `Bob_BowIdle` (idle) are sampled as
  poses, so their length barely matters.

## Authoring rules (per Documentation/guides/09-custom-animations.md)

- **Root motion mandatory**, matching the reference clip's direction/speed (see golden rule above).
- **Action name = `.glb` filename = the exact name in the table** (all three identical; #1 gotcha).
- Export via the **batch script** (`PY-BobBatchExportGLB`) so CTRL->DEF is baked; a plain glTF
  export leaves DEF bones still and nothing moves.
- Drop in `42/media/anims_X/Bob/`.

## Handoff / wiring contract

Tell me which clips are in `42/media/anims_X/Bob/` and I do the wiring (anim XML loads at startup ->
full restart to test):
- **Non-aiming:** repoint `movement/walk_bow.xml`, `run/run_bow.xml`, `sprint/sprint_bow.xml` from
  the default `Bob_Walk`/`Run`/`Sprint` to `Bob_BowWalk`/`Run`/`Sprint`. One-line-per-node change.
- **Strafe:** build `strafe/strafe_bow.xml` — self-contained mirror of `strafeRifle` (2D blend on
  `DeltaX`/`DeltaY`, gated `Weapon==firearm` + `RadGunModRangedType==bow`, priority 10, transitions
  verbatim) with the 9 blend slots pointed at the clips (center -> `Bob_HoldDraw`; diagonals ->
  cardinals if not authored).

Partial deliveries are fine — e.g. drop the 3 non-aiming clips first and I'll wire those while you
finish the strafe set.

## Bow animation system — state so far (context)

Done and committed (self-contained nodes gated on `RadGunModRangedType==bow`, set by
`lua/client/RadGunModBowAnim.lua`):
- **Idle** (`idle/idle_bow.xml`) -> `Bob_BowIdle`.
- **Aim (stationary)** (`aim/aim_bow.xml`) -> `Bob_HoldDraw`; raise = 1.0s blend-in; lower =
  `Bob_HoldDraw` reversed (`m_AnimReverse`).
- **Walk / run / sprint** (`movement/walk_bow.xml`, `run/run_bow.xml`, `sprint/sprint_bow.xml`) ->
  vanilla DEFAULT `Bob_Walk`/`Run`/`Sprint` for now; **to be repointed to the section-1 clips**.
- **Fire** = vanilla rifle release.
- **Aim (stationary)** upper body already correct via `aim/aim_bow.xml` (`Bob_BowDraw`).
- **Aim-walk (strafe)** = DONE (2026-07-15): pure vanilla `strafeRifle` movement + overlay
  `aim-strafe/aim_bow.xml` (arms/torso = `Bob_BowStrafe`). No custom base strafe node. See the
  ARCHITECTURE box in section 2. `Bob_WalkAimBow.glb` authored but unused (overlay approach chosen).
- **Crouch IDLE** = DONE (2026-07-16): `idle/sneakidleRifle_bow.xml` overlay (arms = `Bob_BowStrafe`,
  masked to upper body over vanilla crouch legs). Watch for frozen-mid-stride legs when stopping.
- **Crouch MOVING (walk/run)** = PENDING section-3 clips. Overlay can't do it (freezes legs); needs
  full-body `Bob_WalkSneak_Bow` / `Bob_RunSneak_Bow` (+ Low variants). Until authored, crouch-moving
  shows vanilla rifle arms.
