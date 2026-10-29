---
paths:
  - "42/media/registries.lua"
  - "42/media/scripts/characters/**"
---

# Archery traits — Amateur Archer and Bowyer

Two selectable, stackable, non-profession character-creation traits, added 2026-10-08 and
verified in SP and on a dedicated server (twin) the same day. Defined in
`42/media/scripts/characters/RadArcheryTraits.txt`; ids registered in `42/media/registries.lua`.

| Trait | Id | Cost | `XPBoosts` | Icon (`Texture =`) |
|---|---|---|---|---|
| Amateur Archer | `radarchery:amateur_archer` | 4 | `Archery=2` | vanilla `trait_target_shooter.png` |
| Bowyer | `radarchery:bowyer` | 4 | `Archery=1;Fletching=1` | vanilla `trait_hiker.png` |

A positive `Cost` is a good trait; the creation menu shows it as −4 (vanilla `base:hiker` is
`Cost = 5`). No `MutuallyExclusiveTraits`, no `GrantedRecipes`, no profession, no sandbox option,
and **no combat effect** — the only lever is the starting level and the XP boost. Starting Archery
does feed the normal Archery-level scaling (hit, range, nock speed); that is the skill working, not
a trait effect. Fletching 1 unlocks nothing (the craftable bows gate at 4 and 7).

**Trait ids are frozen once saves exist.** A character stores its traits by id; there is no alias.

## Registration is required — the script block alone NPEs

`CharacterTrait = <id>` resolves through `Registries.CHARACTER_TRAIT.get(...)`, a plain map get
that returns **null** for an unregistered id (`CharacterTraitDefinitionScript`, jar). The null
reaches `CharacterTraitDefinition.<init>`, which calls `getName()` on it: a NullPointerException at
**script parse**, and the trait never exists.

- `CharacterTrait.register(id)` is public and **namespaced only**: `RegistryReset.createLocation`
  throws for `base` (`registerBase` is private). Hence `radarchery:`.
- It runs from `registries.lua`, which `ModRegistries.init` executes before `ScriptManager.Load`
  on the client **and** the dedicated server — same file and same pattern as the `AmmoType`,
  `ItemTag` and `ItemBodyLocation` registrations. `Registry.register` throws on a duplicate, so
  each call appears exactly once and is never guarded.
- The ids live once as `RadArchery.AmateurArcherTraitId` / `RadArchery.BowyerTraitId`; the script
  cannot read Lua, so it spells the same strings. **Change both or neither.**
- **MP:** the client sends trait ids in `CreatePlayerPacket`; the **server** runs `applyTraits`
  and silently skips an id it has not registered. **Discriminating signal:** a character created
  with a trait that spawns at Archery 0 / Fletching 0 means the server did not run
  `registries.lua` (or runs an older copy of the mod).
- `XPBoosts` names perks by `perks.txt` name. `CustomPerks.init` runs first on both hosts, but an
  unknown perk name is **silently dropped** — a `perks.txt` that fails to parse kills the boost
  with nothing in the log. The `[RadArchery] Skill books registered` lines prove it parsed.

## Icons — vanilla art through `Texture =`

`CharacterTraitDefinition.<init>` builds `media/ui/Traits/trait_<getName() lowercased>.png`, where
`getName()` is the id **path** (`amateur_archer`), and falls back to `trait_generic.png` —
**which does not exist in the install**, so with neither the texture is null. A null-texture trait
still appears and works in character creation, but the **in-game Character Info trait row and the
admin stats panel skip traits without a texture** (`ISCharacterScreen.lua:580`,
`ISPlayerStatsUI.lua:684`).

The script's `Texture = <path>` key overrides that lookup (`setTexture(getSharedTexture(value))`).
Both traits point at **vanilla** icons; the mod ships no trait PNG and no `ui/Traits/` folder.
`trait_hiker.png` is not a loose file — it lives in `UI2.pack` — and the plain
`media/ui/Traits/trait_hiker.png` path still resolves (vanilla Hiker loads through the same call;
verified in game). Custom art would mean an **18x18 8-bit RGBA** PNG (13 of the 16 loose vanilla
trait icons; drawn at file size, never scaled) — not the 32x32 of `models-and-icons.md`, which is
for item icons. A dedicated server loads no texture; harmless.

## The XP rule — Archery and Fletching DIFFER, on purpose

`IsoGameCharacter.applyTraits` sums every trait's boost per perk, sets the starting level, and
stores `min(3, total)` in the descriptor's XPBoostMap. `AddXP` with the boost on then scales by
map **0/absent → 0.25, 1 → 1.0, 2 → 1.33, 3 → 1.66**.

| Pick | Archery / Fletching start | Archery map | Fletching map |
|---|---|---|---|
| none | 0 / 0 | 0 | 0 |
| Amateur Archer | 2 / 0 | 2 | 0 |
| Bowyer | 1 / 1 | 1 | 1 |
| both | 3 / 1 | 3 | 1 |

- **Archery is gated.** `RadArchery.archeryXpAmount` multiplies by 4 only when
  `getPerkBoost(Perks.Archery) == 0` (`archery-skill-xp.md`), so boost 1 lands the authored value,
  boost 2 lands 1.33x, boost 3 lands 1.66x. Measured: both traits, nock +0.415, hit +1.328.
- **A crossbow award inherits both boosts** when `CrossbowUsesArchery` is on (`crossbow.md`): the
  boost is keyed on the perk, not the weapon (`IsoGameCharacter.java:18125`), so no code was
  needed. Observed 2026-10-21 with Amateur Archer.
- **A slingshot with `SlingshotUsesAiming` on earns no Archery at all** (`slingshot.md`), so the
  Archery boosts never apply to it; its Aiming XP follows the character's Aiming boost like a
  firearm's. A marble load pays nothing in either mode, so the measured nock gain above is a bow's.
- **Fletching is not gated.** Every Fletching `xpAward` and the Arrow Repair award are authored at
  4x the landed value with no boost check (`arrow-crafting.md`), so a Bowyer lands **4x** an
  unboosted character: Fletch Shaft +15 vs +3.75, Make Fletching +10 vs +2.5, repair +6 vs +1.5.
  That is the engine's ordinary boosted-vs-unboosted gap, accepted by design. No trait combination
  reaches Fletching 2.

**Rejected:** moving Fletching XP to a Lua `OnCreate` award with a boost gate. The engine's
exclusion lists have no lever, `XpAward.getAmount()` is an int (3.75 cannot be authored), and
compensating through `Events.AddXP` is the banned phantom level-up.

## Translations

`UIName`/`UIDescription` keys are `IGUI_RadArchery_Trait*` in `IG_UI.json` (`translations.md`):
`Translator` routes `IGUI_` to the `igui` map and `UI_` to a `UI.json` this mod does not have.
Labels resolve **once at script parse**, so a language switch needs a restart.

Everything here — registries, the script, translations — loads at startup: **full restart**,
never `/reloadlua`. Plan: `2026-10-08-archery-traits-plan.md`.
