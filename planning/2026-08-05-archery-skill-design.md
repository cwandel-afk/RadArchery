# Archery Character Skill — Design Spec

_Date: 2026-08-05 · Branch: `archery-skill` · Status: approved, pre-implementation_

## Goal

Add a new character skill, **Archery**, to RadArchery. It sits under the **Firearm** category
beside Aiming and Reloading, has ten levels on the same XP curve as every other skill, gains XP
when the player lands a bow shot, and improves the player's accuracy with bows as it levels.

Archery **fully replaces** Aiming for bows: firing a bow no longer trains Aiming, and the bow's
accuracy no longer scales off the Aiming level. Firearms are untouched.

Non-goals (deferred): professions or traits that grant starting Archery levels or an XP boost;
a skill book / VHS tape; a crossbow entry (the crossbow is out of the mod); any change to
firearm behaviour in RadGunMod.

## Background — what the engine provides

Everything below was read out of the decompiled engine, not inferred. Line numbers are from
`DecompiledZomboid/zombie` (see `reference_decompiled_engine_path`).

**1. Build 42 has a first-class custom-skill system.** `CustomPerks.init()`
(`characters/skills/CustomPerks.java:25-42`) scans every enabled mod for
`<mod>/<version>/media/perks.txt`, parses `perk` blocks with `parent`, `translation`, `passive`
and `xp1`..`xp10`, constructs a `PerkFactory.Perk`, flags it `setCustom()`, and calls
`PerkFactory.AddPerk` with the same signature vanilla uses for its own skills (`:44-61`).
`initLua()` (`:64-71`) then writes the perk into the Lua `Perks` table under its id, so
`Perks.Archery` resolves in Lua exactly like `Perks.Aiming`. No Lua registration is needed or
possible — `perks.txt` is the only entry point.

**2. XP persists to the save with no extra work.** `IsoGameCharacter.XP.savePerk` writes
`perk.getId()` and `loadPerk` resolves it back through `PerkFactory.Perks.FromString`
(`IsoGameCharacter.java:18316-18324`), so a custom perk round-trips by id.

**3. The skills panel picks it up automatically.** `ISCharacterInfo.loadPerk`
(`client/XpSystem/ISUI/ISCharacterInfo.lua:265-283`) walks `PerkFactory.PerkList` and buckets
each perk under `perk:getParent()`. Setting `parent = Firearm` is what places Archery in the
same group as Aiming and Reloading — nothing else is required.

**4. Aiming XP for ranged weapons is awarded in Lua, not Java.** `IsoGameCharacter.XP.AddXP(HandWeapon, int)`
is `@Deprecated` and empty (`IsoGameCharacter.java:18309-18310`). The live path is
`CombatManager.java:1110`, which fires `LuaEventManager.triggerEvent("OnWeaponHitXp", owner,
weapon, hitObject, damageSplit, 1)`; vanilla's listener `xpUpdate.onWeaponHitXp`
(`server/XpSystem/XpUpdate.lua:48-106`) contains the ranged branch:

```lua
if weapon:isRanged() then
    local xp = hitCount;
    if owner:getPerkLevel(Perks.Aiming) < 5 then xp = xp * 2.7 end
    addXp(owner, Perks.Aiming, xp)
end
```

Because it is Lua, it can be interposed on. Bows are `Ranged = TRUE`, so today they take this
branch and train Aiming.

**5. Only three Aiming effects route through per-weapon fields.** These read a value off the
`HandWeapon` instance and multiply it by the character's Aiming level, so setting the weapon
field from Lua controls them completely:

| Effect | Site | Expression |
|---|---|---|
| Hit chance | `CombatManager.java:2652` | `hitChance += weapon.getAimingPerkHitChanceModifier() * perkLevel(Aiming)` |
| Critical chance | `IsoPlayer.java:3854` | `var14 += weapon.getAimingPerkCritModifier() * perkLevel(Aiming)` |
| Max range | `HandWeapon.java:966` | `maxRange + getAimingPerkRangeModifier() * (perkLevel(Aiming) / 2)` |

