---
paths:
  - "42/media/anims_X/**"
  - "42/media/AnimSets/**/*.xml"
  - "42/media/sound/**"
  - "42/media/scripts/sounds/**/*.txt"
---

# Clips, variables, redirects and sound

> **Retired audits.** `anim-audit.py` was removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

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
`scripts/sounds/radarchery_sounds.txt`: `BowRelease` → `media/sound/BowReleaseSound.ogg`.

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
