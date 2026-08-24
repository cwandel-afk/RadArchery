# Prone With A Bow — Lethal Stealth Integration

_Date: 2026-08-24 · Branch: `main` · Status: spec, pre-implementation_

Reported: with **Lethal Stealth** (workshop `3531611692`, id `LethalStealth`) installed, a prone
archer holding a bow is posed as though holding a rifle. Two asks: show a correct pose, and stop
the player shooting a bow while lying down.

The fix ships **no new animation node and no new clip**. It works by making the bow stop reading
as a firearm to LS's node set while prone, so LS's own weaponless prone nodes win — the state a
player holding a knife is already in today.

---

## 1. What is actually happening

It is not vanilla's rifle. It is **LS's** rifle.

`.claude/rules/animation-nodes.md` documents a deliberate carve-out: the fourteen full-body bow
nodes carry `ltsproneposition == false` so that this mod's uniform `m_ConditionPriority 500` band
does not outrank LS's prone nodes and stand a prone archer back up. The two **masked** fire nodes
and the two masking shadows take no carve-out on purpose — they compose over whatever posture is
playing rather than driving the body.

So while prone: LS's `LTS_Idle_prone_rifle` drives the body on `Bob_AimProneRifle`, and this mod's
hand masks composite a bow grip on top. Body says rifle, hands say bow.

### The LS node surface, surveyed

Only a handful of LS's prone nodes are weapon-specific. Everything else is un-gated:

| State | Weapon-gated prone node | Gate |
|---|---|---|
| `idle` | `LTS_Idle_prone_rifle` | `Weapon == firearm` |
| `aim` | `LTS_aim_acostado_rifle` | `Weapon == firearm` |
| `aim-strafe` | `LTS_aim_rifle_Prone` | `Weapon == firearm` |
| `strafe` | `LTS_strafeRifle_Prone` | `Weapon == firearm` |
| `ranged/firearm` | `LTS_ProneFirearm*` | `Weapon == firearm` |
| bite / hitreaction | `LTS_BiteFirearm_Prone`, `LTS_BiteDefendedRifle_Prone` | `Weapon == firearm` |

**`movement/`, `run/` and `sprint/` prone nodes have no `Weapon` gate at all** — LS crawls the same
way whatever is in hand, so crawling with a bow already looks right and is out of scope.

Each `_rifle` node is an `x_extends` child of an un-gated base — `LTS_Idle_prone` on
`Bob_PronePosition`, `LTS_strafeDefault_Prone`, `LTS_Bite_Prone` — which is the fallback that
currently loses to it. Those bases are the pose this spec routes to.

**LS's highest `m_ConditionPriority` anywhere is 100, and 34 of its nodes are 10.** No contest with
this mod's 500 band is possible; that is why no node of ours is needed to win.

---

## 2. Design decisions, and what they rule out

| Decision | Consequence |
|---|---|
| Prone stays allowed with a bow | Not blocking the posture; the pose and the shot are what change |
| Aiming is blocked entirely while prone with a bow | The `aim`, `aim-strafe`, `strafe` and `ranged` prone nodes become **structurally unreachable**, so only `idle` needed solving |
| Neutral prone pose, from LS's own weaponless node | No new clip, and no reference to an LS asset name from our XML |
| The bow auto-un-nocks on going prone | Prone means an empty bow; no half-state |
| Unconditional — no sandbox option | An "allow prone shooting" branch would need the prone aim and fire nodes this design deliberately never builds |

**Explicitly not built:** prone bow aim/fire nodes; a sandbox toggle; any change to LS's crawl
locomotion; any change to how the bow model attaches while prone.

### Rejected: shipping our own prone bow node

The alternative was one node in `idle/` named `LTS_Idle_prone_rifle` (shadowing LS's name so LS's
transitions still resolve), at cp 500, pointing `m_AnimName` at LS's `Bob_PronePosition`.

Rejected because it names a **third-party clip from our XML**, and that is the one failure this
codebase's audits structurally cannot see: `anim-audit.py` checks clips in our own tree, so if LS
renamed or dropped `Bob_PronePosition` our node would still select and play nothing. The approach
taken instead is verifiable offline by `node-selection-audit.py`, which replays the real comparator
across every installed mod.

It remains a strictly additive fallback if the neutral pose reads badly with a bow in hand.

---

## 3. Detecting prone

New `lua/shared/RadArcheryProne.lua`.

```
RadArchery.isProne(character)   -- false unless RET_LTS and RET_LTS.isPronePosition both exist
```

