# Archery skill — in-game regression checklist

Branch `archery-skill`, commit `934a69d`. This is the final human-run pass before the branch
merges. Everything offline (all three audit tools, the code reviews) is already green; nothing
below can be checked from outside the running game.

**Start with a full game restart, not `/reloadlua`.** `perks.txt`, `sandbox-options.txt` and
`IG_UI.json` are read at startup only.

Have to hand: `RadArchery` enabled, a **HoytCarbonRX7**, arrows (`CarbonHuntingArrow` or
`WoodenArrow`), a firearm, and an axe. Debug item spawner is `` ` ``.

Steps 1–7 run in one normal save. Step 8 needs its own fresh sandbox save.

---

## 1. Console is clean on load

**Load into a world first.** `RadArcheryXP.lua` lives in `media/lua/server/`, and server-side Lua
is not executed at the main menu — it runs when the world starts loading. Checking `console.txt`
from the menu will not show this line no matter how long you wait.

Then search `%USERPROFILE%\Zomboid\console.txt` for `XP hook`. Expect it roughly 90% of the way
down the file, in the middle of the `WorldGen` recursive-require warnings and just above
`SafeMode is off` — not near the end, and not near the `loading RadArchery` mod lines.

**Expect exactly one line per game load:**

```
[RadArchery] XP hook installed: bow hits award Archery, Aiming untouched.
```

- `DEGRADED` → a game patch renamed `xpUpdate.onWeaponHitXp`. **Stop and tell me.**
- `NOT installed` → `perks.txt` failed to parse. **Stop and tell me.**

Also scan for any `ERROR` / `Exception` mentioning `RadArchery`.

## 2. The skill exists and reads correctly

Open the skills panel.

**Expect:** an **Archery** row under the **Firearm** header, next to Aiming and Reloading, with
ten level pips, at level 0.

- Row missing → `perks.txt` was dropped; search `console.txt` for `failed to parse custom perk`.
- Row literally reads `IGUI_perks_Archery` → `IG_UI.json` didn't load.

## 3. Bows train Archery, guns and melee are untouched

Paste this helper into the Lua console, then run it once for a baseline:

```lua
RadArcheryProbe = function()
    print("[probe] archery=" .. tostring(getPlayer():getXp():getXP(Perks.Archery))
       .. " aiming=" .. tostring(getPlayer():getXp():getXP(Perks.Aiming))
       .. " axe=" .. tostring(getPlayer():getXp():getXP(Perks.Axe)))
end
RadArcheryProbe()
```

Then, running `RadArcheryProbe()` after each:

| Action | Expect |
|---|---|
| Bow — land a hit on a zombie | `archery` up, **`aiming` unchanged** |
| Firearm — land a hit | `aiming` up, `archery` unchanged |
| Axe — land a hit | `axe` up |

The gun and axe rows are the delegation path — they prove nothing outside bows was disturbed.

A single sub-level-5 bow hit awards `0.675` XP (`1 hit × 2.7 × 0.25`); `0.25` is the flat rate
every skill trains at when no profession boosts it.

> **Do not test the bow row at Archery 0 with a single hit — it will look broken when it isn't.**
> `CombatManager.java:725` rolls `Rand.Next(100) <= hitInfo.chance`, and `hitInfo.chance` is the
> weapon's hit chance (`:2650`) — 30 for the Makeshift Bow, 55 for the Hoyt at Archery 0, with the
> Aiming term now zeroed. On a failed roll with `FirearmUseDamageChance = 2` (the game default)
> and a zombie target, `:731-735` sets `ignoreHitCountDamage = true`: **full damage lands, the
> zombie can die, and `OnWeaponHitXp` never fires** (`:1109` requires `!ignoreHitCountDamage`).
> An arrow that visibly kills can legitimately award zero XP.
>
> So test the bow row with the odds stacked: `setPerkLevelDebug(Perks.Archery, 10)`, use the Hoyt
> (chance 105, capped to 95), and land **three** hits. Expect ~`0.25` per hit — the ×2.7 bonus
> applies only below Archery 5. Then set the level back for the remaining steps.

## 4. `/reloadlua` doesn't stack the hook

Run `/reloadlua` three times, then land another firearm hit and check `aiming` again.

**Expect:** the same increment per shot as in step 3. Doubling or tripling means the wrapper
registered more than once — **tell me.**

In `console.txt`: one extra `XP hook installed` line per `/reloadlua`, and never a `DEGRADED`.

## 5. Accuracy scaling at Archery 0

Paste this, equip the **HoytCarbonRX7**, then run it:

```lua
RadArcheryStats = function()
    local w = getPlayer():getPrimaryHandItem()
    print("[probe] level=" .. tostring(getPlayer():getPerkLevel(Perks.Archery))
       .. " hitChance=" .. tostring(w:getHitChance())
       .. " crit=" .. tostring(w:getCriticalChance())
       .. " maxRange=" .. tostring(w:getMaxRange())
       .. " aimHitMod=" .. tostring(w:getAimingPerkHitChanceModifier()))
