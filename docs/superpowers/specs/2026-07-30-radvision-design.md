# RadVision — Design

**Date:** 2026-07-30
**Mod id:** `RadVision`
**Status:** approved

## Problem

Project Zomboid's isometric renderer draws building geometry over anything further "up-screen"
from it. A zombie your character has clear line of sight to — same street, nothing between you
and it in world space — can be completely hidden behind a house that happens to sit between the
*camera* and that zombie. The engine's own visibility model says you see the zombie; the picture
on screen says you don't.

RadVision closes that gap: every zombie the engine already considers visible to the player gets a
colored outline that draws on top of world geometry.

## Scope

**In:** outline visible zombies, in a configurable color, with a master on/off toggle and a mode
choosing whether outlines show always or only while the character is aiming/strafing.

**Out:** revealing zombies the base game hides (outside the vision cone, in darkness, beyond view
distance); outlining players, animals, or corpses; any change to AI, detection, or combat.

RadVision adds **zero** information the game was not already giving you. It only makes information
the game already decided to show you actually visible.

## Engine mechanism

All findings below are from the decompiled source at
`~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid/zombie`.

### The outline pipeline draws through walls

`IsoObject` carries a per-player outline flag and color:

```java
// IsoObject.java:5709
public final boolean isOutlineHighlight(int playerIndex) {
    return !DebugOptions.instance.terrain.renderTiles.renderContainerHighlight.getValue()
        ? false : (this.isOutlineHighlight & 1 << playerIndex) != 0;
}
```

`renderContainerHighlight` defaults to `true` (`debug/options/Terrain.java:30`) and is a
debug-only option, so it is always on in normal play.

During character rendering, `ModelSlotRenderData` picks the flag up:

```java
// ModelSlotRenderData.java:173
this.characterOutline = this.character.isOutlineHighlight(playerIndex);
// :309-310
this.outlineColor.setABGR(this.character.getOutlineHighlightCol(playerIndex));
this.outlineBehindPlayer = this.character.isProne() || this.x + this.y < this.camCharacterX + this.camCharacterY;
```

and renders the model with a flat-color shader into `ModelOutlines.fboA`
(`performRenderCharacterOutline`). The decisive detail is how `fboA` is built:

```java
// ModelOutlines.checkFBOs()
Texture texA = new Texture(Core.width, Core.height, 16);
this.fboA = new TextureFBO(texA, false);   // bUseStencil = false, depthTex = null
```

With `depthTex == null`, `TextureFBO.initInternal` attaches a **private depth renderbuffer**
(`GL_DEPTH_COMPONENT16`), and `startDrawing(clear = true, …)` clears it with
`GL11.glClear(16640)` (`GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT`). World geometry is never
rendered into that depth buffer, so the silhouette captured there is complete regardless of what
is drawn in front of the zombie in the main scene.

`ModelOutlines.endFrame` then thickens the silhouette (two separable shader passes into `fboB`
and `fboC`) and blits it full-screen with `glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)`
and no depth test. That composite happens immediately after the world is drawn:

```java
// IngameState.renderFrameInternal()
ModelOutlines.instance.startFrameMain(nPlayer);
IsoWorld.instance.render();
ModelOutlines.instance.endFrameMain(nPlayer);
```

**Therefore an outlined zombie's outline is drawn over any building that occludes it.** This is
the entire basis of the mod.

The engine also handles the "outline behind the player's own body" case itself, via
`outlineBehindPlayer` and the `bPlayerToMask` path in `ModelOutlines.endFrame`. RadVision does
not need to do anything about it.

### Vanilla already drives this exact path on zombies

`CombatManager.highlightMeleeTargets` (the vanilla **Melee Outline** display option) sets the
same two fields on `IsoZombie` every tick:

```java
// CombatManager.java:3160-3161
isoGameCharacter.setOutlineHighlight(isoPlayer.getIndex(), true);
isoGameCharacter.setOutlineHighlightCol(r, g, b, a);
```

So this is a shipped, tested code path for this object type — not an exploit of an unused field.

### The flag self-clears every frame

```java
// IsoMovingObject.renderlast()
if (this.isOutlineHighlight(playerIndex)) { … this.setOutlineHighlight(playerIndex, false); }
```

The flag must be re-applied every tick. There is no "leak" risk: if RadVision stops setting it,
outlines vanish within one frame. Disabling the mod needs no cleanup pass.