Every other file asks only this. Without LS installed the whole feature is inert, and there is one
place to change if LS renames its API.

- **Detection is a rising edge polled in `OnPlayerUpdate`, not `Events.OnLTSProneAction`.**
  The event does not fire on a dedicated server: `LTSSyncProneStatesFromClient` calls
  `setPronePosition(player, acostado, true, true)` with `ignoreTriggerEvent = true`, and the same
  suppression applies on receiving clients via `LTSSyncProneStatesFromServer`. The event reaches
  only the archer's own client. Polling also matches house style —
  `RadArcheryBowAnim.lua` and `RadArcheryStrainShot.lua` both work this way.
- **This file owns the command module and name constants**, in one place, for the same reason
  `RadArcheryStrain.lua` owns its pair: a client sending `proneUnnock` to a server listening for
  `proneunnock` fails on every server forever with nothing in `console.txt`. Neither handler may
  spell the string out; the audit fails on a literal.

---

## 4. Blocking the shot

New `lua/client/RadArcheryProneBlock.lua`. Per tick, while `RadArchery.isProne` and the primary
hand holds one of `RadArchery.Bows`:

- **`setIgnoreAimingInput(true)`** — `IsoGameCharacter.isAiming()` short-circuits to `false`
  whenever this is set (`:14454`), and the ranged attack branch is gated on
  `this.isAiming() && this.CanAttack()` (`IsoPlayer.java:2558`). This is the lever **LS itself
  already uses** to stop prone melee (`LTSProneMovementAimingBehavior.lua`), so it is not a new
  mechanism.
- **`setBannedAttacking(true)`** — the backstop, gating the same branch at `IsoPlayer.java:2559`.
  It is needed because LS rewrites `setIgnoreAimingInput(false)` from its own event handlers
  whenever a prone player stops moving (`CheckAimingMoving`), and our per-tick re-assert leaves a
  one-tick window.

Both restore to `false` on the falling edge, once. Neither is written when the primary hand is not
a bow, so a prone rifleman is untouched.

- **Accepted side effect: `bannedAttacking` also gates the melee and shove branches**
  (`IsoPlayer.java:2516`, `:2532`), so a prone archer cannot shove while holding a bow. LS
  otherwise permits this for aimed firearms. Judged consistent with the premise and accepted
  deliberately, not overlooked.
- **`setIsAiming(true)` at `IsoPlayer.java:2407` is not a hole.** Pressing aim+attack does set the
  field, but `isAiming()` is the gate and it consults `isIgnoringAimingInput()` unconditionally, so
  the getter still returns `false`.
- **Success is observable**, per the codebase rule about engine calls that report success without
  doing anything: `player:isAiming()` reads `false` at runtime, and the audit asserts the calls
  exist offline.

---

## 5. The pose

`lua/client/RadArcheryNockedArrow.lua` keeps its documented status as **sole owner of the `Weapon`
variable** — the prone override goes there, not into a new file.

`Weapon` becomes three-valued:

| Condition | Value |
|---|---|
| Bow in hand, not prone | `firearm` (unchanged) |
| Bow in hand, prone | `radarcheryprone` |
| No bow | untouched |

Every weapon-specific LS prone node in §1 then fails its gate, and LS's un-gated bases win:
`LTS_Idle_prone` on `Bob_PronePosition`, `LTS_strafeDefault_Prone`, `LTS_Bite_Prone`.

- **The sentinel is namespaced, and deliberately neither `"bow"` nor `""`.** LS's
  `aim/LTS_aim_acostado.xml` already gates on an empty `m_Value`, so empty is a live gate value,
  not a null. `"bow"` is plausible enough that another mod could gate on it. The whole mechanism
  depends on the value matching **nothing**, so it is named to collide with nothing.
- **No node of this mod needs changing.** The fourteen full-body nodes are already carved out by
  `ltsproneposition == false`, and both masking shadows gate on `RadArcheryNocked == true`, which
  §6's un-nock turns off by itself.
- **`Weapon` is animation-only for combat purposes.** `CombatManager.pressedAttack` recomputes the
  weapon class from the hands via `WeaponType.getWeaponType(isoPlayer)` rather than reading the
  variable; its only read of the variable is an `equals("throwing")` check
  (`CombatManager.java:3200`). Nothing about damage or hit resolution moves.

---

## 6. The nocked arrow

`RadArcheryUnequip.lua`'s `local function unnock` is promoted verbatim into a new
`lua/shared/RadArcheryUnnock.lua` as `RadArchery.unnockNow(character, bow)`, and
`RadArcheryUnequip.lua` requires and delegates. It is already exactly the needed operation —
`RadArchery.stowArrow` for the arrow, zero the count **only if it landed**, `syncHandWeaponFields`
— and a second copy would be a second place to miss.

