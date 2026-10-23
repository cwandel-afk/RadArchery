---
paths:
  - "42/media/lua/client/RadArcheryNockedArrow.lua"
  - "42/media/scripts/ammo/RadArcheryNockedArrows.txt"
---

# Nocked arrow in the off-hand

> **Retired audits.** `nocked-arrow-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

`lua/client/RadArcheryNockedArrow.lua` puts a display-only `Type = Weapon` arrow
(`Base.NockedArrow{Wooden,Hunting}`, mapped by `RadArchery.BowArrows[*].nockedDisplay`) into the
SECONDARY hand while a bow has ammo, because `ModelManager` draws `Bip01_Prop2` only when the
secondary item is a different object from the primary (`ModelManager.java:707`) and renders a
non-weapon there only under `overrideHandModels` (`:746`). `overrideSecondaryHandModel` cannot be
reached from Lua — public field, no setter, and every reflection global is `Core.debug`-gated
(`LuaManager.java:6588`).

**The crossbow's loaded bolt is the other display prop, and it does not use the off-hand**: it is a
client-local entry in the attached-item list on the rail (`crossbow.md`, *The loaded bolt*), so
it never touches the secondary hand or `Weapon`.

**This file is the sole owner of the off-hand slot and of the `Weapon` variable.** Nothing else in
the mod touches either. It is mesh-agnostic and data-driven by `RadArchery.BowArrows[*].nockedDisplay`,
so a third arrow needs no change here.

**Occupying the off-hand breaks `WeaponType`'s `inv1 == inv2` identity check and demotes the bow
to `HANDGUN` (`WeaponType.java:105-109`), which fails the `Weapon == firearm` gate on all 19 bow
nodes**, so the handler compares and, only when it has drifted, sets `Weapon` back to `firearm`
(never an unconditional per-tick write); that holds because the variable is backed by the stored
field `weaponT` and is recomputed only on hand-item changes, `BaseAction` start/stop, save load
and teleport (`IsoPlayer.java:3812-3818`). **Accepted, known:** direct `WeaponType.getWeaponType()`
callers still see `HANDGUN`. Only two matter — melee `calculateCombatSpeed()` ×0.77
(`IsoGameCharacter.java:10340`, melee path only, so it applies solely if you melee with the bow)
and retained vehicle steering while aiming (`IsoPlayer.java:4372`).

The arrow hides on the `RadArcheryBowShot` release cue, not on ammo count, so it leaves the hand on
the frame the projectile spawns. `isMidRelease` reads `RadArcheryFiring` + `RadArcheryBowShot`, the
same pair `RadArcheryBowFireSound.lua` keys on: the fire node sets `RadArcheryBowShot` at
`TimePc 0.15`, the same frame as its `AttackCollisionCheck`. **Retuning the shot frame moves the
arrow and the thwip together**, because it is one node.

## The loaded marble is the same display, drawn at nothing

A nocked marble takes the off hand as `Base.RadNockedMarble`, for the same grip reason. It must
still be a `Type = Weapon` item with a real model, so it reuses vanilla `WorldItems/GolfBall` at
`scale = 0.0001`, which drew nothing in SP and to a watcher (`slingshot.md`). The display-type set
reads `SlingshotAmmo` beside `BowArrows`.

## The order inside `sync()` is load-bearing

1. Resolve the off-hand to one of four kinds and ask `RadArchery.offHandPlan`
   (`lethal-stealth.md`). Anything not ours, not the bow and not empty is **foreign** — another
   mod, or a path we did not foresee — and that slot is left completely alone, **including the
   `Weapon` override**, which would be both meaningless and rude there.
2. `prone` is gated on the same `claimable`, for the same reason. A foreign off-hand does not
   produce the reported bug anyway: it already makes `getWeaponType` report `handgun`, so Lethal
   Stealth poses the player with its *handgun* prone node, not its rifle one.
3. **The `"restore"` branch does not force `Weapon`.** `setSecondaryHandItem` recomputes it
   correctly on its own, and it also calls `resetEquippedHandsModels()`
   (`IsoGameCharacter.java:4154`) — which is why this handler never calls that itself.
4. The prone sentinel and its falling edge come **after** the branches, so they see the settled
   off-hand state and get the last word on `Weapon`.
5. `RadArcheryNocked` is published **last**, read back off the character rather than inferred from
   `wantType` / `claimable`, so it states what is actually in the slot and cannot drift from it if
   `instanceItem()` returned nil.

### `RadArcheryNocked` is not `RadArcheryRangedType == bow`

`RadArcheryNocked` means "**our** display arrow is in the off-hand this tick", and is read only by
the two masking-layer shadow nodes (`animation-masking.md`). `RadArcheryRangedType == bow` means "a
bow is in the primary hand", which is also true when the player has put something else entirely in
the off-hand — Fancy Handwork's Ctrl+hotbar does exactly that. In that case `sync()` leaves the slot
alone and the other mod's grip is its own business, so the shadow nodes must not fire.

**A string, not a bool.** `setVariable` is overloaded on `(String,String)`, `(String,boolean)` and
`(String,float)` at the same arity, and the string form is the one proven in this codebase; this mod
has been bitten twice by Kahlua picking the wrong overload silently.

`getTimestampMs` is `System.currentTimeMillis` (`LuaManager.java:7870-7873`) — elapsed milliseconds,
never a frame count, or the heartbeat's packet rate would track the player's framerate.

## The leak guard

`dropHandItems()` (`IsoGameCharacter.java:12003`) force-drops **both** hand items into the world and
would strand a display arrow on the ground as a pickup-able fake item. It is reachable from a fall
above a light one (`IsoGameCharacter.java:2508`), tripping over a fence (`:14522`), a botched
sprint-vault landing (`ClimbOverFenceState.java:359`) and death (`IsoPlayer.java:6607`). Every
dropped item fires `onItemFall`, so the handler catches ours there and deletes the world item. The
next `sync()` re-creates one if the bow is somehow still nocked — after a fence trip it will not be,
because the bow was dropped too.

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