### The engine's visibility verdict is free to read

`IsoGameCharacter.updateSeenVisibility` runs `TestIfSeen` per player and zeroes the alpha of any
character the player cannot see:

```java
// IsoGameCharacter.java:9909
this.isVisibleToPlayer[playerIndex] = this.TestIfSeen(playerIndex, player);
if (!this.isVisibleToPlayer[playerIndex] && !(this instanceof IsoPlayer) && !player.isSeeEveryone()) {
    this.setTargetAlpha(playerIndex, 0.0F);
}
```

`TestIfSeen` folds in view distance, `square.isCanSee(playerIndex)` (the vision-cone/LOS flag),
`canSeeHeadSquare`, detection range, and square light level. Its conclusion is observable from
Lua as `zombie:isTargetAlphaZero(playerIndex)`.

Using that as the gate means RadVision's notion of "visible" is *definitionally* the game's own,
for one cheap call and with no chance of drifting from engine behavior.

It is also a hard ceiling: `IsoGameCharacter.render()` early-outs on `isAlphaAndTargetZero()`, so
a zombie the engine does not draw cannot be outlined no matter what flags we set. That matches
the scope decision above.

### Lua surface (all verified present in Umbrella-42.17.0)

| Call | Source |
|---|---|
| `zombie:isTargetAlphaZero(playerIndex)` | `IsoObject.lua:860` |
| `zombie:isOutlineHighlight(playerIndex)` | `IsoObject.lua:798` |
| `zombie:setOutlineHighlight(playerIndex, bool)` | `IsoObject.lua:1243` |
| `zombie:setOutlineHighlightCol(playerIndex, r,g,b,a)` | `IsoObject.lua:1263` |
| `cell:getZombieList()` → `ArrayList<IsoZombie>` | `IsoCell.lua:487` |
| `player:getPlayerNum()` | `IsoPlayer.lua:358` |
| `player:isStrafing()` | `IsoGameCharacter.lua:2613` |
| `player:isAiming()` | `IsoPlayer.lua:471` |
| `PZAPI.ModOptions` incl. `addColorPicker` / `addComboBox` | `media/lua/client/PZAPI/ModOptions.lua:158` / `:121` |

## Architecture

Three client-side Lua units, each with one job, mirroring the RadBags layout in this workspace.

```
RadVision/
  mod.info
  42/
    mod.info
    media/lua/
      client/RadVision/
        RadVisionSettings.lua        -- defaults, validation, persistence  (pure Lua, tested)
        RadVisionOutline.lua         -- the per-tick outline pass          (decision fn tested)
        zz_RadVisionModOptions.lua   -- PZAPI.ModOptions wiring
      shared/Translate/EN/
        IG_UI.json
  tests/
    run.lua
    settings_spec.lua
    outline_spec.lua
```

Client-only by design: this is a display change with no world state and no network traffic.

### RadVisionSettings

Owns the settings and nothing else.

```lua
RadVisionSettings.defaults = {
    enabled = true,
    mode = "always",                                           -- or "aiming"
    outlineColor = { r = 1.0, g = 0.85, b = 0.15, a = 1.0 },   -- amber
}
```

Amber is the default because it separates cleanly from vanilla's red melee-target outline and
reads against Zomboid's greens, greys and browns.

Interface: `load()`, `get()`, `save()`, plus the pure `merge(loaded)` / `serialize(t)` /
`deserialize(s)` helpers. `merge` fills missing keys from defaults and rejects wrong-typed ones,
so a corrupt or hand-edited settings file degrades to defaults rather than erroring. `mode` also
carries a value validator (`RadVisionSettings.validators`), because an unrecognized *string* is
type-correct but would otherwise reach the pass and silently suppress every outline. Persistence
uses `getFileReader`/`getFileWriter` on `RadVision_settings.txt`, exactly as RadBags does — the
mod needs correct values at game start, before the options screen has ever been opened.

Depends on: nothing.

### RadVisionOutline

The per-tick pass. The per-zombie decision is factored into a pure predicate so it can be tested
offline against fake zombies:

```lua
function RadVisionOutline.shouldOutline(zombie, playerIndex)
    if zombie == nil then return false end
    if zombie:isTargetAlphaZero(playerIndex) then return false end   -- engine says: not visible
    if zombie:isOutlineHighlight(playerIndex) then return false end  -- vanilla melee outline owns it
    return true
end
```