**6. Everything else reads Aiming off the character and cannot be reached from Lua.** Recoil
variance (`IsoGameCharacter.java:1246`), recoil delay (`HandWeapon.java:1576`), aim sway
(`IsoGameCharacter.java:11792`), effective sight range (`HandWeapon.java:1887`, `:1902`), the
wind penalty (`CombatManager.java:2592`), and the `(aiming + nimble) / 40` hit-chance penalty
scale (`CombatManager.java:2536`). These keep reading Aiming for bows. **Accepted, by decision:**
a rifle-trained character still holds a bow marginally steadier than an untrained one. The
alternative — pre-dividing `RecoilDelay` / `MinSightRange` / `MaxSightRange` so the engine's
Aiming factor cancels — was considered and rejected as more clamp-guard complexity than the
effect size justifies.

**7. `AimingPerkMinAngleModifier` is cosmetic.** It is applied only at
`IsoGameCharacter.java:8643-8644`, which feeds `LineDrawer` calls that draw the aim outline. Real
target selection uses the raw `weapon.getMinAngle()` (`CombatManager.java:1407`, `:1585`;
`IsoLivingCharacter.java:107`). It is therefore not a usable lever — it is zeroed only so the
drawn cone stops widening with a skill that no longer applies to bows. `MinAngle` itself is left
at its script value; changing it would be a real targeting buff vanilla never grants.

**8. Hit chance is clamped before the perk modifier is added.**
`CombatManager.java:2651` reads `min(weapon.getHitChance(), MAXIMUM_START_TO_HIT_CHANCE)`, and
`MAXIMUM_START_TO_HIT_CHANCE` defaults to `95.0` (`combat/CombatConfigKey.java:28`). A bonus
folded into the weapon's base `HitChance` therefore saturates at 95, whereas the vanilla
`AimingPerkHitChanceModifier` path is added after the clamp and can exceed it. Consequences are
per-bow; see "Stat scaling" below.

**9. Awarding XP on a custom perk crashes when the global XP toggle is off.**
`IsoGameCharacter.java:18212`:

```java
SandboxOptions.instance.getOptionByName("MultiplierConfig." + perk.getType()).asConfigOption().getValueAsString()
```

There is no null check. `Perk.toString()` returns the perk id (`PerkFactory.java:322-325`), so
the lookup key for Archery is `MultiplierConfig.Archery`, which does not exist among the
hard-coded `MultiplierConfig.*` options in `SandboxOptions.java:1784+`. The branch is only
reached when `MultiplierConfig.GlobalToggle` is `false` (it defaults to `true`,
`SandboxOptions.java:1786`), but in that configuration every Archery XP award would throw NPE.
The sibling lookup in `XP.getMultiplier()` (`IsoGameCharacter.java:18019-18021`) does null-check,
so this is the only exposed site.

The fix is to register the option ourselves. `CustomSandboxOptions.init()`
(`sandbox/CustomSandboxOptions.java:24-42`) reads `<mod>/<version>/media/sandbox-options.txt`,
and `SandboxOptions.newCustomOption` (`SandboxOptions.java:1115-1122`) uses the block id
**verbatim** as the option name. Declaring `option MultiplierConfig.Archery` both closes the NPE
and gives players the same per-skill XP-multiplier slider every vanilla skill has.

**10. Custom skills always train at 0.25×.** `AddXP` sets `mod = 0.25` for any perk absent from
the character's XP-boost map (`IsoGameCharacter.java:18169-18171`), and that map is populated
only from the chosen profession (`SurvivorDesc.java:151-152`). No profession will ever list
Archery. **Accepted, by decision:** this is the same rate Aiming trains at for any character
without a firearm profession, so it is parity for most builds. A Veteran or Police character
loses their Aiming head start when they pick up a bow — which is the intended meaning of "full
replacement".

