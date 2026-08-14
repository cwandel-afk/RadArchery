---
paths:
  - "42/media/lua/client/RadArcheryBow.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
  - "42/media/sandbox-options.txt"
  - "tools/recover-chance-test.lua"
---

# Arrow recovery lodges the arrow IN the zombie, not on the floor

Arrows have a per-hit `recoverChance` and the recovered item is the same one fired;
`RadArcheryBow.lua`'s `lodgeArrow` puts it inside the zombie so it is looted off the corpse, and a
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
  destroyed without leaving a corpse takes its arrows with it; accepted. MULTIPLAYER
  UNVERIFIED — this is a client-side handler, and `onKilled` guards the wipe with
  `if (!GameClient.client)`, so on a server the rebuild happens server-side.
- **NEVER pass a type string to `ItemContainer:AddItem` from Lua. Build the item with
  `instanceItem(key)` and pass the object.** `AddItem` is overloaded on both `InventoryItem`
  and `String` at the same arity, and from Kahlua the string form silently added **nothing**
  while still returning non-nil — no exception, no `ERROR: ItemContainer.AddItem: can't find`,
  nothing in `console.txt` at all. Lodging shipped broken on 2026-08-07 for exactly this reason
  and cost a full debugging session, because the non-nil return also made the ground-drop
  fallback unreachable, so the arrow disappeared with no trace anywhere.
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

**The shipped defaults are 25 / 40 / 50 / 50 / 55 / 90** (carved, fine, stone, bone, tipped,
hunting), set by the 2026-08-11 crafting rework. **Do not restate them anywhere a third time.**
They live in exactly two places that are cross-checked against each other — the registry and
`sandbox-options.txt` — and `archery-skill-audit.py` fails on drift. `recover-chance-test.lua`
deliberately reads its expectations out of the registry rather than hardcoding them: it used to
hardcode the pre-rework 15 and 35, was not updated with the rebalance, and failed unnoticed. A
third copy of a balance number is not a third opinion.

**Audit:** `luajit tools/recover-chance-test.lua` unit tests `RadArchery.getRecoverChance` against
the real registry file: fallback when `SandboxVars` is absent, a missing per-arrow key, both
extremes, clamping, non-numeric values and a nil entry. It is the mod's only genuinely
unit-testable function — everything else needs the engine.
