---
paths:
  - "42/media/lua/shared/RadArcheryTarget.lua"
  - "42/media/lua/client/RadArcheryTargetShot.lua"
  - "42/media/lua/client/RadArcheryTargetHighlight.lua"
  - "42/media/lua/server/RadArcheryTargetCommand.lua"
  - "42/media/lua/server/RadArcheryTargetBuild.lua"
  - "42/media/scripts/entities/RadArcheryTarget*.txt"
  - "42/media/scripts/models/RadArcheryTargetModel.txt"
  - "42/media/RadArchery.tiles"
  - "common/media/spriteModels.txt"
---

# The Archery Target: our own hit test, modData identity, and arrows as world items

A buildable practice target (Carpentry / Furniture, Woodwork 2). Shooting it trains Archery, and
recovered arrows **stick out of its face** as world items, which the player picks back up.
Verified 2026-09-15 in single player and on a dedicated server with a second player watching.
The record is the `## Verification` section of `2026-09-14-archery-target-v3-plan.md`, and the
test sheet is `2026-09-14-archery-target-test-checklist.md`.

**Design decisions the user fixed. Do not reopen them:**
- Every aimed shot within range hits; there is no hit roll.
- Lodged arrows are world items, never a container. A container plus display props would
  duplicate arrows.
- Capacity is 20 in the face, then the base.
- The exploit ceiling below is accepted.

## The engine never offers furniture to a ranged weapon, so the hit test is ours

- **Ranged targeting only ever considers two object types** (`CombatManager.java:2400-2401`), so
  no engine event says "you hit the target". `raycastForTarget` is our own `CalcHitListWindow`
  (`CombatManager.java:2288-2328`):
  - It steps along `owner:getLookVector()`, 4 samples per tile, out to
    `RadArchery.effectiveBowRange`, the same function `RadArcheryAiming.lua` uses for
    `MaxRange`.
  - It checks each square it enters once.
  - The first target found must pass `LosUtil.lineClearCollide`, where **`true` means blocked**
    (`LosUtil.java:191`).
  - The target's `solidtrans` tile does not block its own test. `solid` would.
- **Detection is two-phase, and it has to be.** `OnWeaponSwingHitPoint` fires at
  `CombatManager.java:637`, *before* `calculateHitInfoList` (`:663`) and `setLastHitCount`
  (`:683`). Read inside the event, `getLastHitCount()` is the **previous** shot's. So
  `RadArcheryTargetShot.lua` marks the shot there and decides on the next `OnPlayerUpdate`:
  - **A zombie that took the arrow** (a client `OnHitZombie` flag, since 2026-10-06) means the
    target gets nothing. Not `getLastHitCount() > 0`: that counts a zombie before its hit roll,
    so a whiff read as a hit. A whiff with a target behind the zombie now credits the target.
  - **No target on the line** is a miss, landed by the same decide step — see `arrow-recovery.md`.
    One mark, one consumer. Never `/reloadlua` this file: two of its listeners have no removal
    guard.
  - A shove is not a shot (`isDoShove`).
  - The bow must still be the one in hand.
- **Facing plays no part in hit detection.** Back and side shots register. Facing only decides
  where and at what yaw the arrow lodges.

## Who runs what

| | SP host | MP client | dedicated server |
|---|---|---|---|
| `RadArcheryTargetShot.lua` | detects and applies | detects and **sends only** | never runs: `OnWeaponSwingHitPoint` returns early on a server (`IsoPlayer.java:6596-6598`), and `lua/client` is checksum-only there (`GameServer.java:1453`) |
| `RadArcheryTargetCommand.lua` | inert (`isServer()`) | inert | validates, then calls the mutator |
| `resolveTargetHit` | called directly | **errors if called**: it `instanceItem()`s a real arrow the server never issued | called by the command |

- **The client sends with FOUR arguments** (`sendClientCommand(player, module, command, args)`).
  Three selects the overload with no player, which credits nobody.
- **The server trusts nothing on the wire.** The bow and the arrow come from its own copy of
  the player. Checks run in this order, and each rejection logs under DEBUG:
  1. `not holding a bow`
  2. `no arrow resolvable`
  3. `malformed square`
  4. `no archery target at`
  5. **its own raycast must land on the claimed square** (`the server's raycast found no
     target` / `landed on …`)
  6. `rate limit`, with the floor at `RadArchery.bowNockMs`
