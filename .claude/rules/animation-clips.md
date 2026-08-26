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

## The exporter's scene must hold exactly one rig

Two object names in every clip file are **exact-match** engine lookups, and both are silent when
they break. Diagnosed 2026-08-25, after the first prone crawl export rendered the archer enormous
and immobile.

| object | looked up at | losing it |
|---|---|---|
| `Dummy01` | `ImportedSkeleton.java:57` | character renders **enormous** |
| `Translation_Data` | `ImportedSkeleton.java:77` | character animates **in place, never travels** |

### `Translation_Data` IS what moves the character

Not a marker, not a reference track -- **the mover**, for every clip this mod ships. The chain:

| step | site |
|---|---|
| every node defaults its deferred bone to `Translation_Data`, axis `Y`, movement on | `AnimNode.java:58`, `:60`, `:64` |
| the layer copies both into the track's start parameters | `AnimLayer.java:984-985` |
| the player resolves the bone and binds it to the track | `AnimationPlayer.java:453-461` |
| the track maps the bone position to the ground plane | `AnimationTrack.getDeferredMovement` |
| the player accumulates it and the character is displaced | `calculateDeferredMovement()` -> `IsoGameCharacter.java:1592` |

Under the default `BoneAxis.Y` the mapping is **`(x, -z)`**:

```java
if (this.deferredBoneAxis == BoneAxis.Y) { deferredPos.set(bonePos.x, -bonePos.z); }
```

So **+Z is forward travel, X is strafe, and Y is genuinely unused.** That is exactly what the
shipped set does -- `Bob_RadWalk_Bow` ramps Z 0 -> 94.75, `Bob_RadStrafe_Left_Bow` ramps X 0 ->
41.75, and every one of them holds Y at 0.000. Animating Y does nothing at all.

`AnimationClip.getTranslationLength` computes `sqrt(dx^2 + dz^2)` from the **first and last
keyframes only**, so the ramp's endpoints set the distance and the keys between them set the speed
curve. Keep it linear unless you want the character to accelerate.

**Distance travelled per cycle is therefore a property of the clip, and tuning it is a re-export.**

**TRAP -- do not disprove this by grepping.** Scanning the shipped jar for the string `Translation_Data`
finds nine classes and not one of them displaces a player: the consumer reaches the bone through
`params.deferredBoneName`, so `AnimationPlayer` and `AnimationTrack` never spell it. On 2026-08-25
that absence was read as evidence and this rule was briefly rewritten to say the bone does not
affect movement. It was wrong, it was corrected the same day from the call chain above, and the
in-game behaviour -- an exact correlation between the ramp and the distance crawled -- was right all
along. **Absence of the literal is not absence of the consumer.**

Both names break from the *same* cause -- a second rig in the scene -- and the audit checks both.

The way to break them is to **import a reference animation into a Blender scene that already holds
the rig** -- exactly what happened here, importing Lethal Stealth's crawl to match its timing.
Blender uniquifies **object** names with a `.001` suffix, so the scene ends up with
`Dummy01.001`, `Translation_Data.001` and `Bip01.001`.

What makes this so hard to see is what *survives*: **bone names live inside the armature datablock,
not the object namespace**, so every bone keeps its name and 114 of the crawl's 115 channels still
resolved. The pose data was completely intact. Only the three top-level objects were renamed.

The engine's reaction is not a warning but a **different code path**. `FindNode("Dummy01")` returns
null, so `readSkeleton` falls to `FindNode("VehicleSkeleton")` -- also null, but that branch has
already set `bVehicle = true` -- and then to `rootBoneNode = rootnode`, the scene root.
`CollectBoneNodes` now walks the entire scene, so the mesh object, the `HLPR-*` helpers and the
armature object are all collected as bones, and the anim file starts supplying bind-pose and
skin-offset matrices that an animation-only import is never meant to supply. Separately,
`FindNode("Translation_Data")` returns null, so the clip's displacement channel is orphaned onto a
name the deferred-bone lookup cannot find. `AnimationPlayer.java:455` logs
`Deferred bone not found: "Translation_Data"` on the `DebugType.Animation` channel -- the one
console line either half of this failure produces, and only if that channel is on.

**One rename, two unrelated-looking symptoms.**

A near-miss worth recording: `Translation_Data` is *also* matched with
`startsWithIgnoreCase(f.boneName, "Translation_Data")` at `ImportedSkeleton.java:321`, which the
`.001` name **does** satisfy. Only the two exact lookups fail. Do not reason about this bone from
that line.

**A clip carrying `Translation_Data` is not the same as a clip that travels.** Every locomotion clip
in this mod animates the object and every held pose does not -- but `strafeRifle_bow.xml` and
`strafeRifle_NoAim_bow.xml` correctly name a *stationary* pose as their top-level clip, because it
is the blend space's centre slot. An audit rule of the form "a strafe clip must translate" was
written, measured against the shipped set, found false for those two nodes, and removed rather than
carried with an exception list.

## Audit

`python tools/anim-audit.py` checks every node reference resolves without launching the game; it
also verifies each mod clip's internal name, its duration, and that it still contains objects named
exactly `Dummy01` and `Translation_Data` -- naming the `.001` variant it found instead, since that
points straight at the second rig in the scene.
