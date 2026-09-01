---
paths:
  - "42/media/lua/client/RadArcheryProneBlock.lua"
  - "42/media/lua/server/RadArcheryProneCommand.lua"
  - "42/media/lua/shared/RadArcheryProne.lua"
  - "42/media/lua/shared/RadArcheryOffHand.lua"
  - "42/media/lua/shared/RadArcheryAnimVars.lua"
---

# Lethal Stealth — the integration surface

> **Retired audits.** `nocked-arrow-audit.py`, `offhand-test.lua`, `graph-audit.py`, `node-selection-audit.py`, `prone-audit.py`, `prone-test.lua` were removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Lethal Stealth (Workshop `3531611692`, id `LethalStealth`, global `RET_LTS`) adds a prone
position. Shooting a bow lying down is not a thing an archer does, and while prone with a bow the
character was posed as a rifleman — LS's `LTS_Idle_prone_rifle`, not vanilla's. Both were fixed
2026-08-24 by blocking the shot and writing a sentinel into `Weapon`.

**LS is optional and most installs do not have it.** Everything below is written so that a game
without LS behaves exactly as it did before this feature existed.

## The one contact point

`RadArchery.isProne(character)` in `lua/shared/RadArcheryProne.lua` is the **only** place in this
mod that may name `RET_LTS`. It returns false when LS is absent, when the function is absent, and
when the character is nil, and it normalises the result to a real boolean.

A direct `RET_LTS.isPronePosition(player)` anywhere else throws **once a frame, forever, on every
install without LS** — and is invisible on a dev box that has it subscribed. `prone-audit.py`
fails on `RET_LTS` appearing in any file but that one.

The guard tests **both** `RET_LTS == nil` and `RET_LTS.isPronePosition == nil`. Those are not
redundant: LS builds `RET_LTS` incrementally across many files, so the table can exist while the
function does not.

## What LS's API does not reach

**`OnLTSProneAction` never reaches the server, and never reaches an observer.** Both
`RET_LTS.LTSSyncProneStatesFromClient` and `...FromServer` (`LTSSync.lua:59`, `:75`) apply the
state with `RET_LTS.setPronePosition(player, acostado, true, ...)` — the third parameter is
`ignoreTriggerEvent` (`LTSPlayerProneStates.lua:53`), and it is `true` at every sync site. The
event fires only for the player who pressed the key, on their own machine. **Poll a rising edge
instead**, which is what `RadArcheryProneBlock.lua` does.

**LS never calls `addVariableToSyncList`.** Grep it: there is no call anywhere in the mod. It
relays prone state through its own `sendClientCommand`/`sendServerCommand` pair, and the receiving
client calls `setPronePosition` on its **local copy of the remote player**. That is why
`ltsproneposition` is nevertheless set on every client for every prone player, and therefore why
this mod's `ltsproneposition == false` node carve-outs work for observers and not just for the
archer. It is a different mechanism from `VariableSync` reaching the same place — see
[[animation-variable-sync]] for why our own variables cannot rely on that.

## LS blocks both of this mod's timed-action classes while prone

`LTSProneTimedActionsController.lua:56` replaces `ISTimedActionQueue.add` wholesale. An action is
enqueued only if `RET_LTS.validTimedActionsOnPronePositionTypes[action.Type]` exists and is valid;
**an action absent from that table is denied** (`:45-49`), and a *moving* prone character is denied
everything regardless (`:23-26`).

The trap is that the table looks like it allows us. It lists `ISReloadWeaponAction` and
`ISUnloadBulletsFromFirearm` — the two vanilla classes this mod derives from. But `action.Type` is
the **`derive()` name**, so ours read `RadArcheryNockAction` and `RadArcheryUnnockAction`, neither
of which is in the table, and both fall to default-deny.

**This is why the prone door calls `RadArchery.unnockNow` and not `RadArchery.unnock`.** The queued
un-nock cannot serve prone: the action would be silently swallowed by LS's override, with a
`Say`-bubble to the player and nothing in `console.txt`. See [[arrow-nocking]] for the four doors.

## LS empties both hands across its prone transition, and will not put our arrow back

`LTSProneTimedAction:start()` calls `removeFromHands()` on **both** hand items (`:44-45`), and
its `perform()` puts each back only when `RET_LTS.isHandEquippableValid` accepts it (`:107-119`)
— an aimed firearm, bare hands, or a `WeaponPart`. This runs for **both** directions of the
transition, lying down and standing up.

A bow passes. **Our off-hand display arrow does not**: `NockedArrowCarved` is `Type = Weapon`
with `Ranged = FALSE` and no `IsAimedFirearm`, so it is a `HandWeapon` that is neither an aimed
firearm nor bare hands, and it is not in LS's `extraValidEquippableHandItems`. The slot is left
**empty**.

That produced the 2026-08-25 bug: nock, go prone, stand up, and the bow animates as a **handgun**
until re-equipped or nocked again. `WeaponType.getWeaponType` requires `inv1 == inv2` — an
identity check (`WeaponType.java:105-109`) — so a bow held in one hand only is not a firearm to
the engine. The mod's own handler could not recover, because it re-established the two-hand grip
only when the off-hand still held one of *our* arrows.

**The rule that came out of it: a bow's resting state is the two-hand grip, and this mod must be
able to recover it from an off-hand emptied by anyone.** `RadArchery.offHandPlan`
(`lua/shared/RadArcheryOffHand.lua`) owns that decision as a truth table, tested by
`luajit tools/offhand-test.lua`. Lethal Stealth is only the first third party observed to empty
the slot; the fix is not LS-specific and names nothing of LS's.

