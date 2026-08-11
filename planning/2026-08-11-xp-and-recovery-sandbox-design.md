# Design — Archery XP on connect, configurable arrow recovery, and hotbar icon size

Date: 2026-08-11
Status: approved, not yet implemented

Driven by post-release feedback on the Steam Workshop listing (`3775407541`) and the
accompanying Reddit thread, both for RadArchery v1.0.

Three changes, independent of each other and shippable together:

1. **Archery XP is awarded every time an arrow connects with a zombie**, rather than every
   time an arrow damages a character. This also fixes a bug that has meant no shipped player
   has ever received Archery XP at all.
2. **Three new sandbox options let players set the recovery chance of each arrow type**, with
   the current values as the defaults.
3. **Bow icons are resized to 32×32** so a bow slung on the back renders in the right hotbar
   slot at the right size on the vanilla hotbar.

---

## 1. Archery XP on connect

### 1.1 The reported problem

Players report, consistently and in volume, "I hit the zombie and nothing happened" — meaning
the Archery skill does not move. Two distinct things are wrong.

**The award almost certainly never fires.** `RadArcheryXP.lua`'s `installDamageHook()` guards
its `OnWeaponHitCharacter` listener with:

```lua
if not IsoPlayer.isLocalPlayer(wielder) then return end
```

`IsoPlayer` declares **two static `isLocalPlayer` overloads at the same arity** —
`isLocalPlayer(IsoGameCharacter)` at `IsoPlayer.java:6552` and `isLocalPlayer(Object)` at
`:6556`. That is the same shape that already cost this project a full debugging session:
`ItemContainer.AddItem` is overloaded on `InventoryItem` and `String` at the same arity, and
from Kahlua the wrong form "silently added **nothing** … no exception, no error, nothing in
`console.txt` at all" (see `CLAUDE.md`, arrow-lodging notes). If dispatch here throws or
misresolves, `awardArchery` is never reached and Archery stays at zero with no trace.

Two pieces of circumstantial evidence support this over the alternatives:

- **The working handler and the broken handler differ on exactly this line.**
  `RadArcheryBow.lua`'s `onHitZombie` — arrow recovery, confirmed working in game on
  2026-08-09 — guards with `if attacker ~= getPlayer() then return end` and does not call the
  ambiguous static. It fires. The XP hook does not.
