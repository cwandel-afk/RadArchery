# Nocked Arrow in the Off-Hand — Design Spec

> **Diverged from during implementation (2026-08-03):** two corrections. (1) The item template
> below is missing `WeaponSprite` — for a `Type = Weapon` item that field, not `StaticModel`, is
> what `HandWeapon.getStaticModel()` actually reads; omitting it NPEs every render frame and
> crashed the game. (2) Arrow placement was **not** solved by tuning `attachment Bip01_Prop2` as
> planned — it stayed zeroed, and fit was instead achieved by re-exporting the 18 `Bob_Rad*_Bow`
> animation clips so the hand meets the arrow at the bone origin. See `RadArchery/CLAUDE.md`'s
> "Nocked arrow in the off-hand" bullet for the current, load-bearing explanation.

_Date: 2026-08-03 · Branch: `bow-nocked-arrow-offhand` · Status: approved, pre-implementation_

## Goal

When a bow has an arrow nocked, render that arrow in the character's **off-hand** so it follows
the `Bip01_Prop2` bone through every animation. The displayed arrow matches which arrow is
actually loaded. It appears the moment the nock completes and disappears on the release frame.

Non-goals (deferred): a bow-attached (rigid to the riser) arrow; an arrow visible only while
aiming; per-bow variation in arrow placement; crossbow support (the crossbow is out of the mod).

## Background — what the engine will and will not do

Everything below was read out of the decompiled engine, not inferred. Line numbers are from
`DecompiledZomboid/zombie` (see `reference_decompiled_engine_path`).

**1. The off-hand bone is free, but only an item can fill it.**
Bows are `TwoHandWeapon = TRUE` + `RequiresEquippedBothHands = TRUE`, so vanilla equipping puts
the same bow instance in both hands. `ModelManager` renders the primary at `Bip01_Prop1` and
guards the secondary with `if (secondaryItem != null && primaryItem != secondaryItem)`
(`ModelManager.java:707`) — so with a bow equipped, `Bip01_Prop2` is never drawn. To render
anything there, `getSecondaryHandItem()` must be non-null **and** a different object from the
primary.

**2. There is no render-only backdoor.** `IsoGameCharacter.overridePrimaryHandModel` /
`overrideSecondaryHandModel` (`IsoGameCharacter.java:698-699`) would do exactly what we want —
`ModelManager.java:697` feeds them straight to `addStatic(slot, …, "Bip01_Prop2")` with no
equip-state involvement. They are **public fields with no setter**, and PZ's Lua exposer binds
methods only (Umbrella declares zero `@field` entries across the entire API). The reflection
escape hatch is closed too: `getNumClassFields` / `getClassField` / `getClassFieldVal` all open
with `if (!Core.debug) throw new IllegalStateException("Not in debug")`
(`LuaManager.java:6588-6610`, `:6710`), and `Field.class` is only exposed inside
`if (Core.debug)` (`LuaManager.java:2635`). Unusable in a shipped mod. **Do not revisit this.**

**3. The off-hand item must be `Type = Weapon`.** `addEquippedModelInstance` renders a
`HandWeapon` unconditionally, but a non-weapon only when `overrideHandModels` is set
(`ModelManager.java:746`) — which requires an active `BaseAction` with `overrideHandModels`, or
one of the unreachable override fields above. A `Type = Normal` arrow in the off-hand renders
**nothing**.

**4. The blocker — putting anything in the off-hand demotes the bow to a handgun.**

```java
// WeaponType.java:105-109
} else {
    result = HANDGUN;
    if (inv1 == inv2 && inv1.isTwoHandWeapon()) {
        result = FIREARM;
    }
}
```

`inv1 == inv2` is an **identity** check. The instant an arrow occupies the off-hand, the bow
evaluates to `HANDGUN`, the `Weapon` anim variable becomes `"handgun"`, and **every** RadArchery
bow node fails its `Weapon == firearm` condition — idle, walk, run, sprint, all four sneak
states, both strafe nodes, aim, aim-strafe, both fire nodes. The entire `Bob_RadBow_*` suite
silently reverts to vanilla handgun animations. This is the central risk of the whole feature.

**5. The workaround — `Weapon` is a plain stored field, so an override sticks.**

```java
// IsoPlayer.java:729
this.setVariable("Weapon", this::getWeaponType, this::setWeaponType, …);
// IsoPlayer.java:3812-3818
private String getWeaponType() { return !this.isAttackAnimThrowTimeOut() ? "throwing" : this.weaponT; }
private void   setWeaponType(String val) { this.weaponT = val; }
```

