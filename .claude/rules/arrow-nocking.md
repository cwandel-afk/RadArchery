---
paths:
  - "42/media/lua/client/RadArcheryBow.lua"
  - "42/media/lua/client/RadArcheryArrowSelect.lua"
  - "42/media/lua/client/RadArcheryNockedArrow.lua"
  - "42/media/lua/client/RadArcheryShotAmmo.lua"
  - "42/media/lua/client/RadArcheryProneBlock.lua"
  - "42/media/lua/shared/RadArcheryUnnock.lua"
  - "42/media/lua/shared/RadArcheryUnequip.lua"
  - "42/media/lua/shared/RadArcheryRack.lua"
  - "42/media/lua/shared/RadArcheryReload.lua"
  - "42/media/lua/shared/RadArcheryHookGuard.lua"
  - "42/media/lua/shared/RadArcheryQuiverStow.lua"
  - "42/media/lua/shared/RadArcheryProne.lua"
  - "42/media/lua/shared/TimedActions/**/*.lua"
  - "42/media/lua/server/RadArcheryQuiver.lua"
  - "42/media/lua/shared/RadArcheryVehicle.lua"
  - "42/media/lua/client/RadArcheryVehicleBlock.lua"
  - "42/media/lua/client/RadArcheryVehicleWatchdog.lua"
  - "42/media/lua/server/RadArcheryVehicleCommand.lua"
  - "tools/arrow-selection-audit.py"
  - "tools/mod-compat-hook-test.lua"
  - "tools/loaded-arrow-test.lua"
  - "tools/shot-ammo-sync-audit.py"
  - "tools/shot-ammo-sync-test.lua"
---

# Nocking: the arrow lives in modData, never in the live AmmoType

> **The crossbow** (2026-10-20) rides the same `RadArchery_loadedArrow` key, the durability-trap
> mirror and the tap-R / rack / reload doors, with its own three actions and a `cocked` modData
> flag -- see `crossbow.md`. Its actions write `WeaponReloadType` and the step flag **before**
> `setActionAnim`, because `PlayerActionsState.setParams` captures action variables on entry
> (`PlayerActionsState.java:92-113`); `RadArcheryNockAction:start` writes `bownock` after it.

