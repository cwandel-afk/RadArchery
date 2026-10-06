---
paths:
  - "42/media/lua/server/RadArcheryRecovery.lua"
  - "42/media/lua/client/RadArcheryBow.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
  - "42/media/sandbox-options.txt"
  - "tools/recover-chance-test.lua"
  - "tools/arrow-recovery-test.lua"
  - "42/media/lua/shared/RadArcheryMissedArrow.lua"
  - "42/media/lua/server/RadArcheryMissCommand.lua"
  - "42/media/lua/client/RadArcheryTargetShot.lua"
---

# Arrow recovery ATTACHES the arrow to the zombie, and the engine owns the corpse handoff

> **Retired audits.** `archery-skill-audit.py` was removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Arrows have a per-hit `recoverChance`. **Since 2026-09-20 every hit lodges an arrow** — the roll
decides whether it is the whole one or its broken counterpart, not whether one comes back at all.
See *A lost roll breaks the arrow* below. On a winning roll `RadArcheryRecovery.lua`'s `lodgeArrow`
calls `zombie:setAttachedItem(location, item)` — the engine's own stuck-weapon mechanism, the same
one vanilla's `OnBreak.lua` uses when a blade snaps off in a body. The arrow is then **visibly
stuck** in the zombie while it walks, rides the corpse, and is looted off it. Verified in game
2026-09-08 in single player and on a real Linux dedicated server with observing players.

**This replaced a completely different mechanism on 2026-09-07.** Everything the old page said
about the live zombie's inventory being a scratch buffer, about `inv:AddItem` plus
`addItemToSpawnAtDeath`, and about container capacity is **gone** — that code no longer exists.
The history is in `memory-project-history.md`; do not reintroduce any of it.

## The attach itself

- **Try-order is per `BodyPartType`,** because a chest hit should not sprout an arrow from the
  stomach. `OnHitZombie` only ever passes `Torso_Upper`, `Torso_Lower` or `Head`
  (`IsoZombie.java:1364-1369`), so the table covers the first two and everything else falls to a
  default order. Each list is tried in turn and the **first free** location wins;
  `getAttachedItem(location)` returning non-nil means occupied.
- **Never clobber an occupied location.** Overwriting drops the item that was already there with
  no event and no log. When every candidate is taken, the arrow goes to the ground instead
  — see the ground-drop section below.
- **The corpse handoff needs no code of ours.** `DoZombieInventory` rebuilds the corpse container
  from the zombie's worn *and attached* items, so an attached arrow arrives on the corpse by the
  engine's own path. This is the whole reason the mechanism changed: the old approach fought that
  rebuild, and this one is carried by it.
- **`sendAttachedItem` broadcasts the LIVE attach, and only on the server.** Without it other
  players see nothing until the zombie dies. The corpse itself replicates through the death
  packet, so there is no second broadcast to write. Guarded by `isServer()`, since single player
  has no one to tell.
- **`setAttachedItem` has exactly one overload** — no Kahlua ambiguity here, unlike the two traps
  below.

## SEVEN anchors, auditioned by looking at them — not fifteen

The list was cut from 15 to 7 on 2026-09-20, after watching arrows lodge in game. All 7 are
pre-registered by vanilla's own `AttachedLocations.lua`; the mod registers none of its own.

| `BodyPartType` | try-order |
|---|---|
| `Torso_Upper` | Knife Stomach, Stomach, Belt Left, Belt Right, Wrench Right, Knife Left Leg, Knife Right Leg |
| `Torso_Lower` | Stomach, Knife Stomach, Belt Right, Belt Left, Wrench Right, Knife Left Leg, Knife Right Leg |
| anything else | Stomach, Knife Stomach, Belt Right, Belt Left, Wrench Right, Knife Left Leg, Knife Right Leg |

