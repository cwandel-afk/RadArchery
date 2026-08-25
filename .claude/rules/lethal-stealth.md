---
paths:
  - "42/media/lua/**/*.lua"
  - "tools/prone-audit.py"
  - "tools/prone-test.lua"
---

# Lethal Stealth — the integration surface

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