- **On the 2026-09-15 server run,** 16 claims were credited, each preceded by the server's own
  HIT. 11 forged or out-of-position claims were rejected: aimed away, a different target, no
  bow, malformed.
  - **The `no archery target at` and `rate limit` branches were never exercised in game.** They
    are built; they have not been seen firing.
- **The exploit ceiling, accepted:** a client standing in range and aimed at a target can send
  claims without shooting. Each is credited at no faster than the nock speed, and each spawns
  the loaded arrow type. The server cannot tell a real release from a forged one, because it
  never sees the shot.

## Identity is modData, never the sprite

`RadArcheryTargetBuild.lua`'s `OnCreate` hook writes `RadArchery_Target = true` and
`RadArchery_TargetFacing` onto the built object. `isTargetObject` reads **only** the marker.

- **No tile is ours alone.** A Brush Tool placement of `radarchery_target_01_*` has the sprite
  but no marker, and it is correctly **not** a target.
- modData persists on its own (`IsoObject.save`, `IsoObject.java:1483-1486`).

## Facing: the tile's own property, never `getDir()`

- **Primary:** `object:getSprite():getFacing()` (`IsoSprite.java:2093-2111`) reads each of the
  four tiles' own `Facing` property, live, on every host. Nothing needs syncing.
- **Fallback:** the modData copy of `params.facing`. **`params.facing` is always lowercase**,
  because `SpriteConfigManager` lowercases face names centrally (`SpriteConfigManager.java:432`),
  so `OnCreate` stores it through `string.upper`.
- **Never `object:getDir()`.** The field defaults to `N` (`IsoObject.java:203`), and a built
  entity never sets it.

## Lodged arrows: the placement traps

`resolveTargetHit` calls `square:AddWorldInventoryItem(item, x, y, zoff)`. Pass the **object**,
never the type string; the offsets are sub-tile (`arrow-recovery.md`, same call, same two
traps). In face mode, it then:
1. calls `obj:setExtendedPlacement(true)` on the world object;
2. calls `item:setWorldXRotation` / `setWorldZRotation` on the item;
3. on a server, calls `obj:syncExtendedPlacement()`.

- **Two different flags, and only one is ours.**
  - The object-level `extendedPlacement` stops `fixPlacedItemRenderOffsets` from snapping the
    arrow's `zoff` back to a floor-stack height (`IsoGridSquare.java:10613`). That is its
    entire job.
  - The item-level `doingExtendedPlacement` belongs to the debug drag editor
    (`WorldItemModelDrawer.java:113`). **Never set it.**
  - Pitch and yaw render through the ordinary atlas path either way.
- **An offset of exactly `0.0` is re-randomised** by the `IsoWorldInventoryObject` constructor,
  each axis on its own (`IsoWorldInventoryObject.java:85-91`). The face's out axis sits at 0 or
  1, so every face offset is clamped to `0.01`–`0.99` (`subTile`). The base spots must never
  contain an exact 0 either.
- **A negative `worldZRotation` is re-randomised** when the object is rebuilt
  (`IsoWorldInventoryObject.java:70-77`), so yaw is normalised into `0`–`360`.
- **Yaw is a lookup table, found in game, not a formula:** `TargetFaceYawByFacing = { N = 0,
  E = 90, S = 180, W = 270 }`, ±15 jitter.
  - A world item's `worldZRotation` is a different coordinate system from a tile model's
    `rotate`.
  - The first derivation had N and S 180° backwards.
  - **Re-check any change with the Extended Placement gizmo** (Debug → Extended Placement),
    not by reasoning.
- **Placement is uniform inside an ellipse on the face.** It was tuned on an EAST target from
  the tester's hand-placed outer arrows; `TargetFaceFrames` turns that frame 90° per facing. One
  shared point table cannot serve four facings.
- **Capacity:** `countLodgedArrows` counts items carrying `RadArchery_TargetLodged`. Below 20
  they go in the face. From the 21st on they lie flat at `TargetBaseOffsets`' 4 spots, which
  the tester kept as shipped.
  - A picked-up lodged arrow stacks with plain ones and fires. If it is dropped back on the
    square, it counts toward the 20.