- **The name is `unnockNow`, not `unnock`, and the distinction is load-bearing.**
  `RadArchery.unnock` in `RadArcheryRack.lua` *queues a timed action*, and **LS blocks it**: its
  `ISTimedActionQueue.add` override denies any action absent from
  `validTimedActionsOnPronePositionTypes`, and neither `RadArcheryNockAction` nor
  `RadArcheryUnnockAction` is in that table — the default is deny. The queued path cannot work
  while prone. Two functions one letter apart is a hazard, so each header points at the other.

This makes prone the **fourth un-nock door**, after the radial/`R`, the rack key `x`, and unequip.

### Deployment split

| | applies locally | sends command |
|---|---|---|
| Single player | ✔ | ✘ — `sendClientCommand` loops back through `SinglePlayerServer.java:198` |
| MP client | ✘ | ✔ |
| MP server | — | — `lua/client` never executes here (`GameServer.java:1453`) |

`lua/server/RadArcheryProneCommand.lua` applies the server's copy behind
`if not isServer() then return end`.

- **Unlike muscle strain, this is NOT applied on both sides, and the difference is that an arrow
  is an item rather than a stat.** `unnockNow` calls `RadArchery.stowArrow`, which
  `instanceItem`s a real arrow; doing that on an MP client would conjure a second arrow the server
  has no record of. `RadArcheryUnequip.lua` already gates its whole mutation on `not isClient()`
  for exactly this reason, and this handler follows the same discipline — **send only** on a
  client, apply only where we are the authority.
- **The visual correction costs nothing extra.** Once the server's `syncHandWeaponFields` lands,
  the client's copy of the bow reads `getCurrentAmmoCount() == 0`, and
  `RadArcheryNockedArrow.sync()` drops the off-hand display arrow on its next tick without being
  told to.
- **Four arguments to `sendClientCommand`** selects the player-aware overload
  (`LuaManager.java:7592` vs `:7613`); the three-argument form associates the command with no
  player and the server would have nobody to un-nock.

---

## 7. Multiplayer: the observer guarantee

**`Weapon` is already registered in the sync list** (`lua/shared/RadArcheryAnimVars.lua`), added
2026-08-18 for the bug where observers watched archers shoot rifles. So the sentinel reaches other
players on the engine's own path: the send branch at `IsoGameCharacter.java:13070-13072` fires
(key registered, `isLocalPlayer()`, `GameClient.client`), the server relays, and observers apply it
to their copy. Players joining or walking into range are covered by `GameServer.setCustomVariables`
re-sending every synced variable on connect (`GameServer.java:2866-2872`) — which is why the
registration lives in `lua/shared` and the server registers the keys too.

**The residual hole is staleness, not absence.** The send branch fires only when *our* client calls
`setVariable`. An observer's engine recomputes `Weapon` locally at `IsoGameCharacter.java:4155` on
every hand-item change, and the `RadArcheryNockedArrow.lua` header lists action start/stop, save
load and teleport as further triggers. Hand-item changes are mirrored on the archer's client and so
self-heal within a tick; **the others cannot be proven to be**, and a change-guarded write would
then never re-send, leaving the observer on `firearm` indefinitely.

**Therefore the write is an unconditional ~1 Hz heartbeat while prone with a bow, not a
change-guarded write.** `setVariable` emits a packet on *every* call when the key is registered, so
this bounds observer staleness to one second from any cause, at one small packet per second per
prone archer.

The interval is elapsed **wall-clock milliseconds**, one constant
(`RadArchery.ProneResyncMs = 1000`) living beside the other prone constants — not a frame counter.
`OnPlayerUpdate` fires per frame, so a tick count would make the packet rate track the observer's
framerate rather than the guarantee. The rising edge into prone writes immediately; the heartbeat
carries it from there.

> **Trap.** Converting the heartbeat back into a `if value ~= last then` write is the obvious
> "optimisation" for a later reader, and it silently reopens exactly this hole — invisible in
> single player, invisible to the person testing, and only visible to a second player watching.
> `prone-audit.py` fails if the write is guarded on a change.

---

## 8. Files