**What was dropped, and why it must not come back:** the six back mounts, `Knife Shoulder` and
`JawStab`. Vanilla hangs a **sheathed weapon** at those anchors, so an arrow placed there reads as
strapped on rather than shot in — it looks like kit the zombie is carrying. Front torso, hip and
thigh are the ones that read as a hit. This is a judgement about how it *looks*, which is why it
could only be settled by shooting zombies and none of the 14 tools can defend it.

**A head shot now lodges in the torso.** `JawStab` was the only head-specific anchor and it went
with the rest, so `Head` falls to the default order. That is deliberate, not a gap to fill.

**The union of the three orders IS the simultaneous-arrow cap**, because every location is a
single slot — 7 arrows in one zombie, then the ground-drop fallback. `arrow-recovery-test.lua`
pins that union at `5..8`, a band rather than an exact number so the order can be re-auditioned
without a test edit; **widening the lists raises the cap**, which is the thing the band is
guarding. The test reads the lists out of the module and never names a location, so do not
hardcode one back into it.

## The hip anchors need a per-model `attachment` block, or the arrow points at the zombie's head

An attached item's final transform is **`bone x parentAnchor x selfAttachment`**
(`AnimatedModel.java:1461-1487`). The `parentAnchor` half is vanilla's location definition, and
the belt anchors are built to hang **a knife, handle-up**. An arrow declaring only
`attachment world` inherits that pose verbatim and stands vertically at the hip.

- **`invertAttachmentSelfTransform` is declared but never assigned anywhere in the engine**, so it
  is always `false` and the item-side block applies un-inverted. Do not reason about the
  composition as though the self transform were inverted; it is not.
- The fix is a per-anchor `attachment belt_right` / `belt_left` / `wrench_right` block on the item
  model. Ten model blocks, one per arrow, cover all 20 arrow items, because the 10 Broken
  counterparts reuse the whole arrow's `StaticModel`.
- **AUTHOR THESE IN THE IN-GAME ATTACHMENT VIEWER.** Two computed attempts failed — one by hand,
  one by solving the Euler angles from the composition above — and the viewer produced usable
  numbers in a single pass. **It strips comments from the file it writes**, so re-add the header
  after exporting and re-run `comment-audit.py`.

## An attached item with no `StaticModel` is INVISIBLE, and nothing says so

**This cost a full session on 2026-09-08.** The attach succeeded, the console said so, the arrow
was on the corpse and lootable — and nothing rendered, in any deployment.

- `AttachedModelNames.initFrom` is the **sole gate** on whether an attached item gets a render
  entry at all (`AttachedModelNames.java:39-40`). It reads
  `attachedItem.getItem().getStaticModelException()` and, if that is null or whitespace,
  `continue`s — silently, with no error and no log line. No render entry is ever built, so
  `AnimatedModel.java:634-654` (live character), `DeadBodyAtlas.java:768/825` and
  `FBORenderCorpses.java:206` (corpse) all have nothing to draw.
- `getStaticModelException()` (`InventoryItem.java:4075`) returns `getWorldStaticModel()` **only**
  under the `USE_WORLD_STATIC_MODEL` tag, and otherwise `getStaticModel()`
  (`InventoryItem.java:4057-4065`), which ends at the script's own `StaticModel =` field.
- **So `WorldStaticModel` alone is not enough.** Every arrow declared only `WorldStaticModel`,
  which is why every one of the 8 was invisible when attached, with no partial successes to hint
  at the cause. **All 8 now declare `StaticModel` at the same value.** The general rule, and when
  to reach for the tag instead, is in `models-and-icons.md`.
- **Adding a new arrow means adding both fields.** No audit covers this — attached-item rendering
  is pure engine Java with no Lua surface any of the 14 tools reach. It is verified by shooting a
  zombie and looking.
