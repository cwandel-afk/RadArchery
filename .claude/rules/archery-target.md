---
paths:
  - "42/media/lua/shared/RadArcheryTarget.lua"
  - "42/media/lua/client/RadArcheryTargetShot.lua"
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
  - **`> 0`** means a zombie, vehicle or character already took this arrow, and the target gets
    nothing.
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

## Shipping: `common/` must go up alongside `42/`

- **`spriteModels.txt` is read from `common/media/` ONLY** (`SpriteModelManager` checks
  `mod.mediaFile.common`, jar-verified). Without it the target reaches subscribers as a flat
  sprite, with no error on either side. `sync-workshop.ps1` junctions `common/` as well as
  `42/` (`release-and-workshop.md`), and so does the MP twin's copy of it.
- **`pack=radarchery` and `tiledef=radarchery 4729` go in `42/mod.info`.** `ChooseGameInfo`
  reads the version folder's `mod.info` first; the root one is never read for tiles. The twin
  carries the same two lines.

## DEBUG, and the reload trap

- **Three flags,** all `false` for release:
  - `RadArcheryTarget.lua` (ray trace, XP, lodge lines);
  - `RadArcheryTargetShot.lua` (client send / SP apply);
  - `RadArcheryTargetCommand.lua` (server accept / reject).
- The command's rejections **only log under DEBUG**, so a server test needs its copy on.
- **Never `/reloadlua "RadArcheryTargetShot.lua"`.** It adds its two listeners with no
  removal-by-reference guard, so a reload **doubles every hit**:
  - two sends in MP, where the second is rate-limited;
  - two credits in SP.
- Restart instead. `RadArcheryTarget.lua` and `RadArcheryTargetCommand.lua` are safe to reload,
  since the command removes its old listener by stored reference.
