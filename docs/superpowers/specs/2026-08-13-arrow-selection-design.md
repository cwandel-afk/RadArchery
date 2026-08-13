# Arrow selection and the multiplayer reload bug

Date: 2026-08-13
Status: approved, not yet implemented

## The report

Server players cannot fire anything but the lowest-tier arrow. The reporter also asked for two
things the mod does not currently offer: the hold-`R` reload radial should list the arrows in
your inventory, and right-clicking an arrow should offer to load it into the equipped bow. All
arrows must work on all bows.

The bug does not reproduce in single-player, which is the first clue about its cause.

## Root cause

Every bow script declares `AmmoType = radarchery:carved_arrow` — the lowest tier.
`RadArcheryBow.lua:93-101` rebinds the **live** AmmoType from client Lua to whichever arrow the
player is carrying, chosen by the fixed ladder in `RadArchery.BowArrowPreference`.

That live value never leaves the client.

- `SyncHandWeaponFieldsPacket` carries `currentAmmoCount`, chambering flags, damage, hit chance,
  attachments and modData. It does not carry `ammoType` (field list, `:29-70`).
- `HandWeapon.save` writes no ammo type either (`:1612-1730`). The field is resolved from the
  script when the item is created and is never persisted.

So on a server the bow's AmmoType is permanently the script value. `ISReloadWeaponAction:serverStart`
calls `initVars`, which searches the character's inventory for `getAmmoType():getItemKey()`
(`:123-126`) — `Base.CarvedArrow` — finds none, and calls `netAction:forceComplete()` (`:167-169`).
Ammo insertion is gated `if not isClient()` (`:199`), so it is the server's lookup that decides.
Only carved arrows load.

Single-player never runs `serverStart`, which is why the mod author cannot reproduce it.

### A second, independent source of the same symptom

Seven handlers guard on `player ~= getPlayer()` — `RadArcheryBow.lua:120,127,214`,
`RadArcheryAiming.lua:142`, `RadArcheryBowAnim.lua:33`, `RadArcheryBowFireSound.lua:46`,
`RadArcheryNockedArrow.lua:104`. `getPlayer()` only ever returns player 0. On a split-screen
co-op host, player 2 therefore gets no arrow binding, no damage bonus, no fire sound, no nocked
arrow in the off-hand and no arrow recovery, which presents the same way.

## Approach

**Retire the dynamic AmmoType entirely.** `setAmmoType` is never called again. Bows keep
`AmmoType = radarchery:carved_arrow` permanently, and that field's only remaining job is anchoring
the bullet-tracer config (see `CLAUDE.md`, "Key mechanics") and keeping
`ISReloadWeaponAction.canRack` from returning early (`:18`). It stops carrying information.

The nocked arrow's identity travels two ways instead, both of which the engine already syncs:

1. As a **constructor parameter** on a custom timed action. `NetTimedAction.set` walks the named
   parameters of the action's `new()` function and serialises the same-named field off the action
   object (`:41-52`); the server rebuilds the action by calling `Type.new(...)` with them
   (`:150-168`). An extra parameter therefore reaches `serverStart` with no packet of our own and
   no race.
2. As **`RadArchery_loadedArrow` in the bow's modData**, written by the action inside `loadAmmo`.
   That code runs server-side in multiplayer, and the `syncHandWeaponFields` call already inside
   vanilla's `loadAmmo` (`:244`) carries modData down to the client
   (`SyncHandWeaponFieldsPacket:97, 219-227`).

### Rejected alternatives

- **Push the AmmoType to the server with `sendClientCommand`.** Smaller, and the existing handlers
  would not need to change. But it races `serverStart`, and because the field is not persisted the
  server's binding evaporates on every world load and must be re-pushed for every player and every
  bow. It keeps the fragile design and adds a patch whose failure mode is the current silent one.
- **Per-arrow bow variants.** 19 bows x 6 arrows = 114 items.

## Design

### The single modData key

`RadArchery_loadedArrow` holds an item key such as `"Base.StoneTippedArrow"`. It is written **only**
by the nock action, on whichever side runs `loadAmmo`, and it is **never cleared**. Its meaning is
read off the bow's ammo count:

- `getCurrentAmmoCount() > 0` — this is the arrow currently nocked.
- ammo count 0 — this is the arrow the player last chose, i.e. the sticky preference.

Not clearing it is deliberate. `SyncHandWeaponFieldsPacket.processClient` calls
`getModData().wipe()` before copying the server's table in (`:219-227`), so any key the client
writes on its own is destroyed the next time the server syncs that weapon. Everything that must
survive is written by the action, on the server, in the same breath as the ammo count. One key
with two readings means there is no second client-side write to lose.

### `RadArcheryNockAction`

