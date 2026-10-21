---
paths:
  - "42/media/lua/client/RadArcheryAiming.lua"
  - "42/media/scripts/bows/**/*.txt"
---

# Archery skill — half (2), the per-weapon Aiming replacement

> **Retired audits.** `archery-skill-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

`lua/client/RadArcheryAiming.lua` zeroes the bow's four `AimingPerk*` fields and folds an
Archery-scaled bonus into `HitChance` / `CriticalChance` / `MaxRange` instead. Half (1) is
`archery-skill-xp.md`. The crossbow has its own branch, live only behind the sandbox option
`RadArchery.CrossbowUsesArchery` (default off) -- see *The crossbow* below.

Only those three Aiming effects route through per-weapon fields (`CombatManager.java:2652`,
`IsoPlayer.java:3854`, `HandWeapon.java:966`); recoil, sway, sight range and the wind penalty read
Aiming off the **character** and cannot be reached from Lua, so a rifle-trained character still
holds a bow marginally steadier — accepted, not a bug.

## The `MaxRange` fold leaks into target ACQUISITION — deliberately

**A user-approved divergence from vanilla, not a bug to "fix" later.** Vanilla's
`AimingPerkRangeModifier` only ever enters play through the owner-aware
`HandWeapon.getMaxRange(owner)` overload used when actually firing (`CombatManager.java:3584`);
the candidate-target list `CombatManager` rebuilds every tick instead multiplies the raw, no-arg
`weapon.getMaxRange()` by `weapon.getRangeMod(owner)` (`CombatManager.java:1404`), and
`getRangeMod` (`HandWeapon.java:516-529`) returns `1.0` for anything but a high-level
Blunt/Axe/Spear melee weapon — always `1.0` for a bow. Because we fold the Archery bonus into the
base `MaxRange` field itself instead of leaving it in `AimingPerkRangeModifier`, that raw
`getMaxRange()` sees the scaled value too, so Archery extends how far a bow can *acquire* targets,
not just how far it can fire once aiming. **Do not route the range bonus back through
`AimingPerkRangeModifier` to "match vanilla"** — the buff is intentional and has been reviewed.

## Aiming effects that still apply to bows

All of these read the perk off the **character**, with no weapon field in between, so none is
reachable from Lua. A rifle-trained character therefore holds a bow marginally steadier than a pure
archer, and kills animals with it faster too. Known and accepted.

- Recoil variance (`IsoGameCharacter.java:1246`) and recoil delay (`HandWeapon.java:1576`).
- Aim sway (`IsoGameCharacter.java:11792`) — and `updateAimingDelay` reads Aiming **twice**, the
  sway term plus a second, distinct one earlier in the same function
  (`IsoGameCharacter.java:11784`) scaling the recoil-delay threshold aiming must clear before the
  delay starts counting down.
- Effective sight range (`HandWeapon.java:1887`, `:1902`).
- The wind penalty (`CombatManager.java:2592`) and the `(aiming + nimble) / 40` hit-chance penalty
  scale (`CombatManager.java:2536`).
- A PvP ranged critical-hit term (`CombatManager.java:3312`).
- Animals shot with a bow bleed out faster (`IsoAnimal.java:1166` —
  `dropDeadTimer /= 1 + perkLevel(Aiming) / 10`).

**`muscleStrainMod` is no longer on this list — it was resolved on 2026-08-18** by shipping
`StrainModifier = 0` on every bow and replacing the engine's contribution outright
(`muscle-strain.md`). Strain is not one of the three per-weapon fields this file writes, so **do
not add it here**. The old entry recorded it as an accepted limitation on the reasoning that
`StrainModifier` scales the whole term and so cannot cancel just the skill factor — true, and the
wrong thing to want.

`AimingPerkMinAngleModifier` is zeroed but is cosmetic either way: only
`IsoGameCharacter.java:8643-8644` reads it, to draw the aim outline, while real target selection
uses raw `getMinAngle()` (`CombatManager.java:1407`, `:1585`; `IsoLivingCharacter.java:107`).
Zeroing it just stops the drawn cone widening with a skill that no longer applies to bows.
**`MinAngle` itself stays at its script value** — changing that would be a real targeting buff
vanilla never grants.

## Crit and range bonuses come from two shared LADDERS, not a per-bow term

Since the 2026-09-18 balance pass, the Archery crit and range bonuses are **flat per-level lookups
shared by every bow**, replacing the old per-bow `critPerLevel` / `rangePerLevel` linear terms
(those fields no longer exist on `BowArcheryScaling`):

```lua
RadArchery.ArcheryRangeLadder = { 1, 2, 3, 4, 5, 7, 9, 11, 13, 15 }
RadArchery.ArcheryCritLadder  = { 2, 4, 6, 8, 12, 15, 18, 21, 25, 30 }
```

Index is Archery **1..10**; **level 0 is always +0**, handled in the helpers rather than by a
zeroth entry. Range additionally takes the nocked arrow's `rangeMulti` *before* the ladder bonus,
then caps at 40 tiles — `RadArchery.effectiveBowRange` is the one copy of that fold, and it lives
in `lua/shared` because the Archery Target's range check needs it too. `hitChance` /
`hitChancePerLevel` are **unchanged** and remain per-bow.

**The engine clamps crit chance to `[10, 90]`** (`PZMath.clamp(var14, 10.0F, 90.0F)`,
`IsoPlayer.java:3978`), so the top of the crit ladder is partly absorbed on the compound bows —
expected, not a bug. Full model in `bow-damage-model.md`.

## Why `BowArcheryScaling` duplicates the bow scripts' numbers

`scripting/objects/Item.java` — the **script** object — declares `hitChance` and the three
`aimingPerk*` fields as **bare public fields** (`:214-218`) with no getters; `criticalChance` is
declared separately, also with no getter, at `:88`. None of those specific fields are readable as
public fields from Kahlua either, and that combination — no getter, not Kahlua-visible — is why the
values are duplicated in the registry rather than read live.

**The instance is different: `HandWeapon` has a getter for every one of them** (`getHitChance`
`HandWeapon.java:1543`, `getCriticalChance :1499`, `getAimingPerkCritModifier :1527`,
`getAimingPerkRangeModifier :1535`, `getAimingPerkHitChanceModifier :1551`,
`getAimingPerkMinAngleModifier :1559`). They are no use as a base: they return whatever this file
last wrote, and a fold computed from its own output accumulates. The script's value is the base,
and only the script object hides it.

**This is not a blanket "Item has no getters" situation.** `Item.getMaxRange()` does exist
(`:790-798`), and `RadArcheryBow.lua` reads `getMinDamage()` / `getMaxDamage()` straight off
`getScriptItem()` for the damage bonuses. Only these five fields need the copy.

**Drift is silent, and nothing checks it for you** — `archery-skill-audit.py` was retired
2026-09-01 — so **verify by hand** after editing either the table or a bow script, and **add every
new bow**. Each compound tier is one item with one row here and one script since 2026-10-06 —
its eight colours are model blocks, not items (`bow-color-variants.md`) — so a tier's balance is
one row and one script.

## Hit chance caps at 95

`CombatManager.java:2651` clamps `min(getHitChance(), 95)` — `MAXIMUM_START_TO_HIT_CHANCE`,
`combat/CombatConfigKey.java:28` — *before* adding the perk modifier, so a base-folded bonus
saturates where vanilla's would not; RadCompoundBow reaches it at Archery 9 and RadHeavyCompoundBow
reaches it at Archery 8. Each stops improving there while crit and range keep climbing.
`getHitChance()` still reads the raw `105` (`HandWeapon.java:1543`) for a maxed RadHeavyCompoundBow,
which is expected, not a bug to fix.

## The crossbow: Archery mirrors Aiming, behind `CrossbowUsesArchery`

Added 2026-10-21, **verified in SP and on a dedicated server**
(`2026-10-21-crossbow-uses-archery-plan.md`, its `## Verification` section). `scaleBow` dispatches
a type with no `BowArcheryScaling` row that is in `RadArchery.Crossbows` to `scaleCrossbow`,
**before** the `Perks.Archery == nil` guard, so a crossbow is restored even when the perk failed to
parse. The numbers come from the pure `RadArchery.crossbowAimingStats(type, level, on)`.