end
RadArcheryStats()
```

**Expect:** `level=0 hitChance=55 crit=40.0 maxRange=26.0 aimHitMod=0.0`

`aimHitMod=0.0` is the whole point of the design: Aiming level no longer feeds bow accuracy.

## 6. Accuracy scaling at Archery 10

```lua
getPlayer():setPerkLevelDebug(Perks.Archery, 10)
RadArcheryStats()
```

**Expect:** `level=10 hitChance=105 crit=120.0 maxRange=31.0 aimHitMod=0.0`

**`105` is correct, not a bug.** `getHitChance()` returns the raw stored field; the 95 cap lives
in `CombatManager` and is applied at fire time. In practice the Hoyt saturates at Archery 8.

Full expected table, if you want to check the other two bows:

| Bow | Archery 0 (hit / crit / range) | Archery 10 |
|---|---|---|
| MakeshiftBow | 30 / 20.0 / 16.0 | 70 / 80.0 / 21.0 |
| DiamondEdge320 | 45 / 35.0 / 20.0 | 95 / 115.0 / 25.0 |
| HoytCarbonRX7 | 55 / 40.0 / 26.0 | 105 / 120.0 / 31.0 |

## 7. Reset-then-apply is clean

```lua
getPlayer():setPerkLevelDebug(Perks.Archery, 0)
```

Unequip the bow, re-equip it, `RadArcheryStats()`.

**Expect:** back to `55 / 40.0 / 26.0`. Values must recompute down, not stay stuck at the
level-10 numbers.

(Known and accepted: a bow stashed while you were level 10 keeps showing scaled numbers in its
tooltip until it is next equipped. That's cosmetic — the tick recomputes on equip.)

## 8. The NPE test — the one that matters most

This is the only step that exercises the crash `sandbox-options.txt` exists to prevent, and it
needs a **new sandbox save**.

1. New game → Sandbox → custom settings → find the XP multiplier settings.
2. Turn the **global** XP multiplier toggle **OFF** (`MultiplierConfig.GlobalToggle`) so the
   per-skill multipliers apply instead.
3. **Expect an "Archery Multiplier" row** at the end of the per-skill multiplier list on the
   **Character** page, just after "Glassmaking Multiplier".

   This row only exists as of the `page = Character` fix — the option shipped page-less at
   first, and `ServerSettingsScreen.lua:5135` skips any custom option whose `getPageName()` is
   nil. If the row reads the raw key `Sandbox_Archery`, `Translate/EN/Sandbox.json` didn't
   load. Note that the row's absence would **not** by itself mean the NPE is back — the crash
   guard reads the option registry, not the UI.
4. Start the game, equip a bow, **land a hit on a zombie**.
5. Check `console.txt`.

**Expect:** Archery XP goes up as normal and there is **no `NullPointerException`**.

Without our sandbox option, `IsoGameCharacter.java:18212` looks up
`MultiplierConfig.Archery`, gets null, and throws on *every* Archery XP award in this
configuration.

You can confirm the option registered without touching the sandbox UI at all: `console.txt` prints
the whole XP-multiplier table on load, and **`Archery 1.0`** should appear at the end of it, after
`Glassmaking 1.0`. (Confirmed present as of 2026-08-05.) That proves registration — it does not
prove the no-NPE behaviour, which still needs the bow hit above.

Or from the Lua console — non-nil means the option registered:

```lua
print(tostring(SandboxOptions.instance:getOptionByName("MultiplierConfig.Archery")))
```

## 9. An existing save still loads

Load a save made before this branch.

**Expect:** Archery is present at level 0, and previously banked **Aiming XP is intact** (we never
subtract, only redirect future awards).

---

## What to send back

The `[probe]` lines from steps 3, 5, 6 and 7, plus yes/no on steps 1, 2, 4, 8 and 9. Raw paste is
fine.

If everything is green I'll delete the SDD workspace, drop the `archery-skill-backup` branch, and
walk you through merging — the branch carries both the Archery skill and the nocked-arrow work,
so they land on `main` together.