`42/media/lua/shared/TimedActions/RadArcheryNockAction.lua`, derived from `ISReloadWeaponAction`
via `ISBaseObject:derive("RadArcheryNockAction")`.

**`shared/`, not `client/`, is load-bearing.** `NetTimedAction.parse` resolves the class server-side
with `LuaManager.get(this.type)` (`:150`); a client-only class leaves the server with
`this.action = null` and the reload silently never happens. The derive name matters for the same
reason — `NetTimedAction.set` reads the type name off the metatable's `Type` field (`:38`).

Constructor: `new(character, gun, arrowType)`, storing `o.arrowType = arrowType`. **The parameter
name and the field name must match**, because the serialiser pairs them by name. A rename on one
side only serialises `nil` to the server and breaks multiplayer, silently.

Overrides:

- **`initVars`** — search the inventory for `self.arrowType` instead of
  `self.gun:getAmmoType():getItemKey()`. Everything else is unchanged: same `getItemCountRecurse`,
  same `getSomeType`, same `self.bullets` / `self.ammoCount` contract, so `update()` and
  `loadAmmo()` need no changes to their arithmetic. Runs on both sides; both sides have
  `arrowType`.
- **`loadAmmo`** — call the vanilla implementation, then set
  `gun:getModData().RadArchery_loadedArrow = self.arrowType`.
- **`start`** — call the vanilla implementation, then set the `WeaponReloadType` anim variable to
  `bownock` for bows, from `RadArchery.BowReloadAnim`.

### `RadArcheryUnnockAction`

`ISUnloadBulletsFromFirearm:animEvent` builds the returned item from
`self.gun:getAmmoType():getItemKey()` (`:75`) inside a block gated `if not isClient()` (`:73`).
On a server, unloading a bow with a hunting arrow nocked hands back a carved arrow. A downgrade
rather than a duplication, but wrong, and live today.

`42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua`, derived from
`ISUnloadBulletsFromFirearm`, same `shared/` requirement, overriding `animEvent` to read
`RadArchery_loadedArrow`. The server wrote that key, so the server can read it. Its `start` sets
the `bownock` anim variable itself.

### The shared resolver

`RadArchery.loadedArrow(weapon)` in `RadArcheryRegistry.lua` returns a `BowArrows` entry:

1. `weapon:getModData().RadArchery_loadedArrow` looked up in `RadArchery.ArrowByItemKey`
2. failing that, `weapon:getAmmoType():getItemKey()` looked up the same way
3. failing that, the `carved` entry

Step 2 is the migration path for bows saved by the current version and for any bow the engine
created before an action ever ran on it. Step 3 is what an existing save's nocked arrow actually
becomes: since `ammoType` is not persisted, a bow saved with a hunting arrow nocked comes back
with one carved arrow. A one-time, one-arrow downgrade per bow, accepted rather than migrated.

### Selection surfaces

All three end the same way: `ISInventoryPaneContextMenu.transferBullets` to pull the arrow into
the main inventory, then queue `RadArcheryNockAction` with that item key.

- **Hold `R`.** Wrap `ISFirearmRadialMenu.fillMenu`. For a bow, build the slices directly — one per
  arrow type actually in inventory, labelled with display name and count, plus an unload slice
  queueing `RadArcheryUnnockAction`. Non-bows fall through to the original untouched. The vanilla
  `CLoadRounds` / `CUnloadRounds` command classes are file-locals
  (`ISFirearmRadialMenu.lua:75, 127`), so there is nothing to subclass.
- **Tap `R`.** Wrap `ISReloadWeaponAction.BeginAutomaticReload`. For a bow, nock
  `RadArchery_loadedArrow` if the player still has any; otherwise walk down
  `RadArchery.BowArrowPreference` for the best they are carrying. This also covers the gamepad
  path, which routes through the same function (`ISFirearmRadialMenu.lua:365`).
- **Right-click an arrow.** `OnFillInventoryObjectContextMenu`, offering "Nock in *(bow name)*"
  when a bow is in the primary hand and the clicked item is one of the six arrows.

`RadArchery.BowArrowPreference` survives, demoted from "the rule" to "the fallback when the player
has no stated choice".

### All arrows on all bows

No per-bow restriction exists anywhere in this design. `RadArchery.BowArrows` is a flat global
table and nothing consults the bow when choosing. All six arrows work on all nineteen bows, and
the audit asserts it.

### Local-player guards

Seven sites guard on `player ~= getPlayer()` today. One of them — `RadArcheryBow.lua:127`, the
swing snapshot — is deleted outright by this change, leaving six. Those six move to the arity-0
instance method, guarded as
`player.isLocalPlayer and player:isLocalPlayer()` — the pattern `RadArcheryXP.lua:233` already
uses, and specifically **not** the static `IsoPlayer.isLocalPlayer(x)`, which is the same-arity
overload trap that has cost this mod a release twice.

