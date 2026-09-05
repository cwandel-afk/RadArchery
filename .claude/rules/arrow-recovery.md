---
paths:
  - "42/media/lua/server/RadArcheryRecovery.lua"
  - "42/media/lua/client/RadArcheryBow.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
  - "42/media/sandbox-options.txt"
  - "tools/recover-chance-test.lua"
  - "tools/arrow-recovery-test.lua"
---

# Arrow recovery lodges the arrow IN the zombie, not on the floor

> **Retired audits.** `archery-skill-audit.py` was removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Arrows have a per-hit `recoverChance` and the recovered item is the same one fired;
`RadArcheryRecovery.lua`'s `lodgeArrow` puts it inside the zombie so it is looted off the corpse, and a
zombie that survives the shot carries it until something finally kills it. Confirmed in game
2026-08-09, after two earlier attempts that both failed silently — read all of the below first.

- **A LIVE ZOMBIE'S INVENTORY IS A SCRATCH BUFFER, NOT ITS LOOT — this is the single most
  important fact in this feature.** `IsoZombie.onKilled()` calls `DoZombieInventory()`
  (`IsoZombie.java:5467`), whose first act is `this.getInventory().removeAllItems()` (`:3831`);
  it then rebuilds the container from the zombie's worn items, its attached items, and
  `itemsToSpawnAtDeath` (`:3851-3863`). **Zombie loot is generated at the moment of death**,
  and anything a mod placed in that container while the zombie was alive is destroyed on the
  way to the corpse. So `getInventory():AddItem(...)` alone can never work, no matter how
  correctly the add itself is performed — it worked, and the arrow was then wiped.
- Therefore `lodgeArrow` does **both**: `inv:AddItem(item)` (the zombie genuinely carries it
  while walking, and it is the only thing that survives the two cases `DoZombieInventory`
  skips outright — `isReanimatedPlayer` / `wasFakeDead`, guarded at `:3826`) **and**
  `zombie:addItemToSpawnAtDeath(item)` (`:4949`), the engine's own "this zombie must drop
  this item" hook that vanilla uses for story keys and planted weapons. It survives because
  it is replayed *after* the wipe.
- **No duplication results.** `removeAllItems` only nulls `item.container` and clears the list
  (`ItemContainer.java:2948-2967`), and `ItemSpawner.spawnItem` re-adds that **same object**
  (`ItemSpawner.java:71-86`). Normal path: the AddItem copy is dropped and respawned. Skipped
  path: the wipe never runs and the AddItem copy stays. Either way, one arrow.
- **Ordering:** `OnHitZombie` is triggered at `IsoZombie.java:1363`, one line *before* the
  `super.Hit(...)` at `:1366` that applies damage and can kill, so the `addItemToSpawnAtDeath`
  registration always lands before `onKilled` runs. Do not move this award onto a later event.
- **No capacity check:** `ItemContainer.AddItem` (`ItemContainer.java:546-585`) appends
  unconditionally — a "full" zombie is not a failure mode. The ground drop
  (`square:AddWorldInventoryItem`) survives only as the no-container fallback. A zombie
  destroyed without leaving a corpse takes its arrows with it; accepted.
- **NEVER pass a type string to `ItemContainer:AddItem` from Lua. Build the item with
  `instanceItem(key)` and pass the object.** `AddItem` is overloaded on both `InventoryItem`
  and `String` at the same arity, and from Kahlua the string form silently added **nothing**
  while still returning non-nil — no exception, no `ERROR: ItemContainer.AddItem: can't find`,
  nothing in `console.txt` at all. Lodging shipped broken on 2026-08-07 for exactly this reason
  and cost a full debugging session, because the non-nil return also made the ground-drop
  fallback unreachable, so the arrow disappeared with no trace anywhere.
- **`ZombRand(100)` yields 0..99**, so `chance = 0` never recovers and `chance = 100` always does.
  Both extremes mean exactly what a player expects; no special-casing is needed.