## Architecture

Five new files plus one registry table, one audit tool, and doc updates. Nothing existing is
rewritten; `RadArcheryBow.lua` is deliberately left alone.

| File | Role |
|---|---|
| `42/media/perks.txt` | Declares the perk. Engine entry point. |
| `42/media/sandbox-options.txt` | Registers `MultiplierConfig.Archery`. |
| `42/media/lua/shared/Translate/EN/IG_UI.json` | `IGUI_perks_Archery` → `"Archery"`. |
| `42/media/lua/server/RadArcheryXP.lua` | Redirects bow hit XP from Aiming to Archery. |
| `42/media/lua/client/RadArcheryAiming.lua` | Per-tick accuracy scaling from Archery level. |
| `tools/archery-skill-audit.py` | Cross-checks the registry against the bow scripts. **Conditional** — see section 5. |

Each unit has one job and a narrow interface: the perk definition is pure data read by the
engine; the XP file owns exactly one event; the aiming file owns exactly three weapon fields;
the registry owns the numbers both share with the bow scripts.

### 1. `42/media/perks.txt`

XP values are copied verbatim from Aiming's `AddPerk` call (`PerkFactory.java:108`) so the curve
is identical to every other skill. `PerkFactory.AddPerk` multiplies each by 1.5 internally
(`:79-88`) — do not pre-apply that.

```
VERSION = 1,

perk Archery
{
    parent      = Firearm,
    translation = Archery,
    passive     = false,

    xp1  = 50,
    xp2  = 100,
    xp3  = 200,
    xp4  = 500,
    xp5  = 1000,
    xp6  = 2000,
    xp7  = 3000,
    xp8  = 4000,
    xp9  = 5000,
    xp10 = 6000,
}
```

### 2. `42/media/sandbox-options.txt`

```
VERSION = 1,

option MultiplierConfig.Archery
{
    type    = double,
    min     = 0,
    max     = 1000,
    default = 1,
}
```

Mirrors the shape of the vanilla per-skill multipliers (`SandboxOptions.java:1787`,
`newDoubleOption("MultiplierConfig.Fitness", 0.0, 1000.0, 1.0)`).

### 3. Translation

New file — the mod currently ships only `ItemName.json` and `Tooltip.json`. Build 42 uses JSON;
the file is named `IG_UI.json` but keys keep the `IGUI_` prefix. `PerkFactory.AddPerk` resolves
the display name as `Translator.getText("IGUI_perks_" + translation)` (`:78`).

```json
{
    "HEADER_IG_UI_EN_RadArchery": "RadArchery",
    "IGUI_perks_Archery": "Archery"
}
```

Translation files load at game **startup only** — `/reloadlua` will not re-read this.

### 4. `42/media/lua/server/RadArcheryXP.lua`

Placed in `lua/server/` to mirror vanilla's own `server/XpSystem/XpUpdate.lua`, which is where
the handler being replaced lives.

```lua
require "RadArcheryRegistry"

local vanilla = xpUpdate and xpUpdate.onWeaponHitXp

local function onWeaponHitXp(owner, weapon, hitObject, damage, hitCount)
    if not (weapon and weapon.getType and RadArchery.Bows[weapon:getType()]) then
        return vanilla(owner, weapon, hitObject, damage, hitCount)
    end
    -- Bow: the exact formula vanilla uses for Aiming, pointed at Archery instead.
    local xp = hitCount
    if owner:getPerkLevel(Perks.Archery) < 5 then xp = xp * 2.7 end
    addXp(owner, Perks.Archery, xp)
end
```

Install, guarded so `/reloadlua` cannot double-register (the `__RADGUNMOD_LOOT_DONE` idiom from
`RadGunModLoot.lua`):

- If `Perks.Archery` is nil, `perks.txt` failed to parse. Log once and install nothing.
- If `vanilla` is non-nil: `Events.OnWeaponHitXp.Remove(vanilla)` then add ours.
- If `vanilla` is nil (a future patch renamed it): log loudly and register an Archery-only
  handler **without** removing anything. Bows then train both skills — degraded, not broken.
