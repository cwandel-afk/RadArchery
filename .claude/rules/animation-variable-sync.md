---
paths:
  - "42/media/lua/shared/RadArcheryAnimVars.lua"
  - "42/media/lua/client/RadArcheryBowAnim.lua"
  - "42/media/lua/client/RadArcheryNockedArrow.lua"
  - "42/media/lua/shared/RadArcheryProne.lua"
  - "42/media/lua/shared/RadArcheryOffHand.lua"
---

# Anim variables across the network — why other players saw a rifle

> **Retired audits.** `anim-var-sync-audit.py`, `prone-audit.py` were removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

A bow node that selects perfectly in single player can show **everyone except the archer** a
vanilla rifle. That shipped. Diagnosed and fixed 2026-08-18.

## The rule

**Animations are computed independently on every client that renders a character, from that
client's own copy of that character's variables.** The server renders nothing and takes no part
in it. So a node condition is only as good as the variable's presence *on the machine doing the
drawing* — and **no anim variable is implicitly networked**.

`IsoGameCharacter.setVariable(String,String)` sends a `VariableSync` packet **only** when the key
is already in `VariableSyncPacket.syncedVariables` (`IsoGameCharacter.java:13067/13080/13093` — verified
against the shipped jar, not just the decompile; the branch is
`GameClient.client && this instanceof IsoPlayer && isLocalPlayer() && syncedVariables.contains(key)`).
That set is populated from exactly two places: the Lua global `addVariableToSyncList`
(`LuaManager.java:7647-7650`) and the server adding a key the first time it receives one
(`VariableSyncPacket.java:93-95`).

Without the registration, `setVariable` is a **purely local write**. It returns normally.

## Registration also buys a server-driven rebroadcast — and a server-side clobber

Traced 2026-08-25, while deciding whether to replace this mechanism with Lethal Stealth's
command-based one. **`setVariable`'s send is the smaller half of what registration does.**

`GameServer.setCustomVariables(IsoPlayer, IConnection)` (`GameServer.java:2866-2872`) walks
`VariableSyncPacket.syncedVariables` and re-sends **every registered key** down that connection.
Three call sites, and the third is the one that matters:

| call site | when |
|---|---|
| `GameServer.java:2963` | a player finishes connecting — both directions |
| `GameServer.sendPlayerConnected` (`:2878`) | a player is announced to a connection |
| **`PlayerPacket.java:184`** | **inside the relay loop — on every player-update packet forwarded to every in-range observer** |

So a registered variable is rebroadcast *continuously* to everyone who can see the character, at
player-update rate, server-driven, with none of this mod's Lua running. That is why a client
heartbeat as coarse as `ProneResyncMs` holds up at all.

**The rebroadcast reads the SERVER's copy, and the server's copy is clobberable.**
`EquipPacket.processServer` calls `setSecondaryHandItem` on the server's `IsoPlayer`
(`EquipPacket.java:129-143`), which reaches `IsoGameCharacter.java:4155` and recomputes `Weapon`
there exactly as it does on a client. A clobbered server copy is then pushed to every observer on
every relayed packet — this mod's own sentinel, actively broadcast wrong. Repairing that is a job
only the unconditional heartbeat can do; see the `proneResync` bullet under Traps.

**`setCustomVariables` re-sends everything as a String** — it calls `p.getVariableString(key)`
however the value was written. All three of this mod's synced variables are strings already, on
purpose (`RadArcheryNockedArrow.lua:61` says so in as many words), so nothing is lost here. A
future registered variable written as a Boolean or Float would be silently re-typed on this path.

### Do not replace this with a command-based sync

Lethal Stealth syncs `ltsproneposition` through its own `sendClientCommand` / `sendServerCommand`
round trip (`LTSSync.lua`) and never calls `addVariableToSyncList`. LS is a well-built mod and the
question of copying it will come up again; the answer is no, for three reasons:

- **It solves an easier problem.** `ltsproneposition` is a key nothing but LS ever writes, so it is
  never clobbered. `Weapon` is a vanilla key every client recomputes for itself. Neither transport
  addresses a clobber — a command would arrive at an observer and be overwritten by that observer's
  own recompute exactly as a `VariableSync` packet is. **Our bug was never delivery.**