- **The bit is saved** (`IsoWorldInventoryObject.java:496-498`), so poses survive a save and
  relaunch. Verified.
- **"3D ground items" off draws every lodged arrow flat.** That is a per-player graphics
  setting, out of our control.

## The two-packet race: accepted, and not seen

- `AddWorldInventoryItem` transmits the new item synchronously on a server
  (`IsoGridSquare.java:6662-6664`), *before* `syncExtendedPlacement` runs. The two packets
  travel on different RakNet ordering channels. If the correction arrives first, it finds no
  item and no-ops, so that arrow draws flat on that one client until the square refreshes.
- **On the 2026-09-15 dedicated-server run, with a second player watching, no flat arrow was
  seen.**
- **The accepted mitigation is none:** the effect is cosmetic, self-healing, and the window is
  back-to-back sends. Do not add a delayed re-sync unless a tester actually reports flat arrows.

## XP and the sandbox options

- **`TargetArcheryXpPerHit = 0.5` landed per hit** (`RadArcheryRegistry.lua`). It was raised
  from 0.4, half a zombie hit, on 2026-09-15, because 0.4 felt too slow. It goes through the
  shared `RadArchery.archeryXpAmount`:
  - ÷2.7 at Archery 5+;
  - ×4 when the perk boost is 0, because the engine quarters it (`archery-skill-xp.md`).
  - So the log reads `passed 2.000 … (landed 0.500)` at Archery 0.
- **The cap is checked in `resolveTargetHit` only.** A zombie hit at any level still awards XP
  (verified at Archery 5).
- **A slingshot with `SlingshotUsesAiming` on pays reduced Aiming, no Archery** (added 2026-10-23,
  verified in SP and on a dedicated server; `slingshot.md`). It fails `weaponUsesArchery`, so the
  `else` branch pays `addXp(player, Perks.Aiming, RadArchery.aimingXpAmount(aiming, 1, scale))`
  with `scale = weaponAimingXpScale(weapon)` = 0.5: vanilla's ranged rule restated, 1.35 below
  Aiming 5 and 0.5 from 5, with **no** ×4 (the same amount a zombie hit hands vanilla,
  `archery-skill-xp.md`). Any other non-Archery weapon gets `scale == nil` and no XP, as before.
- **On that branch the cap is counted on Aiming**, since Aiming is the skill being trained: an
  Archery-10 / Aiming-0 player still earns, and target XP stops at Aiming = `TargetXpCapLevel`.
  The cap's sandbox label still says Archery; the option's tooltip says it is counted on Aiming.
  The award precedes the recovery roll, so a lost marble still pays, as on the Archery branch.
  `luajit tools/arrow-recovery-test.lua` pins the slingshot's target XP with the option off and on.
- **The target raycast still sizes a slingshot's shot with Archery** (`launcherRange` at the
  Archery level) with the option on, although its real range is then 12 + Aiming / 2: an
  Archery-10 / Aiming-0 player's target hits register beyond what the slingshot can reach, and the
  reverse. Left out on purpose; a follow-on plan if wanted.
- `RadArchery.TargetArrowRecovery`: 0–100, default 90. `ZombRand(100) < chance` recovers, so
  0 never recovers and 100 always does.
- `RadArchery.TargetXpCapLevel`: 0–10, default 5. **0 means no cap**, not "no XP".
- `luajit tools/recover-chance-test.lua` covers the chance, the cap level and the XP amounts,
  and reads the rate from the registry.

## Build menu: the crate's own mechanism

- The name is **not** a `Recipes.json` key. It is the `DisplayName` of the xuiSkin entity style
  `ES_RadArcheryTarget` (`RadArcheryTarget_xuiSkin.txt`), read through `getDisplayName()` →
  `Translator.getText` (`XuiSkin.java:348-349`).
  - `EC_`-prefixed keys route to `Entity.json` (`Translator.java:464`, `:160`), all five
    languages.
- **`Icon = Build_RadArcheryTarget`** resolves to `media/textures/Build_RadArcheryTarget.png`
  (`Texture.java:499-502`).
  - **It is 48×48**, like vanilla's `Build_CrateWood.png`. The 32×32 inventory-icon rule in
    `models-and-icons.md` does **not** apply to it.
  - A missing file logs `Could not find icon` (`XuiSkin.java:469`) and shows a question mark.