`Weapon` is a bound variable backed by the field `weaponT`. The engine recomputes it from
`WeaponType.getWeaponType` at only four moments — `setPrimaryHandItem`
(`IsoGameCharacter.java:3722`), `setSecondaryHandItem` (`:4155`), `BaseAction` start/stop
(`BaseAction.java:313`, `:318`), and save-game `load()` (`IsoPlayer.java:1272`) — plus
`TeleportPacket.java:73`. **It is never recomputed per tick.** So
`player:setVariable("Weapon", "firearm")` holds. This is the same "let vanilla set it, then
override" lever `RadArcheryBowReload.lua` already uses for `WeaponReloadType`.

**6. Residual cost.** Code that calls `WeaponType.getWeaponType()` *directly* still sees
`HANDGUN`. Every caller was traced; the two below change behavior most visibly, plus two further
deltas found on a later review pass, both real but negligible in magnitude:

- `calculateCombatSpeed()` × 0.77 (`IsoGameCharacter.java:10340`) — reached only from the melee
  attack path (`CombatManager.java:3196`), so it applies only if you melee with the bow.
- Vehicle steering is retained while aiming (`IsoPlayer.java:4372` locks controls only for
  `FIREARM`).
- `Thermoregulator.java:681,701-705` selects the `Metabolics.UsingTools` calorie/heat rate (2.5)
  instead of `LightWork` (3.2) while attacking, since that selection also keys off the demoted
  `HANDGUN` type.
- `IsoGameCharacter.java:17000`'s `addCombatMuscleStrain` skips `UpperArm_R` / `Hand_L` /
  `ForeArm_L` stiffness accrual because its `getSecondaryHandItem() != weapon` check reads the
  arrow, not the bow, in the off-hand — so firing a nocked bow accrues slightly less muscle strain
  than an otherwise-identical firearm attack would.

All other callers compare against `UNARMED`, `KNIFE`, or `SPEAR` only
(`IsoPlayer.java:3667`, `IsoGameCharacter.java:11848`, `:17010`, `CombatManager.java:1354`,
`:2312`, `IsoMovingObject.java:1223`).

### Rejected alternative: make the bow one-handed

Offered during review and deliberately **not** taken. With `TwoHandWeapon = FALSE` the
`inv1 == inv2 && inv1.isTwoHandWeapon()` upgrade never fires at all, so `Weapon` is `"handgun"`
regardless of what is in the off-hand — the identical override is still required. It buys only
the × 0.77 melee number, and costs real gameplay semantics (a bow could be equipped alongside a
torch or bag). Hold it in reserve: if the reconcile below turns out to fight vanilla equip
logic in practice, this is the fallback.

## Approach (chosen)

A single new client handler owns the off-hand slot and the `Weapon` variable. No other file in
the mod touches either. The three existing bow handlers are read-only inputs and are
**unchanged**.

```
RadArcheryBow.lua           (AmmoType binding, damage, recovery)      — unchanged
RadArcheryBowAnim.lua       (RadArcheryRangedType)                    — unchanged
RadArcheryBowFireSound.lua  (RadArcheryFiring / RadArcheryBowShot)    — unchanged
                                  │
                                  ▼  reads only
        ┌─────────────────────────────────────────────┐
        │  RadArcheryNockedArrow.lua   (NEW)          │
        │  sole owner of: off-hand slot, "Weapon" var │
        └─────────────────────────────────────────────┘
                    │                        │
   setSecondaryHandItem(display)   setVariable("Weapon","firearm")
                    │                        │
        renders at Bip01_Prop2      keeps every bow anim node selected
```

## Components

### 1. Display-only items — `42/media/scripts/ammo/RadArcheryNockedArrows.txt`

Two items, following the RadGunMod model-only magazine precedent (`FNSCARHMag`): engine-managed,
never lootable, no recipe, no loot entry, `Weight = 0.0`.

```
item NockedArrowWooden {
    DisplayCategory  = Ammo,
    Type             = Weapon,        // MANDATORY — see Background #3
    ItemType         = base:weapon,
    DisplayName      = Nocked Arrow,
    Icon             = CrossbowBolt,
    Weight           = 0.0,
    StaticModel      = NockedArrowWooden,
    WorldStaticModel = NockedArrowWooden,
    SwingAnim        = Rifle,         // never read: WeaponType inspects inv1 only
    Ranged           = FALSE,
    TwoHandWeapon    = FALSE,
}
model NockedArrowWooden {
    mesh = MakeshiftArrow, texture = MakeshiftArrow, scale = 0.01,
    attachment world       { … }
    attachment Bip01_Prop2 { offset = …, rotate = … }   // tuned in-game
}
```

