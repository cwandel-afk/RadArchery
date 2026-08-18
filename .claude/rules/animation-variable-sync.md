# Anim variables across the network — why other players saw a rifle

A bow node that selects perfectly in single player can show **everyone except the archer** a
vanilla rifle. That shipped. Diagnosed and fixed 2026-08-18.

## The rule

**Animations are computed independently on every client that renders a character, from that
client's own copy of that character's variables.** The server renders nothing and takes no part
in it. So a node condition is only as good as the variable's presence *on the machine doing the
drawing* — and **no anim variable is implicitly networked**.

`IsoGameCharacter.setVariable(String,String)` sends a `VariableSync` packet **only** when the key
is already in `VariableSyncPacket.syncedVariables` (`IsoGameCharacter.java:13070-13072` — verified
against the shipped jar, not just the decompile; the branch is
`GameClient.client && this instanceof IsoPlayer && isLocalPlayer() && syncedVariables.contains(key)`).
That set is populated from exactly two places: the Lua global `addVariableToSyncList`
(`LuaManager.java:7673-7676`) and the server adding a key the first time it receives one
(`VariableSyncPacket.java:93-95`).

Without the registration, `setVariable` is a **purely local write**. It returns normally.

## What that looked like

`lua/client/RadArcheryBowAnim.lua` set `RadArcheryRangedType = "bow"` on the local player. On every
other client the variable was simply absent, so the condition failed on all 19 bow nodes and the
vanilla rifle nodes won — they need only `Weapon == firearm`, which each client computes for itself
from the synced hand items. The archer saw their bow; everyone else watched them shoot a rifle.

The failure is invisible from every angle a developer normally looks: it cannot happen in single
player, it cannot happen to the person testing it, there is no console line, and the character
still animates — as the vanilla weapon whose node name the mod is shadowing.

## The three variables, and why `Weapon` is one of them

`lua/shared/RadArcheryAnimVars.lua` owns the names and the registration:

| Variable | Nodes | Set by |
|---|---|---|
| `RadArcheryRangedType` | 19 | `RadArcheryBowAnim.lua` |
| `Weapon` | 19 | forced by `RadArcheryNockedArrow.lua` |
| `RadArcheryNocked` | 2 (masking shadow nodes) | `RadArcheryNockedArrow.lua` |

`Weapon` is a **vanilla** key and is here deliberately. `WeaponType.getWeaponType` returns `FIREARM`
only when `inv1 == inv2 && inv1.isTwoHandWeapon()` (`WeaponType.java:105-109`) — an **identity**
check — so the instant the display arrow takes the off-hand the bow evaluates to `HANDGUN`.
`RadArcheryNockedArrow.lua` forces it back, but only on the local copy. Hand items propagate
(`IsoGameCharacter.java:4152` sets `handItemShouldSendToClients`), so remote clients ran
`setSecondaryHandItem` themselves and recomputed `"handgun"` at `:4155` with nothing to force it
back. Registering the key means **the engine's own `setVariable` at `:4155` carries the corrected
value** — the sync is engine-driven, not driven by our per-tick Lua. The value sent is what a remote
would have computed anyway in every case except the nocked bow, which is the case being corrected.

## Traps

- **The registration must be in `lua/shared`, not `lua/client`.** `GameServer.setCustomVariables`
  re-sends every synced variable to a player coming into range (`GameServer.java:2866-2872`) by
  iterating the **server's** copy of the set, and `lua/client` never executes on a dedicated
  server. Client-only registration works until someone joins or walks up, then quietly does not.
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