- Always print one line at install so `console.txt` shows which path was taken.

**Why interpose rather than subtract the Aiming XP back.** Compensating with a negative
`addXp(owner, Perks.Aiming, -xp)` looks less invasive but is visibly wrong: vanilla's award can
cross a level threshold, which fires `LevelPerk` and the level-up sound
(`IsoGameCharacter.java:18239-18250`), and the subtraction then takes the level straight back —
a phantom Aiming level-up on every bow hit near a threshold. It also needs a special case at
Aiming 10, where the `newXP > maxXP` clamp (`:18224-18227`) means vanilla awarded nothing but
the subtraction would still bite.

**Known limitation.** If another mod performs the same `Remove` + wrap on `OnWeaponHitXp`, both
wrappers delegate to vanilla and non-bow weapons receive doubled XP. The Lua event API exposes
no way to enumerate registered listeners, so this cannot be detected programmatically. The
install log line is the mitigation: it makes the condition greppable in `console.txt`.

Non-bow weapons — guns, melee, bare hands — reach vanilla unchanged, so the "favourite weapon"
modData bookkeeping and the Fitness/Strength awards are untouched.

### 5. Registry addition — `42/media/lua/shared/RadArcheryRegistry.lua`

```lua
-- Archery-skill accuracy scaling, one row per bow. These numbers MUST mirror the bow's own
-- script fields -- run tools/archery-skill-audit.py after editing either side:
--   hitChance / crit / maxRange      -> the bow's HitChance / CriticalChance / MaxRange
--   *PerLevel                        -> the bow's AimingPerk{HitChance,Crit,Range}Modifier
RadArchery.BowArcheryScaling = {
    MakeshiftBow   = { hitChance = 30, hitChancePerLevel = 4, crit = 20, critPerLevel = 6, maxRange = 16.0, rangePerLevel = 1 },
    DiamondEdge320 = { hitChance = 45, hitChancePerLevel = 5, crit = 35, critPerLevel = 8, maxRange = 20.0, rangePerLevel = 1 },
    HoytCarbonRX7  = { hitChance = 55, hitChancePerLevel = 5, crit = 40, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
}
```

**Why duplicate the numbers instead of reading the script item.** `scripting/objects/Item.java`
declares `hitChance`, `criticalChance`, `aimingPerkCritModifier`, `aimingPerkRangeModifier` and
`aimingPerkHitChanceModifier` as bare public fields (`:214-218`) with **no getters** — unlike
`getMinDamage()` / `getMaxDamage()`, which `RadArcheryBow.lua` already reads off
`getScriptItem()`. Whether PZ's Kahlua exposes public Java fields for reading cannot be settled
from the source. The registry table always works and matches how this mod already handles
drift-prone data. **Implementation must first spend two minutes** checking
`print(getPlayer():getPrimaryHandItem():getScriptItem().hitChance)` in the in-game Lua console;
if that reads the number, drop `BowArcheryScaling` and `tools/archery-skill-audit.py` entirely
and read the bases off the script item, exactly as the damage bonus already does.

### 6. `42/media/lua/client/RadArcheryAiming.lua`

Client-side, matching every other bow handler; the hit-chance and crit calculations run on the
firing client (`CombatManager.java:1100`, gated on `ownerPlayer.isLocalPlayer()`).

Reset-then-apply on `OnEquipPrimary`, `OnEquipSecondary` and `OnPlayerUpdate` — the same tick
shape as `RadArcheryBow.lua`, for the same reason: unequipping or de-levelling must cleanly
restore the base.