- **`OnHitZombie` passes `(zombie, wielder, bodyPart, weapon)` — the ZOMBIE FIRST.** Transcribing
  another event's order onto it fails silently: `isBow(bodyPart)` returns false, nothing ever
  recovers, and nothing appears in `console.txt`.
- **Listener removal is by stored reference** (`RadArchery._recoveryHook`), never a boolean guard,
  so a `/reloadlua` replaces the listener instead of registering a second one that would double
  every recovery. `Remove` on an unregistered listener is a no-op.
- **`DEBUG` reports WHICH chance source won.** "Recovery feels wrong" is unanswerable otherwise: a
  dropped sandbox option and a deliberately low setting look identical from the roll alone. Same
  reason the lodge trace prints the container count before and after — it is the only practical way
  to tell "the roll lost" from "the roll won and the arrow vanished", since recovery is rare enough
  that eyeballing it in game proves nothing. On a dedicated server that output lands in the
  *server's* `console.txt`, and only once a world is loaded.
- **Confirm the add by COUNTING `inv:getItems():size()` before and after, not by testing
  AddItem's return value.** That is what caught the bug above and it is why the fallback is
  now reachable. This rule generalises to any engine call whose success we cannot otherwise
  observe: a silent no-op that reports success is the worst failure mode in this codebase,
  since recovery on a plain carved arrow is rare enough (25%) that playing the game proves
  nothing. Test with carbon hunting arrows (90%) when you want a fast read.
- **`zombie:getInventory()` reads `container=none cap=50` while the zombie is alive** — that
  is the plain default `ItemContainer`, and it is correct. `IsoDeadBody.setContainer`
  (`:1444-1449`) is what retypes it to `inventorymale`/`inventoryfemale` and drops capacity to
  12, at corpse-creation time. Do not "fix" the live container's type.
- **Red herring, documented so it is not chased twice:** `ItemPickInfo -> cannot get ID for
  container: inventorymale` in `console.txt` is harmless vanilla noise, not this feature
  failing. `ItemPickerJava.fillContainer` calls `GetPickInfo` — which logs that line whenever a
  container's name is not a registered `ItemConfigurator` id (`ItemPickInfo.java:166`) — and
  only *then* does `fillContainerInternal` (`:565`) bail out for any `inventorymale` /
  `inventoryfemale` container. The corpse loot fill never runs and never touches the contents.
  It fires when the player walks near any unexplored corpse.
- **A corpse not being lootable for a second or two after death is vanilla, not this mod.**
  Its loot does not exist until `onKilled` runs `DoZombieInventory`, and the `IsoDeadBody`
  itself only appears once the death animation resolves. Nothing in RadArchery can advance
  or delay that. Do not read it as a symptom of the recovery handler.

## THE HANDLER LIVES IN `lua/server/`, AND MOVING IT BACK BREAKS EVERY SERVER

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
- **On the MP client the handler did run, and it did lodge the arrow — into a copy that is
  thrown away.** `CombatManager` calls `hitObject.Hit(...)` locally when the owner is the local
  player (`:1099-1101`), so `OnHitZombie` fires there (`IsoZombie.java:1363`). But `onKilled()`
  runs `DoZombieInventory()` only under `!GameClient.client` (`:5466-5468`), so the client never
  even consumes its own `itemsToSpawnAtDeath`.
- **The corpse comes from the server and it does not merge.** On death the server sends
  `DeadZombiePacket`, and `DeadCharacterPacket.parseCharacterInventory` **clears the character's
  container, inventory, worn items and attached items** before reading the server's list in.
  Anything the client lodged is destroyed on the way to the corpse, unconditionally.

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
for a melee one (`CombatManager.java:1139`), and `PlayerHitZombiePacket.process()` →
`hit.process(...)` → `target.Hit(...)` (`WeaponHit.java:99`) runs `IsoZombie.Hit` server-side with
the real wielder. `RadArchery.loadedArrow(weapon)` is readable there because
`RadArcheryNockAction:loadAmmo` writes `RadArchery_loadedArrow` **server-side**, vanilla having
gated the insert `if not isClient()`.

