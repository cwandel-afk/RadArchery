# Bow Draw Pose on Aim — Design Spec

_Date: 2026-07-10 · Branch: `bows-and-arrows` · Status: approved, pre-implementation_
_Supersedes the fire-animation behavior in `2026-07-10-bow-fire-animation-design.md` (the custom clip moves from the fire state to the aim state; the fire node is removed)._

## Goal

Play the custom clip `Bob_Draw_Arrow` when a bow **raises into aim** (the draw), and **hold the
drawn pose** for as long as the player keeps aiming. Firing (release) reverts to the **vanilla**
rifle release. Bows only; no other weapon affected. Full-restart, in-game verified (no automated
test harness).

Non-goals (deferred): a distinct release/fire clip (fire is plain vanilla for now); aim-angle
up/down blending on the bow.

## Background — how PZ picks the aim pose

When the player holds aim with a rifle-class weapon (bows have `SwingAnim = Rifle`, so the engine
sets `Weapon = firearm`), the animation graph enters the aim state and plays the node
`media/AnimSets/player/aim/aim_rifle.xml`:

- `aim_rifle.xml` `x_extends aim.xml`; it plays `Bob_IdleAimRifle` (a looped hold pose) as a 2D
  aim-angle blend, gated on `Weapon == firearm`, and transitions out via `Bob_AimToIdle_Rifle`.
- This is a **different state** from the fire node (`ranged/firearm/`), selected by the same kind
  of condition matching + priority.

Two lessons already proven on this branch carry over:
- **`x_extends` resolves relative to the MOD folder.** A mod node cannot `x_extends` a vanilla file
  it does not ship (that caused the fire node's `FileNotFoundException`). So the bow aim node must
  be **self-contained** — inline the vanilla structure.
- **`--` (double hyphen) is illegal inside an XML comment** — keep comments free of it.

## Approach (chosen)

Self-contained aim node gated on the existing `RadGunModRangedType == bow` variable, plus removal
of the fire node. Rejected: overriding only the idle→aim transition clip (keeps the vanilla hold —
contradicts "hold the drawn pose"); Lua-forced emote (fragile, fights the aim state).

## Components

### 1. New aim node — `42/media/AnimSets/player/aim/aim_bow.xml`

- Self-contained: inline the merged content of vanilla `aim.xml` + `aim_rifle.xml` (structure,
  scalars, torso twist, 2D-blend triangulation, rifle aim-out transitions). **No `x_extends`.**
- `m_AnimName` and all six `m_2DBlends` clip names → `Bob_Draw_Arrow` (single clip at any aim
  angle; no up/down aim blend — intended).
- `m_Looped = false` so the draw plays once on aim-in, then the aim state holds its final (drawn)
  frame while aiming.
- Conditions: `Weapon == firearm` (bows aim on the rifle path) AND `RadGunModRangedType == bow`.
- `m_Priority = 10` so the bow node outranks vanilla `aim_rifle` while a bow is equipped; every
  non-bow firearm has `RadGunModRangedType == none`, fails the condition, and plays vanilla aim.
- Keep the rifle aim-out transitions (`Bob_AimToIdle_Rifle`) so lowering the bow looks right.

### 2. Remove the fire node — delete `42/media/AnimSets/player/ranged/firearm/FirearmBow.xml`

With it gone, firing a bow plays the vanilla rifle release. This is the "move it to aim only"
decision.

### 3. Keep + rename the client handler — `RadGunModBowFire.lua` → `RadGunModBowAnim.lua`

The handler still sets `RadGunModRangedType = "bow"/"none"` from `RadGunMod.Bows` on equip +
`OnPlayerUpdate`; that variable now drives the aim node instead of the fire node. Rename the file
and update its header comment (it is no longer fire-specific). No logic change. `git mv` to
preserve history.

## Data flow

equip bow → handler sets `RadGunModRangedType = "bow"` → player holds aim → graph enters aim state
→ `aim_bow` matches (`Weapon == firearm` + `RadGunModRangedType == bow`) and outranks `aim_rifle`
→ `Bob_Draw_Arrow` plays once and holds the drawn pose. Release → fire uses the vanilla rifle
release (no bow fire node). Stop aiming → `Bob_AimToIdle_Rifle` lowers the bow. Any non-bow weapon
→ `RadGunModRangedType == none` → vanilla aim + vanilla fire.

## Key risk to validate in-game

Whether a **non-looped aim node holds its final frame** while the aim state persists (giving
"draw then hold at full draw"), rather than snapping back or re-triggering the clip. This is the
one real unknown. If it does not hold cleanly, the fix is confined to `aim_bow.xml` (e.g. a short
dedicated hold pose, or a looped tail). Node-selection/priority is a secondary check, already
proven on the fire node with the identical technique.

## Testing (visual, in-game — anim XML loads at startup, so FULL RESTART, not `/reloadlua`)

1. Equip the Makeshift Bow and hold aim. **Pass:** the draw (`Bob_Draw_Arrow`) plays once and the
   character holds the drawn pose while aiming.
2. Release/fire. **Pass:** the vanilla rifle release plays (no custom clip on fire), the arrow
   fires and resolves, recovery still works.
3. Stop aiming. **Pass:** the bow lowers cleanly (no snap).
4. Equip a SCAR-H (and the Crossbow) and aim. **Pass:** normal vanilla rifle aim — the draw clip
   does NOT play. `getPlayer():getVariableString("RadGunModRangedType")` prints `none`.
5. `console.txt` clean: no parse error referencing `aim_bow.xml`; no `FirearmBow` references remain.

## Rollback

Restore `FirearmBow.xml` and delete `aim_bow.xml`; `git mv` the handler back. The
`RadGunModRangedType` variable is harmless if unread. No script or model changes are involved.

## Docs cleanup (folded into this work)

Correct the now-wrong `x_extends`-against-vanilla claim in
`2026-07-10-bow-fire-animation-design.md` / `-plan.md`, and note there that the fire node was
removed in favor of the aim draw pose.