| File | Change |
|---|---|
| `lua/shared/RadArcheryProne.lua` | **new** — `RadArchery.isProne`, command module/name constants |
| `lua/shared/RadArcheryUnnock.lua` | **new** — `RadArchery.unnockNow`, promoted from `RadArcheryUnequip.lua` |
| `lua/shared/RadArcheryUnequip.lua` | require and delegate to `unnockNow` |
| `lua/client/RadArcheryProneBlock.lua` | **new** — aim/attack block, prone rising edge, local un-nock, command send |
| `lua/client/RadArcheryNockedArrow.lua` | `Weapon` becomes three-valued; heartbeat write while prone |
| `lua/server/RadArcheryProneCommand.lua` | **new** — server-side un-nock |
| `lua/shared/RadArcheryAnimVars.lua` | document the second legal `Weapon` value |

No script (`.txt`), model, icon, translation, perk or sandbox change. No AnimSet change.

---

## 9. Audits

**New `tools/prone-audit.py`** — owns the wiring:

1. `RadArchery.isProne` exists, guards on `RET_LTS` **and** the method, and is the only place
   `RET_LTS` is named.
2. Both handlers reference the shared command constants; a literal fails.
3. `lua/server/RadArcheryProneCommand.lua` carries the `if not isServer() then return end` guard in
   its actual shape.
4. The `Weapon` sentinel is defined once, is not `""`, and matches no `m_Value` in any installed
   mod's AnimSets.
5. The prone `Weapon` write is **unconditional**, not change-guarded (§7's trap), and its interval
   is `RadArchery.ProneResyncMs` in elapsed milliseconds rather than a frame count.
6. `unnockNow` lives in `lua/shared`, routes through `RadArchery.stowArrow`, calls
   `syncHandWeaponFields`, and zeroes the count to exactly 0.
7. `RadArcheryUnequip.lua` delegates rather than keeping its own copy.
8. `setIgnoreAimingInput` and `setBannedAttacking` are both called, and both restored on the
   falling edge.
9. Listener removal before re-registering.

Negative-tested per house rule — every check confirmed to fire.

**`tools/node-selection-audit.py`** — new scenarios, each run with `isFemale` both ways, a tie
failing as loudly as a loss:

- prone + bow ⇒ LS's weaponless `LTS_Idle_prone` wins.
- prone + bow ⇒ **no** `_rifle` prone node wins, in `idle`, `aim`, `aim-strafe`, `strafe` or
  `ranged/firearm`.
- prone + non-bow firearm ⇒ LS's `_rifle` nodes still win (we have not broken LS for riflemen).

This is the check that makes the whole approach safe, and the only thing that can see a future LS
update breaking it.

**`tools/anim-var-sync-audit.py`** — widen its `Weapon` expectations to two legal values.

**`tools/arrow-selection-audit.py`** — add the fourth un-nock door.

**No audit can see multiplayer.** They prove the wiring, not that the packet arrives.

---

## 10. Rules to update

- `animation-variable-sync.md` — the `Weapon` justification is **rewritten, not extended**. It
  currently reads "the value sent is what a remote would have computed anyway in every case except
  the nocked bow," and this design makes that false on purpose.
- `animation-nodes.md` — the prone-with-bow case, and why no node was added.
- `arrow-nocking.md` — the fourth un-nock door, and why the queued path cannot serve it.
- **new** `.claude/rules/lethal-stealth.md` — the LS integration surface: which APIs are depended
  on, that `OnLTSProneAction` does not reach the server, that LS's timed-action allowlist blocks
  both our action classes, that LS never calls `addVariableToSyncList` and relays prone state
  through its own commands instead, and that LS's `_rifle` nodes use `x_extends` and therefore do
  not load at all on a Linux dedicated server.

---

## 11. Testing

Per `mptest-then-port-workflow`:

1. `python tools/parity-audit.py` **before starting**, not just after.
2. Build and test in `RadArcheryMPTest`, with this mod disabled — they define the same `Base.*` IDs
   and the same Lua globals.
3. On a real server, **with a second player watching the prone archer**. That is the only view that
   can see §7, and it is where this bug class hides.
4. Port, re-run `parity-audit.py`, re-run every audit.

Manual checks, each from both the archer's and the observer's screen:

- Prone with a bow ⇒ neutral prone pose, no rifle.
- Prone with a rifle ⇒ unchanged LS rifle prone pose.
- Aim key while prone with a bow ⇒ nothing; attack key ⇒ no shot, no arrow spent.
- Going prone nocked ⇒ arrow returns to the quiver (inventory if no quiver), bow reads empty on
  both hosts.
- Stand up ⇒ aiming and firing restored, bow still empty, nock works normally.
- Crawl while prone with a bow ⇒ unchanged.
- Relog while prone with a bow ⇒ state consistent on both hosts.
