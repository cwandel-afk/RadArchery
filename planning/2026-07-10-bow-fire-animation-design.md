# Bow Fire Animation — Design Spec

> **Superseded (2026-07-10):** the custom clip moved from the fire state to the AIM state — see `2026-07-10-bow-aim-draw-pose-design.md`. Also correcting this doc: the `x_extends="FirearmDefault.xml"` approach described below does NOT work (x_extends resolves against the mod folder), so `FirearmBow.xml` was reworked self-contained and then removed entirely.

_Date: 2026-07-10 · Branch: `bows-and-arrows` · Status: approved, pre-implementation_

## Goal

When a bow fires, play the custom clip `Bob_Draw_Arrow` instead of the vanilla rifle
attack (`Bob_AttackRifle`) — **for bows only**, with **zero change to fire mechanics** and
**no effect on any other weapon**. Structure it so a *distinct* fire clip (draw ≠ fire) can be
dropped in later by editing a single file.

Non-goals (deferred): a dedicated release/fire clip different from the nock clip; per-bow
distinct fire clips; aim-angle blending on the bow.

## Background — how PZ animates a ranged shot

Unlike reload (a single-clip node), firing a ranged weapon is driven by the animation graph's
ranged-attack state:

- The bow's `SwingAnim = Rifle` makes the engine set the anim variable `Weapon = firearm`.
- The graph plays `media/AnimSets/player/ranged/firearm/FirearmDefault.xml` (→ `FirearmSingle.xml`
  for single-fire), which plays `Bob_AttackRifle` as a **2D aim-blend** (6 clips blended by
  `verticalAimAngle` × `recoilVarY`).
- **The shot's gameplay events live on the node, not the clip:** `AttackCollisionCheck=Shot`,
  `ShotDone=true`, `AttackAnim` start/end, `ZombieHitReaction=Shot`. So swapping the clip that a
  node plays changes visuals only — the shot still resolves.
- Nodes are chosen by matching conditions (`Weapon`, `FireMode`, `RangedWeaponEmpty`, `bDoShove`)
  and `m_Priority`; the most specific / highest-priority matching node wins.

This is the same lever the existing nock wiring uses (`LoadBow.xml` selected by
`WeaponReloadType == bownock`, set by `RadGunModBowReload.lua`).

## Approach (chosen)

**Dedicated bow fire node + Lua anim-variable redirect.** Parallel to the reload/unload wiring.
Rejected alternatives: (A) global filename override `Bob_AttackRifle.glb` — changes every
rifle-class weapon incl. vanilla; (C) pure-Lua forced emote on `OnWeaponSwing` — fights the
aim/recoil state, unreliable timing, looks worse.

## Components

### 1. Fire anim node — `42/media/AnimSets/player/ranged/firearm/FirearmBow.xml`

- `x_extends="FirearmDefault.xml"` — inherits all shot events and the aim-blend structure, so
  fire mechanics are unchanged.
- Override the base `m_AnimName` **and all six `m_2DBlends` `m_AnimName` entries** to
  `Bob_Draw_Arrow`, so the release plays that one clip at any aim angle (no up/down blend).
- Add one extra condition `RadGunModRangedType == bow` (STRING) and set `m_Priority` above
  `FirearmDefault`/`FirearmSingle` so this node wins **only** when a bow is equipped. Every other
  firearm fails that condition and falls through to the vanilla node.

### 2. Client redirect — `42/media/lua/client/RadGunModBowFire.lua`

- On `OnEquipPrimary`, `OnEquipSecondary`, `OnPlayerUpdate`: if the local player's primary-hand
  item type is in `RadGunMod.Bows`, set player anim variable `RadGunModRangedType = "bow"`;
  otherwise set `"none"`. Write only when the value changes (no per-tick churn).
- Reuses the existing `RadGunMod.Bows` registry for the is-a-bow test — no new registry data.
- Single-purpose file, consistent with `RadGunModBowReload.lua` / `RadGunModCrossbowReload.lua`.

## Data flow

equip bow → handler sets `RadGunModRangedType = "bow"` → player fires → graph enters
ranged-attack state → `FirearmBow` conditions match and outrank vanilla → `Bob_Draw_Arrow` plays
while the inherited node events resolve the shot (collision check, ShotDone, ammo consume).

Unequip / switch to any other weapon → handler sets `RadGunModRangedType = "none"` →
`FirearmBow` condition fails → vanilla `FirearmSingle`/`FirearmDefault` plays as normal.

## Key risk to validate in-game

**Node selection / priority.** Must confirm `FirearmBow` reliably beats `FirearmSingle` for a
single-fire weapon. If it loses at first, the fix is confined to the one XML file (raise
`m_Priority`, and/or match `FireMode == Single` so it is at least as specific as `FirearmSingle`).
This is the primary thing to verify.

## Testing (visual, in-game — anim/model files load at startup, so FULL RESTART, not `/reloadlua`)

1. Equip Makeshift Bow, nock an arrow, fire. **Pass:** the release plays the bow clip
   (`Bob_Draw_Arrow`), the arrow fires, lands/consumes normally, recovery still works.
2. Equip a SCAR-H (and the Crossbow), fire. **Pass:** normal vanilla rifle fire animation — no
   bleed-through from the bow node.
3. Console check: no new errors in `console.txt` referencing the anim node or the handler.

## Future work — draw ≠ fire

The nock clip lives in `LoadBow.xml`; the fire clip lives in `FirearmBow.xml` — already separate
files. To give the bow a distinct release later: author `Bob_Fire_Bow` (or similar), export to
`42/media/anims_X/Bob/`, and change the clip names in `FirearmBow.xml`. No Lua change needed.

## Rollback

Delete `FirearmBow.xml` and `RadGunModBowFire.lua`. With the redirect gone the anim variable is
never set, so bows fall back to the vanilla rifle fire node — no other file references these two.
