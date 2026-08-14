---
paths:
  - "42/media/anims_X/**"
  - "42/media/AnimSets/**/*.xml"
  - "42/media/sound/**"
  - "42/media/scripts/sounds/**/*.txt"
  - "tools/anim-audit.py"
---

# Clips, variables, redirects and sound

**Anim redirects:** bows keep `WeaponReloadType = handgun` on the item script; the reload/unload
handlers force `WeaponReloadType = bownock`, which selects
`AnimSets/player/actions/LoadBow.xml` and `UnloadBow.xml` (the unload plays the reload clip
reversed via `m_AnimReverse`).

**Re-exporting `Bob_RadReload_Bow` at a different length is a multiplayer change, not just an
art one.** Both actions replace vanilla's hardcoded server durations with
`RadArchery.BowActionEndMs`, derived from that clip's length and the nodes' `m_BlendTime`; if
they drift apart the graph replays the whole nock on a server and never in single-player. Run
`python tools/reload-timing-audit.py` after any re-export — it re-derives the number rather than
trusting it. See `arrow-nocking.md` for the mechanism.

**Anim state variables:** `RadArcheryRangedType` (set by `RadArcheryBowAnim.lua`, gates every bow
node: idle, walk, run, sprint, the four sneak states, both strafe nodes, aim and fire),
`RadArcheryFiring` and `RadArcheryBowShot` (fire bracket + release cue, both read by
`RadArcheryBowFireSound.lua`), and `RadArcheryNocked` (set by `RadArcheryNockedArrow.lua`, gates
only the two masking shadow nodes; see `animation-masking.md` for why it is distinct from
`RadArcheryRangedType`). Each is set in the AnimSets XML and read in Lua — rename in both places
together if ever changed. All four are **strings**, `RadArcheryNocked` deliberately so:
`setVariable` is overloaded on `(String,String)`, `(String,boolean)` and `(String,float)` at the
same arity, and this mod has already lost a release twice to Kahlua picking the wrong same-arity
overload silently (`ItemContainer.AddItem`, `IsoPlayer.isLocalPlayer`).

**Anim clips:** the `Bob_Rad*` set in `42/media/anims_X/Bob/`. The engine resolves a clip by its
INTERNAL action name, not its filename, and merges every clip in a `.glb` into one global map — so
internal name must equal filename on every export. `RadArcheryBowFireLock.lua` was deleted on
2026-08-03 when the fire node moved to an upper-body mask.

## Limping is a blend slot, not a node

**There is no limp node to shadow.** Added 2026-08-12 with six clips
(`Bob_RadWalk{Light,Heavy}Limp{L,R}_Bow`, `Bob_RadRunLightLimp{L,R}_Bow`). The whole feature is
`m_AnimName` substitution inside the existing `movement/walk_bow.xml` (`walkrifle`, 6 slots) and
`run/run_bow.xml` (`runRifle`, 8 slots): both already declare `m_Scalar = WalkInjury` /
`m_Scalar2 = WalkSpeed`, and their `XPos`/`YPos` are byte-for-byte vanilla `defaultWalk.xml` /
`defaultRun.xml`, so slot *n* means exactly what it means in vanilla. X sign is which leg
(+ right, − left), |X| is severity (0.5 light, 1.0 heavy), Y is WalkSpeed. **The two nodes' slot
orders differ** — the per-slot table is in each file's header comment; read it before editing
rather than assuming walk's order.

- **The run node's Y=0 edge takes WALK limp clips**, because Y there spans walk→run, not
  slow-walk→walk. Vanilla ships **no run-heavy-limp clip at all** (a heavy limp caps WalkSpeed
  below the run node's Y=1 corner), which is why the bow set has run limps in LIGHT only — do
  not author a `Bob_RadRunHeavyLimp*_Bow`, there is no slot for it.
- **Sneak and strafe need nothing.** Vanilla's sneak nodes fill their WalkInjury slots with
  `*_Slow` clips, not limps, and no strafe node references a limp clip — so the six
  `*Sneak*_bow` / `strafe*_bow` nodes are already correct and must not be "completed".
- Slot 6 of walk (`0.00, 0.00`) is vanilla's `Bob_WalkSlow_Rifle` slot and stays on
  `Bob_RadWalk_Bow`: the mod ships no slow-walk bow clip. Same reasoning put the bow *walk* clip
  in run slot 1 (vanilla's `Bob_WalkRifle` slot), which is reached whenever a limp drags
  WalkSpeed toward 0 inside the run node.
- A limp clip needs its `Bip01` root translation channel like any other locomotion clip; an
  in-place export limps on the spot. `anim-audit.py` does not check for root motion — it checks
  name, presence and non-zero duration only.

## Never export a held pose as a single keyframe

A zero-duration clip breaks any blend space it sits in: `AnimLayer.findSyncTrack`
(`AnimLayer.java:1047`) picks the highest-weight track as the sync track without checking
duration, `getCurrentTimeFraction()` then returns `0/0 = NaN`, and `AnimLayer.java:340` forces
every other looping track in the layer to that NaN time — the skeleton collapses. Give a static
pose two identical keyframes spanning the usual 0.667s. `Bob_RadBow_Aim` shipped with one keyframe
and collapsed the character's upper body when strafing while aiming; `tools/anim-audit.py` now
fails on any zero-duration clip.

## Sound

**Custom `file=` clips must be played with `player:playSoundLocal()`**, never the world-emitter
`playSound()` path, which does not reliably resolve mod clips. That is why every bow sets
`SwingSound = null` and routes its thwip through `RadArcheryBowFireSound.lua` instead — the engine
would also fire `SwingSound` at the animation's start rather than a chosen frame. Sounds live in
`scripts/sounds/radarchery_sounds.txt`: `BowRelease` → `media/sound/BowReleaseSound.ogg`.

## Audit

`python tools/anim-audit.py` checks every node reference resolves without launching the game; it
also verifies each mod clip's internal name and duration.
