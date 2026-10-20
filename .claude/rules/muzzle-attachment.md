---
paths:
  - "42/media/scripts/bows/**/*.txt"
  - "42/media/scripts/crossbows/**/*.txt"
  - "tools/muzzle-attachment-audit.py"
---

# The `muzzle` attachment — hit registration, not decoration

**Every bow's `muzzle` block must be `offset = 0.0005 -0.0000 -0.0008, rotate = 180 0 0`.**
Identical on all 19. Getting `rotate` wrong does not misplace a visual effect — it silently
stops arrows hitting the zombies you are aiming at. Fixed 2026-08-17; this was the
"arrows sometimes fire backward on MP servers" bug.

## Why it controls hits

`CombatManager.getTargetList` → `calculateBallistics` (`:1411`, `:1544-1553`) builds the shot ray
from this attachment. `removeUnhittableBallisticsTargets` (`:1509-1521`) then **deletes** every
candidate target that fails `isPointWithinDistance`, whose final clause is `dotProduct > 0.0F`
(`:1506`) — the target must be in front of the muzzle direction. Unlike `:1569` there is **no
reticle fallback**. So a mis-aimed muzzle culls your targets before damage is even considered.

Because the cull is direction-based, whether a target survived depended on which way the
character happened to be facing. That is why the failure looked intermittent and why some shots
appeared to travel exactly 180° the wrong way.

## Every model a bow can be drawn with — not just `StaticModel`

**A compound bow is held with `WeaponSpritesByIndex[modelIndex]`, not its `StaticModel`**
(`HandWeapon.java:2257-2263`, `ModelManager.java:710-722`), so the ray uses the `muzzle` of
whichever of the eight colour blocks the bow rolled (`bow-color-variants.md`). Every one of the
sixteen compound `model` blocks carries the identical block, and so do the Manufactured Recurve's
four (2026-10-07; the same bone-frame values on a new mesh, and its hits registered in game). Since
2026-10-06 `muzzle-attachment-audit.py` walks **every** by-index model as well as `StaticModel` —
one row per `(item, model)`, which is why it reports 25 ranged weapons for eight bow items — and
fails a
`WorldStaticModelsByIndex` or `IconsForTexture` list whose length differs from the sprite list.
Before that it read only `StaticModel`, and after the collapse would have audited one muzzle in
eight per tier and reported success.

## How the engine consumes the two fields

`ModelInstance.getAttachmentWorldPosition` (`:332-354`) builds `M = Bone · T(offset) · R(rotate)`,
where `getAttachmentMatrix` (`:287-292`) composes `R = Rx·Ry·Rz` (JOML `rotateXYZ`
post-multiplies). Then:

```
direction = BoneRotation · R · (0,0,1)     <- modelSpaceForward, ModelInstance.java:82
position  = BoneRotation · offset + BoneOrigin
```

Three consequences that are easy to get wrong:

- **`rotate` only ever selects one bone-local axis**, because `R` acts on the fixed vector
  `(0,0,1)`. `0 0 0`→`+Z`, `180 0 0`→`−Z`, `-90 0 0`→`+Y`, `90 0 0`→`−Y`, `0 90 0`→`+X`,
  `0 -90 0`→`−X`. Anything in the **Z slot is a no-op for aiming** (an Rz rotation fixes the Z
  axis), so vanilla's trailing `-180` only rolls the muzzle flash.
- **`offset` is in bone-local metres** and is **not** scaled by the model's `scale = 0.01`. It is
  also independent of `rotate`, so the two can be tuned separately without interacting.
- Both fields live in the frame of the shared **`Bip01_Prop1`** bone (`ModelManager.java:703`),
  **not** in mesh space. So one identical block is correct for every bow even though the five
  bows use five different meshes. **There is nothing to re-tune per mesh** — if you find yourself
  trying to, the axis is wrong, and no offset can fix a wrong direction.

## Why vanilla long-gun values aim 90° off here

Every vanilla long gun uses `rotate = -90 0 -180` with `offset = 0 <barrel-length> <~0.03>`
(`media/scripts/generated/models_weapons.txt`: M16 `0.3993`, AssaultRifle02 `0.427`, M14
`0.5004` — the offset's Y tracks barrel length). Those numbers encode one assumption: on the
**vanilla** rifle-aim pose, `Bip01_Prop1`'s local **+Y** is the bore.

Our custom aim animation orients that bone differently. Measured in game, **the bore is bone-local
`−Z`**. So `-90 0 -180` selects `+Y` and aims 90° away from where the player is pointing. Copying
any vanilla muzzle value reintroduces the bug.

If the aim animation is ever re-authored so that bore = bone `+Y` (matching vanilla), the muzzle
value becomes `-90 0 0` — but the prop bone rotation must then be compensated in the model's own
`Bip01_Prop1` block, or the bow renders 90° out.

## The 180° degeneracy — real, but not a reason to change the value

`getAttachmentWorldPosition` (`:337`) recovers the direction via `Matrix4f.getRotation` →
`AxisAngle4f.set(Matrix4fc)`, the textbook rotation-matrix→axis-angle algorithm. Its singular
branch hardcodes `angle = 3.1415927f` and rebuilds the axis from `sqrt((diag+1)/4)`, discarding
each component's sign.

`rotate = 180 0 0` maps `(0,0,1)` to its exact negation, which is necessarily a 180° rotation, so
it is formally on that singularity. **This is not a practical risk.** The branch requires all
three off-diagonal differences below `1.0E-4f`, and those are `2·sin(θ)·axis`, so it only triggers
within roughly **0.003° of exactly 180°**. Do not perturb the angle to "avoid" it — you would
trade a non-issue for a real aiming error.

## The second weapon class: the crossbow's bore is +Y

**The crossbow is rifle-posed** (vanilla aim, fire and idle nodes), so on it `Bip01_Prop1`'s local
**+Y** is the bore, exactly as on a vanilla long gun -- the bows' `−Z` does not apply.
`muzzle-attachment-audit.py` splits the classes: `−Z` for anything in `scripts/bows/`, `+Y` for
`scripts/crossbows/`, every `WeaponSpritesByIndex` model included. Shipped and verified from all
eight facings on 2026-10-19: `offset = 0.0000 0.4968 0.0000, rotate = -90.0000 0.0000 180.0000`
on all 13 crossbow blocks (`crossbow.md`).

**The bore-axis offset never moves the shot.** `BallisticsController.getMuzzlePositionAtCharacterPlane`
(`:210-228`) projects the muzzle point onto the character's plane along the shot direction, so the
Y offset is thrown away for the origin; the removed distance comes back as `muzzleOffsetDistance`,
which only scales spread by `1/(1+d)` (`CombatManager.java:3620-3621`). Moving X or Z moves the
line; Y only tightens spread. A weapon with no `MuzzleFlashModelKey` (the crossbow) draws no flash
model, so what moves in game is the debug ballistics line.

## Do not use the in-game attachment editor on this block

`AttachmentEditorState.writeScript` rewrites the entire `model` block and **deletes every comment
inside it**. It has already destroyed this documentation once, along with the `rifle_back` notes
from commit `0eaea4a`. It also previews `muzzle` wrongly, because `muzzle` is the one attachment
read outside the render path — which is exactly why the other slots feel easy to tune in the
editor while this one never lands. Edit these numbers by hand.