- **On: a mirror, not a bow row.** The four `AimingPerk*` are zeroed and the crossbow's **own**
  script terms are folded into the base: `HitChance = 50 + 4N`, `CriticalChance = 35 + 6N`, so
  Archery N gives exactly what Aiming N gives with the option off. Observed: Archery 0 / 5 / 10 →
  hit 50 / 70 / 90, crit 35 / 65 / 95, perk modifiers 0, range 40.
- **The 95 cap does not bite.** `min(HitChance, 95)` is taken before the modifier
  (`CombatManager.java:2682-2683`, `MAXIMUM_START_TO_HIT_CHANCE`, `combat/CombatConfigKey.java:28`);
  the folded base tops out at 90 < 95, so the clamp is the identity and the mirror is exact.
  `bow-balance-test.lua` fails if a retune pushes `HitChance + 10 × AimingPerkHitChanceModifier`
  past 95. Crit reaches 95 at N = 10 and the engine clamps it to 90 (`IsoPlayer.java:3978`), as it
  does for Aiming 10.
- **Range: zero bonus, and `MaxRange` is never written.** The crossbow's
  `AimingPerkRangeModifier` is 0 and its `MaxRange 40` is already the cap, so the mirror is zero;
  range keeps going through `launcherRange` (`crossbow.md`). The test pins the range modifier at 0,
  so a script that gains one fails until the fold grows a range term.