## Moving, rotating and scrapping: tile properties only, no Lua of ours

Since 2026-09-30 (2.0), the target is a vanilla moveable, like the Wood Crate. The only change
is in `RadArchery.tiles`. Each of the four `radarchery_target_01_*` tiles carries
`IsMoveAble`, `Material = Wood`, `CanScrap`, `CustomName = Archery Target` and, for one-click
Rotate, `N/E/S/Woffset`. Vanilla's `ISMoveableSpriteProps.lua` (shared, so it runs on every
host) derives everything else from those properties (`:85-206`). The record is the
`## Verification` section of `2026-09-29-movable-archery-target-plan.md`. It passed in SP and
on a dedicated server with a second player watching.

- **The marker survives a move.** Our object is always an `IsoThumpable`, so pick-up calls
  `saveThumpableParameters`, which copies the whole modData onto the item
  (`ISMoveableSpriteProps.lua:1330-1331`). Place then calls `restoreThumpableParameters`, which
  writes it back (`:1346-1348`). Both keys come back every time.
- **Facing needs nothing.** Placing picks which of the four tiles goes down, and
  `targetFacing` reads that tile's own `Facing` (see Facing, above).
- **Rotate is pick-up plus place, run in one action** (`rotateMoveable`, `:2881-2902`), so the
  proof above covers it too. `hasFaces()` resolves the other facings from the
  `N/E/S/Woffset` properties (`:151-154`, `:284-293`). Each value is a **spriteID delta from
  this tile**, not an absolute index: `_0` (N) carries `E=1 S=2 W=3`, and `_3` (W) carries
  `N=-3 E=-2 S=-1`. No shipped vanilla tile uses these properties, but they worked in game.
  - TileZed's `~/.TileZed/TileProperties.txt` does not list the offset properties. Add them
    there before editing.
  - **Never set `CustomItem`.** A first save set `CustomItem = Archery Target` by mistake,
    which breaks pick-up. `CustomName` is the one that names the carried item.
- **Scrap** is vanilla's `"Wood"` definition (`ISMoveableDefinitions.lua:348-352`): a hammer,
  Woodwork, and a roll for up to 6 Planks and 4 Nails. The mod registers nothing.
- **Repair is registered but has nothing to do.** `Material = Wood` also registers a repair
  (`:656`). The target is built at 0/0 health, like the crate (`SpriteConfigScript.java:29`,
  `ISBuildIsoEntity.lua:659`), and a move keeps 0/0 (`:1339-1342`).
- **A moved target becomes `setIsThumpable(true)`** (`ISMoveableSpriteProps.lua:2383-2384`),
  which the build path never calls. It has no visible effect: in testing, zombies did not bash
  a target, moved or not.
- **Lodged arrows stay on the old square when the target moves.** The user accepted this. They
  keep counting toward the 20 on that square, and a target placed over leftovers counts them.

**A tile can belong to only one entity.** A second build entity (a Grass Bag route) pointing at
the same four tiles failed a new game with `Sprite 'radarchery_target_01_0' is duplicate`
(`SpriteConfigManager.java:504`), then `World loading could not proceed`. An alternative
recipe needs its own tiles or a different lever.

## Aim highlight: the target lights up, and it is the engine's own per-player bitmask

Verified 2026-09-16 in SP and on an MP client. The record is the `## Verification` section of
`2026-09-15-target-aim-highlight-plan.md`, which also lists the two checks that were **not** run.

- **`IsoObject` carries the whole mechanism already** — a 4-bit `ppfHighlighted` field, one bit
  per split-screen player, plus a parallel `isOutlineHighlight` mask and per-player colour arrays
  (`IsoObject.java:190-191,235,239-242`). Vanilla's own `DebugContextMenu.lua:191-195` drives it
  with the exact four-call shape `setLit` uses. **The index is an int** from
  `getPlayerNum()` (`IsoPlayer.java:991`), never a player object.
