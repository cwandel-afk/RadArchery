---
paths:
  - "42/media/lua/client/RadArcheryNockedArrow.lua"
  - "42/media/scripts/ammo/RadArcheryNockedArrows.txt"
---

# Nocked arrow in the off-hand

> **Retired audits.** `nocked-arrow-audit.py` was removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

`lua/client/RadArcheryNockedArrow.lua` puts a display-only `Type = Weapon` arrow
(`Base.NockedArrow{Wooden,Hunting}`, mapped by `RadArchery.BowArrows[*].nockedDisplay`) into the
SECONDARY hand while a bow has ammo, because `ModelManager` draws `Bip01_Prop2` only when the
secondary item is a different object from the primary (`ModelManager.java:707`) and renders a
non-weapon there only under `overrideHandModels` (`:746`). `overrideSecondaryHandModel` cannot be
reached from Lua — public field, no setter, and every reflection global is `Core.debug`-gated
(`LuaManager.java:6588`).

**Occupying the off-hand breaks `WeaponType`'s `inv1 == inv2` identity check and demotes the bow
to `HANDGUN` (`WeaponType.java:105-109`), which fails the `Weapon == firearm` gate on all 16 bow
nodes**, so the handler compares and, only when it has drifted, sets `Weapon` back to `firearm`
(never an unconditional per-tick write); that holds because the variable is backed by the stored
field `weaponT` and is recomputed only on hand-item changes, `BaseAction` start/stop, save load
and teleport (`IsoPlayer.java:3812`). Accepted side effects: melee `calculateCombatSpeed()` ×0.77
and retained vehicle steering while aiming.

The arrow hides on the `RadArcheryBowShot` release cue, not on ammo count, so it leaves the hand
on the frame the projectile spawns. `Events.onItemFall` deletes the display item if
`dropHandItems()` ever throws it on the ground.

## `Type = Weapon` items need `WeaponSprite`, not just `StaticModel`

`HandWeapon.getStaticModel()` is `staticModel != null ? staticModel : weaponSprite`, but
`HandWeapon.staticModel` is never assigned anywhere in the class — `Item.java`'s weapon-creation
block calls `setWeaponSprite(...)` but never `setStaticModel(...)`. Omitting `WeaponSprite` makes
`getStaticModel()` return null, which NPEs every frame inside `ModelManager.addStatic` →
`ScriptManager.getItemName(null)` and makes the game unusable — this crashed the game during
testing before `WeaponSprite` was added. `tools/nocked-arrow-audit.py` enforces `WeaponSprite` on
both nocked-arrow items.

## Alignment is done in the animation clips, not the attachment

The arrow's `attachment Bip01_Prop2` block in `RadArcheryNockedArrows.txt` is intentionally all
zeros — the 18 `Bob_Rad*_Bow` clips were re-exported so the hand meets the arrow at the bone
origin instead. This is a deliberate exception to the workspace's usual "fix fit on the
attachment, never by re-exporting" rule: a static offset can't fit idle, aim and run at once when
the hand's position relative to the bone moves throughout the clip, so only re-exporting the clips
could fix it. **Do not "correct" those zeros back toward tuned values for these two arrows.** (A
future third arrow with a different mesh origin is the one case where a non-zero `Bip01_Prop2` is
correct — tune it on that arrow's own model block, which cannot disturb these two.)

MULTIPLAYER UNVERIFIED.

## Audit

`python tools/nocked-arrow-audit.py` cross-checks each `nockedDisplay` against its item and model
blocks, the `WeaponSprite`/`StaticModel` fields, the `attachment Bip01_Prop2` block, and the
mesh/texture files on disk. Run it after touching the registry — a bad `nockedDisplay` name fails
silently.

Related: this display item is what triggers the third-party hand-masking collision — see
`animation-masking.md`.