- **The complaint is universal, not graded.** Commit `9b4c45b` ("award Archery XP on every
  damaging bow hit") landed *before* `526f43e` ("prepare v1.0 for Workshop release"), so every
  shipped player has only ever run the `OnWeaponHitCharacter` path. A rate that is merely too
  slow produces mixed reports; a handler that never runs produces the "across the board"
  report we got.

**Separately, the semantics are wrong for what players want.** Even working,
`OnWeaponHitCharacter` fires from inside `IsoGameCharacter.Hit` at `:6784`, which is past the
point where damage has been resolved and immediately before the `avoidDamage` check and the
`WeaponHitCharacter` Lua hook, either of which can still zero the hit. Players want
*arrow connects = XP awarded*.

### 1.2 The chosen event

`OnHitZombie`, triggered at `IsoZombie.java:1363`:

```java
LuaEventManager.triggerEvent("OnHitZombie", this, wielder, bodyPart, weapon);
this.lastHitPart = bodyPart;
wielder.setLastHitCharacter(this);
float damage = super.Hit(weapon, wielder, damageSplit, bIgnoreDamage, modDelta, bRemote);
```

It sits at the very top of `IsoZombie.Hit`, before `super.Hit` and therefore before all damage
resolution, `avoidDamage`, `noDamage`, and the `WeaponHitCharacter` hook. Nothing gates it
except the tutorial-immortal early return. It is the literal "an arrow connected with this
zombie" signal.

It is also the event `RadArcheryBow.lua` already uses for arrow recovery, so we have direct
in-game evidence that it fires for bow-on-zombie in this mod.

**Scope is zombies only** — a decided product call, not an oversight. Bow hits on animals and
NPCs will no longer train Archery. `OnHitZombie` does not fire for them, and adding
`OnWeaponHitCharacter` back for the non-zombie case would reintroduce a second award path that
has to be de-duplicated against the first. If animal hunting should train Archery, that is a
separate change with its own spec.

### 1.3 Changes to `42/media/lua/server/RadArcheryXP.lua`

This is the only file that changes for this feature.

**Unchanged:** `install()`, the `OnWeaponHitXp` wrapper. It still removes vanilla's
`xpUpdate.onWeaponHitXp` listener, still delegates every non-bow weapon to it untouched, and
still awards nothing itself — it exists to suppress vanilla's Aiming award for bows and to keep
`updateFavouriteWeapon` on vanilla's own rolled-hit basis, the same basis guns are counted on.
The remove-by-stored-reference discipline (`RadArchery._xpWrapper`) stays exactly as it is.

**Rebuilt:** `installDamageHook()` becomes `installHitHook()`.

| | before | after |
|---|---|---|
| event | `OnWeaponHitCharacter` | `OnHitZombie` |
| callback args | `(wielder, victim, weapon, damage)` | `(zombie, wielder, bodyPart, weapon)` |
| local-player guard | `IsoPlayer.isLocalPlayer(wielder)` | `wielder.isLocalPlayer and wielder:isLocalPlayer()` |
| stored reference | `RadArchery._xpDamageHook` | `RadArchery._xpHitHook` |
| install logging | none, on any path | one line on success, one on the `Perks.Archery == nil` bail |

Detail on each:

- **The argument order inverts, and the zombie comes first.** Transcribing the old signature
  onto the new event fails silently — `isBow(bodyPart)` simply returns false and the award
  never fires, with nothing in the log. This is the same class of mistake that produced the
  bug being fixed, so it gets an explicit comment at the callback.
- **`isLocalPlayer()` as an instance method is unambiguous**: arity 0, one declaration
  (`IsoPlayer.java:6538`), and it is **not** declared on `IsoGameCharacter` — only `IsoPlayer`
  and `IsoAnimal` have one. So `wielder.isLocalPlayer` is nil for a zombie or NPC wielder and
  the guard falls out on the nil check before the call. This is preferred over
  `wielder == getPlayer()` because it still holds up in multiplayer, where `getPlayer()` is nil
  server-side.
- **`isBow(weapon)` and the `isDoShove` guard are kept.** A shove with a bow in hand still
  routes through `Hit()` with the bow as the weapon (`CombatManager.java:1179-1181`), so it
  still reaches `OnHitZombie`, and a shove is not archery.
- **The install also removes any stale `RadArchery._xpDamageHook` from
  `OnWeaponHitCharacter`.** This is dev-loop insurance only: without it, a `/reloadlua` in a
  session that had already loaded the old file leaves both listeners registered and doubles
  every award. `Events.*.Remove` on an unregistered listener is a no-op, so this is safe
  unconditionally.
- **`installHitHook` logs on both paths** — one line confirming the listener registered, and a
  distinct line on the `Perks.Archery == nil` bail. Today it prints nothing on either, which is
  a substantial part of why a dead award survived a whole release: there was no way to tell
  "installed and awarding" from "never installed" without a debugger. Note that `lua/server/`
  files execute on world load, not at the main menu, so these lines appear deep in
  `console.txt` among the `WorldGen` warnings, not near the mod-load lines.

**The award rate does not change.** `awardArchery` stays at `1 × 2.7 × 0.5 × 4` = **1.35 XP
per hit**, and every factor keeps its existing justification:

- `2.7` mirrors vanilla's sub-level-5 ranged bonus.
- `×4` cancels the 0.25 penalty `AddXP` applies to any perk absent from the descriptor's
  XPBoostMap (`IsoGameCharacter.java:18169-18171`), which no profession or trait can ever
  populate for a mod perk. It stays gated on `getPerkBoost(...) == 0` so it never stacks on a
  real boost.
- `×0.5` compensates for firing on more events than vanilla's. That compensation still holds
  under the new event: on default sandbox (`FirearmUseDamageChance = 2`,
  `SandboxOptions.java:247`) every acquired zombie shot reaches `IsoZombie.Hit` — the failed
  hit-chance roll skips the `continue` at `CombatManager.java:728-734` and only sets
  `ignoreHitCountDamage` — while vanilla's `OnWeaponHitXp` at `:1110` is gated on
  `!ignoreHitCountDamage` and fires only on a passing roll. For the 50-HitChance compound bows
  that is roughly 2×, which is what the 0.5 is sized for.

**Known and accepted:** the 26-HitChance Crude Carved Bow reaches `Hit` on roughly 3.8× as many
events as vanilla's award would, so it trains about 1.9× vanilla parity per arrow fired. It is
the weakest bow in the mod and `MultiplierConfig.Archery` is the intended tuning knob, so this
is left alone rather than given a per-bow correction factor.

---

## 2. Per-arrow recovery sandbox options

### 2.1 Goal

Players can set the recovery chance of each of the three arrows independently. Today's values
become the defaults, so a player who touches nothing sees no change.

| arrow | registry key | sandbox option | default |
|---|---|---|---|
| Carved Arrow | `carved` | `RadArchery.CarvedArrowRecovery` | 15 |
| Tipped Carved Arrow | `tipped` | `RadArchery.TippedCarvedArrowRecovery` | 35 |
| Carbon Hunting Arrow | `hunting` | `RadArchery.HuntingArrowRecovery` | 90 |

**Scope is the on-hit roll only.** An arrow that misses, or that is fired at a zombie the
engine never acquired as a target, is still consumed with no roll and no ground drop — that is
today's behaviour and it is unchanged here. Recovery for missed arrows is a plausible follow-up
but is deliberately out of scope for this change.

### 2.2 Engine mechanics, verified

- **Option id → Lua path.** `SandboxOptions.parseName` splits a dotted id into
  `tableName` + `shortName`, and `toTable` writes `vars[tableName][shortName]`
  (`SandboxOptions.java`, `IntegerSandboxOption.toTable`). So
  `option RadArchery.CarvedArrowRecovery` is read from Lua as
  `SandboxVars.RadArchery.CarvedArrowRecovery`.
- **`page` creates a new settings page.** `ServerSettingsScreen.lua:5135-5145` adds any custom
  option with a non-nil page name to the matching page, creating the page if it does not exist.
  A page named `RadArchery` therefore appears as its own tab.
- **The single-player new-game screen shows it too.** `SandboxOptions.lua:530` builds its pages
  from `ServerSettingsScreen.getSandboxSettingsTable()`, the same table. No separate wiring is
  needed for SP.
- **`type = integer` renders a numeric entry box** (`onlyNumbers = true`), which is right for a
  0–100 percentage.
- **All three of `min`, `max` and `default` are mandatory.**
  `CustomIntegerSandboxOption.parse` returns `null` unless all three are present, and the
  option is then dropped with only a debug warning. In-game this looks exactly like "the slider
  does nothing."
- **Out-of-range values cannot enter through the engine.** `IntegerConfigOption.setValue` logs
  an error and leaves the previous value in place rather than clamping or storing, and
  `initSandboxVars` normalises the table at load. The clamp added in §2.3 is therefore
  defensive against a hand-edited `_SandboxVars.lua` or another mod writing the table, not
  against the settings UI.

### 2.3 File changes

**`42/media/sandbox-options.txt`** — three blocks appended, in the shape:

```
option RadArchery.CarvedArrowRecovery
{
    type    = integer,
    min     = 0,
    max     = 100,
    default = 15,
    page    = RadArchery,
}
```

The existing `MultiplierConfig.Archery` option **stays on the `Character` page**, beside the
vanilla XP multipliers where it belongs. RadArchery deliberately ends up with options on two
different pages; that is correct and should not be "tidied" into one.

**`42/media/lua/shared/Translate/EN/Sandbox.json`** — seven new keys:

- `Sandbox_RadArchery` — the page tab label. `ServerSettingsScreen.lua:5148` resolves it with
  `getText("Sandbox_" .. page.name)`, so without this key the tab renders the raw key string.
- `Sandbox_CarvedArrowRecovery`, `Sandbox_TippedCarvedArrowRecovery`,
  `Sandbox_HuntingArrowRecovery` — the row labels, resolved from the option's **shortName**
  (`IntegerSandboxOption.getTranslatedName`).
- The matching `_tooltip` keys. These must **not** restate the range or the default:
  `getTooltip()` already appends `Sandbox_MinMaxDefault` with min, max and default filled in.

**`42/media/lua/shared/RadArcheryRegistry.lua`** — each `BowArrows` entry gains a `sandboxKey`
field holding its option shortName, and the file gains one accessor:

```lua
function RadArchery.getRecoverChance(entry)
```

Behaviour: read `SandboxVars.RadArchery[entry.sandboxKey]`; if it is a number, clamp it to
0–100 and return it; otherwise return `entry.recoverChance`.

That fallback is the point of the accessor. If the option is ever dropped by the parser, or
`SandboxVars.RadArchery` is not populated, recovery degrades to **today's behaviour** rather
than to 0%. `recoverChance` stays in the registry as the code-side default and as the value the
audit checks the sandbox default against.

Putting the lookup in one accessor rather than inline at the roll site means one nil-guard to
maintain and one symbol for the audit to key on.

**`42/media/lua/client/RadArcheryBow.lua`** — in `onHitZombie`, the roll reads
`RadArchery.getRecoverChance(arrow)` instead of `arrow.recoverChance`. The `DEBUG` branch
reports the effective chance and whether it came from sandbox or from the registry, so a
"recovery feels wrong" report can be answered without guessing which source was in play.

Boundary behaviour is already correct and needs no special-casing: `ZombRand(100)` yields
0–99, so `roll >= 0` is always true (never recovers) and `roll >= 100` is always false (always
recovers). 0 and 100 mean exactly what a player expects.

**`tools/archery-skill-audit.py`** — a new `check_recovery_options(defects)`, reusing the
existing `block_body` / `block_values` / `lua_table_rows` helpers. For every entry in
`RadArchery.BowArrows` it asserts:

1. an `option RadArchery.<sandboxKey>` block exists in `sandbox-options.txt`;
2. it declares `type = integer` and **all three** of `min`, `max`, `default`;
3. its `default` equals that entry's `recoverChance` in the registry;
4. it declares `page = RadArchery`;
5. `Sandbox.json` contains `Sandbox_<sandboxKey>` and its `_tooltip`;

and once, globally, that `Sandbox.json` contains `Sandbox_RadArchery`.

Every one of those failures is invisible at runtime, which is this repo's standing reason for
an offline audit.

### 2.4 Multiplayer

`SandboxVars` is authored server-side and synced to clients, so in multiplayer the per-arrow
chances come from the server's settings — which is the desired behaviour. The recovery handler
itself remains client-side and remains **MULTIPLAYER UNVERIFIED**, exactly as it is today. This
change neither improves nor worsens that status.

---

## 3. Hotbar icon size

### 3.1 The reported problem

With a bow slung on the back, its icon on the **vanilla** hotbar renders enormous and in the
wrong slot. This was invisible during development because the mod was tested alongside UI mods
that replace the hotbar render path.

### 3.2 Root cause

Both symptoms come from one fact: `ISHotbar:render()` draws the attached item's icon
**completely unscaled** (`ISHotbar.lua:51-52`):

```lua
local tex = item:getTexture()
self:drawTexture(tex, slotX + (tex:getWidth() / 2), (self.height - tex:getHeight()) / 2, 1, 1, 1, 1)
```

That is the native-size `drawTexture` overload — no fitting, no clamping — and **both position
terms are derived from the texture's own dimensions.** The formula is written around a
32-pixel icon. With the hotbar's `slotWidth = 60`, `slotHeight = 60`, `slotPad = 10`,
`margins = 10` and `height = 82` (`ISHotbar.lua:850-862`), a 32×32 icon lands at
`y = (82-32)/2 = 25`, which is exactly the slot's vertical centre (`margins+1 + (60-32)/2`).
Exact, not approximate.

RadArchery ships every bow icon at **256×256**:

| | 32×32 (vanilla) | 256×256 (shipped) |
|---|---|---|
| x | `slotX + 16` — centred | `slotX + 128` — about two slots right, slot pitch is 70 |
| y | `25` — centred in the slot | `-87` — 87 px above the panel |
| drawn size | 32 in a 60 px slot | 256 in a 60 px slot, ≈4.3× oversize |

Wrong slot and giant, from a single cause.

Two facts make the fix unambiguous:

- **32×32 is the vanilla icon size.** The seven loose `Item_*.png` files in the game install
  are 32×32 (five) and 32×31 (two), which is what the position formula is built for.
- **Nothing is lost by shrinking.** `ISInventoryPane.lua:2289` draws item icons scaled to
  `texWH = math.min(self.itemHgt - 2, 32)` — hard-capped at 32 px regardless of UI scale. Above
  32×32 the extra pixels are never displayed anywhere in the game. They only break the hotbar.

### 3.3 Changes

**Resize all 17 bow icons in `42/media/textures/` to 32×32.** No script, Lua or UI change.

The 17 are `Item_CarvedBow.png`, `Item_CarvedBow_Crude.png`, `Item_CarvedBow_Fine.png`, and
`Item_CompoundBow[_Heavy]_<Colour>.png` for all seven colours of both tiers.

**`Item_HuntingArrow.png` (64×64) is normalised to 32×32 as well.** All three arrows and both
nocked-arrow display items use it as their `Icon`. Arrows carry no `AttachmentType`, so they can
never occupy a hotbar slot and never reach the unscaled path — this one is wasted bytes, not a
bug, and is included only for consistency.

**`tools/resize-icons.ps1`** — the resize is not a one-off: every new bow colour ships an icon,
and the failure is invisible without the vanilla hotbar in front of you. Neither PIL nor
ImageMagick is available in this environment (note that `C:\Windows\system32\convert.exe` is the
Windows FAT-conversion utility and must **not** be invoked as an image tool), so the script uses
PowerShell + `System.Drawing`, matching the existing `sync-workshop.ps1` tooling. Two details
that matter for output quality:

- Draw onto a `32bppArgb` bitmap with `CompositingMode = SourceCopy` so destination alpha is
  replaced rather than blended — otherwise transparent edges pick up halos.
- **Downsample in successive halving passes** (256 → 128 → 64 → 32). GDI+'s
  `HighQualityBicubic` does not prefilter adequately at an 8:1 reduction in one step and the
  result aliases.

**`tools/icon-audit.py`** — a new offline check. For every `Icon = X` field on every item
script, assert that `42/media/textures/Item_X.png` exists and is exactly 32×32, reading the PNG
IHDR header directly with `struct` (no third-party dependency). This catches two silent
failures at once: the oversize-icon bug above, and the already-documented trap that a **missing**
icon file produces a blank inventory slot with no error at all.

### 3.4 Risk to flag during implementation

A bow is a tall, thin silhouette. Scaling a 256×256 render down to 32×32 may leave some of the
17 icons unreadable — a smudge rather than a recognisable bow. **Resize first, then look at all
17 in-game before proceeding.** If any are illegible, the fix is to re-crop and tighten the
source art at 32 px, not to raise the icon size — 32×32 is what the hotbar arithmetic requires
and what the inventory pane caps at, so a larger icon reintroduces the bug.

### 3.5 Explicitly rejected

**Overriding `ISHotbar:render()` to scale the texture.** It is a vanilla file-override, the same
conflict class already recorded for RadBags versus CleanUI, where a UI mod overriding the same
file silently wins and the mod's own version becomes a no-op. It would fight exactly the UI mods
this bug was masked by. Resizing the source art fixes the problem for every player with no
compatibility surface at all.

### 3.6 Out of scope

RadGunMod ships its icons at 64×64 and has a milder form of the same bug — guns on the back
render `slotX + 32` (half a slot right) at 64 px in a 60 px slot. It is real but unreported, and
fixing it means a second Workshop upload. It gets its own change. Note that the workspace
`CLAUDE.md` currently documents "Inventory icons (PNG, typically 64×64)", which is wrong and is
where the 64×64 convention came from; correcting it belongs with that change.

---

## 4. Verification

`perks.txt`, `sandbox-options.txt` and the translation JSONs all load at **startup only**.
`/reloadlua` does not re-read any of them, so every check below needs a full game restart. A
bare `/reloadlua` with no filename is a silent no-op and proves nothing at all.

**Offline, no game launch:**

- `python tools/archery-skill-audit.py` — must pass, including the new recovery-option checks.
- `python tools/icon-audit.py` — new; every `Icon` field resolves to a file that is exactly
  32×32.
- `python tools/tracer-config-audit.py`, `python tools/nocked-arrow-audit.py` and
  `luajit tools/loot-audit-offline.lua` — regression guard. Note `nocked-arrow-audit.py`
  cross-checks texture files on disk, so it should be re-run after the icon resize.

**In game — XP:**

1. Start a world and find the new install line from `installHitHook` in `console.txt`. It
   appears at world load, among the `WorldGen` warnings, not near the mod-load lines.
2. Read `getPlayer():getXp():getXP(Perks.Archery)` from the Lua console before and after each
   shot. Expect **+1.35 per arrow that connects with a zombie**, including arrows that fail the
   hit-chance roll — that is the behaviour change.
3. Read the number, not the skill bar. At 1.35 against a 75-XP first level the bar moves 1.8%
   per hit, which is why "it doesn't work" and "it works" look identical on screen.
4. Confirm Aiming does **not** move on bow hits, and that a firearm still trains Aiming
   normally — the `OnWeaponHitXp` wrapper must still be delegating.

**In game — recovery:**

1. Set Carved Arrow recovery to `100`, start a new game, and confirm every carved arrow is on
   the corpse. Then `0`, and confirm none are.
2. Do not test at the defaults. At 15% a handful of shots proves nothing either way — the same
   trap already documented for arrow lodging.
3. Confirm the **RadArchery** tab appears with a translated label, and that all three rows show
   translated names with min/max/default in the tooltip, in **both** the SP new-game sandbox
   screen and the MP server settings screen.
4. Confirm `MultiplierConfig.Archery` is still on the **Character** page and still works.

**In game — hotbar icons. Test with all UI mods disabled**, on the vanilla hotbar. Testing
under a UI mod is what hid this bug in the first place, so a pass under one proves nothing.

1. Sling a bow on the back and confirm the icon sits inside its own slot, centred, at roughly
   the size of a vanilla weapon's icon.
2. Repeat with a backpack worn, and with a second item in an adjacent slot — the old failure
   drew the icon roughly two slots to the right, so a neighbour occupying that slot is where an
   overlap would show.
3. Check every one of the 17 bows for legibility at 32 px, per §3.4. This is the step most
   likely to send work back to the art.
4. Confirm the inventory list icons still look right — they were already being downscaled to
   32, so they should be unchanged.

**Before upload:** `powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1`, which
verifies every shipped file by MD5 and exits non-zero on a mismatch.

---

## 5. Decisions log

| decision | rationale |
|---|---|
| Award on `OnHitZombie`, not `OnWeaponHitCharacter` | Fires before all damage resolution, so "connects" is the trigger; and it is the one event we have in-game evidence fires for bow-on-zombie in this mod. |
| Zombies only; animals and NPCs no longer train Archery | Matches the request. A second award path for non-zombies would need de-duplication against the first for no reported benefit. |
| Instance `isLocalPlayer()` over static `IsoPlayer.isLocalPlayer(x)` | The static is overloaded at the same arity — the exact shape that silently broke `ItemContainer.AddItem` here before. The instance method is unambiguous. |
| Instance `isLocalPlayer()` over `wielder == getPlayer()` | Both fix the ambiguity; only the former also holds in multiplayer, where `getPlayer()` is nil server-side. |
| ~~Award rate left at 1.35~~ → **retuned to 0.8 on 2026-08-11** | Originally kept at 1.35 on the reasoning that the complaint was zero XP, not slow XP, and no shipped player had experienced any rate at all — so ship the fix and judge the rate on real feedback. That feedback arrived immediately: with the award finally firing in game, the mod author found 1.35 levelled faster than intended. Superseded during implementation; `ARCHERY_XP_PER_HIT` now lands 0.8 per connecting hit below Archery 5. This knowingly gives up the vanilla parity the ×0.5 factor bought (now ~0.59× per arrow fired). `MultiplierConfig.Archery` remains the player-side knob. |
| Add an install-time `print` | The dead award survived an entire release partly because `installDamageHook` logged nothing on any path, including its silent bail. |
| Three per-arrow options, not one global multiplier | The request is explicitly per arrow type; a multiplier cannot raise carved while leaving hunting alone. |
| `type = integer`, 0–100 | Renders as a numeric entry box; percentages match how `recoverChance` is already expressed and how `ZombRand(100)` consumes it. |
| Keep `recoverChance` in the registry as the fallback | A dropped or unparsed option degrades to today's behaviour, never to 0% recovery. It also gives the audit a value to check the sandbox default against. |
| One `getRecoverChance` accessor rather than an inline read | One nil-guard to maintain, one symbol for the audit and for future arrow types. |
| `MultiplierConfig.Archery` stays on the `Character` page | It belongs beside the vanilla XP multipliers. Two pages for one mod is correct here. |
| Miss-recovery left out of scope | Needs a reliable "fired and connected with nothing" signal that `OnWeaponSwing` alone does not provide. Separate spec if wanted. |
| Resize the icons to 32×32 rather than override `ISHotbar:render()` | The override is a vanilla file-override with a known conflict class (RadBags vs CleanUI) and would fight the very UI mods that masked the bug. Resizing has no compatibility surface. |
| 32×32 exactly, not 64×64 | `ISHotbar`'s position arithmetic is exact for 32, and `ISInventoryPane` caps icon draws at 32 px regardless of UI scale — so above 32 the pixels are never displayed anywhere and only break the hotbar. |
| Ship a reusable `resize-icons.ps1` rather than resize once by hand | Every new bow colour ships an icon, and the failure is invisible without the vanilla hotbar on screen. |
| Icon dimensions enforced by a new `icon-audit.py` | Both this bug and the already-documented "missing icon file shows a blank slot with no error" trap are silent at runtime. Reading the PNG IHDR with `struct` keeps it dependency-free. |
| RadGunMod's 64×64 icons left alone | Real but unreported, and fixing it means a second Workshop upload. Its own change, together with the incorrect "typically 64×64" line in the workspace `CLAUDE.md`. |

## 6. Rollback

All three features are additive and independent.

- **XP:** revert `RadArcheryXP.lua`. Reverting restores the `OnWeaponHitCharacter` hook, i.e.
  restores the zero-XP bug — so a rollback here is only ever a step toward a different fix, not
  a resting state.
- **Recovery options:** revert the four content files. `RadArchery.getRecoverChance` falling
  back to `entry.recoverChance` means that even a partial revert — Lua reverted, sandbox
  options left in place — lands on today's 15/35/90 rather than on 0%.
- **Icons:** revert the 18 PNGs. The 256×256 originals live only in git history, so a revert
  is the only way back — do not delete or rewrite those objects. Reverting restores the
  oversized-hotbar bug, so like the XP revert this is a step toward a different fix, not a
  resting state.

No save-game migration is involved for any of them. Archery XP already persists by perk id with no
save code (`IsoGameCharacter.java:18316`), and the sandbox options are read fresh on every
roll.