- **It has no `setCustomVariables`.** LS compensates with a 30-second server resync
  (`LTSServerUpdate.lua`, `msToSyncProneStates = 30000`) and a modData fallback inside
  `isPronePosition`. Both are workarounds for the free rebroadcast above, not improvements on it.
- **Deregistering `Weapon` would regress the grip fix**, which depends on the engine's own
  `setVariable` at `:4155` carrying the corrected value with no traffic of ours — see
  *The five variables, and why `Weapon` is one of them* below.

## What that looked like

`lua/client/RadArcheryBowAnim.lua` set `RadArcheryRangedType = "bow"` on the local player. On every
other client the variable was simply absent, so the condition failed on all 19 bow nodes and the
vanilla rifle nodes won — they need only `Weapon == firearm`, which each client computes for itself
from the synced hand items. The archer saw their bow; everyone else watched them shoot a rifle.

The failure is invisible from every angle a developer normally looks: it cannot happen in single
player, it cannot happen to the person testing it, there is no console line, and the character
still animates — as the vanilla weapon whose node name the mod is shadowing.

## The five variables, and why `Weapon` is one of them

`lua/shared/RadArcheryAnimVars.lua` owns the names and the registration:

| Variable | Nodes | Set by |
|---|---|---|
| `RadArcheryRangedType` | 42 -- every node except the two `actions/` reload nodes | `RadArcheryBowAnim.lua` |
| `Weapon` | 42 -- the same set | `RadArcheryNockedArrow.lua`, for TWO reasons — the grip, and the prone sentinel |
| `RadArcheryNocked` | 2 (masking shadow nodes) | `RadArcheryNockedArrow.lua` |
| `RadArcheryCrossbowLook` | none | `RadArcheryCrossbowLook.lua` |
| `RadArcherySlingshotLook` | 6 (the slingshot copies, `STRNEQ ""`) | `RadArcherySlingshotLook.lua` |

Registered in that fixed order, `SlingshotLook` last; `RadArchery.SyncedAnimVars` is the list.

`Weapon` is a **vanilla** key and is here deliberately. `WeaponType.getWeaponType` returns `FIREARM`
only when `inv1 == inv2 && inv1.isTwoHandWeapon()` (`WeaponType.java:105-109`) — an **identity**
check — so the instant the display arrow takes the off-hand the bow evaluates to `HANDGUN`.
`RadArcheryNockedArrow.lua` forces it back, but only on the local copy. Hand items propagate
(`IsoGameCharacter.java:4152` sets `handItemShouldSendToClients`), so remote clients ran
`setSecondaryHandItem` themselves and recomputed `"handgun"` at `:4155` with nothing to force it
back. Registering the key means **the engine's own `setVariable` at `:4155` carries the corrected
value** — the sync is engine-driven, not driven by our per-tick Lua.

`Weapon` now carries **two** mod-written values, and the second changes what the registration is
for:

| Value | When | Why |
|---|---|---|
| `"firearm"` | the display arrow holds the off-hand | restores the grip the engine just recomputed away |
| `RadArchery.ProneWeaponValue` | prone with a bow (2026-08-24) | a value **no remote would ever compute**, on purpose |

The first is a correction: the value sent is what a remote would have computed anyway, except for
the nocked bow. The second is not a correction at all. It is a sentinel chosen so that it matches
**nothing** — every one of this mod's 42 gated bow nodes tests `Weapon == firearm`, and so does every
third-party prone *rifle* node, so writing it drops the character out of all of them at once and
onto whatever un-gated weaponless pose the prone mod ships. See [[lethal-stealth]].

That makes the registration load-bearing for the **pose** as well as the grip. An unregistered
sentinel would put the archer in a neutral prone pose on their own screen while every observer
watched them lie there holding a rifle — the same failure as the original bug, arrived at from the
other side.

**A fourth registered name, `RadArcheryCrossbowLook`** (2026-10-20), gates no node: it carries the
crossbow's held-look index from the owner to every observer, who map it to a model index and
apply it with `setModelIndex` + `resetEquippedHandsModels`, and put its bolt on the rail, from an
`OnTick` poll, since `OnPlayerUpdate` never fires for a remote
player. Verified on a watcher on a dedicated server (`crossbow.md`).

