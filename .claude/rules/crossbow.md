---
paths:
  - "42/media/scripts/crossbows/**"
  - "42/media/scripts/ammo/Bolt_*.txt"
  - "42/media/scripts/crafting/RadArcheryBoltRecipes.txt"
  - "42/media/scripts/crafting/RadArcheryFastBoltRecipes.txt"
  - "42/media/lua/shared/RadArcheryCrossbow.lua"
  - "42/media/lua/shared/TimedActions/RadArcheryCrossbow*.lua"
  - "42/media/lua/client/RadArcheryCrossbow*.lua"
  - "42/media/AnimSets/player/actions/*Crossbow.xml"
---

# The crossbow: a vanilla rifle with a two-step reload

`Base.RadCrossbow` is loot-only, rifle-posed and **not a bow**. R once **cocks** it (stand still;
the arms tire), R again **loads** a bolt (walking is fine), and R on a loaded crossbow **unloads**
the bolt and leaves it cocked. Aim, fire, idle and walk are vanilla's rifle nodes, and the stats
are vanilla `MSR7T_Rifle`'s (`weapon.txt:19566`). It fires 11 bolts that mirror the 11 shootable
arrows, with 10 Broken twins (the Firecracker Bolt shares the Fletched Bolt's) -- **22 items**.
**Shipped 2026-10-20, verified in single player and on a dedicated server with a second player
watching** (`2026-10-18-crossbow-plan.md`, its `## Verification` section). It is a rebuild, not
a revert: the 2026-08 crossbow was deleted on purpose (`memory-project-history.md`).

## Two predicates: `Launchers` and `Bows`

The crossbow is in `RadArchery.Crossbows`, **never in `RadArchery.Bows`** or any bow table
(`BowNockMs`, `BowStrain`, `BowArcheryScaling`, `BowReloadAnim`, `StrainBowFamilyStems`).
`RadArchery.Launchers` is derived as bows ∪ crossbows, and a handler joins the crossbow only by
testing `Launchers` (or `RadArchery.isLauncher`). Putting it in `Bows` with exclusions would have
pulled it into ~20 handlers by default, including Archery XP, the bow aim nodes
(`RangedType = "bow"`) and the wrong muzzle axis.

| Serves the crossbow (`Launchers`) | Does not (`Bows`, and why) |
|---|---|
| damage/crit sync (`RadArcheryBow.lua`), client shot-ammo spend, recovery/break/lodge, target and miss (client + server), target highlight, muzzle-flash suppression, rack door (`x`), reload-press swallow, repair modal | bow anim gate (crossbow stays `RangedType = "none"`), anim health check, off-hand nocked display, unequip/un-nock door (a loaded crossbow keeps its bolt), prone, vehicle, strain draw/hold, Archery aiming, Archery XP, nock XP, nock-speed curve, traits, bow fire sound |

**No Archery at all.** A crossbow hit on an Archery Target still lodges and credits, but
`resolveTargetHit` gates the Archery XP on `RadArchery.Bows` (`RadArcheryTarget.lua`). Aiming XP
and the AimingPerk modifiers are vanilla's.

**Range goes through `RadArchery.launcherRange`**, never `effectiveBowRange`, which returns nil for
a type absent from `BowArcheryScaling` -- the target raycast would never hit and a missed bolt
would vanish. `CrossbowRange` duplicates the script's `MaxRange`; `bow-balance-test.lua` compares.

## State: a modData flag plus the ammo count

`cocked` is `item:getModData().RadArchery_cocked` (`RadArchery.CrossbowCockedKey`). The chamber
fields cannot carry it: with `HaveChamber = FALSE` the only fire gate is `ammo > 0`, and using
`roundChambered` as "cocked" would let a cocked-empty crossbow fire and make `onShoot` re-chamber
ammo it does not have (`ISReloadWeaponAction.lua:408-423, 493-521`).

- `RadArchery.crossbowState(cocked, ammo)` is pure: `loaded` if `ammo > 0`, else `cocked` if the
  flag, else `uncocked`. **Ammo wins**, so an inconsistent save can never produce an unfireable
  state. Loaded implies cocked.
- Written only on the authoritative host (`not isClient()`) at `cockFinished`, then
  `syncHandWeaponFields` -- the same owner-only channel `RadArchery_loadedArrow` rides
  (`arrow-nocking.md`).
- **The shot clears it on EVERY host**, client included (`RadArcheryCrossbow.lua`,
  `OnWeaponSwingHitPoint`). `SyncItemFieldsPacket` on a condition loss wipes and replaces the
  server's modData with the client's, so a client still holding `cocked = true` would hand the
  server a free cock (the durability trap, `arrow-nocking.md`).
- `JamGunChance = 0` and no `RackAfterShoot`, so vanilla's auto-rack never queues.

**Bolts ride the arrow's modData key.** The loaded bolt is `RadArchery_loadedArrow`, so
`RadArchery.loadedArrow`, the sticky pick and every recovery consumer are reused unchanged.
`loadedArrow`'s last-resort fallback is launcher-aware (`CrossbowBolts.fletched` for a crossbow),
or an unresolved crossbow would lodge an **arrow**.

## Bolts: a parallel table, one AmmoType

`RadArchery.CrossbowBolts` is a separate table, not rows in `BowArrows`: four tests and the bow
radial iterate `BowArrows`, and mixing bolts in breaks or silently widens all of them.
`ArrowByItemKey` stays **arrows only**, so no bow door can offer or nock a bolt, and
`RadArcheryNockAction:initVars` refuses any `arrowType` absent from it. Derived beside it:
`BoltByItemKey`, `AmmoByItemKey` (arrows ∪ bolts, read only by `loadedArrow`), `BrokenToBoltKey`,
and `BrokenToAmmo` (broken full type → row, the repair roster).

- **One AmmoType** `radarchery:crossbow_bolt` → `Base.RadFletchedBolt`, **one registrar**
  `RadTracerCrossbowBolt` (`ammo-types.md`). The weapon's AmmoType only anchors the tracer and the
  fallback; the real bolt is the modData key.
- **No tag** on any bolt or Broken bolt (`item-tags.md`): not quiver-admissible, never an arrow
  recipe input. **No quiver, no packs.**
- **Damage** is a compressed ladder: `1 + (arrowMulti / 0.4 − 1) × BoltDamageCompression`,
  `BoltDamageCompression = 1/9`. The Fletched Bolt is exactly an MSR7T, the Broadhead Carbon Bolt
  1.5×, the Carved 0.92×; the arrows' order and ties carry over. `critMulti = 4.0` on every row,
  equal to the script's `CritDmgMultiplier`. **Grip:** `GripCrossbow = 1.0` -- no off-hand display
  arrow, so the engine's one-handed halving the bows pay never applies (`bow-damage-model.md`).
- **Recovery** reuses each arrow's `sandboxKey` and `recoverChance`: zero new sandbox options.
- **Art is the arrows'** by decision: each bolt's `StaticModel`/`WorldStaticModel` is its arrow's.
- **Recipes:** 8 slow + 8 Fast twins (`generate-bowyer-fast-recipes.py`) + `RigFirecrackerBolt`.
  The Carved Bolt has none, as the Carved Arrow has none.

## The 13 held looks: a synced anim variable

**Index order, frozen once saves exist:** 0 uncocked, 1 cocked, then carved 2, fletched 3,
firecracker 4, stoneTipped 5, boneTipped 6, metalTipped 7, pinpointCarbon 8, bodkin 9,
broadhead 10, bulletPointCarbon 11, broadheadCarbon 12 (`lookIndex` on each row). Reordering
`WeaponSpritesByIndex` after release changes every saved crossbow's look.

**There is no replicated lever for "this held item changed model".** `SyncHandWeaponFieldsPacket`
goes to the owner only and does not carry `modelIndex`; observers learn an item at equip, from the
server's copy (`EquipPacket.java:44-85`); a server-side re-equip flushes to the owner only
(`IsoGameCharacter.java:9354-9357`), so it refreshes nobody.

So (`RadArcheryCrossbowLook.lua`): the **owner** derives the index from item state each
`OnPlayerUpdate` and writes it to the synced variable `RadArcheryCrossbowLook`
(`animation-variable-sync.md`); **every client** applies it to its own copy of that player's
crossbow with `setModelIndex` + `resetEquippedHandsModels`, observers by polling
`getOnlinePlayers()` from `OnTick` every `CrossbowLookPollTicks` (5), because `OnPlayerUpdate`
never fires for a remote player. The server needs nothing: its stale `modelIndex` is overwritten by
each observer's poll. **Verified on a watcher 2026-10-20.**

- `WorldStaticModelsByIndex` is 13 × uncocked and `IconsForTexture` 13 × `Crossbow_Standard`: a
  dropped crossbow never shows a state, and `synchWithVisual`'s unguarded icon `get` needs the
  list as long as `WeaponSpritesByIndex` (`muzzle-attachment-audit.py` checks the lengths).
- **Meshes (mechanism B):** `Crossbow_Standard_Uncocked`, `_Cocked`, and one `_Loaded` shared by
  all 11 loaded blocks. Per-bolt looks on the crossbow are a separate feature, not more meshes.

## The three actions

`RadArcheryCrossbowCockAction` and `…LoadAction` derive `ISReloadWeaponAction`;
`…UnloadAction` derives `ISUnloadBulletsFromFirearm`. All three live in `shared/TimedActions/`
(`NetTimedAction` resolves the global by name on the server) and **override every method that
matters, `complete()` included**, so no Gunworks or Hot Brass wrapper on the base class is
reached (`arrow-nocking.md`); `isValid` and `getDuration` are inherited.

- **Variables before `setActionAnim`.** `PlayerActionsState.setParams` captures the action's anim
  variables when the sub-state is entered (`PlayerActionsState.java:92-113`), so
  `WeaponReloadType` and `isRacking` / `isLoading` / `isUnloading` are written first. Observers
  saw all three clips on the server.
- **Authority is `initVars`**, which runs on all three hosts and sets `self.refused` (cock: not
  uncocked; load: not cocked-empty, no bolt, Firecracker Bolt without an igniter, or seated).
- **Timing:** clips `Bob_RadNock_Crossbow` (cock, 2000 ms) and `Bob_RadReload_Crossbow` (load,
  1000 ms); unload plays the load clip reversed. `stepMs = crossbowStepMs(clipMs, ReloadSpeed)` =
  `clipMs / speed − CrossbowBlendOutMs (200)`, floor 100 ms, computed **once** in `initVars` and
  emulated on the server with `emulateAnimEventOnce`. Never `getReloadTime`, which divides by speed
  itself (`reload-speed.md`). `reload-timing-audit.py` re-derives both clip lengths from the `.glb`.
- **Speeds** are vanilla's `setReloadSpeed`: cock the racking branch, load the loading branch.
  **Reloading XP** on load only, the vanilla block under `not isClient()`.
- **Cock is stand-still and whole-body:** `CockCrossbow.xml` binds `Bip01`; an action node with no
  `m_SubStateBoneWeights` plays only on head, neck and arms (`AnimNode.java:167-173`). The load
  node keeps the default set so the legs still walk.
- **Watchdogs on Cock and Load only.** A missing clip means no end event, ever. **Unload carries
  none on purpose**: the un-nock watchdog fired in SP for an unknown cause
  (`unnock-watchdog-recurve-bug`), and Unload reuses the Load clip, whose watchdog catches it first.

**Cock strain** (`muscle-strain.md`): `CrossbowCockStrain.RadCrossbow = 4.2`, through
`strainCockImpulse` with Archery passed as 0, on the **left** arm (`CrossbowStrainParts`) with the
0.1 off-hand share on the right. About **10 cocks to the Pain moodle** at Strength 5. Applied
inside the action on both copies -- no client command. Script `StrainModifier = 0`, or vanilla's
per-shot firearm strain would land on top.

## The doors

- **Tap R / RB:** `beginAutomaticReloadBow` dispatches a crossbow to
  `RadArchery.CrossbowSelect.tapReload` first and **never calls through**, so neither Gunworks'
  wrapper nor vanilla's `ammo >= max` early return is reached. Uncocked → cock, cocked → load the
  auto-pick (strongest carried, `CrossbowBoltPreference`, Firecracker never auto-picked), loaded →
  unload.
- **Hold R:** `fillMenuBow` dispatches to `CrossbowSelect.fillMenu`.
- **Inventory context menu:** three `installTableHook`s on `ISInventoryPaneContextMenu`.
  `doBulletMenu` offers **"Cock crossbow"** on an uncocked crossbow (vanilla only ever offered
  "Insert … into", which would load an uncocked one); `onLoadBulletsIntoFirearm` and
  `onUnloadBulletsFromFirearm` route to our doors, because vanilla's unload returns
  `getAmmoType()`'s item (a Fletched Bolt) whatever is loaded. **One hook per field** -- a second
  `installTableHook` on a hooked field cycles (`RadArcheryHookGuard.lua`).
- **`x` and R mid-step:** `RadArcheryRack.lua` and `RadArcheryReload.lua` carry crossbow branches
  keyed on `RadArchery.crossbowPhase`, with the bows' swallow-plus-tail shape.
- Doors refuse seated; the action is the authority, the door is courtesy.

## Muzzle, sound, loot, repair

- **Muzzle** is the vanilla long-gun frame, bore along `Bip01_Prop1` **+Y** (bows: −Z):
  `0 0.4968 0` / `-90 0 180`, identical on all 13 blocks (`muzzle-attachment.md`). The crossbow
  has no `MuzzleFlashModelKey`, so no flash model draws; the 18-tile flash *light* is put out by
  `RadArcheryMuzzleFlash.lua` like a bow's (`muzzle-flash.md`).
- **Fire sound:** `BowRelease`, played locally by `RadArcheryCrossbowFireSound.lua`. Kept by
  decision; `CrossbowFireSound` is the one place to change it.
- **Loot** (`RadArcheryLoot.lua`): the crossbow at **0.25 ×** the light compound's weight in each
  bow list, except shelving, garages and the two lists RadGunMod caps (`PawnShopGuns`,
  `GunStoreRifles`); in containers, vehicles and outfits. Bolts ride with it at a multiple of the
  crossbow's weight: Fletched 4, Metal Tipped 2, Pinpoint Carbon 1 (`loot.md`).
- **Repair:** one self-donor fixing block, `Maintenance = 1`, no Archery gate (`bow-repair.md`).
  Broken bolts repair through the Arrow Repair Modal via `BrokenToAmmo`.

## Not yet observed

The four-mod pass named in the plan (Hot Brass, Gunworks, TacHold, 3D Gun Racks with the crossbow
reloading on exactly two presses) is designed for, not recorded as observed. If a reload with one
of those mods misbehaves, start from the door table above: every crossbow door is ours and never
calls through.