The second check is the melee-outline conflict rule. `GameWindow.update` calls
`CombatManager.getInstance().update(doUpdate)` *before* `states.update()`, which is what
eventually fires `OnPlayerUpdate` (`IsoPlayer.java:2287`) — so by the time RadVision runs,
vanilla has already flagged the attack target this tick, and skipping it leaves that target its
distinct vanilla color.

The mode gate is a second pure predicate, evaluated once per tick rather than per zombie:

```lua
function RadVisionOutline.shouldRunPass(player, mode)
    if player == nil then return false end
    if mode ~= "aiming" then return true end
    local aiming = RadVisionOutline.isAimingOrStrafing(player)   -- nil == cannot tell
    if aiming == nil then return true end                        -- fail open, warn once
    return aiming
end
```

`isAimingOrStrafing` prefers `IsoGameCharacter.isStrafing()`, which the engine defines as
`pathfinder-is-strafing OR isAiming()` (`IsoGameCharacter.java:1385`) — the widest correct reading
of "aiming or strafing", covering both the held-aim stance and the short strafe steps taken while
aimed. `IsoPlayer.isAiming()` is the fallback. When neither method exists the gate fails **open**,
behaving as `always` and logging once: outlining constantly is a behavior the player can reason
about, whereas outlining nothing is indistinguishable from a broken mod.

This is a gate on *when the pass runs*, not on the visibility rule — the set of zombies eligible
for an outline is identical in both modes. Because the engine clears the flags every frame, there
is nothing to undo when the player lowers their weapon; outlines vanish on the next frame.

The pass itself, on `Events.OnPlayerUpdate`:

1. bail if disabled, or player is nil/dead, or `shouldRunPass` is false, or `getCell()` is nil
2. read `playerIndex = player:getPlayerNum()` and the color once
3. walk `getCell():getZombieList()` (0-indexed, `:size()` / `:get(i)`)
4. for each zombie passing `shouldOutline`, set the flag and the color

Depends on: `RadVisionSettings`.

### zz_RadVisionModOptions

Builds the native Mod Options page (`addTickBox` for enable, `addComboBox` for mode,
`addColorPicker` for color), and on Apply mirrors values into `RadVisionSettings` and saves. The
`zz_` prefix forces it to load after `RadVisionSettings.lua` under the client's alphabetical load
order, so it can seed the widgets from current values. `PZAPI.ModOptions`, `addColorPicker` and
`addComboBox` are each feature-detected, so an older build without them skips that widget cleanly
instead of erroring at load.

PZAPI combo boxes report a 1-based **index**, not a value (`ModOptions.lua:137`), so a single
`MODE_BY_INDEX` table is the contract between the order items are added and the order they are
read back. An index outside that table leaves the current mode alone rather than guessing.

Depends on: `RadVisionSettings`.

## Data flow

```
Mod Options Apply ──> RadVisionSettings (in-memory + RadVision_settings.txt)
                            │
                            │ read once per tick
                            v
OnPlayerUpdate ──> RadVisionOutline.run(player)
                            │
                            │ per zombie: shouldOutline() ? setOutlineHighlight + Col
                            v
                     IsoZombie flags
                            │
                            v
        ModelSlotRenderData ──> ModelOutlines fboA/B/C ──> full-screen composite
                            │
                            v
                  IsoMovingObject.renderlast() clears flag ──> repeat next tick
```

## Error handling

- **Capability guard.** On `OnGameStart`, verify the `getCell` global exists; if not, log once
  and never register the tick handler. The four `IsoObject` methods are probed lazily against the
  first real zombie the pass encounters (once per session), because that reports *which* method
  is missing rather than surfacing a bare Lua error at tick rate. A missing method deactivates
  the mod immediately.
- **Consecutive-error circuit breaker.** The whole per-tick pass runs inside one `pcall` — one
  per tick, not one per zombie. On error, log and increment a counter; a clean tick resets it to
  zero, so scattered transient errors do not accumulate. After 5 *consecutive* failures the mod
  deactivates itself for the session. A display mod must never spam `console.txt` at 60 Hz or
  take the game down with it.
