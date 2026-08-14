---
paths:
  - "42/media/lua/server/RadArcheryXP.lua"
  - "42/media/perks.txt"
  - "42/media/sandbox-options.txt"
  - "tools/archery-skill-audit.py"
---

# Archery skill — the perk and its XP

A custom ten-level perk declared in `42/media/perks.txt`, the only entry point the engine offers
(`CustomPerks.init` reads `<mod>/<version>/media/perks.txt`, `CustomPerks.java:25-42`, then
publishes it to the Lua `Perks` table, `:64-71`). `parent = Firearm` is what groups it beside
Aiming and Reloading — `ISCharacterInfo.loadPerk` buckets by `getParent()`. XP persists by perk id
with no save code (`IsoGameCharacter.java:18316`).

**It fully replaces Aiming for bows**, in two halves. This file is half (1); half (2) is
`archery-skill-aiming.md`.

## (1) Intercepting vanilla's ranged XP

`lua/server/RadArcheryXP.lua` removes vanilla's `xpUpdate.onWeaponHitXp` listener and registers a
wrapper: bows award Archery, everything else is delegated to the original function untouched.
Vanilla awards ranged XP from **Lua**, not Java — `XP.AddXP(HandWeapon, int)` is `@Deprecated` and
empty (`IsoGameCharacter.java:18309`) — which is the only reason this is interceptable. Do not
"simplify" it to subtracting the Aiming XP back: vanilla's award can cross a level threshold and
fire `LevelPerk` plus the level-up sound (`:18239-18250`), so a compensating negative award
produces a phantom Aiming level-up on every bow hit near a threshold.

**The wrapper no longer awards anything** — it only suppresses vanilla's Aiming award for bows and
keeps the favourite-weapon counter.

**The award lives on `OnHitZombie`** (`installHitHook`), and the split from the `OnWeaponHitXp`
wrapper is deliberate: `OnWeaponHitXp` does **not** fire for every arrow that damages a zombie. On
a failed hit-chance roll, `FirearmUseDamageChance` at its default of 2
(`SandboxOptions.java:247`) makes `CombatManager` bypass the `continue` at `:728` and set
`ignoreHitCountDamage`; it still calls `hitObject.Hit(...)` at `:1101` with damage intact
(`bIgnoreDamage |= ignoreHitCountDamage` only lands at `:1177`, after the fact), while the XP
trigger at `:1109` is gated on `!ignoreHitCountDamage` and skipped. So roughly half of all bow
kills awarded nothing. `OnHitZombie` fires at the very top of `IsoZombie.Hit`
(`IsoZombie.java:1363`), before the `super.Hit` that resolves damage and before `avoidDamage` /
the `WeaponHitCharacter` hook can zero it — so it is the literal "an arrow connected" signal,
which is what players asked for. **Zombies only, deliberately: bow hits on animals and NPCs no
longer train Archery.**

**The award sat on `OnWeaponHitCharacter` until 2026-08-11 and never fired once in the shipped
v1.0**, because its guard called the STATIC `IsoPlayer.isLocalPlayer(wielder)` — overloaded at the
same arity on `(IsoGameCharacter)` (`IsoPlayer.java:6552`) and `(Object)` (`:6556`). **That is the
same Kahlua overload shape that made `ItemContainer.AddItem` silently add nothing here**, and it
is now the second time it has cost this project a release. Use the arity-0 **instance**
`isLocalPlayer()` (`:6538`), which is not declared on `IsoGameCharacter` at all, so a non-player
wielder falls out on a nil check rather than a dispatch.

Removal is by stored reference (`RadArchery._xpWrapper` / `_xpDamageHook`), never a boolean guard,
because reloading vanilla's `XpUpdate.lua` re-adds its listener — a guard that made us skip would
leave both registered and double every gun's Aiming XP. (Reloading it takes
`/reloadlua "XpUpdate.lua"`; a bare `/reloadlua` cannot do this.)

## The rate

**`ARCHERY_XP_PER_HIT` is the value that LANDS, not the value passed to `addXp`.** It is `0.8` per
connecting hit below Archery 5, retuned from 1.35 on 2026-08-11 after in-game testing. **Change
that one constant and nothing else.**

The distinction is load-bearing: `AddXP` sets `mod = 0.25` for any perk absent from the
descriptor's XPBoostMap (`IsoGameCharacter.java:18169-18171`, exempting only
Sprinting/Fitness/Strength), and **nothing in the game can ever put Archery in that map** — only
professions populate it (`SurvivorDesc.java:151`). So the handler multiplies by **4** to cancel the
quartering exactly, and hands `addXp` 3.2 to land 0.8. The ×4 is gated on `getPerkBoost(...) == 0`
so it never stacks on a real boost. Above Archery 5 the award is **divided** by 2.7, mirroring
vanilla's ranged shape where that bonus applies only below level 5 (`XpUpdate.lua:79-83`) —
written as a division so the constant stays the literal landed value at the levels players
actually occupy.

**0.8 deliberately gives up vanilla parity:** the old ×0.5 existed because we award on every arrow
that CONNECTS while vanilla awards only on arrows passing the hit-chance roll, so halving kept the
rate per arrow *fired* equal to a firearm's. At 0.8 it is about 0.59× vanilla. That is a chosen
balance decision. Player-facing rate tuning belongs in the `MultiplierConfig.Archery` sandbox
slider.

## `sandbox-options.txt` is load-bearing

`AddXP` dereferences `getOptionByName("MultiplierConfig." + perk)` with no null check
(`IsoGameCharacter.java:18212`), so without a `MultiplierConfig.Archery` option every Archery XP
award NPEs on a game with the global XP multiplier toggle off. That option's **`page = Character`
is separately load-bearing, for the UI rather than the crash**: `ServerSettingsScreen.lua:5135`
adds a custom option to the settings screen only when `getPageName()` is non-nil, so a page-less
option registers fine — NPE closed, nothing crashes — while rendering no slider at all.
`Character` is the vanilla page holding the XP multipliers (`:4966-5036`), and custom options
append, so Archery lands after Glassmaking. Its label resolves through
`Translator.getText("Sandbox_" + shortName)` (`SandboxOptions.java:1367`) where `shortName` is the
segment after the dot (`:1341-1342`), hence `Sandbox_Archery` in `Translate/EN/Sandbox.json`.

Custom perks also always train at 0.25× — the same rate Aiming trains at for a character with no
firearm profession.

**Audit:** `python tools/archery-skill-audit.py` fails on `Events.OnWeaponHitCharacter.Add`, on a
missing `Events.OnHitZombie.Add`, and on the ambiguous static `IsoPlayer.isLocalPlayer(x)`. Full
coverage is in `archery-skill-aiming.md`.