`NockedArrowHunting` is identical but uses `mesh`/`texture = CrossbowBolt`.

The `attachment Bip01_Prop2` block is what positions and rotates the arrow in the hand and is the
only part requiring iterative in-game tuning — two offsets, one per arrow. Per the workspace
export rule, fit is fixed on the attachment block, never by re-exporting the FBX.

`WorldStaticModel` is set defensively so a display item that somehow reaches the ground is not an
invisible object; the leak guard (§4) should prevent that from ever happening.

### 2. Registry — `42/media/lua/shared/RadArcheryRegistry.lua`

Add one field to each existing `BowArrows` entry:

```lua
wooden  = { …, nockedDisplay = "Base.NockedArrowWooden"  },
hunting = { …, nockedDisplay = "Base.NockedArrowHunting" },
```

The handler builds the same `item key -> entry` reverse index `RadArcheryBow.lua` already builds,
so adding a third arrow later needs no handler change.

### 3. Handler — `42/media/lua/client/RadArcheryNockedArrow.lua`

Driven by `OnPlayerUpdate` + `OnEquipPrimary` + `OnEquipSecondary`, local player only, matching
the cadence of every other handler in this mod.

**Want-state**, computed each tick. `wantDisplay` is true when all three hold:

1. the primary-hand item is in `RadArchery.Bows`, and
2. `weapon:getCurrentAmmoCount() > 0`, and
3. **not** mid-release — i.e. not
   (`RadArcheryFiring == "true"` and `RadArcheryBowShot == "true"`).