- **Corrupt settings file** degrades to defaults via `merge` (see above).
- **No cleanup path needed** — `renderlast()` clears every flag each frame, so deactivating mid-
  session removes all outlines within one frame on its own.

## Performance

Per tick per local player: `N_loaded` × 1 Java call (the `isTargetAlphaZero` early-out) +
`N_visible` × 3. `getZombieList()` holds only zombies in loaded chunks — typically a few hundred,
and `N_visible` is usually well under fifty. This is the same order of work as vanilla's own
`highlightMeleeTargets`.

One consequence worth stating: `ModelOutlines.beginRenderOutline` batches by color, and a color
change forces an extra full outline pass. RadVision uses a single color for every zombie, so it
costs one batch — two only while a vanilla melee target is also outlined.

If profiling ever shows this is too hot, the documented fallback is to rescan the zombie list
every N ticks into a cached candidate array and re-apply flags from that cache on intervening
ticks. Not built up front.

## Testing

**Offline** (`luajit RadVision/tests/run.lua`, harness copied from RadBags):

- `settings_spec.lua` — serialize/deserialize round-trip; `merge` fills missing keys, rejects
  wrong types, drops unknown keys, and returns full defaults for nil/garbage input; nested
  `outlineColor` survives a round-trip; `mode` defaults to `always` and falls back to it for an
  unrecognized string as well as a wrong-typed value.
- `outline_spec.lua` — `shouldOutline` against fake zombie tables: outlines a visible zombie;
  skips an alpha-zero zombie; skips one vanilla already flagged; handles nil; and honors
  `playerIndex` (a zombie visible to player 0 but not player 1 outlines only for 0).
  `shouldRunPass` / `isAimingOrStrafing`: `always` ignores the stance, `aiming` follows it,
  `isStrafing` is preferred over `isAiming`, and a player exposing neither fails open.

**In-game** (the part only the user can do):

1. Enable RadVision, load a save, find a street with a house between the camera and open ground.
2. Confirm zombies that were previously swallowed by the building now show an amber outline.
3. Walk so a zombie moves behind the building relative to the camera — the outline should persist
   and track it.
4. Turn to put a zombie outside the vision cone — the outline must **disappear**, confirming
   RadVision is not revealing anything vanilla hides.
5. With vanilla Melee Outline enabled, ready a melee weapon at a zombie — that target keeps the
   vanilla color while everything else stays amber.
6. Change the color in Mod Options → Apply → confirm live update; restart and confirm it stuck.
7. Set **Outline when** to *Only while aiming or strafing* → outlines gone; hold the aim key →
   they appear on the same visible zombies as before; release → gone within a frame. Restart and
   confirm the mode stuck.
8. Untick enable → outlines gone within a frame.
9. `console.txt` clean of RadVision errors throughout.

Note for step 2: a zombie in `FakeDeadZombieState` (playing dead) renders as an atlas sprite
rather than a model, so it takes no outline. That is a known and accepted limitation.

## Decisions log

| Decision | Choice | Why |
|---|---|---|
| Trigger | Every visible zombie; always, or aim-only by config | Simplest and fully reliable; no occlusion heuristic to get wrong. Aim-only added 2026-07-30 at user request as a mode, not a second code path |
| Aim detection | `isStrafing()`, falling back to `isAiming()` | `isStrafing()` is `pathfinder-strafing OR isAiming()`, so it matches "aiming or strafing" exactly |
| Aim detection unavailable | Fail open (behave as always), warn once | A mod that outlines nothing looks broken; one that outlines too much is at least legible |
| Visibility source | `isTargetAlphaZero(playerIndex)` | Is the engine's own `TestIfSeen` verdict; cannot drift from vanilla |
| Reveal hidden zombies? | No | Keeps the mod a pure rendering fix, not a gameplay change |
| Melee-target conflict | Vanilla wins | Preserves the combat cue; ordering is guaranteed by `GameWindow.update` |
| Config surface | Color + enable toggle + mode | What was asked for; still no distance cap or separate opacity |
| Rendering approach | Engine outline flag | Reuses a shipped path; alternatives (UI markers, wall transparency) are more work for a worse or riskier result |
| Scope | Zombies only | Matches the stated problem |

## Rollback

Delete the `RadVision/` directory, or disable the mod in the Mods menu. There is no world state,
no save data, no script items, and no network traffic — outlines clear themselves within one
frame of the tick handler no longer running.