- **Side effect, expected and benign:** `CraftRecipeData.getModel()`
  (`CraftRecipeData.java:1766-1783`) reads `getStaticModel()` directly for a recipe input flagged
  `Prop2`. `RadCarvedArrow` and `RadFletchedArrow` are held props in several recipes, so they are now
  visible in the off-hand during crafting where before nothing showed. That is an improvement, not
  a regression; do not "fix" it by removing the field.

## The ground-drop fallback, and TWO overload traps in one line

> A target's recovered arrows use the same `AddWorldInventoryItem` call plus extended placement,
> not the zombie-attach mechanism. See `archery-target.md`.

When every candidate location is occupied, `lodgeArrow` drops the arrow at the zombie's feet
rather than clobbering an attachment. That one line has now been wrong twice, both times silently.

- **`x` and `y` are SUB-TILE OFFSETS IN `[0.0, 1.0]`, NOT world coordinates.**
  `IsoGridSquare.AddWorldInventoryItem` (`:6537`, `:6545`, `:6549`) hands them to
  `IsoWorldInventoryObject`, whose constructor names them `xoff`/`yoff`
  (`IsoWorldInventoryObject.java:70-104`) and whose render adds them to the square's own position
  (`:664`). Passing `square:getX()`/`getY()` — tile coordinates in the low thousands on any real
  map — draws the object at roughly **double** the square's true position, far outside any loaded
  chunk. The object is still appended to the correct square (`:6561-6562`), so pickup works and
  yields the right item; **only the render position is wrong**, which is exactly why this survived
  so long. Nothing throws, nothing logs.
- **Pass the `InventoryItem` OBJECT, never the type string.** There are three arity-4 overloads
  (`String`, `ItemKey`, `InventoryItem`), and a Lua string binds the `String` one, which calls
  `InventoryItemFactory.CreateItem` and manufactures a **second, brand-new item** — discarding the
  one `instanceItem(arrow.item)` already built. Vanilla's own `OnBreak.lua:47` passes the object.
  Copy that call shape exactly.
- **This is the same shape of bug, in the same file, as the `ItemContainer.AddItem` trap that cost
  a release in 2026-08.** Same-arity overloads are this codebase's most expensive recurring
  mistake (`CLAUDE.md`). When an engine method has several, decide which one you want and pass a
  type that can only bind to it.
- **`arrow-recovery-test.lua` pins this contract** — that the captured argument is a table with an
  `itemKey` rather than a string, and that `x`/`y` land in `[0.0, 1.0]` with `z` at `0.0`. It
  captures the whole argument list precisely so the offsets can be asserted, not merely that some
  drop happened.

## The handler lives in `lua/server/`, and moving it back breaks every server

**Fixed 2026-08-17. Before that, recovery was 0% on every multiplayer server** — at any sandbox
setting, carbon hunting arrows at 90% included. Reported and reproduced in game. The handler was
in `lua/client/RadArcheryBow.lua`, and three engine facts stack up so that the roll ran only
where its result could not survive, and was skipped on the one host whose zombie becomes the
corpse. None of them logs anything.

- **`lua/client` IS NOT EXECUTED ON A DEDICATED SERVER.** `GameServer` loads it as
  `LuaManager.LoadDirBase("client", true)` (`GameServer.java:1453`) — `onlyChecksum = true`, so
  the files are hashed for the client integrity check and never run. The roll never happened
  server-side at all. `lua/server`, by contrast, runs in **all three** deployments:
  `GameLoadingState.java:150` loads it unconditionally, MP clients included, and
  `GameServer.java:1454` loads it on the server.
- **On the MP client the handler did run, into a copy that is thrown away.** `CombatManager` calls
  `hitObject.Hit(...)` locally when the owner is the local player (`:1099-1101`), so `OnHitZombie`
  fires there (`IsoZombie.java:1363`). But `onKilled()` runs `DoZombieInventory()` only under
  `!GameClient.client` (`:5466-5468`).