## What `RadArcheryBow.lua` loses

The rebinding block (`:90-101`), `ammoObjFor`, `currentArrowKey`, and the `AmmoType.get` /
`ResourceLocation.of` resolution the file header spends thirty lines warning about. `preferredArrow`
moves to the selection module as the fallback ladder.

The `RadArchery_firedArrow` swing snapshot (`:126-132`) also goes. It existed only because the bow
rebound itself the moment it emptied; nothing rebinds anything now, so `RadArchery_loadedArrow`
still names the right arrow when the hit lands.

What stays: the damage reset-then-apply, and arrow recovery / `lodgeArrow` unchanged.

## Files

**New**

- `42/media/lua/shared/TimedActions/RadArcheryNockAction.lua`
- `42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua`
- `42/media/lua/client/RadArcheryArrowSelect.lua` — radial wrap, context menu, `BeginAutomaticReload`
  wrap, fallback ladder
- `tools/arrow-selection-audit.py`

**Modified**

- `42/media/lua/shared/RadArcheryRegistry.lua` — add `RadArchery.loadedArrow`
- `42/media/lua/client/RadArcheryBow.lua` — mostly deletion; local-player guards
- `42/media/lua/client/RadArcheryAiming.lua` — use the resolver; local-player guard
- `42/media/lua/client/RadArcheryNockedArrow.lua` — use the resolver; local-player guard
- `42/media/lua/client/RadArcheryBowAnim.lua` — local-player guard
- `42/media/lua/client/RadArcheryBowFireSound.lua` — local-player guard
- `42/media/lua/shared/Translate/EN/IG_UI.json` and the PTBR / IT scaffolds
- `CLAUDE.md`

**Deleted**

- `42/media/lua/client/RadArcheryBowReload.lua` — absorbed into `RadArcheryNockAction:start`
- `42/media/lua/client/RadArcheryBowUnload.lua` — absorbed into `RadArcheryUnnockAction:start`

**Unchanged.** Nothing under `scripts/`: no bow, arrow or tracer-registrar edit, and no
`registries.lua` change. All six tracer registrars stay. Only carved is ever fired now, so five of
them are belt-and-braces, but they cost nothing and `tracer-config-audit.py` still enforces one per
registered type.

## Verification

### Offline

`tools/arrow-selection-audit.py` asserts:

- every `RadArchery.BowArrows` entry resolves to a real item script
- no bow script restricts which arrows it accepts
- both action classes live under `lua/shared/`
- **each action's `new()` parameter names match the field names it assigns** — the check that
  matters most, since a mismatch serialises `nil` to the server and breaks multiplayer silently

`tools/translation-audit.py` picks up the new `IG_UI` keys once EN has them.

### In game

Translation files load at startup only; `/reloadlua` will not re-read the new `IG_UI` keys. A full
restart is required.

1. Single-player, each of the six arrows: the radial lists a slice per type carried; nock; fire;
   correct damage bonus; correct off-hand display model; recovery.
2. Single-player: right-click each arrow, "Nock in *(bow)*".
3. Single-player: unload returns the arrow that was nocked, not a carved one.
4. Multiplayer, from a **joining** client: all of the above.
5. Split-screen player 2: binding, damage, fire sound, recovery.

### The multiplayer caveat

On a hosted co-op game the host process is the server, so `isClient()` is expected to be false for
the host player and the host's own reload should take the single-player path — meaning **the host
will most likely not reproduce the bug**. Confirm this first with `print(tostring(isClient()))`
from the host's Lua console. If it holds, a genuine repro needs a second player connecting: a
second machine or a second Steam account. Split-screen player 2 on the host is also server-side
and will not exercise the client path either, though it is the right way to test the local-player
guard fix.

If no joining client is available, the multiplayer half of this ships reasoned-from-the-decompiler
rather than confirmed. In that case enable `RadArchery.Debug` logging on the nock path so a
reporter's `console.txt` can settle it.

## Decisions log

| Decision | Rationale |
|---|---|
| Retire the dynamic AmmoType rather than sync it | The field is neither synced nor saved; any sync scheme is a race plus a re-push on every world load |
| Carry the arrow as a constructor parameter | `NetTimedAction` already serialises those by name; no packet of our own, no ordering to get wrong |
| One modData key, never cleared, meaning read off the ammo count | `processClient` wipes modData wholesale, so client-only writes cannot be relied on |
| Sticky choice, with a fallback ladder | A bow is a one-shot weapon; requiring a menu interaction per shot is unplayable |
| Actions in `shared/`, not `client/` | The server resolves the class by name; a client-only class silently no-ops the reload |
| No migration for saved nocked arrows | `ammoType` is not persisted, so the loss is one arrow per bow, once |