**A SHOVE IS NOT A SHOT.** Shoving with a bow in hand still routes through `Hit()` with the bow
as the weapon (`CombatManager.java:1179-1181`), so `OnHitZombie` fires for an arrow that was never
fired. Without an `isDoShove` guard recovery mints an arrow out of nothing, repeatable at will,
naming whichever arrow was nocked last. The guard was missing until 2026-08-17 — harmless-looking
in single player, and server-authoritative once recovery moved to `lua/server/`, which is what
made it worth closing. `isDoShove()` is trustworthy on the server too: `PlayerHit.preProcess()`
runs `wielder.process()` (`:84-86`), applying the packet's shove flag via `setDoShove`
(`network/fields/hit/Player.java:105`), before `process()` calls `hit.process()`.
`RadArcheryXP.lua` carries the identical guard for the identical reason.

**Audit:** `luajit tools/arrow-recovery-test.lua` drives the real `OnHitZombie` listener with
`isClient()` / `isServer()` stubbed to each of the three deployments and asserts *where the arrow
is created* — not merely that the roll happened. Its MP-server and MP-client blocks both failed
before this change, and both shove assertions fail if that guard is removed.

## The chance is player-configurable

**The registry value is the FALLBACK, not the live value.** `RadArchery.getRecoverChance(entry)`
in `RadArcheryRegistry.lua` reads `SandboxVars.RadArchery[entry.sandboxKey]` and falls back to
`entry.recoverChance` when the option is absent or non-numeric — never to 0, because a silent
degrade to 0% recovery is indistinguishable from the lodging bug above and unobservable by
playing at a carved arrow's 25%.

The option ids are `RadArchery.{Carved,FineCarved,StoneTipped,BoneTipped,TippedCarved,Hunting}ArrowRecovery`
— one per arrow, all six — in `42/media/sandbox-options.txt` on their own `page = RadArchery`
tab; `min`, `max` **and** `default` are all mandatory or `CustomIntegerSandboxOption.parse` drops
the option with only a debug-log warning. `Sandbox.json` needs `Sandbox_RadArchery` for the tab
itself plus a label and `_tooltip` per option. Adding an arrow means a registry `sandboxKey`, an
option block and three translation keys — `tools/archery-skill-audit.py` fails on any of them
missing, and on drift between an option default and its `recoverChance`. See
`archery-skill-aiming.md` for that audit's full coverage.

**The shipped defaults are 25 / 40 / 50 / 50 / 55 / 90 / 75 / 65** (carved, fine, stone, bone,
tipped, hunting, bodkin, broadhead), set by the 2026-08-11 crafting rework and extended by the
2026-09-02 forged line. **The last two are deliberately not monotonic with the rest of the
ladder** -- bodkin at 75 recovers better than the tipped carved arrow it outclasses because a
narrow four-sided head punches through and survives, and broadhead at 65 trades recovery for the
biggest damage roll in the mod. That is a designed trade-off pair, not an ordering mistake: do
not "fix" either number into rank order. **Do not restate them anywhere a third time.**
They live in exactly two places that are cross-checked against each other — the registry and
`sandbox-options.txt` — and `archery-skill-audit.py` fails on drift. `recover-chance-test.lua`
deliberately reads its expectations out of the registry rather than hardcoding them: it used to
hardcode the pre-rework 15 and 35, was not updated with the rebalance, and failed unnoticed. A
third copy of a balance number is not a third opinion.

**Audit:** `luajit tools/recover-chance-test.lua` unit tests `RadArchery.getRecoverChance` against
the real registry file: fallback when `SandboxVars` is absent, a missing per-arrow key, both
extremes, clamping, non-numeric values and a nil entry. It is the mod's only genuinely
unit-testable function — everything else needs the engine.