> **Retired audits.** `quiver-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**The nocked arrow is chosen by the player and carried in modData — the live AmmoType is
never rebound.** Until 2026-08-13 `RadArcheryBow.lua` rebound `setAmmoType` from client Lua to
the best arrow in inventory. That works in single-player and **cannot** work on a server:
`ammoType` is in neither `SyncHandWeaponFieldsPacket` (`:29-70`) nor `HandWeapon.save`
(`:1612-1730`), so the server's copy of the bow keeps the script value and
`ISReloadWeaponAction:serverStart` → `initVars` (`:123-126`) finds no matching ammo and
`forceComplete`s (`:167-169`). Server players could only ever fire carved arrows, and
single-player never runs `serverStart`, which is why it did not reproduce locally.

Now: `RadArcheryNockAction` (`lua/shared/TimedActions/`) takes the arrow as a **constructor
parameter**, which `NetTimedAction.set` serialises by name (`:41-52`) and the server replays
through `.new` (`:150-168`); its `loadAmmo` writes `RadArchery_loadedArrow` into the bow's
modData before delegating, so vanilla's own `syncHandWeaponFields` (`:244`) carries it back
down to the client.

**Ask `RadArchery.loadedArrow(weapon)` for the arrow — never `getAmmoType()`.** Callers: the
unnock action, the selection UI (`RadArcheryArrowSelect.lua`), `RadArcheryBow.lua`'s damage
sync, and the two Archery-skill handlers (`RadArcheryAiming.lua`'s hit-chance bonus,
`RadArcheryNockedArrow.lua`'s off-hand display). `getAmmoType()` itself now has exactly one
caller left in the whole mod: the last-resort fallback inside `RadArchery.loadedArrow` for a bow
this version has never nocked.

- **`RadArchery_loadedArrow` is never cleared, and that is deliberate.** Read it while
  `getCurrentAmmoCount() > 0` and it names what is nocked; read it while the bow is empty and
  it names the sticky preference for the next nock. One key, two readings, and so no
  client-side write to lose — `SyncHandWeaponFieldsPacket.processClient` calls
  `getModData():wipe()` before copying the server's table in (`:219-227`), so anything the
  client writes on its own is destroyed on the next sync of that weapon.
- **Both timed-action classes MUST stay in `lua/shared/TimedActions/`.** `NetTimedAction.parse`
  resolves the class server-side with `LuaManager.get(type)` (`:150`); from `lua/client/` the
  server gets `action = null` and the reload silently never happens. And `new()`'s parameter
  name must equal the field name it assigns, because the serialiser pairs them by name.
- `RadArchery.BowArrowPreference` survives as the **fallback** for a player who has not chosen,
  not as the rule. `carved` is its last *plain* arrow; special arrows (`firecracker`) follow it,
  so a bare tap of R never auto-picks one over a plain arrow. Selection UI is `lua/client/RadArcheryArrowSelect.lua`: the reload radial,
  tap-`R`, and right-click → "Nock in *(bow)*".
- `RadArcheryBowReload.lua` and `RadArcheryBowUnload.lua` are **gone**, absorbed into the two
  action classes' `start` methods, where the `bownock` redirect cannot reach a firearm.

## Both actions must end their own animation on an MP client

**Vanilla ends a reload from inside the branch it skips on a client, so the mod has to end it
instead — otherwise the anim graph plays the whole nock a second time.** This shipped in the
first MP build and was reported as "the reload animation plays twice, every single time".

`ISReloadWeaponAction:animEvent` puts its **entire** `loadFinished` branch behind
`if not isClient()` (`:199`), and `ISUnloadBulletsFromFirearm` only sets `unloadFinished` once
the bow already reads empty (`:88-94`), which on a client it does not until the server's sync
lands. Either way the client reaches the end of the clip and does nothing: `isLoading` /
`isUnloading` stay set. Single-player clears `isLoading` inside `loadAmmo` (`:248`) at that same
instant, which is why neither reproduces locally.

What the graph then does with the leftovers, verified against `projectzomboid.jar`:
`m_EarlyTransitionOut` makes `LiveAnimNode.addMainTrack` arm the early fade-out (`:351-359`), so
the End event fires one blend-out before the last frame (`AnimationTrack.java:425-431`);
delivering it sets that node's `transitioningOut` (`LiveAnimNode.java:531-538`, on by default —
`Animation.java:12`); `AnimLayer.findLiveNode` refuses to reuse a `transitioningOut` node
(`:889-905`), so `getOrCreateLiveNode` allocates a fresh one and replays the clip from zero
(`:875-887`) — because the node's conditions all still pass.

- **Clearing the anim variable is the fix; the timer alone is not.** Both `animEvent` overrides
  clear their variable on the client so the node cannot be re-entered. Shortening the server
  timer without that still leaves a ~200 ms stub of a second play.
- **The server duration comes from `RadArchery.bowNockMs`**, replacing vanilla's hardcodes —
  1000 ms for the nock (`ISReloadWeaponAction.lua:180`; bows declare
  `WeaponReloadType = handgun` so they land in that else-branch) and 2300 ms for the un-nock
  (`ISUnloadBulletsFromFirearm.lua:40`), which remain only as the unknown-bow fallback. It was
  a single constant `BowActionEndMs` (467) until 2026-08-27; that constant pre-subtracted the
  blend and was divided again by `ReloadSpeed`, which made single player and multiplayer
  disagree by up to 88 ms. **See [[reload-speed]]** for the curve, the algebra and why the
  table is in milliseconds.
- **Emulated events REPEAT.** `LuaManager.java:10173-10178` passes `isOnce = false`, so
  `AnimEventEmulator.update` re-fires every `duration` until the action ends — never pass 0.
  `RadArchery.UnnockReturnMs` (100) must stay below the SHORTEST nock the curve can produce:
  the arrow has to be back before `unloadFinished` is emulated, at every skill level, or the
  count guard refuses to complete.
- Every branch added for this is gated on `isClient()`, so single-player behaviour is unchanged.
- **And if the clip never plays at all, neither `loadFinished` nor `unloadFinished` ever
  arrives** — not late, never. A clip missing from `skinningData.animationClips` yields no
  `AnimationTrack` (`AnimationPlayer.java:427`) and so no node callbacks (`LiveAnimNode.java:519`),
  which on a single-player client leaves the action stuck in `characterActions[0]` for the session.
  Both action classes carry a wall-clock watchdog that `forceStop()`s themselves rather than wait
  forever. **See [[reload-speed]]** for the constant, why it is `forceStop` and not
  `forceComplete`, and the 30-minute engine ceiling it tightens on MP.

## `RadArcheryNockAction:complete()` is defined to keep other mods' firearm cosmetics off the bow

Added 2026-08-22, shipped in 1.5.1. **`arrow-selection-audit.py` fails if the override is removed.**

**The bug.** With Gunworks Framework (SWMG) + Guns of Marz installed, pressing `R` nocked an arrow
and then instantly un-nocked it: the animation played, no arrow reached the off-hand, and the bow
read empty and could not be fired. Reported after 1.5 and **reproduced in single player**. A probe
logging ammo either side of every method:

```
loadAmmo AFTER   ammo=1/1        <- our nock succeeded
complete ENTER   ammo=1/1
EQUIP new=nil       secondary=RadNockedArrowFletched
EQUIP new=RadCarvedBow secondary=nil
complete EXIT    ammo=0/1        <- something emptied the bow inside complete()
```

**The chain.** Gunworks wraps `ISReloadWeaponAction:complete` (`AnimationsHooks.lua:24-31`) and
calls `Animations.CallAnimate` unconditionally. `CallAnimate` has two halves
(`Animations.lua:106-109`) and only the **first** is guarded: `CallAnimationFunction` returns early
for a weapon it has not registered, but `CallSyncHandWeaponFields` has no guard at all and runs for
every ranged weapon in the game. It does
`setPrimaryHandItem(nil)` → `setSecondaryHandItem(nil)` → `setPrimaryHandItem(weapon)` →
`setSecondaryHandItem(weapon)` to force a model refresh. `setPrimaryHandItem` fires
`OnEquipPrimary` (`IsoGameCharacter.java:3689-3720`), and this mod rightly treats a bow leaving the
hand as reason to return its arrow — the unequip doors above. **Those doors cannot tell a synthetic
hand swap from a real one**, so the mod un-nocked the arrow one line after nocking it.

**Why override rather than guard the unequip doors.** The doors are correct; a reload finishing is
simply not a hand change, and our action has no business on a firearm-cosmetics hook. Vanilla
`ISReloadWeaponAction:complete` is exactly `return true` (`:188-190`), so the override is
byte-faithful and loses nothing.

**Why it must be a definition on this class, not a captured original.** `RadArcheryNockAction` is a
`derive()` of `ISReloadWeaponAction`, so an undefined method resolves through the metatable **at
call time** and reaches whatever the last-loading mod left on the base table. That is why the bug is
**load-order independent** and reordering the mods does not fix it: whichever loads first, the
lookup still lands on Gunworks' wrapper. Capturing the original into a file-scope local would
"work" only while RadArchery loads first and would silently re-break the moment it did not.
Defining the method here ends the lookup at this table for every load order and every wrapping mod,
present or future.

Gunworks is not doing anything unreasonable; it simply cannot know a bow is on its hook. Its own
equip listener is protected from the same swap by a `GW_SkipEquipRestoreCount` marker it sets in
`MarkSkipEquipRestore` — proof the synthetic events are known to be disruptive.

**`RadArcheryUnnockAction:complete()` closes the same door.** Gunworks wraps
`ISUnloadBulletsFromFirearm:complete` with the same unguarded `Animations.CallAnimate`
(`AnimationsHooks.lua:101-105`). No arrow is lost there the way it is on the nock — by then the bow
is already empty, so the unequip doors find nothing to return — but the swap still rips the off-hand
out from under `RadArcheryNockedArrow.lua` and fires two bogus equip events per un-nock. Vanilla's
is likewise exactly `return true` (`:47-49`).

### Other details of the two action classes

- **`RadArcheryNockAction` requires `RadArcheryQuiverStow` explicitly**, because `setBowNockSpeed`
  reads the worn quiver and `RadArcheryQuiverStow` requires the registry — so the registry cannot
  require it back. The dependency is named rather than left to load order.
- **`serverStart` is faithful to vanilla (`:163-182`) apart from the duration.** The
  `ejectSpentRounds` call and the `not self.bullets -> forceComplete` guard are what make an MP nock
  *terminate* when the chosen arrow cannot be found server-side; dropping either hangs the action.
- **`initVars` is the Firecracker Arrow's ignition gate** (2026-10-06, verified SP and on a
  dedicated server). A row flagged `detonates` with no igniter carried
  (`RadArchery.findIgniter`) returns **before `self.bullets` is assigned**, so the refusal reuses
  the guard above: `start()` ends in `forceStop()` (`ISReloadWeaponAction.lua:105-108`) and
  `serverStart()` in `forceComplete()`. `initVars` runs on the SP host, the MP client and the
  server, and the server's inventory is the authority — no new refusal mechanism. The radial is
  courtesy only. See `firecracker-arrow.md`.
- **`initVars` must run before `setActionAnim` (`:56-57`)**, because
  `AnimLayer.startLiveNodeTracks` samples `ReloadSpeed` when the track starts (`:913`), not
  continuously.
- **The nock's `animEvent` copies vanilla's `loadFinished` branch (`:198-210`) for the same
  reason the un-nock copies its own**: vanilla awards the **Reloading** perk there and a bow
  trains Archery, and an award taken back afterwards is a phantom level-up. Faithful otherwise —
  `loadAmmo` under the same `if not isClient()`, and the client-side `isLoading` clear the
  section above requires. See [[archery-skill-xp]] for the rate.
- **The un-nock's `animEvent` copies vanilla's body (`:60-87`) rather than delegating and
  correcting**, because delegating would add the *wrong* item first and there is no clean way to
  take it back. Its `count` logic is kept faithful to vanilla even though every bow is
  `MaxAmmo = 1` / `InsertAllBulletsReload = FALSE` and it always resolves to a single pass —
  divergence would be a trap for whoever adds a multi-shot bow.
- **The ammo count drops whether or not the arrow came back.** A destination that refuses it is not
  a reason to leave the bow nocked with the clip already played: that re-arms the `animEvent` count
  guard at `:89` and hangs the action.
- **`start()` redirects only the anim variable.** Bows keep `WeaponReloadType = handgun` on the item
  script so the reload *logic* stays vanilla; the variable is what selects
  `AnimSets/player/actions/LoadBow.xml`. This absorbed what `RadArcheryBowReload.lua` used to do by
  wrapping the vanilla action, and here it cannot affect a firearm.

## Tap R is a plain table field, so the last mod to load owns it

Added 2026-09-06. **`arrow-selection-audit.py` fails if the installer stops being named, stops
reassigning the field, or stops re-asserting on `Events.OnGameBoot` and `Events.OnGameStart`.**
**The `OnGameStart`-only shape described below was superseded the next day** — read this section
for the collision it explains, then the harness section after it for what actually ships.

**The bug.** With the Workshop 3633421539 pack (`ModernFirearmsSystem`) enabled alongside this mod,
tapping `R` with a bow equipped did nothing at all — no animation, no arrow, no console line,
**no error**. Holding `R` still worked. That asymmetry is the whole fingerprint: hold-R goes through
`ISFirearmRadialMenu.fillMenu`, which nothing else touches, while tap-R goes through
`ISReloadWeaponAction.BeginAutomaticReload` (`ISFirearmRadialMenu.lua:460`, a live table lookup made
at the moment of the key release).

**The chain.** `BeginAutomaticReload` is a plain field on a shared vanilla table. It is not resolved
through a metatable, so there is no dispatch to win — **assignment is the entire mechanism, and
whichever mod's file parses last owns the field for the rest of the session.** The pack's
`ReloadAmmoInBox.lua` reimplements it from scratch with no captured original and no call-through of
any kind, so once it parses, our wrapper is simply gone. An empty bow then routes to vanilla
`ISReloadWeaponAction:new` instead of `RadArcheryNockAction`; nothing throws, because from the
engine's side an ordinary reload ran to completion and merely used the wrong item. The reporter's
own load order put RadArchery before the pack, which is why it reproduced for them and not for
everyone.

**The fix is re-assertion, not a better capture.** The wrapper and its installer are both named, so
the installer can ask *by identity* whether it already owns the field, and it runs twice: once at
parse time, and again on `Events.OnGameStart`. `OnGameStart` fires from `IngameState.enter()`
(`IngameState.java:763`), which cannot run until a world is entered — necessarily after every
enabled mod's client Lua has parsed. So by the time our handler runs, every other mod's parse-time
overwrite has already landed and is captured as the delegate, **in either load order**. The identity
check is what makes a second firing (a same-session save reload) a no-op instead of nesting our
wrapper inside itself.

**Do not try to fix this the way `complete()` was fixed.** The Gunworks collision two sections up
was closed by *defining* `complete()` on our own `derive()`d class, which ends the metatable lookup
at our table for every load order. **That technique does not transfer here** — there is no derived
class and no dynamic lookup, only one shared field and a race to assign it last. The transferable
lesson is the general one: a file-scope capture is only correct while we happen to load in a
particular position, and nothing guarantees that position.

**Known limitation, accepted.** A third mod that also defers an unconditional, call-through-free
overwrite to an event firing after our `OnGameStart` handler would still win. None is known; the
pack's own `MFSReloadGuard.lua` accepts the same limitation for the same reason. If one is ever
reported, the discriminating question is where its assignment happens: **at parse time this fix
wins; from a later event it needs re-evaluating.**

**Two things not to touch.** Never edit the other mod's files, and never go back to a file-scope
capture. `installBeginAutomaticReload` no longer exists — the named-local installer this section
describes was replaced on 2026-09-06 by the shared harness below, and the audit now binds on
`RadArchery.installTableHook` instead.

## The shared hook-install harness — generalising tap-R without opening a cycle

Added 2026-09-06; the report's ordering corrected 2026-09-07. **`arrow-selection-audit.py` owns the
wiring and `luajit tools/mod-compat-hook-test.lua` owns the delegate arithmetic.**

**Three plain vanilla table fields, one installer.**
`lua/shared/RadArcheryHookGuard.lua` exports `RadArchery.installTableHook(name, obj, field,
handleBow)`, and all three contested fields go through it: `ISFirearmRadialMenu.fillMenu` and
`ISReloadWeaponAction.BeginAutomaticReload` (both `RadArcheryArrowSelect.lua`, `lua/client`) and
`ISRackFirearm.removeBullet` (`RadArcheryRack.lua`, `lua/shared`). The bow logic stays in its own
file as a `handleBow(callThrough, ...)` function; the harness owns only the install and the
call-through, so `callThrough` replaces what used to be a captured `original_x`.

**Hook 4 is deliberately not one of them.** `OnPressRackButton` is an `Events` listener swapped by
reference, and listeners coexist rather than displace each other — there is no field to lose and no
delegate chain to close. **Hook 5, `OnPressReloadButton` (`RadArcheryReload.lua`, 2026-09-12),
follows the identical shape for the identical reason.** Each keeps its own install-or-refuse path
and only *records* its outcome, through `RadArchery.recordHookStatus(name, status)`, so one report
names all five.

**Generalising the tap-R re-assert naively opens a delegate CYCLE, and it was live before this.**
We install at parse time; a mod parsing after us captures **our** wrapper as its "original"; our own
re-assert then captures **their** wrapper as our delegate. Ours calls theirs, theirs calls ours,
forever. Both are proper tail calls, so it does not blow the stack and produces no traceback — the
game simply **hangs**, with nothing in `console.txt` ever naming RadArchery. Part 1 of
`mod-compat-hook-test.lua` reproduces it from the pre-feature source, bounded at 50 hops.

**The re-entrancy guard is what closes it.** `state.inFlight` is set around the call-through; being
re-entered while already dispatching *means* the cycle, so that path falls to `state.trueOriginal` —
captured once, on the first install, and never re-captured. The identity check (`current == ours`)
is separate and does a different job: it stops a second firing nesting the wrapper inside itself.

**`pcall`, not a bare call, and the reason is the failure it prevents.** One throwing mod inside the
delegate chain would leave `inFlight` stuck true for the rest of the session, permanently routing
every later call to true vanilla — a silent, total loss of the hook from one unrelated error. The
result is re-raised with `error(result, 0)` so the throwing mod's own bug still surfaces unchanged.
Part 3 proves the flag resets on that path. Both `pcall` and `error` were jar-verified in Kahlua
before use and have since been driven in a real session by a non-bow firearm reload.

**`Events.OnGameStart` and `Events.OnLoad` NEVER fire on a dedicated server.** This corrects the
tap-R section above, whose fix relied on `OnGameStart` alone. `OnGameStart`'s only trigger site is
`IngameState.enter()` (`IngameState.java:763-764`), and a dedicated server never calls it —
`GameServer` instantiates the state and then only ever calls `update()`. **`Events.OnGameBoot` is
the one event that fires in all three deployments after every enabled mod's Lua has parsed**
(`GameServer.java:1484`, `Core.java:3972-3985`), which is the whole precondition the re-assert
needs.

- **Every hook registers on both events, not just hook 3.** Hooks 1 and 2 live in `lua/client`,
  which a dedicated server loads checksum-only (`GameServer.java:1454-1460`,
  `LoadDirBase("client", true)`), so on that host they never install at all and their `OnGameBoot`
  registration is unreachable rather than wrong. A uniform rule is cheaper to keep correct than a
  per-hook one, and the report names only the hooks that actually registered — so a server's report
  lists three entries (`removeBullet`, `OnPressRackButton`, `OnPressReloadButton`: everything in
  `lua/shared`) and a client's lists five (those three plus `fillMenu` and `BeginAutomaticReload`),
  which is how you tell the deployments apart in a log.

**The report must be the LAST `OnGameBoot` listener, and this is load-bearing.** `reportHooks` is
registered when the guard file parses, which is necessarily **before** any caller has called
`installTableHook` — so it starts out ahead of every installer on the same event. `Event.callbacks`
is an `ArrayList` (`Event.java:22`); `Add` appends (`Event.java:104`), `Remove` drops the first
identity match and shifts the rest left (`Event.java:129`), and `trigger` walks it front to back by
index (`Event.java:54-66`). So every `installTableHook` call does a `Remove` then an `Add` on
`reportHooks`, which moves it to the tail. `OnGameStart` holds only installers and `OnLoad` only the
report, so `OnGameBoot` is the sole list that needs it.

- **Without it the report reads the field one dispatch too early**, before the re-assert it exists
  to report on. On a client this is masked — `OnLoad` fires later and that burst is accurate — so it
  survived client testing. On a **dedicated server** `OnLoad` never fires, so the inaccurate report
  is the *only* one, and that is where it was caught: a real server logged
  `removeBullet hook DEGRADED` while the hook was demonstrably live, the arrow coming back correct.
- **A wrong self-check is worse than none**, because the report is what a bug reporter pastes.
  Part 5 of `mod-compat-hook-test.lua` pins the order by modelling those `ArrayList` semantics, and
  asserts the pre-fix ordering still mis-reports — a test that only agreed with the fix would not
  catch a regression.

**`DEGRADED` is an honest observation, not an alarm, and must not be read as one.** It says exactly
one thing: the field was not ours at report time. A well-behaved mod that wrapped us **and calls
through** produces it too, and nocking, racking and un-nocking all still work. The discriminating
test is behavioural, never the line: rack a non-carved arrow with `x` and see what comes back, since
a genuinely lost `removeBullet` returns a **Carved Arrow** from the bow's permanent `AmmoType`.

**The `derive()` technique from the Gunworks collision still does not transfer here.** That one was
closed by *defining* `complete()` on our own `derive()`d class, which ends the metatable lookup at
our table in every load order. There is no derived class and no dynamic lookup in any of these three
fields — only a shared table, a plain assignment, and a race to write it last. Re-assertion plus a
re-entrancy guard is the answer for this shape; the `derive()` lesson is for the other one. The
transferable half is the general rule both share: **a file-scope capture is only correct while we
happen to load in a particular position, and nothing guarantees that position.**

## The rack door — `x` is a second way out of the bow

**Un-nocking has two entry points, and only one of them is the radial slice.** `x` is bound to
"Rack Firearm" (`keyBinding.lua:84`) and fires `Events.OnPressRackButton` →
`ISReloadWeaponAction.OnPressRackButton` (`:387-406`) → `ISRackFirearm`, which the mod did not
intercept until 2026-08-20. Bows are `HaveChamber = FALSE`, so a nocked bow passes `canRack`'s
no-chamber branch (`:33-35`) and `rackBullet` reaches `removeBullet`
(`ISRackFirearm.lua:82-87`) — **which builds the returned item from
`getAmmoType():getItemKey()`, the exact call `RadArcheryUnnockAction` exists to avoid.** Every
bow's AmmoType is permanently `radarchery:carved_arrow`, so `x` handed back a carved arrow
whatever was nocked, in every deployment including single player. Same defect, second door.

`lua/shared/RadArcheryRack.lua` shuts it twice, and both halves are load-bearing:

- **The routing.** For a bow the rack button queues `RadArcheryUnnockAction`, making `x`
  identical to the radial slice. Without it `x` also played the **wrong clip**:
  `ISRackFirearm:start` seeds `WeaponReloadType` from the item script (`:20`) and every bow
  declares `handgun`, so the bow un-nocked using vanilla's `UnloadHandgun`.
- **The item source.** `ISRackFirearm:removeBullet` is corrected for a bow regardless, because
  the key is not the only handle: the inventory context menu's "Unload Round From *(bow)*"
  (`ISInventoryPaneContextMenu.lua:1904-1906`) and the radial's `CRack` slice
  (`ISFirearmRadialMenu.lua:216-220`) reach the same action. Those are deliberately **not**
  re-routed — the context-menu one can fire on a bow that is not in hand — so the correction is
  the backstop under all of them.

- **It must live in `lua/shared`.** `rackBullet` → `removeBullet` runs under `if not isClient()`
  (`:154-166`), i.e. server-side in MP, and `lua/client` is loaded checksum-only on a dedicated
  server (`GameServer.java:1453`). Same trap as the two action classes.
- **Never reassign `ISReloadWeaponAction.OnPressRackButton`.** Vanilla registered the *function
  value* with `Events.Add` at `ISReloadWeaponAction.lua:541`, so overwriting the field leaves the
  event holding the original — the change reads as installed, nothing errors, and `x` still
  racks. Swap the listener by reference, as `RadArcheryXP.lua`'s `install()` does on
  `OnWeaponHitXp`, and never behind an "already installed" boolean: `/reloadalllua` re-runs
  vanilla's file and re-adds its listener, so a skip would leave both registered and `x` would
  un-nock *and* rack.
- **`RadArchery.unnock` in that file is the only place an un-nock is queued.**
  `RadArchery.Select.unnock` delegates to it. Two copies of the queue call would be two things to
  keep in step.
- Vanilla's `shift and gun:isSelectFire()` fire-mode branch (`:388-392`) is **not** reproduced.
  `HandWeapon.isSelectFire` is `fireModePossibilities.size() > 1` (verified against
  `projectzomboid.jar`) and every bow declares `FireModePossibilities = Single`, so it is
  structurally unreachable for a bow — not silently dropped.
- **A jammed bow is handed BACK to vanilla, and without that branch a jam is unclearable.**
  `checkJam` runs *after* the shot's ammo decrement (`ISReloadWeaponAction.lua:509-520`), so a bow
  always jams **empty** — and then both keys dead-end: `R` returns at `BeginAutomaticReload`'s
  `if gun:isJammed() then return end` (`:358-360`), and `x` reaches `RadArchery.unnock`, which
  refuses an empty bow and queues nothing. Only the radial's Unjam slice and the context menu are
  left, which reads to the player as *"can't reload, hold R and it comes back"*. Vanilla's
  `ISRackFirearm` is the correct destination, not a fallback: bows are `HaveChamber = FALSE`, so
  `rackBullet` takes its else branch (`:69-77`), skips `removeBullet` while jammed and ends in an
  unconditional `setJammed(false)` — one press, one clear, no roll, no arrow conjured
  (`checkUnJam`'s dice only apply to chambered weapons). The accepted cost is vanilla's
  UnloadHandgun clip, since `ISRackFirearm:start` seeds `WeaponReloadType` from the item script.
  **`JamGunChance = 0` is a guarantee, not a low roll, and no server setting can undo it.**
  `HandWeapon.checkJam` returns at `if (chance == 0.0F)` (`HandWeapon.java:2428-2431`)
  *before* it rolls, and `chance` is the field times the sandbox `FirearmJamMultiplier`.
  Both Lua callers skip the call outright as well (`ISReloadWeaponAction.lua:518`,
  `ISRackFirearm.lua:65`), and nothing in vanilla or this mod ever calls `setJammed(true)`.
  **The branch is dormant, not dead.** Every bow ships `JamGunChance = 0`, so it never runs
  today; it was raised to 1 on 2026-08-21 as an experiment and returned to 0 the same day. It
  stays because raising that field arms the trap instantly and silently, and
  `arrow-selection-audit.py` fails if the branch is removed — it reads as deletable, which is
  exactly the problem.

### Details of the rack interception that read as optional and are not

- **The original is captured ONCE, and that is now the harness's job.**
  `RadArchery._vanillaRemoveBullet` is gone; `installTableHook` holds `state.trueOriginal` and
  captures it on the first install only. The hazard it guards is unchanged: `/reloadalllua` re-runs
  vanilla's `ISRackFirearm.lua` before this file, restoring the original, while
  `/reloadlua "RadArcheryRack.lua"` re-runs this file with our wrapper already installed. Keeping
  the first capture is what stops the wrapper wrapping *itself* and recursing on a keypress.
- **If `OnPressRackButton` cannot be found, install NOTHING rather than half of it.** Adding our
  listener without being able to remove vanilla's leaves both registered, and a bow would un-nock
  *and* rack on one press. The `removeBullet` correction is unaffected, so that degrades to "the
  animation is wrong", not to the bug — and it prints a loud line saying so.
- **`canRack` rather than a bare ammo test**, to stay on vanilla's footing. Past the jam branch and
  the in-flight swallow it reduces to "an arrow is nocked": `HaveChamber = FALSE` removes all three chamber branches, and
  `ManuallyRemoveSpentRounds = FALSE` means spent rounds never accumulate.
- **`x` during a nock or an un-nock is SWALLOWED — it cancels nothing.** Fixed 2026-09-13
  (`2026-09-13-x-mid-nock-swallow-plan.md`). Until then this page said `x` mid-nock cancelled the
  nock, reproducing vanilla's `:402-404`. **It never did.** The hook's `isLoading` →
  `ISTimedActionQueue.clear` branch sat *below* its `canRack` check, and `canRack` is false for a
  bow's entire nock: its only true branch for a chamberless bow is `ammo > 0`
  (`ISReloadWeaponAction.lua:33`), and ammo stays 0 until `loadAmmo`, which clears `isLoading` in
  the same call (`:247-248`). The branch was unreachable from the day it was written. What the
  press *did* do came from the engine, before our listener ran at all: `IsoPlayer.checkReloading`
  sets `WeaponReloadType` to the item script's `handgun` and only then fires `OnPressRackButton`
  (`IsoPlayer.java:3533-3535`, the stomp at `:3534`, jar-confirmed). The hook returned on `canRack`
  without undoing it, so the clip snapped to vanilla's `LoadHandgun` node until the untouched nock
  finished underneath.
- **Mid-un-nock, on an MP client, it also queued a duplicate.** The client never decrements the
  bow itself, so its copy reads 1 until the server's sync lands — about `UnnockReturnMs` plus a
  round trip. For that window `canRack` was true, `x` reached `RadArchery.unnock`, and a second
  `RadArcheryUnnockAction` queued behind the first, later playing a whole un-nock clip for an empty
  bow. Single player never saw it: there the arrow returns on `UnloadBow.xml`'s `Start` event, so
  the bow reads 0 from the first frame and only the stomp showed.
- **The fix is the reload door's, shape for shape.** Whenever `isLoading` or `isUnloading` is set,
  `_rackHook` re-asserts `WeaponReloadType` from `RadArchery.BowReloadAnim` and returns — after the
  jam branch, before `canRack` is consulted. `x` on an idle nocked bow still un-nocks. The
  re-assert helper is a file-local copy of the reload door's, not a shared export, so the two door
  files stay independent. **Never write "`x` cancels a nock" again** — no key does, on either door.
  An arrow mid-nock is not lost either way: `RadArchery.Select.nock` only moves it to the main
  inventory, and it does not enter the bow until `loadAmmo`.
- **`RadArchery.unnock`'s ammo guard is not decoration.** `RadArcheryUnnockAction` inherits
  vanilla's `animEvent` count check (`ISUnloadBulletsFromFirearm.lua:60-64`), so queueing on an
  empty bow leaves an action that returns nothing while the character plays the whole clip.

## The reload-button door — `R`/RB during an in-flight nock or un-nock

Added 2026-09-12 (`2026-09-12-reload-press-spam-plan.md`). **`arrow-selection-audit.py` fails if
the listener is lost, reassigned rather than swapped, moved out of `lua/shared`, stops checking
either flag, calls `ISTimedActionQueue.clear`, or stops recording its outcome — and if the RB
queue gate below goes.**

**Every press of `R` or RB reaches Lua, whatever is already running.** `IsoPlayer.checkReloading`
(`IsoPlayer.java:3525-3539`) fires `OnPressReloadButton` on a one-tick press edge
(`TimedInputHandler.java:44-73`, keyboard and gamepad alike) with no in-flight check, and first
sets `WeaponReloadType` to the item script's value (`IsoPlayer.java:3531`) — the rack key's stomp,
one branch up. Vanilla's listener then treats a second press as *cancel and rack*: while
`isLoading` it clears the queue and queues `ISRackFirearm` (`ISReloadWeaponAction.lua:378-380`).
For a firearm that is the intended interrupt. For a bow the clear kills the nock and the rack
`forceComplete`s at once, since `canRack` is false on an empty chamberless bow
(`ISRackFirearm.lua:14-16`). Nothing throws and nothing prints: **spamming `R` silently killed the
nock.** An un-nock sets `isUnloading` instead, so vanilla's branch never ran there — but the stomp
still did, and the clip snapped to vanilla's unload node mid-draw.

`lua/shared/RadArcheryReload.lua` (Hook 5) swallows the press for a bow with `isLoading` or
`isUnloading` set, re-asserting `WeaponReloadType` from `RadArchery.BowReloadAnim` to undo the
stomp. Every firearm, and a bow with nothing in flight, goes to vanilla unchanged. Tap-R's nock
never started from this event anyway — it comes from `ISFirearmRadialMenu`'s key release and
`BeginAutomaticReload` — so an idle bow nocks exactly as before.

- **Swapped by reference, like the rack door's listener, for the same reasons.** Vanilla
  registered the function value (`ISReloadWeaponAction.lua:540`), so reassigning the field is a
  silent no-op; and if vanilla's listener cannot be found, the file installs nothing rather than
  leave both listening. It follows Hook 4's shape, not the table-field harness's — see the harness
  section above.
- **Both flags, not just `isLoading`.** Un-nocking sets only `isUnloading`
  (`ISUnloadBulletsFromFirearm.lua:16`); checking one would have left the un-nock's stomp in place.
- **Gamepad RB had a second, separate gap.** Keyboard's `ISFirearmRadialMenu.checkKey` refuses
  while any action is queued (`ISFirearmRadialMenu.lua:370-393`), but `onJoypadButtonReleased`
  (`:355-368`) calls `BeginAutomaticReload` behind only a 500 ms timing test, so RB spam mid-nock,
  mid-un-nock or mid-quiver-transfer could queue a second action behind the first.
  `beginAutomaticReloadBow` (`RadArcheryArrowSelect.lua`) now carries `checkKey`'s own gate,
  `#queue.queue > 0` — refusing behind *any* action, deliberately as wide as keyboard's. The
  right-click "Nock in *(bow)*" is deliberately left ungated.
