---
paths:
  - "42/media/scripts/crossbows/**"
  - "42/media/scripts/ammo/Bolt_*.txt"
  - "42/media/scripts/models/RadArcheryBoltModels.txt"
  - "42/media/scripts/crafting/RadArcheryBoltRecipes.txt"
  - "42/media/scripts/crafting/RadArcheryFastBoltRecipes.txt"
  - "42/media/scripts/literature/RadArcheryUnidentifiedFlyingBolts.txt"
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

## Three predicates: `Launchers`, `Bows` and `weaponUsesArchery`

The crossbow is in `RadArchery.Crossbows`, **never in `RadArchery.Bows`** or any bow table
(`BowNockMs`, `BowStrain`, `BowArcheryScaling`, `BowReloadAnim`, `StrainBowFamilyStems`).
`RadArchery.Launchers` is derived as bows ∪ crossbows, and a handler joins the crossbow only by
testing `Launchers` (or `RadArchery.isLauncher`). Putting it in `Bows` with exclusions would have
pulled it into ~20 handlers by default, including Archery XP, the bow aim nodes
(`RangedType = "bow"`) and the wrong muzzle axis.

| Serves the crossbow (`Launchers`) | Does not (`Bows`, and why) |
|---|---|
| damage/crit sync (`RadArcheryBow.lua`), client shot-ammo spend, recovery/break/lodge, target and miss (client + server), target highlight, muzzle-flash suppression, rack door (`x`), reload-press swallow, repair modal | bow anim gate (crossbow stays `RangedType = "none"`), anim health check, off-hand nocked display, unequip/un-nock door (a loaded crossbow keeps its bolt), prone, vehicle, strain draw/hold, nock XP, nock-speed curve, bow fire sound |

