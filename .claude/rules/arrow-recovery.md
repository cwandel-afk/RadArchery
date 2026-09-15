---
paths:
  - "42/media/lua/server/RadArcheryRecovery.lua"
  - "42/media/lua/client/RadArcheryBow.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
  - "42/media/sandbox-options.txt"
  - "tools/recover-chance-test.lua"
  - "tools/arrow-recovery-test.lua"
---

# Arrow recovery ATTACHES the arrow to the zombie, and the engine owns the corpse handoff

> **Retired audits.** `archery-skill-audit.py` was removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Arrows have a per-hit `recoverChance`. On a winning roll `RadArcheryRecovery.lua`'s `lodgeArrow`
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
  no event and no log. When all three candidates are taken, the arrow goes to the ground instead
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
  `Prop2`. `CarvedArrow` and `FineCarvedArrow` are held props in several recipes, so they are now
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

## The chance is player-configurable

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
extremes, clamping, non-numeric values and a nil entry. It is the mod's only genuinely
unit-testable function — everything else needs the engine.