- **No key cancels an in-flight nock any more.** `R` and `x` both swallow. Escape still stops it,
  as it stops any action.

### A second listener on the same event, and why the fix is a TAIL listener

Added 2026-09-15 (`2026-09-15-reload-press-spam-mod-conflict-plan.md`), after the swallow above was
found on a 29-mod dedicated server to be defeated: Hot Brass - Tactical Reload's own listener ran
vanilla's cancel-and-rack anyway. The symptom was the seed report's five-step loop — nock clip, a
vanilla-looking clip from the rack action that press queued, the nock cancelled, an un-nock clip,
repeat — with the arrow landing back in inventory.

**`Events.OnPressReloadButton` has no "consumed" signal.** `Event.callbacks` is an `ArrayList`
walked front to back by index (`Event.java:54-66`), so **every** registered listener runs on every
press, in registration order, regardless of what an earlier one did. Hook 5 swallowing a press ends
Hook 5's own function and nothing else; a listener sitting behind it still gets the same press.

**Hot Brass - Tactical Reload registers one, and for a bow it fires unconditionally.** Its listener
falls through to a raw file-scope copy of vanilla's own `OnPressReloadButton` for any weapon with
no `MagazineType` — which is every bow — so vanilla's cancel-and-rack ran anyway:
`ISTimedActionQueue.clear` killed the nock before `loadAmmo`, and the bare `ISRackFirearm` it then
queued bypassed the rack door entirely, because Hook 4 intercepts the `OnPressRackButton` **event**
and that path never fires it. Guns of Marz registers on the same event. No arrow was lost either
way — `RadArchery.Select.nock` had already moved it to the main inventory and `loadAmmo`, the one
place that spends it into the bow, never ran.