- **Off: the script's values are written back, every tick.** Reset-then-apply, as for bows:
  `HitChance 50`, `CriticalChance 35`, `AimingPerk*` 4 / 6 / 0 / 0.01. **This is load-bearing, not
  tidiness.** `HandWeapon.save`/`load` persist `hitChance`, `maxRange` and `minAngle` but neither
  `criticalChance` nor any `aimingPerk*` (checked in the jar). A crossbow folded to 90 keeps 90
  across save/load while its perk modifiers come back from the script, so with the option turned
  off and nothing restoring it the player would get 90 **plus** 4 × Aiming. Observed 2026-10-21:
  after an ON → OFF flip on a save, the crossbow read 50 again once equipped; OFF → ON mirrored
  within a tick.
- **What the fold cannot reach** is the same character-side list as for bows (above): an
  Aiming-trained character keeps its recoil, sway, sight-range and wind terms on the crossbow.
- **Client only, like the bow fold.** `SyncHandWeaponFieldsPacket` can carry the server's
  `hitChance` (50) to the owner after a cock or load (`SyncHandWeaponFieldsPacket.java:40-62`);
  the next tick re-applies the fold. On a
  dedicated server the client's hit chance mirrored Archery, so it reads the server's option.

**Reading the numbers in game:** `print` from the debug Lua console showed nothing on 2026-10-21;
an on-screen `getPlayer():Say(...)` of e.g. `getPrimaryHandItem():getHitChance()` is what worked.

## Writing the three fields

**Reset-then-apply every tick.** `scaleBow` recomputes from the registry base rather than
accumulating, so unequipping, de-levelling or a debug level change always restores cleanly.

`setHitChance` takes an **int** (`HandWeapon.java:1547`), hence the `math.floor`.

**The nocked arrow's flat `hitBonus` is applied here and nowhere else.** It is read fresh every
tick rather than cached, because the player can nock a different arrow at any time. Adding it to
the *base* rather than to a perk modifier puts it under the 95 clamp above, so on a bow already at
the cap it does nothing — expected: it is meant to matter early and on the carved bows. An accuracy
term in `RadArcheryBow.lua` instead would have the two handlers fighting over `HitChance` on
alternating ticks.

### Scaled values persist on the item — known, accepted, cosmetic

`HandWeapon` serialises `maxRange` and `hitChance`, so a bow scaled at Archery 10 keeps e.g. 105 /
31 across save/load and in the inventory until the next `OnEquipPrimary`/`Secondary` or
`OnPlayerUpdate` tick recomputes it. A stashed bow's tooltip can therefore show already-scaled
values, and a nil `Perks.Archery` does **not** leave an already-scaled bow at its base stats — it
freezes at whatever was last applied. This self-corrects the moment the bow is next equipped; no
restore-on-unequip path is planned.

## Interaction with the nocked arrow, checked

When `RadArcheryNockedArrow.lua` puts the display arrow in the off-hand, that also fires
`OnEquipSecondary`, so this handler runs `scaleBow` on the arrow item too — but
`RadArchery.BowArcheryScaling[item:getType()]` is nil for `NockedArrow{Wooden,Hunting}`, so it
returns before touching any field, and `onPlayerUpdate` only ever reads `getPrimaryHandItem()`,
never the off-hand. `RadArcheryAiming.lua` and `RadArcheryBow.lua` write disjoint weapon fields
(accuracy vs. damage/ammo), which is why both can tick every frame on the same bow instance
without interfering.

## What to verify by hand

**`archery-skill-audit.py` was retired on 2026-09-01** (the banner at the top of this page); the
list below was its checklist and is now yours. **Every one of these failures is silent at runtime**,
which is exactly why it is written down.

Drift between `RadArchery.BowArcheryScaling` and the bow scripts' `HitChance` / `CriticalChance` /
`MaxRange` / `AimingPerk*` fields. The crossbow's three duplicates (`CrossbowHitChance`,
`CrossbowCritChance`, `CrossbowAimingPerk`) against `Crossbow_Standard.txt` are **not** manual:
`bow-balance-test.lua` pins all of them, and fails on a crossbow `BowArcheryScaling` row. Then check `perks.txt` parses with all ten XP levels and `parent = Firearm`, `sandbox-options.txt`
declares `MultiplierConfig.Archery` with `page = Character`, `IG_UI.json` has both
`IGUI_perks_Archery` (the skill's name in the panel) and `IGUI_perks_Archery_Description` (its
hover tooltip — `ISSkillProgressBar.lua:78` appends it with `getText`, so a missing key prints the
raw key; the optional per-level `..._Description1`..`10` lines use `getTextOrNull` and may be
absent), and `Sandbox.json` has `Sandbox_Archery`. Confirm `RadArcheryXP.lua` does **not** register
on `OnWeaponHitCharacter`, **does** register on `OnHitZombie`, and never calls the ambiguous static
`IsoPlayer.isLocalPlayer(x)`. Finally check each arrow's recovery sandbox option — presence,
`type = integer`, all three of min/max/default, `page = RadArchery`, both translation keys, and
that the option default matches the registry's `recoverChance`.

Note `perks.txt`, `sandbox-options.txt` and the translation JSONs load at startup only —
`/reloadlua` does not re-read them.