**The fifth, `RadArcherySlingshotLook`** (2026-10-22), does the same job for the slingshot's
Rest/Drawn mesh (`slingshot-drawn-look.md`) **and is also a node gate**: the six slingshot nodes
pass on `STRNEQ ""`, an identity test (`animation-nodes.md`, *Slingshot nodes*). Both values `"0"`
and `"1"` pass, so the gate holds across the aim edge; **the owner must keep it non-empty for as
long as a slingshot is held**, or every slingshot node falls back to its bow original. Rename it in
`RadArcheryAnimVars.lua` and the six XML files together. Verified with a watcher on a dedicated
server, 2026-10-23; a late joiner was on the checklist but not reported separately.

## The state-folder nodes' variables (2026-10-14)

The get-up, vault, shove and sit nodes (`animation-nodes.md`, "State-folder bow nodes") add no
variable of this mod's beyond `RadArcheryRangedType` and `Weapon`. Everything else they gate on is
vanilla's own, copied from the vanilla rifle node, so an observer selects our node exactly where it
would have selected vanilla's -- provided the engine gets each one to the observer:

| Variable | Gates | How it reaches an observer |
|---|---|---|
| `ClimbFenceOutcome`, `VaultOverRun`, `VaultOverSprint` | the five vault nodes | `ClimbOverFenceState.enter` sets them from the state's synced params, with an explicit remote branch (`ClimbOverFenceState.java:88-91,125-128`) |
| `sitonground` | sit loop, sit-out | the `PlayerActionsState.SITONGROUND` param (`PlayerActionsState.java:30,95,123,163`) |
| `hasTimedActions`, `ExtPlaying` | sit loop (exclusions) | engine variables (`IsoGameCharacter.java:962`, `PlayerExtState.java:29-71`) |
| `getUpWalk`, `getUpQuick` | scramble get-ups, sit-out | derived from the owner's **local** input (`PlayerGetUpState.java:41-47`) |
| `AttackFromBehind` | none of ours any more | vanilla's aimed-shove gate, dropped from our node on 2026-10-14 |

**`getUpWalk` / `getUpQuick` are the expected gap:** an observer may always see the idle get-up
variant, as with a vanilla rifle. **None of this table has been watched from a second client yet**
-- the MP pass is owed before the 2.0 release; record what it finds here.

## Traps

- **The registration must be in `lua/shared`, not `lua/client`.** The rebroadcast above runs on the
  server and iterates the **server's** copy of `syncedVariables`
  (`GameServer.setCustomVariables`, `GameServer.java:2866-2872`) — and `lua/client` never executes
  on a dedicated server. Client-only registration works until someone joins or walks up, then
  quietly does not.
- **Register at load, before the first write.** The send branch tests the set at the moment
  `setVariable` is called. `lua/shared` loads ahead of `lua/client`, so file scope is correct.
- **Never guard the call** with `if addVariableToSyncList then`. That converts a missing engine
  method into a silent no-op that reports success — the exact failure class this codebase exists to
  design against. It must fail loudly.
- **Do not "fix" this by dropping the `isLocalPlayer()` guard in the handlers** so they compute the
  variable for every rendered player. It cannot work: `OnPlayerUpdate` is triggered inside the
  else-branch of `if (this.updateRemotePlayer())` in `IsoPlayer.update`
  (`IsoPlayer.java:2238-2287`); a remote player returns early at `:2240` and never reaches the
  trigger. **The event does not fire for other players' characters at all.** Removing the guard
  would leave the same no-op, just a less obvious one.
- **No feedback loop.** `VariableSyncPacket.processClient/processServer` apply the value to a player
  that is not the local player, and the send branch requires `isLocalPlayer()`, so an applied value
  never re-sends.