**THE TRAP: a same-function set-then-restore cannot work, and it is the obvious first attempt.**
Setting `ISReloadWeaponAction.disableReloading = true` and restoring it before Hook 5's own
function returns changes nothing, because `Event.trigger` calls each listener **to completion**
before advancing to the next index (`Event.java:54-66`). By the time the later listener runs, the
earlier one's restore has already happened, and it reads exactly the value it always would have.
This version was written out and abandoned before it shipped. Do not reach for it again.

**The fix is a tail closure, armed mid-dispatch.** The swallow branch saves the current
`disableReloading`, sets it true, re-asserts the bow's clip, and `Add`s `reloadTail` to the very
event it is being dispatched from. `trigger`'s loop bound is `n < this.callbacks.size()`,
re-evaluated every iteration rather than cached (`Event.java:54`), and `Add` appends to the live
list — so the tail lands at a higher index than every sibling and is guaranteed to run **last, in
this same press**. It restores the saved value, re-asserts the clip a second time defensively, and
`Remove`s itself so it does not linger into the next press.

- **The saved value is restored, never a literal `false` or `nil`.** Vanilla's tutorial sets
  `disableReloading = true` for its whole run (`Tutorial1.lua:316`) and never visibly clears it, so
  a hardcoded restore would silently break reloading the one time it mattered.
  `arrow-selection-audit.py` fails on a literal restore, on an inline same-function restore, on a
  tail that never removes itself, and on a missing failsafe.