### The empty off-hand has a second victim: the grip mask

Leaving the slot empty does not only confuse `WeaponType`. It also makes **Fancy Handwork**
engage, because its two-hand early return at `aFancyHandwork.lua:227` tests `primary == secondary`
and a bow against `nil` is not that. `:271` then writes `RightHandMask = "holdinggunright"`, and
its own node claims `Bip01_Prop1` — the bow's bone — at weight 1.0 from `Bob_FH_Hgun`, a pistol
clip. The archer lies there gripping the bow like a handgun.

This mod's standing shadow could not stop it, because the prone sentinel fails its
`Weapon == firearm` gate and the auto-un-nock fails its `RadArcheryNocked == true` gate.
`maskingright/pronehandmask_bow.xml` covers the prone case; see [[animation-masking]] for the full
account. **Two independent defects, both downstream of the same empty slot** — worth remembering
before "simplifying" the off-hand handling.

The recovery row is deliberately **not** applied while prone. Grabbing the slot back mid-prone
would make `setSecondaryHandItem` rewrite `Weapon` from `getWeaponType`
(`IsoGameCharacter.java:4155`), clobbering the prone sentinel, and the heartbeat would not
re-assert it for up to `RadArchery.ProneResyncMs` — a rifle prone pose for up to a second. Prone
is the one state where the grip does not matter, because the sentinel decides the pose.

## Node selection against LS

**LS's condition-priority band tops out at 100** — 6 nodes at 100, 66 at 10, the rest lower, over
247 node files. This mod's uniform band is 500, so no LS node can outrank a bow node
([[animation-nodes]]). LS's prone nodes nevertheless *win* while prone, and should: they gate on
`ltsproneposition`, and every bow node carves that out.

**Every LS `_rifle` prone node uses `x_extends`** — `LTS_Idle_prone_rifle.xml` is
`<animNode x_extends="LTS_Idle_prone.xml">` adding a single `Weapon` condition. Per
[[animation-nodes]], `x_extends` lowercases the whole path and `FileNotFound`s at startup on a
case-sensitive filesystem. **So on a Linux dedicated server those nodes never load at all**, and
prone with any firearm already falls back to the weaponless pose there. Useful when reading a bug
report: a player on such a server may never have seen this bug, and cannot confirm the fix either.

## What the audits cover, and what they cannot

`python tools/prone-audit.py` owns the wiring: the `RET_LTS` guard's actual shape, no stray
`RET_LTS` outside the predicate, the aim block and its `setBannedAttacking` backstop, the command
constants used rather than spelled, the `isServer()` guard, listener removal before
re-registering, the `Weapon` sentinel not being a value real nodes gate on, the heartbeat being
unconditional at **both** its body and its call site, and the falling edge's branch shape.

`luajit tools/prone-test.lua` owns `RadArchery.isProne` — above all that it is **inert without
Lethal Stealth**.

`python tools/graph-audit.py` owns the shape of both prone nodes. For the masking shadow: its
`Bip01 @ 0.00` binding, that it releases **both** prop bones like its siblings, and that it gates
on a sentinel string read back out of the Lua. For the eight full-body prone nodes: that each
carries no bone mask at all, keeps its `ltsproneposition == true` gate, and names a `Bob_Rad*`
clip of ours rather than an LS asset — the check that keeps the once-rejected design rejected.
It also lists any `aBob_*` scratch clip still wired up, and fails on one under `--ship`.
Twenty negative tests across the two; each fired. `node-selection-audit.py` adds the rows that
matter: prone-with-a-bow must select **our** node *playing our prone clip*, and prone with a
**foreign** off-hand item must leave Fancy Handwork's alone.

`luajit tools/offhand-test.lua` owns `RadArchery.offHandPlan` as a truth table, and
`python tools/nocked-arrow-audit.py` keeps the handler routed through it — including that the
grip restore is not re-gated on the slot still holding one of our arrows, which is the exact
shape of the 2026-08-25 bug. Twelve negative tests were run against the pair; each check was
confirmed to fire, two of them only after the audit was taught to strip Lua comments (a
handler that merely *mentioned* the call in a comment was satisfying the check).

`python tools/node-selection-audit.py` owns the pose. It asserts a **differential**, not a winner:
each prone state is selected twice from identical variables with only `Weapon` changed, and the
sentinel's winner must not be a rifle pose. Naming an expected winner would be wrong — which node
wins depends on which other anim mods are installed, and on this box FemaleIdle outranks LS's
prone idle for female characters entirely independently of this mod. The pre-fix column is the
block's own vacuity proof: if no row reaches a rifle pose with `Weapon == firearm`, the check is
testing nothing and fails rather than printing a screen of passes.

**Twenty-three negative tests were run across `prone-audit.py`, `arrow-selection-audit.py` and
`prone-test.lua`, and seven more against `node-selection-audit.py`; each check was confirmed to
fire.** One of them found a real defect — the falling-edge check was a bare `WEAPON_BOW` presence
test, and `WEAPON_BOW` is also used elsewhere in the same function, so deleting the branch left
the check passing.

**None of them can see multiplayer**, and the observer view is exactly where this class of bug
lives. Verify on a real server via `RadArcheryMPTest`, **with a second player watching**, before
porting — see [[release-and-workshop]] and the MPTest note in `CLAUDE.md`.