- **`proneResync` writes the sentinel TWICE, and the two writes must not be merged.** They bound
  different things and have opposite failure modes.

  | write | reached by | bounds | deleting it |
  |---|---|---|---|
  | **heartbeat** | elapsed time alone | a **remote** observer's staleness | observer watches a prone rifleman until the archer stands up |
  | **repair** | the value having drifted | the **local** player's staleness | up to `ProneResyncMs` of the wrong pose, every time |

  The heartbeat must stay unconditional, for **two independent reasons**. The second is not
  derivable from the first, and a reader who knows only the first will think a change-guard is
  safe once the repair exists:

  1. **No resend exists.** `setVariable` emits a `VariableSync` packet when it is *called*; there
     is no "re-send the current value". A change-guard therefore stops re-sending entirely.
  2. **The server's copy drifts independently of the archer's.** The repair is guarded on the
     **archer's local** value, so when an `EquipPacket` reaches the server *after* the repair's
     packet, the archer's copy is **correct** while the server's has been recomputed to `handgun`
     (`EquipPacket.java:129-143` → `IsoGameCharacter.java:4155`) — and
     `GameServer.setCustomVariables` then pushes that wrong value to every observer on every
     relayed player update. The repair sees nothing to fix. **Only an unconditional write puts the
     sentinel back on the server.**

  Both failures are invisible in single player, invisible to the person testing, and visible only
  to a second player.

  The repair is value-guarded **on purpose** and only ever *adds* writes — it cannot suppress the
  heartbeat, which has already returned by the time control reaches it. Extra `setVariable` calls
  cost a packet and make an observer *fresher*, so they are safe in a way that guarding the
  heartbeat is not. **The old wording of this rule said "never compare-then-set" without that
  distinction, and would have had a later reader delete the repair as an obvious violation.**

  Why the repair is needed at all: measured 2026-08-25, going prone with a **nocked** bow. Lethal
  Stealth's prone timed action reaches its restore loop, calls `setPrimaryHandItem(bow)` and
  rejects the mod's display arrow (`Item Base.NockedArrowHunting is not valid to equip while
  prone`). That `setPrimaryHandItem` recomputes `Weapon` (`IsoGameCharacter.java:4155`), and a bow
  with an **empty** off-hand fails `WeaponType.getWeaponType`'s `inv1 == inv2` identity test, so it
  comes back `handgun`. It landed on the *same frame* as a heartbeat write — LS's restore runs a
  fixed delay after the prone action starts and the heartbeat starts on the prone rising edge, so
  the collision is reproducible, not a race — costing the full second: 59 frames of
  `LTS_Idle_prone_handgun` on `Bob_AimPronePistol`, plus Fancy Handwork's `Bob_FH_Hgun` on the
  right hand. The mod cannot dodge this clobber the way it dodges its own (`offHandPlan` leaves the
  slot alone while prone precisely so *it* never triggers the recompute) because the call is
  outside the mod.

  `tools/prone-audit.py` pins both: it requires an unguarded write **and** a value-guarded one, and
  separately requires the **call site** to be `if prone then proneResync(player)` with no guard —
  the call site is the easier edit, since it touches none of the function's comments.
- **The sentinel must be taken back when the archer stands up.** The engine recomputes `Weapon`
  only on hand-item changes, action start/stop, save load and teleport, so getting to your feet on
  its own leaves it written — and then every bow node fails its own gate and the archer reverts
  to vanilla rifle animations upright. `prone-audit.py` pins the falling-edge branch's shape, not
  merely the presence of the identifier it assigns.
- **Names live once**, in `RadArcheryAnimVars.lua` — same discipline as the command constants in
  `RadArcheryStrain.lua`. A setter writing `RadArcheryRangedType` while the list holds
  `RadArcheryRangedtype` desyncs animations on every server forever with nothing in `console.txt`.

## Audit

`python tools/anim-var-sync-audit.py` owns the wiring: every declared name is registered, the
registration call exists and is unguarded, it lives in `lua/shared`, every variable the mod writes
*and* gates one of its own nodes on is in the list, no handler spells a synced name as a literal,
and every handler using the table requires it.

It resolves the indirection when finding `setVariable` calls — literal, `RadArchery.AnimVars.Key`
inline, and via a local alias. That matters: the literal check forces handlers to use the constants,
after which a naive scan for `setVariable("...")` finds nothing and the most important check would
pass vacuously. **That gap was real and was caught by negative test N3**; ten negative tests were
run against this audit and each check was confirmed to fire.

**The audit cannot see multiplayer.** It proves the registration exists, not that the packet
arrives. Verify on a real server via `RadArcheryMPTest`, with a **second player watching**, before
porting.