- **`setHighlighted` is the same-arity trap this codebase has lost two releases to.**
  `setHighlighted(boolean, boolean)` and `setHighlighted(int, boolean)` are **both arity 2**
  (`IsoObject.java:5169-5230`). Only the 3-arity `setHighlighted(playerIndex, highlight,
  renderOnce)` form may ever appear. The three sibling setters are safe by contrast — checked,
  not assumed: `setHighlightColor`, `setOutlineHighlight` and `setOutlineHighlightCol` each have
  a **unique** arity-2 overload, so their 2-arg calls cannot be mis-bound.
- **`renderOnce = false` is load-bearing, and observation settled it.** With `true` — which the
  2-arity forms silently pick — `clearHighlightOnceFlag` turns the highlight back off after one
  frame per player (`FBORenderObjectHighlight.java:107-168`): a flash, not a hold. With `false`
  the render-once branch never runs and the highlight persists until this mod clears it. Confirmed
  in game: it holds for the whole aim.
- **Local render state, never networked.** No `network/` class touches any of these fields, and
  `IsoObject.save`/`load` (`:1059-1063`, `:1331-1335`) never serialise them. **This is engine
  evidence, not a sighting** — the MP run had no second observer, so "another client sees nothing"
  remains reasoned rather than watched. Close that gap before treating it as observed.
- **The lit state must stay welded to the hit path.** There is no hit roll, so a lit target is a
  promise the arrow lands. The handler calls the same `raycastForTarget` + `findTargetOnSquare`
  the shot uses — never a second test that could drift from it.
- **Edge-triggered, and every clearing path is covered:** aim stops, bow swapped for a non-bow, or
  the ray moves to a different object all resolve to a `newTarget ~= old` reference compare, which
  clears the old before lighting the new. All four were watched directly. `OnPlayerDeath` is a
  separate handler **on purpose** — whether `OnPlayerUpdate` keeps firing for a dead character was
  never established, and this makes the answer not matter. Do not delete it as redundant.
  Square unload and object destruction need nothing: `IsoObject.reset()` zeroes all four fields
  itself (`:2288-2303`), and a later clear on a reset object is a harmless no-op.
- **No interaction with `archery-skill-aiming.md`** — looked for, none found. The feature only
  reads `effectiveBowRange` and writes no weapon field, so lit range and can-fire range are the
  same value by construction.
- The colour is `RadArchery.TargetHighlightColor` in `RadArcheryTarget.lua`, built into **one**
  file-scope `ColorInfo`. Deliberately **not** `getWorldItemHighlightColor()`, which is a
  user-configurable debug/filming colour. The outline's alpha is discarded by the renderer
  (`IsoObject.java:6555-6556`), so only the fill's alpha matters.

## Shipping: `common/` must go up alongside `42/`

- **`spriteModels.txt` is read from `common/media/` ONLY** (`SpriteModelManager` checks
  `mod.mediaFile.common`, jar-verified). Without it the target reaches subscribers as a flat
  sprite, with no error on either side. `sync-workshop.ps1` junctions `common/` as well as
  `42/` (`release-and-workshop.md`), and so does the MP twin's copy of it.
- **`pack=radarchery` and `tiledef=radarchery 4729` go in `42/mod.info`.** `ChooseGameInfo`
  reads the version folder's `mod.info` first; the root one is never read for tiles. The twin
  carries the same two lines.

## DEBUG, and the reload trap

- **Four flags,** all `false` for release:
  - `RadArcheryTarget.lua` (ray trace, XP, lodge lines);
  - `RadArcheryTargetShot.lua` (client send / SP apply);
  - `RadArcheryTargetCommand.lua` (server accept / reject);
  - `RadArcheryTargetHighlight.lua` (acquire / lose transitions).
- The command's rejections **only log under DEBUG**, so a server test needs its copy on.
- `RadArcheryStrainDraw.lua` ships `DEBUG = true` and a calibration probe (`muscle-strain.md`),
  which will bury this page's own output while it is still there.
- **Never `/reloadlua "RadArcheryTargetShot.lua"`.** It adds its two listeners with no
  removal-by-reference guard, so a reload **doubles every hit**:
  - two sends in MP, where the second is rate-limited;
  - two credits in SP.
- Restart instead. `RadArcheryTarget.lua`, `RadArcheryTargetCommand.lua` and
  `RadArcheryTargetHighlight.lua` are safe to reload, since each removes its old listener by
  stored reference — the highlight file was reloaded mid-aim during its own verification exactly
  to prove that.
