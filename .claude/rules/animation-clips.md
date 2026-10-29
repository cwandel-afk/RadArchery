---
paths:
  - "42/media/anims_X/**"
  - "42/media/AnimSets/**/*.xml"
  - "42/media/sound/**"
  - "42/media/scripts/sounds/**/*.txt"
---

# Clips, variables, redirects and sound

> **Retired audits.** `anim-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**Anim redirects:** bows keep `WeaponReloadType = handgun` on the item script; the reload/unload
handlers force `WeaponReloadType = bownock`, which selects
`AnimSets/player/actions/LoadBow.xml` and `UnloadBow.xml` (the unload plays the reload clip
reversed via `m_AnimReverse`).

**Re-exporting `Bob_RadReload_Bow` at a different length is a multiplayer change, not just an
art one.** Both actions replace vanilla's hardcoded server durations with a duration derived
from `RadArchery.BowNockMs`, and the clip's length feeds `RadArchery.NockClipMs`, which sets the
speed the node plays at; if they drift apart the graph replays the whole nock on a server and
never in single-player. Run `python tools/reload-timing-audit.py` after any re-export — it
re-derives the length from the `.glb` rather than trusting the constant. **The length itself is
derived from the nock curve, not chosen**: see [[reload-speed]]. See `arrow-nocking.md` for the
double-play mechanism.

**Anim state variables:** `RadArcheryRangedType` (set by `RadArcheryBowAnim.lua`, gates every bow
node: locomotion, sneak, strafe, aim and fire, plus the get-up, vault, shove and sit nodes added
2026-10-14),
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

## Transition clips, and the dead-target rule

The Bow Animation Rework (2026-10-14, SP-verified; MP pass owed before 2.0) re-exported the 34
existing clips and added 22. Ten replace vanilla rifle transition clips at 22 sites in the
locomotion nodes; eleven feed the state-folder nodes (`animation-nodes.md`); one is the aimed strafe
forward slot.

| Clip | Replaces | Sites |
|---|---|---|
| `Bob_Rad_IdleToRun_Bow` | `Bob_IdleToRun_Rifle` | `idle_bow.xml` |
| `Bob_Rad_IdleToSprint_Bow` | `Bob_IdleToSprint_Rifle`, unarmed `Bob_IdleToSprint` | `idle_bow.xml`, both sneak-idle nodes, both sneak-walk nodes |
| `Bob_Rad_RunToStop_Bow` | `Bob_RunToStop_Rifle` | `run_bow.xml` |
| `Bob_Rad_SprintToStop_Bow` | `Bob_SprintToStop_Rifle` | `sprint_bow.xml` |
| `Bob_Rad_RunSneakToStop_Bow` | `Bob_RunSneakToStop_Shotgun` | `sprint_bow.xml`, `sneakRunRifle_bow.xml` |
| `Bob_Rad_SneakToSneakRun_Bow` | `Bob_SneakToSneakRun_Sgun` | both sneak-idle nodes |
| `Bob_Rad_WalkSneakToStop_Bow` | `Bob_WalkSneakToStop_Sgun` | `sneakWalkRifle_bow.xml` |
| `Bob_Rad_SprintToAim_Bow` | `Bob_SprintToAimRifle` | `sprint_bow.xml` (to `strafeRifle` and to `aim_rifle`) |
| `Bob_Rad_WalkToWalkAim_Bow` | `Bob_WalkToWalkAimRifle` | walk, run, and the four sneak walk/run nodes |
| `Bob_Rad_WalkAimToWalk_Bow` | `Bob_WalkAimRifleToWalk` | `strafeRifle_bow.xml` (aim release) |

**A swapped clip plays only if the transition's `m_Target` names the `m_Name` of the node the bow
actually lands on** (`AnimNode.findTransitionTo`, `AnimNode.java:216-232`). Otherwise the
transition never fires and the change is a plain crossfade at `m_BlendTime`, silently. Check every
new transition clip against that before calling it wired. Of the 22 sites, four were dead:

- **Both sneak-walk -> sprint sites target `sprintRifle`, a name that exists nowhere** -- vanilla's
  own `walkrifle.xml`, `sneakWalkRifle.xml` and `sneakWalkLowRifle.xml` carry the same dead target,
  and our sprint node is `sprintFirearm`. Left dead on purpose: retargeting would play an
  idle-start clip from a moving start. The clip name is swapped for consistency only.
- **Both sneak-idle -> sprint sites targeted `defaultSprint`**, the unarmed sprint node a bow never
  lands on. Retargeted to `sprintFirearm` so `Bob_Rad_IdleToSprint_Bow` plays.

**Transition fields matter as much as the clip.** Swapping a clip into a transition that lost a
field in an earlier flattening can expose it: `sprint_bow.xml`'s sprint -> aim froze the archer
until vanilla's `m_speedScale 1` was restored (`animation-nodes.md`, "State-folder bow nodes").

**`Bob_RadStrafeWalk_Bow` is the walk pose by design.** It differs from `Bob_RadWalk_Bow` only in
`Translation_Data`; every bone rotation matches. It fills the forward slot (`m_XPos 0 / m_YPos 1`)
of the **aimed** strafe node only; `strafeRifle_NoAim_bow.xml` keeps `Bob_RadWalk_Bow`.
`Bob_Rad_WalkAimToWalk_Bow`'s first frame was re-exported to match it, which fixed the aim-release
snap for sideways and diagonal releases. The forward release (walking straight along the aim) was
fixed on 2026-10-17; that clip was re-exported again to start from the aimed pose (next section).

**Vanilla transition clips left in on purpose:** `Bob_AimToIdle_Rifle` (both shoves, back to idle)
and `Bob_SitGround_toActionIdle` (the sit loop into a timed action), copied with their nodes.
`Bob_Rad_AimToIdle_Bow` is the drop-in if the end of a shove is ever seen to pop.

**Root motion:** the vaults and get-ups end on the same tile as vanilla's, with no pop (SP,
2026-10-14).

## The aim-strafe overlay and the twist cancel

Fixed 2026-10-17, verified in SP and on a dedicated server with a watcher. The bug: releasing aim
while walking straight along the aim snapped the archer about 90 degrees.

**While aiming and moving, a second layer plays on top of the strafe node.** Vanilla's
`actiongroups/player/strafe/to_aim-strafe.xml` enters the `aim-strafe` sub-state whenever `Aim`
is true in `strafe`, and `aim-strafe/aim_bow.xml` is our node there. It declares no
`m_SubStateBoneWeights`, so the engine's defaults apply (`AnimNode.java:167-173`): Spine1 0.5,
Neck 1.0, BackPack/Prop1/Prop2 1.0. Weights include descendants and both clavicles hang off
`Bip01_Neck`, so the overlay owns the neck, head and **both arms**.

**The engine hides an overlay/base disagreement only while `IsoPlayer.allowsTwist()` is true**
(`IsoPlayer.java:4000-4008`). The twist correction (`AnimationPlayer.java:893-937, 973-1006`)
realigns the head absolutely, so it silently cancels a head the overlay turned away from forward.
The frame `Aim` clears it switches off at once, while the overlay is still fading out over its
`m_BlendTime` 0.30 (`LiveAnimNode.java:391-402`). Whatever the correction was cancelling then
shows in one frame. The overlay used to play the side-on stance clip `Bob_RadBow_Aim` over the
plain-walk forward slot: offline that turned the head 83 degrees, against 3 to 9 for vanilla's
rifle overlay over its own strafe clips. The cause was proved by zeroing the overlay's weights (no
snap, arms at the sides). **That arms-down build is rejected as a fix in any form** (user, 2026-10-16).

**Two clips, two jobs.** `Bob_RadBow_Aim` is the standing aim node and the strafe node's centre
slot. `Bob_RadBow_AimStrafe` is the overlay only, with the upper body aiming along the walk. Its
torso must match the base strafe clips, because the overlay's local rotations sit on the base's
torso. Offline measure (frame-0 model, plan `2026-10-14-aim-release-snap-plan.md`): how far the
composite head turns off the base clip's own head. The plan set the bound at 5 degrees forward and
15 elsewhere. The shipped export measures 47 forward and 27 sideways or backward, and was accepted
on how it looks in game. **Treat the number as a guide; the game is the arbiter.**

**A transition clip that starts from the pose being left must fade in at `m_blendInTime` 0.01.**
The release transition (`strafeRifle_bow.xml`, `walkRifle`, `Bob_Rad_WalkAimToWalk_Bow`, re-exported
to start from the aimed pose) had 0.3. A transition clip starts at weight 0 and eases up over
`m_blendInTime` (`LiveAnimNode.java:326-334`), while the destination's main clip gets the full node
weight from the first frame (`AnimLayer.java:385-409`). So 0.3 showed the walk torso first, then
snapped back to the transition's first frame. 0.05 nearly cured it; 0.01 (under one frame) is
clean. **Never 0:** `LiveAnimNode.java:330` divides by the blend time. Keep `m_blendOutTime` 0.3;
that is the hand-off into the walk. **Do not lower `m_blendInTime` on a transition with no clip.**
There it is the only crossfade, and a small value is a hard cut.

**Known and accepted:** sideways and backward releases keep a minimal snap. The `walkRifle`
transition has no direction condition, so every release plays the one forward-aimed clip. Clean
side releases would need a release clip per direction, as a new plan.

**Every transition with a clip must set `m_blendOutTime`.** Without one, the clip fades out over the
**destination node's `m_BlendTime`** (`LiveAnimNode.getTransitionInBlendOutTime` returns
`getBlendInTime`, `LiveAnimNode.java:470-492`). The fade starts at
`duration - blendOutTime * speed` (`LiveAnimNode.java:321-325`). When the destination's
`m_BlendTime` is as long as the clip, the clip fades out from its first frame and never shows.
The bow raise (`Bob_Rad_IdleToAim_Bow`, 0.667 s, into `aim/aim_bow.xml`'s 1.00) was invisible this
way until 2026-10-17. Editing the clip changed nothing in game, which is the tell. The sneak idle ->
sneak run clip played only half-faded (0.50 destination). All 38 clip transitions now set it.

**A transition clip plays on the layer of the node being LEFT, full-body if that is the root
layer** (`AnimLayer.java:716-738`, `AnimationPlayer.java:446-451`: bone weights apply only on a
sub-layer). Root motion comes from that node too. Transitions pair across layers
(`AdvancedAnimator.java:538-565`), so a walk-node transition with `m_Target aim_rifle` does fire
into the aim-strafe overlay. Tested 2026-10-17 with `Bob_Rad_IdleToAim_Bow`: the archer stopped
walking for the clip. A walking draw clip with walk root motion fixed that, but it changed how
strafing and aiming feel, so it was **removed by decision**. Aiming while walking keeps the plain
crossfade (`walk_bow.xml`'s clip transition to `strafeRifle` needs `isMoving == false`, as vanilla's
does).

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
- **Sneak and strafe take no LIMP clips** — vanilla's sneak nodes fill their WalkInjury slots with
  `*_Slow` clips, and no strafe node references a limp clip at all. Strafe therefore needs nothing;
  **sneak is not exempt from the slow clips**, and this rule used to say it was. See *Every corner
  of a blend space is a speed* below.
- Slot 6 of walk (`0.00, 0.00`) is vanilla's `Bob_WalkSlow_Rifle` slot and carries
  `Bob_RadWalkSlow_Bow` (2026-08-26). Run slot 1 (vanilla's `Bob_WalkRifle` slot) holds the bow
  *walk* clip, and is reached whenever a limp drags WalkSpeed toward 0 inside the run node.
- A limp clip needs its `Translation_Data` root translation channel like any other locomotion clip;
  an in-place export limps on the spot. `anim-audit.py` measures it — see *Audit* below.

## Every corner of a blend space is a speed

**PZ does not choose a movement speed and then pick a matching clip. It reads how far the clip's
`Translation_Data` bone slid this frame and moves the character that far** —
`AnimationTrack.appendDeferredValues` (`:290-317`) diffs the bone,
`AnimationPlayer.calculateDeferredMovementAccumInternal` (`:1084-1116`) sums it across the active
blend tracks weighted, `IsoGameCharacter.doDeferredMovement` (`:1592-1686`) hands it to
`moveUnmodded`. So a locomotion node is a grid of clips and **the mix is the speed**.

Vanilla parks a *slower* clip on the low-`WalkSpeed` and injured corners. Until 2026-08-26 this mod
pointed every corner of sprint, both sneak-runs, both sneak-walks and walk slot 6 at one full-speed
clip, so there was nothing to blend down into: a slowed, hurt or encumbered archer moved up to
**+60%** faster than the same character holding a rifle. `WalkSpeed` is not a constant — it sits
near 0.85 while sprinting and falls from there with injury, encumbrance and thermoregulation
(`IsoGameCharacter.calculateWalkSpeed`, `:10509-10596`) — so those corners are reached in ordinary
play, not just at extremes.

The five `*Slow*_Bow` clips exist for exactly those corners. Each node's header comment lists which
slot holds which clip; the vault's `2026-08-24-movement-animation-fixes.md` has the measurements and
the per-clip root-travel targets.

**Two levers that look like they would fix a speed and do not:**

- **The per-slot `<m_SpeedScale>` inside `<m_2DBlends>` is ignored.**
  `AnimLayer.startLiveNodeTracks` (`:911-950`) reads the *node's* `m_SpeedScale` once (`:913`) and
  passes that one value to every blend track it starts.
- **Retiming a fast clip is not a slow clip.** Vanilla's `_Slow` clips are separate animations;
  only 7–23 of 35–45 bones' rotation curves match their fast counterpart, because the leg cycle has
  to plant at the distance the root actually travels. A root-rescaled copy moves at the right speed
  with the feet skating.

**Root travel convention: the vanilla clip's metres × 100.** Every bow clip in the mod sits within
0.3% of that factor. A clip authored in metres would travel 1/100 of its distance — the character
animates perfectly and barely moves.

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
`scripts/sounds/radarchery_sounds.txt`: `BowRelease` → `media/sound/BowRelease.ogg`.

**The rule is about a held weapon, not every emitter.** An `IsoTrap`'s own emitter plays a `file=`
clip and applies its `volume`: the shotgun primer's `RadPrimerBang` does, verified SP and on a
server 2026-10-26 (`shotgun-primer.md`).

`distanceMax` is deliberately short -- a bow is quiet. What attracts zombies is the bow item's
own `SoundRadius`, not these clips, so shortening one does not make the weapon stealthier.
`playSoundLocal` is local player feedback and does not itself draw zombies.

**The cue frame is shared, and moving it moves two things.** `FirearmSingle_Bow.xml` sets
`RadArcheryFiring = true` for the whole clip (Start..End) and `RadArcheryBowShot` false at Start,
true at `TimePc 0.15` — and that 0.15 is **the same frame as the node's `AttackCollisionCheck`**, so
the thwip and the arrow leaving the hand are one event. Retune the shot frame and both move
together; `RadArcheryNockedArrow.lua` hides the display arrow on the same pair. Firing on frame 1
was tried and read as slightly early. Expect about one extra tick of latency on top, since both
handlers poll from `OnPlayerUpdate` rather than being driven by the event.

**Gating on `RadArcheryFiring` is what makes the edge safe.** A stale `RadArcheryBowShot == true`
left over between shots (or on re-equip) can never spuriously replay, and the `= false` at Start is
what re-arms the edge so rapid fire keeps making noise. The played-this-shot flag is keyed **per
player**, not a bare boolean: two local split-screen players can both be mid-shot on the same tick,
and a shared flag would have one player's rising edge suppress the other's (a missed thwip) or one
player's falling edge re-arm the other's already-played shot (a doubled one).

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

## The slingshot clips (2026-10-23)

Three clips, each played only by a gated slingshot copy of a bow node (`animation-nodes.md`,
*Slingshot nodes*): `Bob_RadSlingshot_Aim` (standing and crouched aim, dry-fire hold, the strafe
centre), `Bob_RadSlingshot_AimStrafe` (the aim-strafe overlay) and `Bob_RadSlingshot_Release` (the
loose). Each is 0.6667 s with `Dummy01` and `Translation_Data`, the bow clips' contract; the held
aim keys every channel twice rather than once (*Never export a held pose as a single keyframe*).
Extra `[Action Stash].NNN` entries in the file are harmless; ten shipped clips carry them.

- **A node naming a missing clip is a silent no-op.** `AnimationPlayer.play` finds no clip, logs
  `Anim Clip not found` on the `Animation` WARN channel (off by default) and returns null; the node
  is still selected and live, so the character holds no pose and nothing reaches `console.txt`
  (`AnimationPlayer.java:425-432`). The health check cannot see it either: it matches only the
  `Bob_Rad` prefix. **Never land a node before its clip is on disk.**
- **The root `m_AnimName` must equal the slot that carries the primary track.**
  `startLiveNodeTracks` starts the primary track only for a blend slot whose clip equals the
  node's own `m_AnimName` (`AnimLayer.java:936-947`); a root that matches no slot never starts
  one. `strafeRifle_slingshot.xml` therefore changes its root and slot 1 together.
- **The user's Blender scene exports every clip at once.** New clips arrive with every existing
  `Bob_Rad*.glb` modified; keep the new files and restore the rest unless the change touches them.

## Audit

`python tools/anim-audit.py` checks every node reference resolves without launching the game; it
also verifies each mod clip's internal name, its duration, and that it still contains objects named
exactly `Dummy01` and `Translation_Data` -- naming the `.001` variant it found instead, since that
points straight at the second rig in the scene.

It then owns **root motion**, added 2026-08-26 (four checks, ten negative tests, each confirmed to
fire):

| check | catches |
|---|---|
| clip length | a clip that is not 0.6667s **and** shares a blend space with a clip that is — the odd one out plays at the wrong phase. A clip that is the sole occupant of every blend space it sits in is exempt, and the exemption is *derived*, not an allow-list: it starts failing the moment someone mixes it. |
| duplicate content | two clips holding identical animation data — how `Bob_RadWalkLightLimpL_Bow` shipped as a copy of the run limp. Content, not bytes, so a re-export under the wrong name is still caught. |
| flat corner | a blend corner carrying **more** root travel than the corner vanilla puts there. This is the +60% bug. |
| clip travel | a clip disagreeing with its vanilla reference × 100, where the wiring names that reference unambiguously. Catches a clip authored in metres, which travels 1/100 of its distance. |

It reads vanilla's own node files to get the reference for each corner rather than carrying a table
of numbers, matching **state folder + `m_Name`** — which works only because this mod deliberately
reuses vanilla node names, and because vanilla's weapon variants override their base node's slots
positionally (`movement/walkrifle.xml` respells six `m_AnimName`s and nothing else). Point
`RADARCHERY_VANILLA_ANIMSETS` at the install if it is not on `D:`.

**It does not check direction.** The mod's clips run `Z` positive where vanilla's run `Z` negative,
consistently across all ten measured pairs, and the shipped set walks forwards in game — so a rule
derived from the sign would be a guess dressed as a check. The same discipline that removed the
"a strafe clip must translate" rule above.

Two things it reports as **notes**, not failures: a slow clip that is a root-rescaled copy of its
fast counterpart (right speed, skating feet — cosmetic), and the three strafe slots in
`BORROWED_SLOTS`. Those three are **real speed defects** left from before the movement pass, which
did not cover the strafe nodes; the table entry for each says what it would take to fix.