- **The corpse comes from the server and it does not merge.** On death the server sends
  `DeadZombiePacket`, and `DeadCharacterPacket.parseCharacterInventory` **clears the character's
  container, inventory, worn items and attached items** before reading the server's list in.
  Anything the client attached is destroyed on the way to the corpse, unconditionally.

So the guards are `recoveryRunsHere()` (`not isClient()` — which mirrors the `!GameClient.client`
that gates `DoZombieInventory`, since `isClient`/`isServer` return those exact two flags,
`LuaManager.java:3921-3934`) plus `recoverableWielder()` (presence of the arity-0 method as the
*is-an-IsoPlayer* test, then `isServer() or wielder:isLocalPlayer()`). **Do not collapse these to
one `isLocalPlayer()` call:** `IsoPlayer.isLocalPlayer()` opens with
`if (GameServer.server) return false;` (`:6538-6540`), so on a dedicated server it is false for
every player. That single guard is what broke this, and it is the same pair of engine facts that
broke the Archery XP award the same day — see `archery-skill-xp.md`. **The rule this generalises
to: anything that must CREATE AN ITEM THAT SURVIVES belongs in `lua/server/`.** The damage and
hit-bonus tweaks stay in `lua/client/RadArcheryBow.lua` because they only mutate the local copy
of the weapon and create nothing.

`OnHitZombie` reaches the server: the client sends `PlayerHitZombie` for a ranged hit exactly as
for a melee one (`CombatManager.java:1139`), and `PlayerHitZombiePacket.process()` calls
`hit.process(...)`, which reaches `target.Hit(...)` (`WeaponHit.java:99`) and runs `IsoZombie.Hit`
server-side with the real wielder. `RadArchery.loadedArrow(weapon)` is readable there because
`RadArcheryNockAction:loadAmmo` writes `RadArchery_loadedArrow` **server-side**, vanilla having
gated the insert `if not isClient()`.

## `OnHitZombie` passes the ZOMBIE FIRST, and a shove is not a shot

- **`OnHitZombie(zombie, wielder, bodyPart, weapon)`.** Transcribing another event's argument
  order onto it fails silently: `isBow(bodyPart)` returns false, nothing ever recovers, and
  nothing appears in `console.txt`.
- **A SHOVE IS NOT A SHOT.** Shoving with a bow in hand still routes through `Hit()` with the bow
  as the weapon (`CombatManager.java:1179-1181`), so `OnHitZombie` fires for an arrow that was
  never fired. Without an `isDoShove` guard recovery mints an arrow out of nothing, repeatable at
  will, naming whichever arrow was nocked last. The guard was missing until 2026-08-17 —
  harmless-looking in single player, and server-authoritative once recovery moved to
  `lua/server/`, which is what made it worth closing. `isDoShove()` is trustworthy on the server
  too: `PlayerHit.preProcess()` runs `wielder.process()` (`:84-86`), applying the packet's shove
  flag via `setDoShove` (`network/fields/hit/Player.java:105`), before `process()` calls
  `hit.process()`. `RadArcheryXP.lua` carries the identical guard for the identical reason.
- **Listener removal is by stored reference** (`RadArchery._recoveryHook`), never a boolean guard,
  so a `/reloadlua` replaces the listener instead of registering a second one that would double
  every recovery. `Remove` on an unregistered listener is a no-op.
- **`ZombRand(100)` yields 0..99**, so `chance = 0` never recovers and `chance = 100` always does.
  Both extremes mean exactly what a player expects; no special-casing is needed.

## `DEBUG` reports WHICH chance source won

"Recovery feels wrong" is unanswerable otherwise: a dropped sandbox option and a deliberately low
setting look identical from the roll alone. The lodge trace names the location actually used, so a
won roll whose arrow went nowhere can be told from a lost one — recovery is rare enough that
eyeballing it in game proves nothing. On a dedicated server that output lands in the *server's*
`console.txt`, and only once a world is loaded. **Ship it `false`**; both this flag and
`RadArchery.Debug` are meant to be off in a release.

