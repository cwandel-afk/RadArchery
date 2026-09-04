---
paths:
  - "42/media/lua/client/RadArcheryAnimHealthCheck.lua"
  - "42/media/lua/client/RadArcheryBowAnim.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
---

# The bow animation health check — when our own clips never loaded

> **No audit covers this page.** The suite is closed at 14 mod-breaking tools (`CLAUDE.md`, and
> the vault's `retired-audits.md`), and a detector for a rare startup race is not one of them.
> Everything here is verified by hand or not at all.

A client can finish loading with **some or all of this mod's animation clips missing for the rest
of the process**. When the missing ones are the *locomotion* clips, the archer's character
**cannot move at all** — not merely mis-animated. This page is the fallback that keeps such a
player playable. Written and verified 2026-09-04.

## The rule

**A missing clip is not a cosmetic problem in this engine — it is a movement problem.** Movement
is driven entirely by animation root motion, so a node whose clip never registered contributes
zero displacement and the character is input-dead while the world keeps running. Anything that
gates a locomotion node on one of our clips inherits that failure mode.

**So the mod checks whether its own clips are actually playing, and stands down if they are
not.** `RadArcheryAnimHealthCheck.lua` samples the local player's layer-0 tracks shortly after the
first bow equip of the session. Finding no `Bob_Rad`-named track, it sets
`RadArchery.animClipsUnavailable`, which makes `RadArcheryBowAnim.lua`'s `wantedValue()` stop
claiming `"bow"`. The archer falls back to vanilla rifle animations — always resident, since they
load at boot in the `game` `ModAnimations` bucket and are never subject to the per-mod race — and
a one-time modal asks for a restart.

**This is detection and fallback, not repair.** Nothing here makes a missing clip appear, and
nothing should try: a mod's clips register **once per client process and are never retried**
(`ModelManager.java:1696-1777`). Do not add a re-registration attempt; the engine has no such path.

## Why the detector is a readout rather than a guess

`IsoGameCharacter.dbgGetAnimTrackName(layerIdx, trackIdx)` returns the name
`AnimationPlayer.startClip()` assigns from `clip.name` at the moment a clip **actually starts
playing** (`AnimationPlayer.java:395`). If the clip never registered, `AnimationPlayer.play()`
returned null (`AnimationPlayer.java:427,430-432`), `startClip()` never ran, and no
`AnimationTrack` was ever created — so the absence of the name *is* the failure, observed
directly, not inferred from a symptom.

- **It is null-safe by construction.** `dbgGetAnimTrack` returns null immediately when
  `animPlayer == null`, and the name accessor only calls `getName()` after that check
  (`IsoGameCharacter.java:1398-1429`). It cannot throw on a character with no animation player.
- **One signature, no overload trap.** `(int, int) -> String`, the only one in the decompile.
  This matters here more than usual — Kahlua's same-arity dispatch has cost this mod two releases
  (`CLAUDE.md`).
- **Scan layer 0, tracks 0..8.** Layer 0 is the root/locomotion layer, the one that transitions
  between Idle / Movement / Run / Actions (`AdvancedAnimator.java:55,453-465,480`), and it is where
  all of this mod's locomotion nodes live. The track bound is the engine's own: it registers one
  debug variable per `(layerIdx, trackIdx)` for tracks 0..8 (`IsoGameCharacter.java:1254-1261`).
  **Call the method directly, never the `dbg.anm.track<L><T>` variable route** — those variables
  only exist once `registerDebugGameVariables()` has run for that character, which nothing here
  can guarantee.
- **Match the `Bob_Rad` PREFIX, never an exact clip name.** It must not matter which node won
  selection. Narrowing this to a specific clip would turn every ordinary state change into a
  false alarm.

## The dominant risk is a false alarm

Telling a healthy player to restart their game is a real cost, and it is the failure mode to
design against — not a missed detection. Four guards, all load-bearing:

**Sample only in ordinary standing/moving states.** The root layer legitimately shows a
non-`Bob_Rad` node while an action is running (`IsPerformingAnAction`), in or seated in a vehicle,
sitting on the ground, asleep, or ragdolled. A sample taken in any of those **concludes nothing**
and must not advance the failure count.

**This exemption list is not claimed to be exhaustive.** Some other vanilla state, or a
third-party mod's own action-anim override, could present a non-`Bob_Rad` root node while the bow
is genuinely fine. **If a false alarm is ever reported, suspect the guard list before the timing
constants** — lengthening the margin to paper over a missing exemption hides the real cause.

**Require several spaced failures, never one snapshot.** A single mid-transition frame must not
read as failure.

**Conclude once per client process.** Healthy or broken, the verdict is final for the session and
the handler goes inert. The observable consequence is that a healthy session logs exactly **one**
confirmation line and nothing after it — and that the exempt-state guard can only ever be
exercised when the exempt state is present at the session's *first* bow equip. That is not a bug;
it is what "once per process" means, and it is why testing the guard needs a deliberate restart.

## The constants

All three live in `RadArcheryRegistry.lua`, never re-spelled as literals:

| Constant | Value | Why |
|---|---|---|
| `AnimHealthCheckSettleMs` | 1500 | Delay after the first bow equip before sampling at all. Generous against every node's own blend time — `LoadBow.xml`'s 200 ms is the mod's largest. |
| `AnimHealthCheckSampleIntervalMs` | 250 | Minimum real-time spacing, so five failures are five spaced observations rather than five reads of one frame. Confirmed in game as ~15-frame spacing at 60 fps. |
| `AnimHealthCheckRequiredFailures` | 5 | ≈1.25 s of sustained absence after the settle delay. Worst case the modal appears ≈2.75 s after equip; a healthy session resolves on the first sample. |

`RadArchery.animClipsUnavailable` is the session verdict. **`RadArcheryAnimHealthCheck.lua` is the
only writer; `RadArcheryBowAnim.lua` only reads it.** Keep it that way — a second writer makes the
fallback untraceable.

## The MP trade-off, stated plainly

**The decision is local, but the lever it pulls is a synced variable.** `RadArcheryRangedType` is
registered via `addVariableToSyncList` (`RadArcheryAnimVars.lua:71-104`), so once this client
writes `"none"` for its own archer, that value reaches **every other client** rendering them
(`animation-variable-sync.md`). A player whose own asset cache is broken therefore makes everyone
else see that archer holding a rifle too, even though those clients could have drawn the bow
correctly.

**This is accepted, not overlooked.** There is no lever that changes what this client renders for
itself without changing what it broadcasts — both read the same variable. A cosmetic mismatch for
observers beats an unplayable character for the affected player.

**A remote archer rendered on a broken client is out of scope.** A remote character's real
position comes from the network, so they would only *look* wrong on this screen and never fail to
move for the person playing them. The detector keys off the local player only, like every other
handler in this mod.

## Reproducing it

**Renaming clips away is the cheapest way to reproduce this whole class of bug**, and it
reproduces the *consequence* exactly:

```bash
cd 42/media/anims_X/Bob && for f in Bob_Rad*.glb; do mv "$f" "$f.bak"; done   # then FULL restart
cd 42/media/anims_X/Bob && for f in Bob_Rad*.glb.bak; do mv "$f" "${f%.bak}"; done
```

The mod ships **36** `Bob_Rad*` clips — 33 locomotion plus three action clips (`Bob_RadBow_Aim`,
`Bob_RadBow_Release`, `Bob_RadReload_Bow`). *(Both 2026-09-04 plan docs say 39 in places; 36 is the
count on disk.)* **Hide all 36 when testing the modal.** Leaving the action clips in place lets one
of them start a layer-0 track, which the prefix match reads as healthy — the check concludes
correctly and the modal never fires, which looks like a broken detector and is not one.

**What it does not reproduce is the trigger.** Why a clip goes missing on a real first launch has
been simulated, never caught in the wild. Set the `Animation` debug channel to at least `Warning`
(`DebugLog.java:374-376`) and `Anim Clip not found: Bob_Rad...` names the specific casualties;
`AnimState not found` for one of *our* states would instead be a node/state-discovery failure,
which is a different bug this page does not cover.

## What is verified, and what is not

**Verified in single player, 2026-09-04** (full record in
`2026-09-04-bow-anim-health-check-plan.md`): healthy sessions confirm on the first sample; 39
consecutive guarded samples advanced the failure counter zero times; and with all 36 clips hidden
the modal fired ~2.75 s after equip and the character moved again, surviving unequip and re-equip.

**Not verified: the MP-observer consequence.** That other players see the rifle fallback is
reasoned from the sync registration above, not seen — it needs the twin and a second player.
Split-screen is likewise untested.

## Related

- **`reload-speed.md`** — the sibling watchdog, same root cause seen from the other end. It bounds
  a *nock* that never hears `loadFinished`; this page reaches the locomotion freeze the watchdog
  structurally cannot, because that one happens outside any action. **Both ship; they are not
  alternatives.** A player who loses only `Bob_RadReload_Bow` is covered by the watchdog alone and
  should never see this modal.
- **`animation-variable-sync.md`** — why `RadArcheryRangedType` reaches other clients at all.
- **`animation-clips.md`** — the clips themselves, and `animation-nodes.md` for how selection ranks.
- **`translations.md`** — the modal's `IGUI_RadArchery_AnimClipsMissing` key.