```lua
local s = RadArchery.BowArcheryScaling[weapon:getType()]
local lvl = character:getPerkLevel(Perks.Archery)

weapon:setHitChance(math.floor(s.hitChance + s.hitChancePerLevel * lvl))
weapon:setCriticalChance(s.crit + s.critPerLevel * lvl)
weapon:setMaxRange(s.maxRange + s.rangePerLevel * (lvl / 2))   -- /2 matches HandWeapon.java:966

weapon:setAimingPerkHitChanceModifier(0)
weapon:setAimingPerkCritModifier(0)
weapon:setAimingPerkRangeModifier(0)
weapon:setAimingPerkMinAngleModifier(0)                        -- HUD cone only; see Background 7
```

`setHitChance` takes an `int` (`HandWeapon.java:1547`), hence the `math.floor`.

This is a separate file from `RadArcheryBow.lua`, which already carries three jobs (ammo binding,
damage bonus, arrow recovery). The two handlers touch disjoint weapon fields — damage and ammo
versus accuracy — so both can tick every frame without interfering.

### Stat scaling — resulting curves

| Bow | Hit chance (L0 → L10) | Crit (L0 → L10) | Max range (L0 → L10) |
|---|---|---|---|
| MakeshiftBow | 30 → 70 | 20 → 80 | 16.0 → 21.0 |
| DiamondEdge320 | 45 → 95 | 35 → 115 | 20.0 → 25.0 |
| HoytCarbonRX7 | 55 → 95 (capped) | 40 → 120 | 26.0 → 31.0 |

Per Background 8, the Hoyt would reach 105 today at Aiming 10 but saturates at the engine's 95
before penalties, so its hit chance stops improving at Archery 8. Crit and range keep climbing,
so levels 9 and 10 are not dead. **Ship as-is**; if it reads badly in play, the fix is to retune
`HoytCarbonRX7.hitChancePerLevel` to 4 so it lands exactly on 95 at level 10 — a cleaner curve
at the cost of a slightly weaker mid-game. That retune is deliberately out of scope for the
initial implementation.

### 7. `tools/archery-skill-audit.py`

Only needed if the console check in section 5 shows script-item fields are unreadable from Lua.
Offline, no game launch — the same contract as `tools/anim-audit.py` and
`tools/nocked-arrow-audit.py`. It must fail on:

- Any key in `RadArchery.BowArcheryScaling` absent from `RadArchery.Bows`, or vice versa.
- Any `hitChance` / `crit` / `maxRange` disagreeing with the bow script's `HitChance` /
  `CriticalChance` / `MaxRange`.
- Any `hitChancePerLevel` / `critPerLevel` / `rangePerLevel` disagreeing with the script's
  `AimingPerkHitChanceModifier` / `AimingPerkCritModifier` / `AimingPerkRangeModifier`.
- A `perks.txt` that is missing, lacks `VERSION = 1`, or omits any of `xp1`..`xp10`.
- A missing `IGUI_perks_Archery` key in `IG_UI.json`.
- A missing `MultiplierConfig.Archery` block in `sandbox-options.txt`.

## Error handling

- **`Perks.Archery` is nil** — `perks.txt` failed to parse or the mod's version directory moved.
  Both Lua files check once at load, log a single explicit line, and install nothing. No
  per-tick error spam, and the mod stays playable with bows on their base stats.
- **`RadArchery.BowArcheryScaling[type]` is nil** — a bow was added to `RadArchery.Bows` without
  a scaling row. The aiming handler no-ops for that bow (base stats, no Archery benefit) rather
  than erroring every frame; the audit tool is what turns this into a loud failure.
- **`xpUpdate.onWeaponHitXp` missing** — handled by the third install branch above.
- **`MultiplierConfig.GlobalToggle` off without our sandbox option** — prevented by shipping
  `sandbox-options.txt`; this is the crash described in Background 9.

## Interaction with the nocked-arrow handler