**Prove an engine call worked by counting state before and after, not by its return value.** That
is how the 2026-08 `AddItem` trap was caught, and the 2026-09-08 render bug is the same lesson
from the other side: the call reported success and *was* successful — it was the render entry
that never existed. A silent no-op that reports success is the worst failure mode in this
codebase. Test with carbon hunting arrows (90%) when you want a fast read.

**A corpse not being lootable for a second or two after death is vanilla, not this mod.** Its loot
does not exist until `onKilled` runs `DoZombieInventory`, and the `IsoDeadBody` itself only
appears once the death animation resolves. Nothing in RadArchery can advance or delay that.

**Audit:** `luajit tools/arrow-recovery-test.lua` drives the real `OnHitZombie` listener with
`isClient()` / `isServer()` stubbed to each of the three deployments and asserts *where the arrow
ends up* — the attach location actually chosen, the occupied-slot fallback, that only the server
broadcasts, and the ground-drop offset/overload contract above. It cannot see rendering.

## A lost roll BREAKS the arrow instead of losing it

**Shipped 2026-09-20, verified in single player.** The loss branch used to `return` and the arrow
was gone. It now lodges `arrow.broken` through the **same `lodgeArrow` call** as a won roll, so a
break picks the same anchor, broadcasts the same way and rides the same corpse handoff — only the
item id differs. `arrow-recovery-test.lua` asserts exactly that: a lost roll must reach the same
slot a won one would.

- **`broken` is a field on every `RadArchery.BowArrows` row** (`Base.Broken<Arrow>`), and it is
  read only by this branch and by `RadArchery.BrokenToArrowKey`, the repair roster built from it. An entry whose `broken` is nil still falls through to the old
  lose-it behaviour rather than erroring, which is the safe shape for a new arrow added without
  a counterpart — but ship the counterpart.
- **The 10 Broken items are not ammo.** No `radarchery:arrow` tag, absent from `BowArrows` as
  entries of their own and from `ArrowByItemKey`, so nothing can nock one and no quiver accepts
  one. See `mod-inventory.md` and `item-tags.md`.
- They carry **no model block of their own** — `StaticModel` and `WorldStaticModel` both point at
  the whole arrow's model, which is why a broken arrow renders lodged exactly as the whole one
  does and why the four hip-transform blocks above cover all 21 items (11 arrows, 10 Broken).
- **Repair is the Arrow Repair Modal** (2026-09-29): right-click a broken arrow and choose Repair.
  A timed action rolls Fletching on the host at `20 + 4.5/level` (20..65%). It replaced the
  recipes and their `OnCreate` roll. `arrow-crafting.md` holds that half.

## The chance is player-configurable

**The sliders now set WHOLE-versus-BROKEN, not returned-versus-lost, and their text does not say
so.** Since the break branch shipped, 0% means "always comes back broken", not "always lost", and
100% means "never breaks". **The 8 labels and 8 `_tooltip`s across six `Translate/*/Sandbox.json`
still describe the old behaviour and are wrong as shipped** — a known debt, not a discovery. The
option **ids** were deliberately left alone so existing saves keep their values, and the defaults
below were calibrated back when a lost roll destroyed the arrow, so they are lenient for what they
now mean. Fix the strings before retuning the numbers, or the retune will be judged against text
that describes a different mechanic.

**The registry value is the FALLBACK, not the live value.** `RadArchery.getRecoverChance(entry)`
in `RadArcheryRegistry.lua` reads `SandboxVars.RadArchery[entry.sandboxKey]` and falls back to
`entry.recoverChance` when the option is absent or non-numeric — never to 0, because a silent
degrade to 0% recovery is indistinguishable from a lodging bug and unobservable by playing at a
carved arrow's 25%.