- **A one-shot `Events.OnTick` backstop restores the flag next tick** if the tail somehow never
  fired this dispatch. `Event.java:57-61` gives each closure its own `try/catch`, so one throwing
  sibling should not stop the loop reaching the tail — the backstop is cheap insurance against a
  stuck flag disabling every firearm's reload for the session, not a known path.
- **The pending state is global, not keyed per player.** Safe because one press's whole dispatch,
  tail included, unwinds before the next local player's `checkReloading` runs on that same main
  thread. Reasoned, not tested in split-screen; if it is wrong the flag still cannot stick, since
  both the tail and the `OnTick` backstop clear it unconditionally.
- **A non-bow never reaches any of this.** `isBow(gun)` is tested first and hands the press to
  vanilla, so no firearm in any mod sees the toggle. Neither does the dedicated server binary:
  `OnPressReloadButton` only fires on the pressing player's own client, so the tail is never even
  armed there.
- **GaelGunStore's `overridePendingReloadType` is a no-op for a bow on this event**, and is named
  here only so nobody re-investigates it: it resolves the type from the **item script's** declared
  `WeaponReloadType`, which is `handgun` for every bow and therefore already a vanilla type, so it
  returns without ever calling `setVariable`. It is not part of the mechanism and nothing in this
  door reads, copies or depends on it.

**Verified in game 2026-09-15 by the user**, in single player and on the 29-mod dedicated server
with a second player watching: spamming `R` mid-nock and mid-un-nock does nothing observable, for
the spamming player or the observer. Gamepad RB was tested on the server too, and so was `x` — the
rack door above, which shares that session's record. The regressions hold — a firearm tapped mid-reload still stops
and racks, an idle bow still nocks on one `R`, and a vanilla firearm reloads normally straight
after a rapid double-tap, which is what confirms `disableReloading` round-trips instead of
sticking. The hook's `console.txt` report line is unchanged on both hosts. The one box not run is
the SP isolation test on **unfixed** code; the server failure earlier that day, with Hot Brass
enabled and no fix present, is that reproduction on a wider mod list.

## Two un-nocks, four letters apart

`RadArchery.unnock` (`RadArcheryRack.lua`) **queues** `RadArcheryUnnockAction` — the player-facing
un-nock, with its clip and its timer. That is the right door for the radial slice and the rack key.

`RadArchery.unnockNow` (`RadArcheryUnnock.lua`, extracted from `RadArcheryUnequip.lua` on
2026-08-24) **mutates immediately**. It is the right door when there is no animation to play and no
player intent to honour: a bow leaving the hand, a bow arriving already nocked from a previous
session, and a player lying down. For prone the queued door is not merely wrong but **blocked**
(`lethal-stealth.md`). The near-identical names are a hazard; each file's header points at the
other.

`lua/shared`, not `lua/client`: both callers run on the authoritative host, which in MP is the
server.

- **`RadArchery.isNocked` guards the method as well as the value.** A non-weapon reaching it would
  be a hard error, and it runs on the server for every hand change every player makes.
- **The ammo count is zeroed only if the arrow actually landed somewhere.** `stowArrow` returns the
  container it used, or nil when `instanceItem` could not build the arrow at all. Zeroing regardless
  would delete the arrow to tidy up a state the player cannot see; the rule is that a failure leaves
  the loud symptom rather than a quiet loss.
- **`syncHandWeaponFields` is a no-op unless `GameServer.server`**
  (`LuaManager.java:10252-10256`), so single player pays nothing — and without it an MP client keeps
  its own copy at 1 and goes on drawing the off-hand arrow for a bow the server has already emptied.

## The unequip door — a bow out of the hand holds no arrow

**Taking a nocked bow out of the primary hand returns the arrow and empties the bow**
(`lua/shared/RadArcheryUnequip.lua`, added 2026-08-21). It is the third of **four** ways an arrow
comes back out of a bow, and like the other three it routes through `RadArchery.stowArrow`.