**Archery is a third predicate, behind a sandbox toggle.** `RadArchery.weaponUsesArchery(weapon)`
(`RadArcheryRegistry.lua`) is true for every bow, and for the crossbow only while the boolean
option `RadArchery.CrossbowUsesArchery` is on -- **default off**, added 2026-10-21
(`2026-10-21-crossbow-uses-archery-plan.md`). The pure half is
`RadArchery.usesArchery(type, crossbowOn, slingshotAimingOn)` (the third flag is the slingshot's
own option, `slingshot.md`; it never changes the crossbow's answer);
`RadArchery.getCrossbowUsesArchery()` is the only place the `SandboxVars` key is spelled, and only
a literal Lua `true` reads as on. **`weaponUsesArchery` has three callers**: the XP hook and the
Archery Target below, and the slingshot's branch of the aiming fold. **The crossbow's own fold is
not one of them** -- `scaleCrossbow` tests its type and reads `getCrossbowUsesArchery()` directly
(`RadArcheryAiming.lua`), which is equivalent for a crossbow. The nock calls neither: there is no
crossbow nock XP. The three crossbow sites:

| Site | Option off (default) | Option on |
|---|---|---|
| `OnWeaponHitXp` wrapper + `OnHitZombie` award (`RadArcheryXP.lua`, via `weaponUsesArchery`) | vanilla Aiming XP | Archery XP as a bow hit, Aiming suppressed (`archery-skill-xp.md`) |
| `resolveTargetHit` (`RadArcheryTarget.lua`, via `weaponUsesArchery`) | lodges, no Archery XP | lodges, Archery XP, target cap applies |
| aiming fold (`RadArcheryAiming.lua` `scaleCrossbow`, via `getCrossbowUsesArchery()` directly) | script `AimingPerk*` written back | Archery mirrors Aiming (`archery-skill-aiming.md`) |

The fold is not gated by `Bows` at all: it runs on any type with a `BowArcheryScaling` row, and
the crossbow, which has none, gets its own branch (`scaleCrossbow`). **Never give it a row** -- the
table feeds bow-only roster checks and `effectiveBowRange`. Nock XP, the nock curve, strain and
Reloading are untouched either way: cock and load keep vanilla Reloading XP and timing. **Verified
2026-10-21 in SP and on a dedicated server** (XP paid by the server, the client reading the
server's option). The option parses at startup only, so flipping it needs a full restart.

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
- **Damage** is a literal `damageMulti` per row (2026-10-29), on the unchanged MSR7T script:
  Fletched and Firecracker 0.60, Metal-Tipped 0.72, Stone- and Bone-Tipped 0.78, Bodkin 0.95,
  Broadhead and Pinpoint Carbon 1.00, Bullet Point Carbon 1.45, Broadhead Carbon 1.50. Non-crit
  torso shots to kill a facing Normal zombie (real health 180-210, `bow-damage-model.md`) are
  **5 / 4 / 3 / 2 by tier**; 1.00 is the rifle itself (3 body, 1 head). **The two carbon bolts
  beat the MSR7T on body shots (2 against 3) on purpose**, by user decision 2026-10-21, so the
  floor is 2 body / 1 head. The Carved Bolt (0.9167, 3 / 1) was left out of the retune. The
  arrows' order and ties carry over, and `bow-balance-test.lua` pins the table. The old compressed
  ladder (`BoltDamageCompression`) is gone. `critMulti = 4.0` on every row,
  equal to the script's `CritDmgMultiplier`. **Grip:** `GripCrossbow = 1.0` -- no off-hand display
  arrow, so the engine's one-handed halving the bows pay never applies (`bow-damage-model.md`).
- **Recovery** reuses each arrow's `sandboxKey` and `recoverChance`: zero new sandbox options.
- **Models are the bolts' own** (2026-10-20): ten `model` blocks in
  `scripts/models/RadArcheryBoltModels.txt`, named by item id, on nine `Bolt_*.fbx` meshes with
  the arrow twins' PNGs (the carbon bolts use `Arrow_Carbon`). The Carved Bolt is `Bolt_Fletched`
  with `Arrow_Carved.png`, the Firecracker Bolt draws `RadFletchedBolt`, and each Broken bolt its
  intact twin's block. `StaticModel` == `WorldStaticModel` on all 21, or a bolt on the rail or in a
  zombie is invisible (`models-and-icons.md`). **Icons are still the arrows'**, by decision.
- **Recipes:** 8 slow + 8 Fast twins (`generate-bowyer-fast-recipes.py`) + `RigFirecrackerBolt`.
  The Carved Bolt has none, as the Carved Arrow has none.

## 13 synced look values over 2 model indexes

**Look index order, frozen once saves exist:** 0 uncocked, 1 cocked, then carved 2, fletched 3,
firecracker 4, stoneTipped 5, boneTipped 6, metalTipped 7, pinpointCarbon 8, bodkin 9,
broadhead 10, bulletPointCarbon 11, broadheadCarbon 12 (`lookIndex` on each row). The look index
is what is synced and what keys `crossbowBoltByLookIndex`; it is **not** a model index.

**Only 2 model indexes exist** (since 2026-10-20): 0 `RadCrossbow_Uncocked`, 1 `RadCrossbow_Cocked`.
`RadArchery.crossbowModelIndex` (pure, `RadArcheryRegistry.lua`) maps look -> model: 0 -> 0,
1..12 -> 1, anything that is not a look index -> nil. `applyLook` passes the **model** index to
`getModelIndex`/`setModelIndex` and the full **look** index to `crossbowBoltByLookIndex`; a nil
model changes nothing. Reordering the 2 models, or any look value, after release changes every
saved crossbow's look. **A hand-written `setModelIndex(lookIndex)` throws**: the held model is
`weaponSpritesByIndex.get(modelIndex)`, unguarded (`HandWeapon.java:2257-2263`), so any index
past 1 is an `IndexOutOfBounds` at render. The same holds for saves: the model index is saved
with the item, so a crossbow saved loaded (model index 2..12) by a pre-collapse test build throws
at load -- accepted, test worlds only (`2026-10-20-crossbow-two-model-collapse-plan.md`).

**There is no replicated lever for "this held item changed model".** `SyncHandWeaponFieldsPacket`
goes to the owner only and does not carry `modelIndex`; observers learn an item at equip, from the
server's copy (`EquipPacket.java:44-85`); a server-side re-equip flushes to the owner only
(`IsoGameCharacter.java:9354-9357`), so it refreshes nobody.

So (`RadArcheryCrossbowLook.lua`): the **owner** derives the look index from item state each
`OnPlayerUpdate` and writes it to the synced variable `RadArcheryCrossbowLook`
(`animation-variable-sync.md`); **every client** applies it to its own copy of that player's
crossbow, mapped to a model index, with `setModelIndex` + `resetEquippedHandsModels`, and puts
that look's bolt on the rail; observers by polling
`getOnlinePlayers()` from `OnTick` every `CrossbowLookPollTicks` (5), because `OnPlayerUpdate`
never fires for a remote player. The server needs nothing: its stale `modelIndex` is overwritten by
each observer's poll. **Verified on a watcher 2026-10-20.**

- **All three by-index lists are 2 long:** `WeaponSpritesByIndex` Uncocked;Cocked,
  `WorldStaticModelsByIndex` 2 × uncocked, `IconsForTexture` 2 × `Crossbow_Standard`. A dropped
  crossbow never shows a state, and `setModelIndex` -> `synchWithVisual`'s unguarded icon `get`
  needs the icon list as long as `WeaponSpritesByIndex` (`muzzle-attachment-audit.py` checks the
  lengths; `loaded-arrow-test.lua` pins the 2 entries and that `crossbowModelIndex` stays in range).
- **Meshes (mechanism B):** two model blocks, `RadCrossbow_Uncocked` (`Crossbow_Standard_Uncocked`)
  and `RadCrossbow_Cocked` (`_Cocked`). The 11 `RadCrossbow_Loaded_*` blocks were byte-identical
  copies of Cocked and were **deleted** 2026-10-20; every loaded look is the Cocked block plus the
  rail bolt. The baked-bolt `Crossbow_Standard_Loaded.fbx` is retired too: the bolt on the rail is
  a separate prop, below, so it can be the bolt actually loaded. **Verified 2026-10-20** in SP and
  on a dedicated server with a watcher: uncocked, cocked and all 11 loaded looks unchanged.

## The loaded bolt: a local attached item on the rail

A loaded crossbow shows **that** bolt's own model on its rail, to the owner and to every watcher.
**Verified 2026-10-20 in SP and on a dedicated server with a second player watching**, all 11
bolts (`2026-10-20-crossbow-bolt-meshes-plan.md`, its `## Verification` section).

**The lever is the engine's attached-item list, edited locally on every client.**
`ModelManager.DoCharacterModelEquipped` draws every `getAttachedItems()` entry from its
`getStaticModelException()` on the location's `attachmentName`, with no inventory gate
(`ModelManager.java:623-629`). So each client puts a display bolt (built once per player per bolt
with `instanceItem`, never in any inventory) at `RadArchery.CrossbowBoltLocation`
(`"zRadBolt Rail"`) with **`player:getAttachedItems():setItem(location, item|nil)`** -- a pure
list edit: no network, no event (`AttachedItems.java:40-62`).

- **Never `setAttachedItem` / `removeAttachedItem` for this location.** On an MP client both send
  (`IsoGameCharacter.java:3902-3929`; remove routes through set). The packet carries the item's
  container and id; a display bolt has neither, so the server resolves `null`, clears the slot and
  **relays the clear to everyone else** -- the owner would see the bolt and nobody else would.
- **The driver is the look index**, not a new signal. Every client already reads the synced
  `RadArcheryCrossbowLook` variable to set the held model (above); `RadArcheryCrossbowLook.lua`
  maps the same index to a bolt row (`RadArchery.crossbowBoltByLookIndex`) and applies the bolt in
  the same pass, owner from `OnPlayerUpdate`, observers from the `OnTick` poll.
- **Registration is client-only** (`RadArcheryCrossbowBoltLocation.lua`). Nothing ever sends the
  bolt, so the server never holds it and never resolves the location; a join packet writes the
  server's own list, which has none. An unregistered location **throws** from `setItem` and
  `getItem` (`AttachedLocationGroup.java:64-76`), so the location is read back after binding and
  `RadArchery.boltDisplayReady` gates every apply. `AttachedLocations.Reset()` empties the group
  on a Lua reset and on exit to menu (`Core.java:3918`, `IngameState.java:982`); `OnGameBoot` and
  `OnGameStart` re-register. Expect `bolt display: zRadBolt Rail ready` in `console.txt`.
- **Compare against the engine's own list, every pass**: `getAttachedItem(location) == want`
  before any write, so a list something else changed heals on the next tick and a steady state
  writes nothing. A hotbar attach touches only its own location and cannot clear ours.
- **Death:** an SP corpse copies the attached list (`IsoDeadBody.java:326`), so
  `OnCharacterDeath` (which fires before `becomeCorpse`) clears the bolt. An MP corpse skips a
  non-inventory item on its own. Observed: no bolt on the corpse.
- **Two constants:** `RadArchery.CrossbowBoltLocation = "zRadBolt Rail"` and
  `RadArchery.CrossbowBoltAttachment = "Bip01_Prop1"`, the character attachment the held weapon is
  bound to (`ModelManager.java:703`).

**The rail block lives only on the ten bolt blocks; the arrows carry none.** The bolt's placement
is the item model's own `attachment Bip01_Prop1` block (bone x character attachment x the item
attachment of the same name, `AnimatedModel.java:1461-1479`); a missing block draws the bolt at
identity on the bone, silently. All ten carry the same values, tuned in game on `RadFletchedBolt`
on 2026-10-20 and fanned out by text edit with no per-bolt exception: `offset = 0.0000 0.0087
0.0403`, `rotate = 0.0000 0.0000 0.0000`. `loaded-arrow-test.lua` asserts the rail is on every
bolt block and on no arrow block.

**Accepted, by decision:** a back-worn or dropped loaded crossbow shows cocked-empty (no bolt).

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
  **One exception:** a reader of the field guide cocks at that speed divided by
  `CrossbowCockMagTimeFactor` (below). Load and unload are never touched.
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

## The field guide: a faster cock

`Base.RadMagazineUnidentifiedFlyingBolts` ("Unidentified Flying Bolts", an Unknown Lifeform field
guide) is read once and makes the cock clip play in **0.65x the time, for good**. **Shipped
2026-10-21, verified in SP and on a dedicated server with a second player watching**
(`2026-10-21-unidentified-flying-bolts-plan.md`, its `## Verification` section). It is not a
recipe magazine and has no gate (`bowyer-magazines.md`).

- **The lever is one write, between `setReloadSpeed` and the step read.**
  `RadArcheryCrossbowCockAction:initVars` calls `ISReloadWeaponAction.setReloadSpeed(char, true)`,
  then `RadArchery.applyCrossbowCockMagazine(char)`, then computes `stepMs` from the variable.
  The glue divides `ReloadSpeed` by `RadArchery.CrossbowCockMagTimeFactor` (0.65) for a reader.
  `start()` runs `initVars` before `setActionAnim` and `serverStart()` runs it too, so the clip
  (`CockCrossbow.xml`'s `m_SpeedScale` is `ReloadSpeed`), the server's emulated step and the
  observers all take that one value. Moved before `setReloadSpeed` it is overwritten; moved after
  the step read the server's `cockFinished` and the clip disagree. `reload-timing-audit.py` pins
  the order.
- **It cannot compound.** `setReloadSpeed` ends with an absolute `setVariable("ReloadSpeed", ...)`
  (`ISReloadWeaponAction.lua:113`), so every `initVars` starts from a fresh base.
- **Observers needed no sync code.** `PlayerActionsState.setParams` captures `ReloadSpeed` for the
  local owner and re-applies it on the remote side when `PerformingAction == "Reload"`
  (`PlayerActionsState.java:120`, `:143-145`; jar-confirmed). The cock already uses
  `CharacterActionAnims.Reload`. Never `addVariableToSyncList` it: that adds a second writer.
  **Observed:** the watcher saw the shorter clip.
- **The step falls a little more than 35%** (38-41%), because the 200 ms blend-out is real time,
  not scaled (`reload-speed.md`). The factor sits in the SPEED argument of `crossbowStepMs`, so
  nothing divides twice and `CrossbowCockClipMs` stays its first argument. Computed from the
  constants and pinned by `bow-reload-test.lua`; the in-game pass confirmed it by eye, with no
  stopwatch figures recorded:

  | Reloading | rack speed | clip play, unread -> read | step (cocked), unread -> read | clip speed read |
  |---|---|---|---|---|
  | 0 | 0.80 | 2500 -> 1625 ms | 2300 -> 1425 ms | x1.231 |
  | 5 | 1.00 | 2000 -> 1300 ms | 1800 -> 1100 ms | x1.538 |
  | 10 | 1.20 | 1666.7 -> 1083.3 ms | 1466.7 -> 883.3 ms | x1.846 |
  | 10 + ammo strap | 1.38 | 1449.3 -> 942.0 ms | 1249.3 -> 742.0 ms | x2.123 |

  The 100 ms step floor never engages. The arms finish the motion; nothing is cut off.
- **Read state is a synthetic marker**, `RadArchery.CrossbowCockMagMarker =
  "RadArcheryUnidentifiedFlyingBoltsLearned"`, the magazine's only `LearnedRecipes` entry, read
  with `getKnownRecipes():contains` (`RadArchery.isCrossbowCockMagKnown`), never `isRecipeKnown`.
  **The marker and the item id are frozen once saves exist**: a rename resets every reader.
- **The server's own known list holds the marker after a read.** With `RadArchery.Debug` on, the
  dedicated server printed `crossbow cock: field guide read=false ... 0.800 -> 0.800
  (server=true)` before the read and `read=true ReloadSpeed 0.800 -> 1.231 (server=true)` after
  (`ISReadABook:complete` runs `ReadLiterature` on the server too). Relog and a server restart
  keep it. If a server ever prints `read=false` after a read, the tell without logs is the cock
  animation ending about 0.9 s before the crossbow reads cocked.
- **The tooltip is vanilla's.** `Literature.DoTooltip` prints "Teaches: %1" per `LearnedRecipes`
  entry through `Translator.getRecipeName`, which falls back to the raw name, so the marker has a
  `Recipes.json` key in all six languages ("Cocking the crossbow takes much less time"), and
  "Already read." / "Not been read" come free. The credit to Unknown Lifeform is the item's own
  `Tooltip = Tooltip_RadMagazineUnidentifiedFlyingBolts` (`translations.md`), never a comment.
- **Stacking:** multiplicative on top of whatever `setReloadSpeed` produced (Reloading, ammo
  strap). `CrossbowUsesArchery` and the traits do not touch it. **Strain per cock is unchanged**
  (`applyCockStrain` reads `CrossbowCockStrain`, not the step): the magazine buys time, not
  stamina. The watchdog and the "Not cocked" message need nothing; the watchdog reads the
  shortened `self.stepMs`. Fixed, no sandbox option.
- **Art is vanilla's, by name:** `Icon = Magazine_StrangeHistory`, `StaticModel = Magazine`,
  `WorldStaticModel = ArmorMag6`. No asset is shipped. Loot: `loot.md`; Handbook:
  `archery-handbook.md`.
- **Testing needs a fresh character with Know All Recipes OFF**, as for the Bowyer magazines.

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
  `0 0.4968 0` / `-90 0 180`, identical on both blocks (`muzzle-attachment.md`). The crossbow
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
- **Sight band** (2026-12-11): the script ships the MSR7T's `MinSightRange = 2` /
  `MaxSightRange = 10.0`; omitted, the instance's band was 0 / 0 and accuracy fell off past about
  5 tiles. `scaleCrossbow` writes it every tick from `RadArchery.crossbowSightRange`: with
  `CrossbowUsesArchery` on, Archery mirrors Aiming (`2 x (1 - L/30)` / `10 x (1 + L/30)`, so
  1.67 / 11.67 at Archery 5, observed); off, the script's 2 / 10 is written back and the engine
  scales it by Aiming as for the rifle. `RadArchery.CrossbowSight` duplicates the script and
  `bow-balance-test.lua` pins both to vanilla (`archery-skill-aiming.md`, *Sight range*).

## The cock-interrupted message

A cock that ends without completing shows a red **"Not cocked"** halo over the acting player
(`IGUI_RadArchery_CrossbowNotCocked`), behind one **Options -> Mods** tick box, default on.
Verified SP and on a dedicated server with a watcher, 2026-10-21.

- **The cue is the end of `RadArcheryCrossbowCockAction:stop()`.** `stop()` runs for every cancel
  (walk, aim, manual cancel, queue clear, unequip via `isValid`, the watchdog `forceStop`) and
  never on success, which goes through `perform` (`IsoGameCharacter.java:9712-9730`,
  `:6135-6195`). The call sits **after** `ISBaseTimedAction.stop`, so a throw cannot skip
  `resetQueue()`.
- **Skipped when `self.refused`**: `start()`'s `forceStop` behind a door refusal (already
  cocked/loaded, seated) is a race guard, not a cancel, and the crossbow is not uncocked.
- **Client only.** The server's copy is a `NetTimedAction`, whose `stop()` calls the Lua
  `serverStop`, not `stop` (`NetTimedAction.java:108-118`). The handler,
  `RadArchery.onCrossbowCockStopped`, lives in `client/RadArcheryCrossbowMessages.lua`, so the
  shared action calls it nil-guarded and never `require`s it. That matters:
  `HaloTextHelper.addBadText` on `GameServer.server` also sends a `HaloText` packet to the player
  (`HaloTextHelper.java:155-174`), bypassing their own option. Its arity-2 overload is used; no
  cooldown is needed because `HaloTextHelper` drops a line already on screen or queued.
- **Stale-copy guard:** the halo is raised only if the crossbow still reads `uncocked`, so an MP
  cancel landing after the server completed the cock says nothing false.
- **`PZAPI.ModOptions` -- the mod's first use.** `create` appends to `Data` on **every** call
  (`ModOptions.lua:247-253`), so registration is guarded by `getOptions(id)` or a `/reloadlua`
  adds a second panel. Names and tooltips are **translation keys** (`MainOptions.lua:2815-2817`).
  Register at client file scope: the Mods panel is built once at main-menu time, and
  `ModOptions:load()` writes the saved ini values onto options already registered. The reader
  treats an absent option as on. `RadArchery.ModOptionsId = "RadArcheryRestrung"` and the
  tick-box id `crossbowMsgCockFailed` are **`ModOptions.ini` keys -- frozen once released**;
  renaming one resets every player's choice. The id followed the 2026-10-27 rename from
  `RadArcheryReforged`, before any release: `load` parks a line whose id is not registered in
  `OtherOptions` and writes it back unchanged (`ModOptions.lua:292-330`), so the old line is inert. The twin uses the same id, harmless since the two
  are never enabled together.
- **Cut: a fire-attempt "Needs loading" message.** A second `Hook.Attack` listener beside
  vanilla's `attackHook` was built and dropped by decision (2026-10-21); in SP it never showed,
  and that was not diagnosed. A listener's return is ignored (`Event.java:26-66`), so one could
  never change vanilla's outcome.

## The four-mod pass

Observed 2026-10-29 on a dedicated server with a second player watching: Hot Brass Tactical
Reload (with its casing framework), Gunworks, TacHold and 3D Gun Racks enabled together. The
crossbow cocked and loaded on exactly two presses, R spam queued nothing, the bolt stayed loaded,
no casing ejected, TacHold left the rifle pose and our clips alone, and a loaded crossbow kept its
bolt through a rack round trip. If a reload with one of those mods misbehaves later, start from
the door table above: every crossbow door is ours and never calls through.

Related: [[reload-speed]], [[bowyer-magazines]], [[loot]], [[archery-handbook]],
[[slingshot-drawn-look]], [[slingshot]].