The option ids are `RadArchery.<Arrow>ArrowRecovery` — **one per arrow, all eight** — in
`42/media/sandbox-options.txt` on their own `page = RadArchery` tab; `min`, `max` **and**
`default` are all mandatory or `CustomIntegerSandboxOption.parse` drops the option with only a
debug-log warning. `Sandbox.json` needs `Sandbox_RadArchery` for the tab itself plus a label and
`_tooltip` per option. Adding an arrow means a registry `sandboxKey`, an option block and three
translation keys — **nothing audits this any more**, so check all three by hand.

**The shipped defaults are 25 / 40 / 50 / 50 / 55 / 90 / 75 / 65** (carved, fine, stone, bone,
tipped, hunting, bodkin, broadhead), set by the 2026-08-11 crafting rework and extended by the
2026-09-02 forged line. **The last two are deliberately not monotonic with the rest of the
ladder** -- bodkin at 75 recovers better than the tipped carved arrow it outclasses because a
narrow four-sided head punches through and survives, and broadhead at 65 trades recovery for the
biggest damage roll in the mod. That is a designed trade-off pair, not an ordering mistake: do
not "fix" either number into rank order. **Do not restate them anywhere a third time.**
They live in exactly two places that are cross-checked against each other — the registry and
`sandbox-options.txt`. `recover-chance-test.lua` deliberately reads its expectations out of the
registry rather than hardcoding them: it used to hardcode the pre-rework 15 and 35, was not
updated with the rebalance, and failed unnoticed. A third copy of a balance number is not a third
opinion.

**Audit:** `luajit tools/recover-chance-test.lua` unit tests `RadArchery.getRecoverChance` against
the real registry file: fallback when `SandboxVars` is absent, a missing per-arrow key, both
extremes, clamping, non-numeric values and a nil entry. It also covers
`RadArchery.arrowRepairChance` — both ends of the ladder, both clamps, and that the ceiling stays
**under 100**, because a maxed fletcher still being able to lose an arrow is a balance decision
rather than an artifact of the arithmetic. Those two are the mod's only genuinely unit-testable
functions — everything else needs the engine.

## A missed shot lands on the ground

**Shipped 2026-10-06, verified in SP and on a dedicated server with a watcher**
(`2026-10-05-missed-arrows-land-plan.md`). A bow shot that reaches no zombie and no Archery
Target leaves its arrow on the ground. `RadArchery.landMissedArrow` (`RadArcheryMissedArrow.lua`)
is the one mutator; it `error()`s on an MP client.

- **The stop point is ours.** The engine computes one (`LosUtil.getFirstBlockingIsoGridSquare`),
  but returns `IsoGridSquareCollisionData`, which is **not in `LuaManager$Exposer`**, and
  `LosUtil.lineClear` returns an unexposed `TestResults`. So we walk the look vector in quarter-tile
  samples like the target raycast (`RadArchery.missWalk`, pure, in the registry).
- **Blocked test, per newly entered square, TRUE MEANS BLOCKED:**
  1. `LosUtil.lineClearCollide(next…, prev…, false)` — it walks the SECOND triple to the FIRST.
     Covers walls, fences, stairs and closed doors; passes `bIgnoreSolid` (`LosUtil.java:215`) and
     carves window frames out, so furniture and windows need their own legs.
  2. **A low fence is flown over:** a block is ignored when `prev:isHoppableTo(next)`
     (`IsoGridSquare.java:1096`, orthogonal `HoppableW`/`HoppableN` edges only). Tall fences are
     `TallHoppable*` and still block. A diagonal step across a fence corner still blocks.
  3. `next:isSolid()` — furniture. The Archery Target is `solidtrans`, so it is not swallowed.
  4. `prev:getWindowTo(next)` (arity-1) — blocked unless smashed, or open and not barricaded.
