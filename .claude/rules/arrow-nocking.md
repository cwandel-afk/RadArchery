---
paths:
  - "42/media/lua/**/*.lua"
  - "tools/arrow-selection-audit.py"
  - "tools/loaded-arrow-test.lua"
---

# Nocking: the arrow lives in modData, never in the live AmmoType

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
  not as the rule. Selection UI is `lua/client/RadArcheryArrowSelect.lua`: the reload radial,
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
- **`RadArchery.BowActionEndMs` (467) replaces vanilla's hardcoded durations** — 1000 ms for the
  nock (`ISReloadWeaponAction.lua:180`; bows declare `WeaponReloadType = handgun` so they land
  in that else-branch) and 2300 ms for the un-nock (`ISUnloadBulletsFromFirearm.lua:40`) — both
  against a 667 ms clip. 467 = 667 − the nodes' 200 ms `m_BlendTime`, which
  `AnimNode.getBlendOutTime` falls back to when `m_BlendOutTime` is unset (`:256-261`). One
  constant serves both because `UnloadBow.xml` is the same clip with `m_AnimReverse`.
- **Emulated events REPEAT.** `LuaManager.java:10173-10178` passes `isOnce = false`, so
  `AnimEventEmulator.update` re-fires every `duration` until the action ends — never pass 0.
  `RadArchery.UnnockReturnMs` (100) must stay below `BowActionEndMs`: the arrow has to be back
  before `unloadFinished` is emulated or the count guard refuses to complete.
- Every branch added for this is gated on `isClient()`, so single-player behaviour is unchanged.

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
  `RadArcherySelect.unnock` delegates to it. Two copies of the queue call would be two things to
  keep in step.
- Vanilla's `shift and gun:isSelectFire()` fire-mode branch (`:388-392`) is **not** reproduced.
  `HandWeapon.isSelectFire` is `fireModePossibilities.size() > 1` (verified against
  `projectzomboid.jar`) and all 19 bows declare `FireModePossibilities = Single`, so it is
  structurally unreachable for a bow — not silently dropped.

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
cannot pass.

`python tools/reload-timing-audit.py` re-derives `RadArchery.BowActionEndMs` from the clip file
and the two node files rather than trusting the constant, so re-exporting a longer animation or
editing `m_BlendTime` cannot silently reintroduce the double-play. It also fails if the two
nodes stop ending together (one shared constant would no longer fit), if either `serverStart`
override is lost or stops reading the constant, if either `animEvent` stops clearing its anim
variable, or if `UnnockReturnMs` is zero or no longer beats `BowActionEndMs`.

`luajit tools/loaded-arrow-test.lua` unit tests `RadArchery.loadedArrow` against the real
registry: modData outranking the live AmmoType, both fallbacks, unknown and non-string keys, and
a weapon missing either accessor.