It exists to delete a state, not to add a behaviour. A bow that kept `getCurrentAmmoCount() == 1`
across an unequip came back into the hand as a two-hand firearm with ammo and **no display
arrow** — `RadArcheryNockedArrow.lua` only claims the off-hand from `OnPlayerUpdate` and
`OnEquipPrimary`, so for the frames before it does, vanilla's rifle nodes win on `Weapon ==
firearm` alone. Reported 2026-08-21 as *"vanilla animations get used when you equip a bow that is
already nocked"*. **Widening the display handler would not have fixed it**: there is no correct
animation for a bow that arrives in the hand already drawn, because the nock clip never played.

- **`lua/shared`, mutation gated on `not isClient()`** — the ammo count belongs to the
  authoritative host, and in MP that is the server. `OnEquipPrimary` does reach it:
  `EquipPacket.processServer` calls `setPrimaryHandItem` on the server's own copy
  (`EquipPacket.java:171-176`), and `setPrimaryHandItem` triggers the event unconditionally once
  the item changes (`IsoGameCharacter.java:3689-3720`). The same guard keeps it inert on an MP
  client, where the event **also fires for remote players** via `processClient`.
- **The event carries the NEW item.** `triggerEvent("OnEquipPrimary", this, leftHandItem)` runs
  *after* `this.leftHandItem = leftHandItem` (`:3718-3720`), so the bow being put away is
  unrecoverable by the time Lua runs — hence the one-entry-per-character table. **Do not replace
  it with an inventory scan**: unequipping by dragging the bow straight into a backpack moves the
  item and clears the hand in an order this file does not control.
- **`syncHandWeaponFields` is required**, or the server empties the bow and the owning client
  keeps its copy at 1 — still drawing the off-hand arrow, still refusing to reload.
- **`RadArchery_loadedArrow` is not cleared.** The ammo count is what says an arrow is on the
  string; the modData key is the bow's memory of which arrow, and `RadArchery.loadedArrow`
  documents both readings.
- **The ammo count is zeroed only if the arrow actually landed somewhere.** `stowArrow` returns
  the container or nil; zeroing regardless would delete the arrow to tidy up a state the player
  cannot see.
- **`lastBow` is bounded, not a cache.** An entry exists only while that character's primary hand
  holds a bow, and the handler's first line clears it the moment anything else is equipped. The
  residual case is a player who disconnects mid-draw, stranding one entry — one dead `IsoPlayer`,
  one dead bow — until the server restarts. Deliberate: the alternatives are a logout event that
  does not exist in all three deployments, or storing the marker in the bow's modData, which would
  persist the state into the save file and defeat the whole point of the file.

### DOOR 2 — a bow ARRIVING in the hand already nocked

Added the same day as door 1, after door 1 alone was shown on a real server to fix every case
**except the first bow equipped after a restart**.

`InventoryItem.save` writes `currentAmmoCount` whenever it is non-zero (`:1774-1776`) and `load`
restores it (`:2102`), so nocked-ness **persists across a save, a relog and a server restart**.
Door 1 can only prevent a bow *entering* that state during a session; it is powerless against a bow
that was already in it when the session began, because the mutation happened in a session that is
over. That is exactly the reported symptom — broken the first time after a restart, flawless every
time after — and what the server log showed:

```
OnEquipPrimary new=RadCompoundBowGreen(ammo=1) remembered-previous=nil
```

**A bow can never legitimately arrive here with ammo on it.** The nock action only loads a bow
already in the hand, and putting it there does not call `setPrimaryHandItem`, so no equip event
fires across a nock. Ammo present on arrival therefore always means stale. Un-nocking rather than
honouring it is the same judgement door 1 makes: there is no correct animation for a nocked bow
that was just equipped, because the nock clip never played for it. The arrow is not lost — it goes
back through `stowArrow` like the other three doors.

An arrow held on the string by a bow in a backpack is also not a thing: it was invisible to the
player while it was there — it did not show in the quiver, could not be counted, and could not be
crafted with.

`tools/arrow-selection-audit.py` owns all six failure modes, and each was confirmed to fire.

## The selection UI

Vanilla's reload UI assumes one weapon has one ammo type and reads it straight off the weapon
everywhere: the radial's load slice (`ISFirearmRadialMenu.lua:136`), the reload action
(`ISReloadWeaponAction.lua:123`) and the quick reload (`:362`). A bow has six arrows, so all three
entry points are redirected to a chosen item key. **Non-bows are handed back to vanilla untouched
in every wrapper** — nothing in `RadArcheryArrowSelect.lua` may change how a firearm reloads.

- **The radial is rebuilt from scratch for a bow rather than filtered**, because vanilla's command
  classes (`CLoadRounds` at `:75`, `CUnloadRounds` at `:127`) are **file-locals** — there is nothing
  to subclass and no way to reach them. A radial with no slices gets one empty slice, which is what
  vanilla does for a weapon with no available action (`:270`); otherwise it renders as nothing at
  all.
- **`RadArchery.Select.carried` orders by `RadArchery.BowArrowPreference`, not by count**, so the
  slice order never jitters as arrows are spent. `getItemCountRecurse` searches bags, so an arrow in
  a backpack is offered; `nock()` is what brings it to hand.
- **`autoPick` reads `RadArchery_loadedArrow` while the bow is empty** — the *second* of that key's
  two readings — so a bare tap of `R` nocks what the player last chose, if they still have any, and
  otherwise the best they are carrying.
- **A `blocked` row is never offered** (2026-10-06): `carried` flags a detonating arrow when no
  lighter or matches are carried (asking `hasIgniter` once per call); the radial and the context
  menu omit it, `autoPick` skips it — sticky included, so tap-R falls through instead of looping on
  a refusal — and `nock` refuses with the `IGUI_RadArchery_NoIgniter` halo before moving the arrow.
  This file never runs on a dedicated server, so `RadArcheryNockAction:initVars` holds the line
  (`firecracker-arrow.md`).
- **`nock` mirrors `CLoadRounds:invoke`** (`ISFirearmRadialMenu.lua:152-161`) except that the item
  key is the player's choice rather than the weapon's AmmoType.
- **`RadArchery.Select.unnock` delegates to `RadArchery.unnock`** rather than queueing the action
  itself, because the radial slice is no longer the only door.
- **The gamepad reload button routes through `BeginAutomaticReload` too** (`:365`), so wrapping that
  one function covers both.
- **`items` in the context-menu callback is mixed**: an `InventoryItem` for a single selection, or a
  table carrying `.items` for a stack, and both forms appear in the same list. The option
  deliberately requires the bow in the **primary hand** — "whatever bow you have equipped" is the
  requested behaviour, and it keeps the option off the menu when it would do nothing.

## The prone door — lying down returns the arrow

**Going prone with a nocked bow returns the arrow** (added 2026-08-24, for Lethal Stealth's prone
position). Shooting lying down is blocked outright, so an arrow left on the string would sit on a
bow the player can neither fire nor un-nock. Like the other three doors it routes through
`RadArchery.stowArrow`, so a worn quiver still gets it back.

**The queued un-nock cannot serve this door.** Lethal Stealth replaces `ISTimedActionQueue.add`
and denies any action absent from its allowlist — which includes both of this mod's action
classes, because the allowlist is keyed on `action.Type` and ours are `derive()`d under their own
names. `RadArchery.unnock` would be swallowed silently. This is why the direct
`RadArchery.unnockNow` was extracted to `lua/shared/RadArcheryUnnock.lua`: so the prone door and
the unequip door share one implementation rather than growing a second answer. See
[[lethal-stealth]].

**The client detects, the server mutates.** `lua/client/RadArcheryProneBlock.lua` polls the rising
edge (LS's own prone event never leaves the pressing player's machine) and then splits:

| | applies locally | sends command |
|---|---|---|
| Single player | ✔ | ✘ |
| MP client | ✘ | ✔ |

**The MP client must not apply locally**, unlike the muscle-strain handler it otherwise resembles.
`unnockNow` reaches `stowArrow`, which `instanceItem()`s a **real arrow** — a client doing that
conjures an item the server never issued. It sends only, and its display arrow clears itself when
the server's `syncHandWeaponFields` lands. `lua/server/RadArcheryProneCommand.lua` re-validates
everything it was told: that the named type is a known bow, that the player is holding it, that it
is nocked, and that **the server's own** `RadArchery.isProne` agrees.

## The vehicle door — no bow in a moving-parts zone

**Nocking while seated in a vehicle used to kill the vehicle outright** (fixed 2026-09-08). The
chain is worth knowing because nothing in it is our code failing:

1. The nock action sets the anim variable `isLoading` true, as every reload does.
2. Seated, the engine is running the **`player-vehicle` animation tree**, not `player` —
   `IsoPlayer.java:4255` switches on exactly that.
3. This mod ships `AnimSets/player/` and no `AnimSets/player-vehicle/`, so there is no node for a
   bow reload in that tree. Selection falls through to vanilla's `default-fallback.xml`, which
   carries zero conditions and **zero events**.
4. No node means no `loadFinished` event, so `ISReloadWeaponAction.lua:248`'s
   `clearVariable("isLoading")` never runs. `isLoading` stays true forever.
5. `IsoPlayer.java:4405-4436 updateWhileInVehicle()` reads `isLoading` and sets `haveControl` false,
   so `updateControls()` is never called. Steering, throttle and brake are all dead.

Pressing Escape recovered it, which is what made this look like a UI bug rather than an animation
one: Escape reaches `StopAllActionQueue()` (`IsoGameCharacter.java:6135-6149`), which stops the
action and clears the variable on the way out.

**The fix is to keep the nock from ever starting, not to add a `player-vehicle` node.** A node
would mean shipping a second animation tree to be kept in step with the first, for a pose nobody
wants; a bow drawn inside a car is not a feature that was lost. Full derivation:
`2026-09-08-vehicle-nock-lockup-plan.md`.

**`getVehicle() ~= nil` is the predicate, never `isSeatedInVehicle()`.** `RadArchery.inVehicle`
(`lua/shared/RadArcheryVehicle.lua`) tests the same thing `IsoPlayer.java:4255` switches the
animation tree on, so the guard and the engine change state on the identical tick. The seated
variant can disagree during entry and exit animations, which is precisely the window this bug
opens in.

**Four ways in, one door out.** `RadArchery.Select.nock` is the sole caller of
`ISTimedActionQueue.add(RadArcheryNockAction:new(...))`, so guarding it closes tap-R, the radial
and the context menu at once; the radial and the menu additionally offer no nock slices while
seated, so the refusal is never the first the player hears of it. The fourth way in is entering a
vehicle already nocked, which `lua/client/RadArcheryVehicleBlock.lua` catches on the rising edge.

**Un-nocking while seated hangs the same way**, on `isUnloading` instead of `isLoading`, so the
rack door and the radial's un-nock slice route through `RadArchery.vehicleUnnockNow` rather than
queueing `RadArcheryUnnockAction`. It splits the way the prone door does — single player mutates
locally, an MP client sends only, because `unnockNow` reaches `stowArrow` and `instanceItem()`s a
real arrow no client has the right to conjure. `lua/server/RadArcheryVehicleCommand.lua`
re-validates all four facts it is told. **The command takes four arguments to `sendClientCommand`**
so Kahlua selects the player-aware overload at `LuaManager.java:7592`; three arguments reach
`:7613` and the server never learns who sent it.

**A cause-agnostic watchdog backs all of it up.** `lua/client/RadArcheryVehicleWatchdog.lua` polls
`OnPlayerUpdate` and force-stops the queue of any local player whose `isLoading` or `isUnloading`
has been true while seated for longer than `RadArchery.VehicleActionWatchdogMs` (8000 ms, in the
registry). It is deliberately separate from `RadArcheryNockAction`'s own per-action watchdog
(`reload-speed.md`), which only guards a missing clip on foot: this one guards a stuck vehicle
control lock from **any** cause, including a third-party weapon with the same missing node. It is
a backstop, not the fix — if it ever fires, a door is missing.

## A returned arrow goes to the quiver, through one shared decision

**`RadArchery.stowArrow` (`lua/shared/RadArcheryQuiverStow.lua`) owns where an arrow leaving a
bow lands: the worn quiver first, the main inventory only as a fallback.** Added 2026-08-21;
before it both doors added to `getInventory()` unconditionally, so an archer wearing a quiver
drained it and never refilled it. The callers are the three doors above —
`RadArcheryUnnockAction:animEvent` and `ISRackFirearm:removeBullet` — and they had already
hand-copied the same `instanceItem` / `AddItem` / `sendAddItemToContainer` block once.
**Callers must not place the arrow themselves**: `stowArrow` owns the create, the destination
and the MP sync as one decision, and a second `AddItem` at a call site duplicates the arrow.

- **`lua/shared`, for the mirror of the reason the accept function is `lua/server`.** Both
  callers place the arrow inside `if not isClient()` — the SP host and the MP **server** — and a
  dedicated server loads `lua/client` checksum-only (`GameServer.java:1453`).
- **Two gates, asking two different questions, and both are required.** `isItemAllowed` runs the
  container's `AcceptItemFunction` (`ItemContainer.java:300-309`) — for a quiver, the
  `radarchery:arrow` tag and nothing else; it has no capacity branch anywhere in it.
  `hasRoomFor` answers whether the arrow *fits*, and since the count cap was removed
  (2026-08-21) it is the quiver's only limit on this path.
- **`hasRoomFor` must be the three-argument `(chr, weight, weight)` form, and the arity is the
  reason.** `hasRoomFor(IsoGameCharacter, InventoryItem)` (`:210`) and
  `hasRoomFor(IsoGameCharacter, float)` (`:233`) have the **same arity** — the Kahlua hazard this
  mod has lost a release to twice. Only `(chr, float, float)` (`:237`) is unambiguous, and it is
  what the float overload itself delegates to (`:233-235`). Passing the weight also dodges the
  item overload's branch at `:216-224`, which decides a worn container's room from the **wearer's**
  total carry weight whenever the item is not already in their inventory — and a freshly
  `instanceItem`'d arrow never is. Being over capacity is routine, and rerouting an encumbered
  archer to the main inventory is exactly the behaviour this replaced.
- **A nock followed by an un-nock always fits, by construction.** Nocking takes the arrow out of
  the quiver first, so the weight test on the way back is fitting one arrow into the space that
  same arrow just vacated. The fallback is for a quiver overfilled by some other route, or for no
  quiver at all.
- **The add is confirmed by counting `getItems():size()`, never by `AddItem`'s return**, and a
  failed quiver add falls through to the inventory. That is safe because `AddItem` opens with
  `if (item.container != null) { item.container.Remove(item); }` (`:487-489`) — one arrow, never
  two.
- **The MP sync of a nested container works and is not special-cased.**
  `sendAddItemToContainer` is inert off the server (`LuaManager.java:10265-10268`); on it,
  `GameServer.sendAddItemToContainer` takes its `container.getCharacter() instanceof IsoPlayer`
  branch (`:2526-2528`), because a worn quiver's inner container walks
  `containingItem -> getContainer() -> getCharacter()` (`ItemContainer.java:3298-3303`) and a
  worn item **is** in the wearer's inventory (`setWornItem`'s own drop branch calls
  `getInventory().Remove` on it, `IsoGameCharacter.java:3791-3801`). The packet addresses it as
  `ContainerID.InventoryContainer`, keyed on the quiver item's id and resolved client-side with
  `getItemWithIDRecursiv` (`ContainerID.java:150-157`, `:373-377`).
- **The way *in* needs nothing.** `RadArchery.Select.nock` uses `transferBullets`, which already
  searches bag contents. This is the return trip only.
- **`RadArchery.wornQuiver` is the only quiver lookup, and the display handler uses it too.**
  `RadArcheryQuiverDisplay.lua` kept a byte-identical private copy until 2026-08-22. The slot
  (`ItemBodyLocation.SATCHEL`) is a fact about the **item**, so a second copy is a second place
  to miss when a quiver ships on another slot -- and missing the display one is silent in the
  worst way: the quiver is worn, visible and stows arrows correctly, and simply never shows
  them. `quiver-audit.py` fails on a re-introduced `local function wornQuiver`.

`python tools/quiver-audit.py` owns the wiring (`check_stow`): the file's location, both
functions, the `isItemAllowed` gate, the **absence** of `hasRoomFor`, the count confirmation,
`sendAddItemToContainer` on both branches, the inventory fallback, the `ItemBodyLocation.SATCHEL`
lookup agreeing with the item script, and — at both call sites — that they route through
`stowArrow`, `require` the file, and no longer add to the inventory themselves. Eleven negative
tests were run against it; each check was confirmed to fire. `check_display_handler` adds the
three that keep the display handler on the shared lookup, also confirmed to fire.

## The durability trap — the client's stale ammo count re-nocks the server's bow

**On an MP client, vanilla never spends the arrow; and when the same shot costs the bow a point
of condition, the client hands that stale count back to the server as truth.** The bow is then
unreloadable for the rest of the session. Reported 2026-08-26 and confirmed with a tester as
*"when the bow loses durability you become unable to reload until you unequip it and re-equip
it"*. Fixed by `lua/client/RadArcheryShotAmmo.lua`.

`ISReloadWeaponAction.onShoot` wraps its subtraction in `if not isClient()` (`:509-513`) — the
ammo count is the server's, and the server pushes the result down with `syncHandWeaponFields`
(`:527`). So the client's copy reads "still nocked" for a full round trip. Normally invisible.

The condition loss makes it visible, because it travels on a **different packet that carries the
ammo count too**:

| step | where | what |
|---|---|---|
| 1 | client, `CombatManager.java:634` | `OnWeaponSwingHitPoint` → `onShoot` → **client stays at 1** |
| 2 | client, `:1139` | the zombie hit packet leaves, from **inside** the hit loop |
| 3 | client, `:1186-1189` | `damageCheck` → `reduceCondition` (`InventoryItem.java:4791-4794`) → `syncItemFields()` |
| 4 | server | the hit packet (`network/fields/hit/Player.java:143`) triggers its own `onShoot` → **server 1 → 0** |
| 5 | server | `SyncItemFieldsPacket.processServer:520` applies the client's `currentAmmoCount` → **server 0 → 1** |

**Step 2 preceding step 3 is what makes this deterministic rather than a race.** The hit packet is
sent inside the loop; the condition-loss packet only after it.

- **`SyncItemFieldsPacket` carries `currentAmmoCount`** (`:57`, `:127`) and `processServer`
  applies it with no reconciliation (`:520`, read from `projectzomboid.jar`). It also
  `wipe()`s and replaces the server's modData (`processModData`) — a second clobber vector on
  the same packet, currently harmless because `RadArchery_loadedArrow` is synced both ways.
- **Nothing corrects it.** `processServer` rebroadcasts only when the container's `getParent()`
  is null — the floor. A player inventory has a parent, so the client stays at 0 and the server
  stays at 1 forever.
- **The condition loss is computed client-side only.** `CombatManager.attackCollisionCheck` has
  one call site, `SwipeStatePlayer.java:289`, gated on `IsoPlayer.isLocalPlayer`. The server
  never rolls it, which is why the server has no idea its count is wrong.
- **The symptom is a silent no-op in `initVars`.** `RadArcheryNockAction:initVars` runs inside
  `serverStart` and computes `getMaxAmmo() - getCurrentAmmoCount()` = `1 - 1` = 0, so
  `self.bullets` is never set and `serverStart` `forceComplete`s. Every nock after that does
  nothing at all, with nothing in `console.txt`.
- **The unequip "fix" the tester found is the fifth door firing.** `RadArcheryUnequip`'s DOOR 1
  sees the server's phantom nock, `unnockNow`s it and syncs — which is also why a stuck player
  gains **a real arrow they never nocked**. That side effect is what confirmed the diagnosis.

### The fix is a mirror, and the direction of its guard is the point

`RadArcheryShotAmmo.lua` puts the client's copy where the server is about to put its own, one
frame earlier, so the snapshot taken in step 3 is already right. The packet is Java with no Lua
hook, so the staleness is the only reachable layer.

- **`if not isClient() then return end` — the OPPOSITE of every other ammo mutation in this mod.**
  `RadArcheryUnequip.lua` and `RadArcheryQuiverStow.lua` gate on `not isClient()` because they
  **decide** something and only the authority may. This one decides nothing: it recomputes the
  value the server is computing independently, by the same rule. Running it on the authoritative
  host would spend the arrow twice.
- **The rule lives in `RadArchery.ammoAfterShot`** (registry, pure) so
  `luajit tools/shot-ammo-sync-test.lua` can replay the whole two-host sequence against the real
  decision. It mirrors vanilla's guards — `isRackAfterShoot` (a weapon spent by `ISRackFirearm`
  instead) and `getAmmoPerShoot` — because a mirror that drifts is worse than none.
- **`OnWeaponSwingHitPoint`, not an anim variable.** It has to land before `CombatManager.java:1188`
  in the same call, and that event is triggered at `:634` of that very method. The rising edges
  `RadArcheryStrainShot.lua` and `RadArcheryBowFireSound.lua` key on are a player-update tick too
  late.
- **Bows only.** Every firearm has the same divergence and survives it; only `MaxAmmo = 1` makes
  it fatal. `shot-ammo-sync-audit.py` fails if a bow ever ships a larger magazine, because the
  symptom would soften into a slow leak of capacity that reads as something else entirely.
- **The write costs no traffic and cannot fight the server.** `setCurrentAmmoCount` sends nothing
  (`InventoryItem.java:4208-4210`), and the next `syncHandWeaponFields` sets the count *absolutely*
  rather than relatively, so a lost shot packet still settles correctly.
- **The debug unlimited-ammo cheat is exempted**, because vanilla exempts it before it ever reaches
  the subtraction (`:489-491`) — the server will not have decremented, so neither may the mirror.
- **Ours is registered later than vanilla's**, so on the shared `OnWeaponSwingHitPoint` cue it runs
  second, after vanilla has taken its `if not isClient()` branch. One cue, one ordering to reason
  about.
- **`lua/client`, not `lua/shared`.** The guard is `isClient()`, so the file has nothing to do on
  the two hosts that would load a shared file — and a dedicated server never executes `lua/client`
  anyway, which is exactly right here.
- **`tools/shot-ammo-sync-audit.py` re-derives vanilla's `if not isClient()` guard from the
  installed game.** If a patch ever makes vanilla decrement on the client too, the mirror would
  spend the arrow twice and must be *deleted*, not adjusted — so that check fails loudly rather
  than the mod quietly un-nocking itself. Fifteen negative tests were run against the audit; each
  check was confirmed to fire.

## Arrow hit bonus belongs to the aiming handler

**`RadArchery.BowArrows[*].hitBonus` is applied in `RadArcheryAiming.lua`, never in
`RadArcheryBow.lua`.** The two handlers tick every frame on the same bow and only coexist
because they write disjoint fields (accuracy vs. damage/ammo); an accuracy term in the damage
handler would have them fighting over `HitChance` on alternating ticks. `scaleBow` resolves
the bound arrow through `RadArchery.loadedArrow(weapon)`, keyed on the arrow's item key —
`weapon:getAmmoType()` returns an `AmmoType` object, not a string, so a table keyed on the item
key can never match it directly. Because the bonus is folded into the base, the 95 clamp applies
to it — the compound bows absorb it at high Archery, which is expected.

## Audits

`python tools/arrow-selection-audit.py` checks the nock path offline. Three of the defects it
catches are silent **only in multiplayer** — a timed-action class outside `lua/shared/`, a
`new()` parameter renamed without its field, a `derive()` name that no longer matches — so no
amount of single-player testing can find them. It also fails on any reintroduced `setAmmoType`,
on a `~= getPlayer()` guard (which excludes split-screen player 2), on the ambiguous static
`IsoPlayer.isLocalPlayer(x)`, on an arrow with no item script, on bows declaring different
AmmoTypes, and on a `getText` key missing from EN. It also owns the rack door: the interception
must exist, the `removeBullet` correction must sit in `lua/shared` and must ask
`RadArchery.loadedArrow` rather than `getAmmoType`, the listener must be *swapped* rather than
reassigned, and the checks read comment-stripped source so a file that only *describes* the fix
cannot pass. It owns the **unequip door** on the same terms: the handler must exist, sit in
`lua/shared`, keep its `isClient()` guard, route through `RadArchery.stowArrow`, call
`syncHandWeaponFields`, and zero the ammo count to exactly 0. It owns the **shared hook harness** last: none of the
three fields may be a bare file-scope assignment, `RadArchery.installTableHook` must exist and be
exported, it must keep its re-entrancy flag and its `pcall`-guarded call-through, it must re-assert
on both `Events.OnGameBoot` and `Events.OnGameStart`, every bow handler must take `callThrough`
first and actually call it, and hook 4 must record its outcome through
`RadArchery.recordHookStatus`. The **reload-button door** is owned on its section's terms above.
**The rack door's in-flight swallow is not audited** — by decision, not by oversight; re-test `x`
mid-nock by hand whenever `RadArcheryRack.lua` changes.

`python tools/reload-timing-audit.py` re-derives `RadArchery.NockClipMs` and `NockBlendOutMs`
from the clip file and the two node files rather than trusting the constants, so re-exporting a
different-length animation or editing `m_BlendTime` cannot silently reintroduce the double-play.
It also fails if the two nodes stop ending together, if either `serverStart` override is lost or
stops reading `self.nockMs`, if either `initVars` override is lost, if either `animEvent` stops
clearing its anim variable, if `UnnockReturnMs` is zero or no longer beats the shortest possible
nock, or if anything calls `getReloadTime` again — see [[reload-speed]].

`luajit tools/loaded-arrow-test.lua` unit tests `RadArchery.loadedArrow` against the real
registry: modData outranking the live AmmoType, both fallbacks, unknown and non-string keys, and
a weapon missing either accessor.

## The slingshot shares the nock path, with exclusive ammo

`RadArchery.isBowLike` (`Bows` + `Slingshots`) is the predicate for the whole nock path; the
slingshot nocks a marble with the bow's action and `LoadBow.xml` clip (`slingshot.md`). **Which
item a launcher may nock is `RadArchery.ammoRowFor(launcherType, itemKey)`**, called in
`RadArcheryNockAction:initVars` before `self.bullets` is set, on every host: a slingshot resolves
only `MarbleByItemKey`, a bow only `ArrowByItemKey`. The radial and context menu read the same
family and word their slices through `RadArchery.verbKey` ("Load" for a slingshot).