- **Above ground, a nil square is open AIR, not an unloaded chunk.** The engine builds no square
  over empty air at z > 0, so the plan's "nil = stop" dropped every upper-floor shot under the
  window. Now a nil square at z > 0 whose z-0 square exists is walked through; a nil z-0 square
  still ends the walk. `lineClearCollide` skips any edge with a nil square (`LosUtil.java:216`),
  so a real-to-air edge is tested on the square that owns it (the E or S one) with
  `getWindow` → `getDoor`/`hasBlockedDoor` → `getWall(north)`. An empty window frame blocks.
- **THE INSTALLED JAR'S EDGE GETTERS TAKE AN ENUM, NOT A BOOLEAN.** `getWindow`, `getDoor` and
  `hasBlockedDoor` take `GridSquareEdgeFacingDirection` (`NORTH_SOUTH` = the north edge,
  `EAST_WEST` = the west edge) or `GridSquareEdge`; the decompile's `(boolean)` versions do not
  exist and threw `No implementation found` in game. Copy vanilla's shape
  (`ISMoveableSpriteProps.lua:1944`). `getWall(boolean)` is unchanged. The test stubs reject a
  boolean there, so the offline test catches this.
- **Where it lands:** `k = min(lastClear, floor(N × (0.85 + roll × 0.15)))` — in front of the
  first blocker, or in the last 15% of `effectiveBowRange`. Sub-tile offsets clamped to
  `[0.01, 0.99]`. In open air it falls to the highest square below; a square with no floor uses
  `getFloorSquareBelow()`, and none means nothing is placed.
- **Break semantics are the MIRROR of recovery:** `ZombRand(100) < MissedArrowBreakChance`
  breaks, so 0 never breaks and 100 always does. One flat option for every arrow, default 90
  (`MissBreakChanceDefault`); measured 35 Broken of 40 on the server.
- **One mark, one consumer.** `RadArcheryTargetShot.lua`'s decide step resolves each shot three
  ways — zombie, target, miss — so a shot can never produce both a target credit and a ground
  arrow. **A zombie whiff is a miss:** `getLastHitCount()` counts a zombie before its hit roll
  (`CombatManager.java:673/728`), so the gate is a client `OnHitZombie` flag instead, read and
  cleared with the mark. A vehicle or character hit therefore also lands an arrow (accepted), and a
  whiffed shot with a target behind the zombie credits the target. Whiffed arrows land past the
  zombie: the walk does not stop at zombies.
- **MP:** the client sends `missedArrowLand` with no args; `RadArcheryMissCommand.lua` (inert
  unless `isServer()`) checks bow, arrow, that its **own** raycast finds no target, and a per-player
  floor of `bowNockMs`, then re-walks with the server's look vector — so an MP landing can sit
  slightly off the client's line. Exploit ceiling, accepted: a client holding a bow can claim
  misses without shooting, one per nock floor, mostly Broken.
- **Never `/reloadlua "RadArcheryTargetShot.lua"`** — its two original listeners have no removal
  guard. `RadArcheryMissedArrow.lua` registers nothing and is safe to reload.

## A detonating arrow skips the roll at all three stop points

**Shipped 2026-10-06, verified in SP and on a dedicated server with a watcher.** A row flagged
`detonates = true` (the Firecracker Arrow) **always** leaves its Broken twin and consumes **no
`ZombRand`**: `onHitZombie` lodges `arrow.broken` through the same `lodgeArrow` call a lost roll
uses, `landMissedArrow` lands it ignoring `MissedArrowBreakChance`, and `resolveTargetHit` skips the
target recovery roll and lodges it in the face or base. Each then calls
`RadArchery.detonateFirecracker` on that square — after the placement, so a dud still leaves the
Broken arrow. Every branch asks `RadArchery.arrowDetonates(arrow)`; none compares an id. The row
has `recoverChance = 0` and no `sandboxKey`, and `recover-chance-test.lua` asserts a detonating
row can never carry one. Its twin is the shared `Base.RadBrokenFletchedArrow`, which is why
`BrokenToArrowKey` skips detonating rows. The lever, the per-deployment trap and the spend are in
`firecracker-arrow.md`.