Condition 3 reuses the exact release cue `RadArcheryBowFireSound.lua` reads (`TimePc 0.15`, the
same frame as the fire node's `AttackCollisionCheck`). This makes the arrow leave the hand on the
frame the projectile spawns and the thwip plays, instead of a tick later when ammo reaches 0.

**Reconcile**, driven off the current off-hand contents:

| current off-hand | wantDisplay | action |
|---|---|---|
| the bow itself (vanilla two-hand) | yes | `setSecondaryHandItem(instanceItem(displayType))`, then force `Weapon = firearm` |
| our display item, correct type | yes | nothing; re-assert `Weapon` only if the engine reset it |
| our display item, wrong type | yes | swap the instance — the bound arrow changed |
| our display item | no | `setSecondaryHandItem(primary)`; the engine's own `setVariable("Weapon", …)` recomputes `firearm` for free |
| anything else | — | never touch it |

The last row matters: if some other mod or an unforeseen path put something else in the off-hand,
this handler leaves it alone rather than clobbering it.

Note the "restore" row covers unequipping too: when the bow leaves the primary hand, `primary` is
`nil` and `setSecondaryHandItem(nil)` is the correct action — the off-hand is cleared rather than
handed a stale reference. The reconcile is idempotent, so it is harmless if vanilla's own unequip
already cleared both slots first.

**Two implementation rules:**

- The `Weapon` re-assert is compare-then-set against `getVariableString("Weapon")`, never an
  unconditional per-tick write — same discipline as `RadArcheryBowAnim.lua`'s `lastSet` cache.
  It is needed because `setSecondaryHandItem` *ends* by writing `Weapon` from
  `WeaponType.getWeaponType` (`IsoGameCharacter.java:4155`), which returns `handgun` the instant
  our arrow lands in the slot.
- No explicit `resetEquippedHandsModels()` call — `setSecondaryHandItem` already does it
  (`IsoGameCharacter.java:4154`).

Display instances are created with `instanceItem` and never enter any container, so a discarded
one is simply garbage-collected. Nothing to clean up.

### 4. Leak guard — `Events.onItemFall`

`dropHandItems()` (`IsoGameCharacter.java:12003`) force-drops both hand items into the world and
would strand a display arrow on the ground. It is reachable from:

- fall damage above a light fall — `IsoGameCharacter.java:2508`
- tripping over a fence — `IsoGameCharacter.java:14522` (`:14517` is debug-only)
- a botched sprint-vault landing — `ClimbOverFenceState.java:359`
- player death — `IsoPlayer.java:6607`

Each dropped item fires `LuaEventManager.triggerEvent("onItemFall", item)`, surfaced in Lua as
`Events.onItemFall(item)` ("Triggered when a local character is forced to drop the items in their
hands"). Hook it; if the item is one of the two display types, remove its world item from the
square. The next tick's reconcile re-creates a fresh display item if the bow is still nocked —
which after a fence trip it will not be, since the bow was dropped too.

## Error handling

Every engine call is nil-guarded so a failure degrades to "no arrow in the off-hand", never a
crash or a stuck state — the same posture `RadArcheryBow.lua` documents for its AmmoType
resolution. Specifically: a nil primary item, a nil script item, a failed `instanceItem`, or an
unmapped arrow key all fall through to the "no display" branch and restore the vanilla two-hand
grip. The reconcile is idempotent and runs every tick, so any state the handler did not expect is
corrected on the following frame rather than persisting.

## Accepted trade-offs

1. The inventory UI shows an arrow in the off-hand equip slot while an arrow is nocked.
2. Direct `WeaponType.getWeaponType()` callers see `HANDGUN`: melee `calculateCombatSpeed()`
   × 0.77 (reachable only when meleeing with the bow), and retained vehicle steering while aiming.
3. **Multiplayer is untested.** `setSecondaryHandItem` sets `handItemShouldSendToClients` and
   remote clients resolve the display item from scripts, so it should replicate — but this has
   not been verified and must not be claimed as working.

## Testing

No build step and no automated harness for this behavior. Verification is:

- `python tools/anim-audit.py` still passes — it does not cover this feature, but proves nothing
  regressed in clip/node resolution.
- Console check: `getPlayer():getVariableString("Weapon")` reads `firearm` while nocked. This is
  the single most important assertion in the whole feature.
- In-game checklist:
  - nock an arrow → arrow appears in the off-hand
  - switch loaded arrow type → the off-hand model swaps
  - fire → arrow disappears on the release frame, not a tick late
  - unload → arrow disappears; unequip the bow → arrow gone and the bow returns to both hands
  - **idle / walk / run / sprint / all four sneak states / both strafes / aim / aim-strafe / fire
    → every bow clip still plays** (this is the `Weapon = firearm` proof, and the thing most
    likely to be broken)
  - trip over a fence with an arrow nocked → no arrow item left on the ground
  - `%USERPROFILE%\Zomboid\console.txt` clean of Lua errors and script parse failures

## Decisions log

| Decision | Rationale |
|---|---|
| Off-hand (`Bip01_Prop2`), not rigid to the bow | Chosen in review: the arrow should track the hand through the draw. |
| Display item is `Type = Weapon` | Only path that renders without `overrideHandModels` (`ModelManager.java:746`). |
| Force `Weapon = firearm` per tick | Only way to keep the bow anim suite alive once the off-hand is occupied. Variable is a stored field, so it holds. |
| Bow stays two-handed | Going one-handed does not remove the override and costs gameplay semantics. Kept as a fallback. |
| Hide on the `RadArcheryBowShot` cue, not on ammo count | Ammo hits 0 a tick after release; the cue is frame-accurate and already exists. |
| Two display items, not one generic | Arrow identity is already tracked by `RadArcheryBow.lua`; matching costs one extra script item. |
| Reflection to reach `overrideSecondaryHandModel` | **Rejected — impossible.** All reflection globals are `Core.debug`-gated. |

## Rollback

Delete `42/media/lua/client/RadArcheryNockedArrow.lua` and
`42/media/scripts/ammo/RadArcheryNockedArrows.txt`, and drop the two `nockedDisplay` fields from
`RadArcheryRegistry.lua`. Nothing else is modified, so bows return to vanilla two-hand behavior
with the full `Bob_RadBow_*` suite intact.

## Known follow-ups

**`RadArcheryNockedArrow.lua`'s restore branch assumes the primary hand is the bow or nil.** The
`elseif ours` branch calls `player:setSecondaryHandItem(primary)`, which is only correct if
`primary` is either the bow itself (re-establishing the vanilla two-hand grip) or `nil` (clearing
the slot). If a primary-hand transition ever went bow → some other item *without* passing through
`nil` in between, that call would put the foreign item into both hand slots at once. A final
review traced every replacement path reachable in vanilla today and found none reachable: they all
set the primary hand to `nil` first, which synchronously fires `OnEquipPrimary` and clears the
off-hand in that window before the new item is ever assigned. So this is not a live bug — it is
deliberately left unguarded to avoid touching the human-verified build. If it is ever taken, the
one-line guard is:

```lua
player:setSecondaryHandItem((primary == nil or isBow(primary)) and primary or nil)
```