`RadArcheryNockedArrow.lua` puts a display item in the off-hand, which demotes the bow's
`WeaponType` to `HANDGUN` (`WeaponType.java:105-109`). Both new paths survive this:
`HandWeapon.isRanged()` is a script field independent of `WeaponType`, and `HANDGUN` is ranged,
so the crit branch at `IsoPlayer.java:3852-3855` still applies. No code change is needed; the
audit tool should assert the two nocked-arrow display items are **not** listed in
`RadArchery.Bows`, so they can never be mistaken for a bow by the XP handler.

## Testing

No build step; symlink or copy into `ProjectZomboid/mods/`, enable, and check
`%USERPROFILE%\Zomboid\console.txt`. A full restart is required after touching `perks.txt`,
`sandbox-options.txt` or `IG_UI.json` — `/reloadlua` reloads Lua only.

Offline: `python tools/archery-skill-audit.py` passes — if that tool was built at all (section 5).

In-game, in order:

1. Skills panel shows **Archery** under the Firearm header beside Aiming and Reloading, with ten
   level pips. If it shows the raw string `IGUI_perks_Archery`, the translation file is wrong.
2. `console.txt` contains the `RadArcheryXP` install line and no Lua errors.
3. Equip a bow, hit a zombie. `getPlayer():getXp():getXP(Perks.Archery)` increases.
4. Same shot: `getPlayer():getXp():getXP(Perks.Aiming)` does **not** change.
5. Equip a firearm, hit a zombie: `getXP(Perks.Aiming)` still increases — the delegation works.
6. `getPlayer():setPerkLevelDebug(Perks.Archery, 10)`, equip the Hoyt, then
   `getPlayer():getPrimaryHandItem():getHitChance()` reads `105`, `getCriticalChance()` reads
   `120`, `getMaxRange()` reads `31.0`, and `getAimingPerkHitChanceModifier()` reads `0`.
   Note `getHitChance()` returns the raw stored field (`HandWeapon.java:1543-1545`) — the 95 cap
   is applied inside `CombatManager` at use time, so `105` here is correct and expected.
7. Unequip and re-equip: values return to `55` / `40` at Archery 0 (reset-then-apply is clean).
8. Sandbox with **Global XP multiplier toggle off**, land a bow hit, confirm no NPE in
   `console.txt` — this is the Background 9 regression test.
9. Load a pre-existing save: Archery is present at level 0, banked Aiming XP is intact.

Multiplayer is **unverified**, consistent with the rest of RadArchery.

## Docs to update

- `RadArchery/CLAUDE.md` — new "Archery skill" bullet under Key mechanics covering: the
  `perks.txt` entry point, the `OnWeaponHitXp` interposition and why subtraction was rejected,
  the three weapon fields that carry the scaling and the six character-level Aiming reads that
  cannot be removed, the `MultiplierConfig.Archery` NPE, and `tools/archery-skill-audit.py`.
- `RadArchery/README.md` — user-facing: bows train Archery, not Aiming.

## Decisions log

| Decision | Chosen | Why |
|---|---|---|
| Aiming's role for bows | Archery fully replaces it | A bow-only skill that means something; no double-dipping where firing a bow levels rifle accuracy. |
| Scope of the swap | Three weapon fields only | The remaining Aiming reads are character-level with no Lua setter; compensating for them costs more clamp-guard complexity than the effect size justifies. |
| Suppressing vanilla Aiming XP | Interpose on `OnWeaponHitXp` | Subtraction causes phantom level-ups and needs a level-10 special case. |
| Base stat source | Registry table, pending a console check | `Item.java` exposes the fields with no getters; verify field reads work before committing to duplication. |
| Skill-tree parent | `Firearm` | Places it beside Aiming and Reloading, as requested. |
| XP curve | Identical to Aiming | "Just as many levels as every other skill." |
| 0.25× XP rate for an unboosted custom perk | Accepted | Matches Aiming's rate for any character without a firearm profession. |
| Hoyt hit chance capping at 95 | Accepted, retune deferred | Crit and range still scale at levels 9-10; retuning is a one-number change if play says otherwise. |
| Profession / trait / skill book support | Out of scope | Separate feature; not needed for the skill to work. |
