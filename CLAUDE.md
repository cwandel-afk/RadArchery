# CLAUDE.md — RadArchery Reforged

Standalone Project Zomboid **Build 42** archery mod (id: `RadArcheryReforged`, folder still `RadArchery`) — bows, arrows, arrow
crafting and a custom Archery skill. No dependency on RadGunMod. Item IDs stay in `module Base`.

Ships 8 bow items (3 carved, 2 craftable Fletching-gated, 2 compound, each rolling one of 8
cosmetic colours at spawn, and the loot-only Manufactured Recurve, rolling one of 4), 11 arrows plus
their 10 Broken counterparts (2026-09-20 — a lost recovery roll now breaks an arrow rather than
losing it; the Firecracker Arrow shares the Fletched one), repaired through the right-click Arrow Repair Modal rather than a recipe (2026-09-29), seven
arrowhead crafting materials (stone/bone/metal added 2026-09-01; bodkin/broadhead added
2026-09-02 behind a forge-gated Blacksmithing tier; the two manufactured heads, Bullet Point and
Broadhead Carbon, added 2026-09-21), the loot-only pre-fletched Carbon Arrow Shaft and the five sealed packs that carry
that chain (4 tip cases + the Carbon Arrow Shaft Pack), the Leather Quiver and three recipe
magazines (The American Bowyer, 2026-09-16; the third, Special Delivery, 2026-10-06). The 2026-09-21 carbon pair are the strongest arrows in
the mod, craftable only from loot, and `pinpointCarbon` was nerfed to 2.0/2.6 to seat them — leaving
`broadhead` and `pinpointCarbon` a deliberate tie (`bow-damage-model.md`).
**2026-09-22 added the craftable bow ladder** — `Base.RadRecurveBow` and `Base.RadHornBow` plus
their two intermediates, the first bows gated on **Fletching** (4 and 7) and the first to sit in
the Fletching tab. Horn deliberately ties the light Compound on damage and pays for it in strain.
The same change retuned Carving's carved line to **no gate / 3 / 5**, raised every Fletching XP
award (a complete arrow is now ~36–42 XP, up from ~17–20), and established that **new `Base.*` ids
are prefixed `Rad`** (`mod-inventory.md` — recipe names are not, and the rename surface spans six
registry tables). No
crossbow — it was removed and cannot be restored by reverting a commit.
Quivers were also cut before v1; the Leather Quiver added 2026-08-19 is a **rebuild**, not that
code revived — see `memory-project-history.md`.
**2026-10-01 this repo became RadArchery Reforged** (`RadArcheryReforged`, 2.0, new saves only).
The original `RadArchery` (Workshop `3775407541`) is frozen forever at 1.9.1 (`9cee394`) as a static
copy with no link to this repo, and the 1.9.1 load-time notice was removed rather than reworded —
the Workshop listing carries that message now (`memory-project-history.md`).
**2026-10-02 the Reforged naming cleanup put `Rad` on every `Base.*` id**, along with their
AmmoType strings, sandbox keys, `BowArrows` keys and `Tooltip_<Id>` keys. `TippedCarvedArrow`
became `RadMetalTippedArrow` ("Metal-Tipped Arrow"), the one display-name change. The
`CarbonHuntingArrow` id freeze is lifted **here only** (it is now `RadPinpointCarbonArrow`); the
frozen 1.9.1 mod keeps every old id. This was free only because Reforged had no saves yet: a
`Base.*` id has no alias, so **any id rename after release breaks saves**
(`2026-10-02-reforged-naming-cleanup-plan.md`, `mod-inventory.md`). The same change deleted the
retired `bow-strain-audit.py`/`bow-strain-test.lua` from `tools/`.
**2026-10-06 added the Firecracker Arrow** (`Base.RadFirecrackerArrow`), the first **special
arrow**: a Fletched Arrow rigged with a firecracker, taught only by a third magazine, nocked only
with a lighter or matches carried. Where it stops the SP host or the server builds the vanilla
firecracker `IsoTrap` — `place()` on a server, because a bare `triggerExplosion()` there is
**silent** — spends one igniter use, and always leaves a Broken Fletched Arrow. The third magazine
took every `MAGAZINE_SHARE` from 0.03 to 0.02 to stay under the 25% book-list cap
(`firecracker-arrow.md`).
**2026-10-06 collapsed the sixteen compound colour items into two**, `Base.RadCompoundBow` and
`Base.RadHeavyCompoundBow` (21 bow items -> 7): one script per tier with eight `model` blocks, the
colour rolled per instance through `WeaponSpritesByIndex` / `WorldStaticModelsByIndex` /
`IconsForTexture`, saved with the bow and seen by other players. The colour-index order is frozen
once saves exist; the sixteen old ids are gone, not aliased (`bow-color-variants.md`).
**2026-10-07 added the Manufactured Recurve Bow** (`Base.RadManufacturedRecurveBow`, 7 bow items
-> 8), a loot-only factory recurve built on the same pattern: one item, four colours (Camo, Carbon,
Purple, Yellow, frozen in that order) rolled at spawn. It ties Horn and the light Compound on
damage, sits between the crafted Recurve and the light Compound on range, hit, crit and nock, has
no let-off, and is repaired only by a second one. It is injected at 0.75x the light compound's
weight, capped on `PawnShopGuns` and `GunStoreRifles` where RadGunMod already crowds the 25%
combined limit. Files are `Bow_ManufacturedRecurve*`, not `Bow_Recurve*` — that stem is the
crafted bow (`mod-inventory.md`, `bow-color-variants.md`, `loot.md`).
**2026-10-08 added two character-creation traits**, the mod's first: **Amateur Archer** (cost 4,
Archery +2) and **Bowyer** (cost 4, Archery +1, Fletching +1), stackable. Their `radarchery:` ids
must be registered in `registries.lua` or the trait script NPEs at parse; icons reuse vanilla
Target Shooter and Hiker through `Texture =`. No XP code changed: Archery stays boost-gated, while
Fletching takes the engine's 4x for a Bowyer by design (`archery-traits.md`).
**2026-10-08 arrows lodge by body part**: `zombie:getHitReaction()` (fresh in SP and, via the hit
packet, on a server) picks head/arm/leg/torso, and the arrow lodges on one of 24 anchors that
`RadArcheryLodgeAnchors.lua` registers at runtime on both body models. Any failure falls back to
the old seven vanilla anchors for the session (`arrow-recovery.md`).

## Layout

```
42/media/          # all shipped game content
  scripts/         # item defs (.txt): ammo/ bows/ characters/ crafting/ fixing/ models/ sounds/
  lua/             # client/ server/ shared/ (incl. shared/TimedActions/ and shared/Translate/)
  AnimSets/player/ # animation graph nodes (.xml)
  anims_X/Bob/     # animation clips (Bob_Rad*)
  models_x/ textures/ sound/
  perks.txt registries.lua sandbox-options.txt
tools/             # offline audits — see below
```

**There is no `docs/` or `planning/` in this repo.** Both moved to the Obsidian vault on
2026-09-01 — see below.

## Where the documentation lives

Everything that is not a `.claude/rules/` page lives in an **Obsidian vault outside this repo**:

```
C:/Users/cwand/OneDrive/Documents/Obsidian Vaults/RadArchery
```

| Vault path | Was | Holds |
|---|---|---|
| `Documentation/` | `docs/` | `dev-setup.md`, `pipeline-stages.md`, `parity-allow-table.md`, `retired-audits.md`, `loot-table.csv`, `Discord/` |
| `Documentation/archive/` | `docs/archive/` | `workspace-CLAUDE.md`, the old multi-mod workspace guide |
| `Planning/imp. plans/` | — | **new plan and design docs go here** (`sherlock-stacktrace`'s only output) |
| `Planning/archive/` | `planning/` | the 22 dated design + plan docs written before the move |
| `Planning/templates/` | `planning/templates/` | `bug-report.md`, `feature-request.md` |
| `Releases/` | root `RELEASE-V*.md` | what shipped in each version |

**Two ways in, and they are not interchangeable.** The main session reads and writes it through
the `obsidian` MCP server, addressing notes by vault-relative path (`Documentation/dev-setup.md`).
**Subagents have no MCP tools** — they must use `Read`/`Bash` against the absolute path above.
`Planning/imp. plans` contains a space and a period, so quote it in any shell command.

The MCP route additionally needs Obsidian running with the Local REST API plugin; the filesystem
route always works. Since the vault is not in git, it is **not** covered by this repo's history —
it lives in OneDrive and is backed up by that alone.

Rule pages stay in `.claude/rules/` and are **cited by bare name** (`loot.md`), never by path —
`comment-audit.py` enforces that. The same convention applies to vault docs cited from shipped
code: `2026-08-24-prone-bow-design.md`, not its folder.

## Essential commands

**No build step.** Symlink/copy into `ProjectZomboid/mods/`, enable, spawn via the debug spawner
(`` ` ``), check `%USERPROFILE%\Zomboid\console.txt` for parse/Lua errors.

**Setting up a new box?** The vault's `Documentation/dev-setup.md` is the onboarding guide — prerequisites, why the
clone location is load-bearing, wiring the audits to a Project Zomboid install that is not on
`D:\`, the decompile and the jar, and the MP twin.

**The audit set is CLOSED, and deliberately small.** On 2026-09-01 it was cut from 36 tools to
14. An audit earns its place only if the thing it guards, when broken, stops **core
functionality** -- equip → nock → fire → recover → craft, the items existing at all, and loot
distribution. Flavor and polish (the Archery skill, skill books, the quiver, repair, strain,
icons, translations, animations, prone) are **not** audited: when they break the mod still
plays, and the tools cost more to maintain than the failures they prevent. **Do not write new
audits, and do not extend an existing one to cover a non-core concern** -- write the rule down
in `.claude/rules/` instead. The vault's `Documentation/retired-audits.md` records what was
removed, where each one's knowledge went, and the three checks that are now manual.

| Command | Checks |
|---|---|
| `python tools/tracer-config-audit.py` | every AmmoType is script-declared (else firing crashes) |
| `python tools/comment-audit.py` | shipped comments -- the `//` / unpaired `/*` that drop a whole script file at parse time, plus block/line length and bare doc names. **Blocks a release on both** since 2026-09-04, when the Lua backlog was cleared and `sync-workshop.ps1` moved to `--all`. `/cleanup-comments` clears them |
| `python tools/arrow-selection-audit.py` | the nock path, and the rack door `x` opens into it (catches MP-only silent failures) |
| `python tools/bow-reload-audit.py` | the nock-speed table -- roster, agreement with the `BowStrain` ladder, and that the derived clip speed stays watchable |
| `luajit tools/bow-reload-test.lua` | the nock curve and its corners -- 1.55 s at Archery 0 with a heavy compound, 0.62 s at Archery 10 with a crude bow |
| `python tools/reload-timing-audit.py` | server nock/un-nock timers still match the bow clip, and neither re-divides by `ReloadSpeed` |
| `python tools/shot-ammo-sync-audit.py` | the client spends its own arrow on the shot -- else a bow that loses condition is unreloadable for the session (MP only) |
| `luajit tools/shot-ammo-sync-test.lua` | replays the two-host packet order behind that bug, with and without the fix |
| `luajit tools/loaded-arrow-test.lua` | `RadArchery.loadedArrow` -- the nocked state itself |
| `luajit tools/recover-chance-test.lua` | `RadArchery.getRecoverChance`, and the missed-arrow break chance, walk and landing step |
| `luajit tools/arrow-recovery-test.lua` | where the recovered arrow ends up, in all three deployments -- the hit-reaction to body-part mapping and its torso fallback, the 24-anchor registrar (both naming layers, no duplicate adds), the guarded fall-back to the vanilla anchors, the occupied-slot fallback, and the ground drop's `[0,1]` offset and object-not-string overload contract; plus where a missed shot lands (walls, low fences, windows, upper floors), the miss command in all three deployments, and the once-per-shot decide step |
| `python tools/muzzle-attachment-audit.py` | every bow's `muzzle` aims down the bore (else hits are culled before damage) -- including every `WeaponSpritesByIndex` model, and that the by-index lists are the same length |
| `luajit tools/loot-audit-offline.lua` | loot injection + combined weight with RadGunMod, and that a skill book is reachable in every camping/fishing/hunting store and library |
| `luajit tools/loot-sandbox-scaling-test.lua` | the five sandbox loot percent sliders — the multiplicative math and that every category reaches all four injection roots (container, vehicle, outfit, books) |
| `python tools/parity-audit.py` | this mod has not drifted from its MP test twin (see below) |
| `powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1` | stages the Workshop upload — run before every upload. Gates on the comment audit, the description length and **`preview.png` being a square 256 or 512 PNG under 1000KB**, which is all the game's uploader accepts (`release-and-workshop.md`) |

**Risky bow, model-attachment and animation changes are developed in the sibling mod
`RadArcheryMPTest`, tested on a real MP server, and only then ported here** — those bugs only
reproduce with a server and a full restart, since scripts parse at startup only. **The two mods
must never be enabled together** — they define the same `Base.*` item IDs and the same Lua
globals, so testing the twin means disabling this one first. **Run
`python tools/parity-audit.py` before starting a fix, not just after.** The failure mode is
silent: the two trees drift and the next fix gets developed against a stale baseline. That has
already happened once — the muzzle fix was ported here for all 19 bows while the twin kept the
broken offsets on 18 of them, so any bow but `CompoundBowBlack` would have been "MP tested" with
its hits still culled. The audit's `ALLOW` table is the list of files that are *supposed* to
differ (mod identity, the Workshop listing and upload script, local Claude settings); everything
else differing is a missed port.

**`/reloadlua` takes a filename; a bare `/reloadlua` is a silent no-op.** Use
`/reloadlua "RadArcheryBow.lua"`; `/reloadalllua` re-runs everything. **Neither reloads scripts,
`perks.txt`, `sandbox-options.txt` or translations** — those parse at startup only, so testing
them needs a full restart.

**Server-side Lua does not run at the main menu.** `lua/server/` files execute on world load, so
their `print` output reaches `console.txt` only once you are in-game — deep in the file, among the
`WorldGen` warnings.

## The development pipeline

Three slash commands drive the same five agents through the same five stages, across **two
sessions**. `/fix-bug <report.md>` and `/new-feature <request.md>` run Stages 0-2 and stop at the
plan doc; you then **clear context** and run `/implement-plan <plan>.md`, which owns Stage 3 and
Stage 4. Write the input from the vault's `Planning/templates/bug-report.md` or
`feature-request.md`; they exist because input quality decides whether Stage 0 is one question or
five.

| Stage | Agent | Does |
|---|---|---|
| 1 | `decompiled-zomboid-explorer` | locates engine + vanilla content, cited `File.java:line` |
| 1 | `radarchery-mod-explorer` | locates this mod's files, tables and rule pages |
| 1 | `mod-conflict-explorer` | locates collisions in **named** third-party mods — never sweeps |
| 2 | `sherlock-stacktrace` | proves the cause / finds the lever, writes the plan doc |
| 3 | `radarchery-implementer` | executes the plan, runs the audits, ticks the boxes |

**The vault's `Documentation/pipeline-stages.md` holds the half the commands share** — Stage 3, the hand-back, the
`## Verification` record and the hard rules. `/fix-bug` and `/new-feature` keep only what differs:
how the work is scoped, which locator is asked what, and what `sherlock-stacktrace` must prove
before it plans.

Four things the pipeline is built around, all of them earned:

- **The plan file has to stand alone, because the session that executes it is cold.** Stages 0-2
  are the expensive half of a context window and none of it is needed to implement — so the root
  cause or approach with its citations, the constants, the deployment split and the per-task
  verification all live in the plan doc rather than in the conversation.

- **`/fix-bug` and `/new-feature` are skippable, and skipping is stated rather than silent.** A plan
  doc for a one-line recipe fix is how a process gets abandoned instead of used; each carries its own
  three-part test for going straight to the work.
- **Nothing is finished until a `## Verification` section exists in the plan doc.** The implementer
  cannot run the game, so it hands in-game tasks back un-ticked — that record is what ticks them and
  what releases the documentation task (and, for a feature, the release tail).
- **Every stage summary ends with a `Checkpoint:` line**, proceeding or concern. It is a required
  output field rather than a reflective instruction, because the stage that feels least worth
  checkpointing is the one already running on momentum.

## Conventions

- **Documentation lands LAST, after the change is verified in game.** Write the code, the
  audits and the tests; test it in a real session (and on a real server where the change
  touches one); only then write the `.claude/rules/` page, the `CLAUDE.md` rows and the
  cross-links. Documentation written against unverified behaviour describes what was
  intended rather than what shipped, and the two are hardest to tell apart precisely where
  it matters most: a rule page is trusted later as the record of how the engine actually
  behaved. Testing first also folds what the session taught into the page, instead of
  leaving it to be rediscovered. This is why an implementation plan puts its documentation
  task after its verification task, not before.
- **Asset and script files are named `<Class>_<Identity>[_<Variant>]`, and deliberately do NOT
  match their item IDs** (2026-09-23). The classes are `Arrow_`, `Tip_`, `Shaft_`, `Bow_`,
  `Pack_`, `Quiver_`, and one stem covers the script, mesh, world texture and icon —
  `Bow_Carved_Crude.txt` defines `Base.RadCrudeCarvedBow`. The `Rad` prefix belongs to **item
  IDs** only, never to a filename. A file holding many items keeps the `RadArchery` namespace
  instead (`RadArcheryArrowPacks.txt`). **Never build a path by concatenating an item ID** — two
  audits assumed stem == ID and broke; `bow-balance-test.lua:54-76` carries an explicit map, which
  is the pattern to copy. Model block names, `StaticModel`/`WorldStaticModel`/`WeaponSprite`,
  registry keys, AmmoType strings, recipe names and translation keys all still follow the **item
  ID**, so a sweep for an old filename stem is mostly false positives by design
  (`models-and-icons.md`, `mod-inventory.md`).
- **Ground every engine claim in the decompiled engine or shipped vanilla scripts**, never in
  another mod. Cite `File.java:line` when you rely on a behaviour. The decompile at
  `~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid` is older than the install — for
  anything load-bearing, check the jar with `javap -c -cp projectzomboid.jar <class>`.
- **Never reference or copy from the GaelGunStore mod.** Its assets do not exist here, so values
  borrowed from it resolve to nothing and break silently.
- **The worst failure mode in this codebase is a silent no-op that reports success.** Prefer an
  offline audit over verifying by playing; where an engine call's success can't be observed,
  confirm it by counting state before and after, not by its return value.
- **Linux dedicated servers have a case-sensitive filesystem; this dev box does not.** Anything
  the engine resolves through `ZomboidFileSystem.activeFileMap` is case-insensitive and safe, but
  paths the engine *builds* are not: `x_extends` / `x_include` in an AnimSet XML lowercases the
  whole path and `FileNotFound`s at server startup on ext4 while working perfectly here — both are
  banned (`animation-nodes.md`). **Nothing enforces this any more** — `graph-audit.py` used to
  fail on them and was retired on 2026-09-01, so `grep -rn "<x_extends\|<x_include" 42/media/AnimSets/`
  by hand whenever you touch an AnimSet XML; it must return nothing. Keep the `<`: the bare words
  also appear in comments that explain the ban, so a grep without it never comes back empty.
  Directory names walked literally must match vanilla's casing exactly: `media/AnimSets/player/<state>` is the only such
  path this mod ships (`AnimationSet.java:52`, `AnimState.java:75`).
- Behaviour is data-driven from `lua/shared/RadArcheryRegistry.lua`. Set `RadArchery.Debug = true`
  there for verbose logging and an automatic loot audit on world load.
- Lua is 5.1 (Kahlua). **Beware same-arity Java overloads** — this mod has lost a release twice to
  Kahlua silently picking the wrong one.
- Umbrella type stubs for the PZ Lua API: `library/Umbrella-42.17.0/library`.

## Detailed rules

Topic rules live in `.claude/rules/` and load when you touch the matching files:

**They stay here, and every page carries a `paths:` block.** A page without one loads on **every
turn** — invisible, and how three pages came to cost 8.4k tokens a turn until 2026-09-01. Do not
move them to the vault either: rule pages encode *traps* you would not know to search for, so
injection-on-touch beats retrieval-on-query; subagents have no MCP tools; and the vault is not in
git, so a page would stop versioning with the code it describes. The dividing line is that nothing
in `.claude/rules/` is a document you would sit down and read — vault docs are. **If rule loading
feels expensive, tighten the glob rather than moving the page**, and when you narrow one, check
what the old glob covered by accident and leave a cross-link: narrowing
`animation-variable-sync.md` off the AnimSet XML needed a pointer added in `animation-nodes.md`.

| Rule | Covers |
|---|---|
| `mod-inventory.md` | item roster and cross-cutting script invariants |
| `arrow-crafting.md` | the upgrade chain, recipe grammar traps, `Recipes.json` |
| `ammo-types.md` | tracer registrars — a missing one is a hard crash on fire |
| `arrow-nocking.md` | modData nocking, timed actions, arrow selection UI |
| `nocked-arrow-display.md` | the off-hand display arrow |
| `arrow-recovery.md` | lodging arrows in zombies by body part (the hit reaction, the 24 runtime anchors, the guarded vanilla fallback), sandbox recovery chances, and where a missed shot lands |
| `firecracker-arrow.md` | the Firecracker Arrow -- the per-deployment `IsoTrap` lever, why a server needs `place()`, the ignition gate at nock and spend at impact, and the shared Broken twin |
| `archery-target.md` | the buildable target -- our own raycast, the server re-check, arrows lodged as world items, and moving it (tile properties only) |
| `bow-back-attachment.md` | `AttachmentType = Rifle` and back-slot fit |
| `muzzle-attachment.md` | the `muzzle` block — it controls hit registration, not visuals |
| `muzzle-flash.md` | putting the gunshot light out — and why the arrow tracer cannot be one |
| `bow-color-variants.md` | one item, many colours -- the by-index lists, the frozen colour order, and adding a colour |
| `bow-repair.md` | the `fixing` blocks -- why every block holds exactly ONE fixer |
| `item-tags.md` | the `Tags` field -- a closed registry, and the recipe that ate our arrows |
| `models-and-icons.md` | model blocks, and why icons must be exactly 32×32 |
| `animation-nodes.md` | node naming and how selection *actually* ranks |
| `animation-variable-sync.md` | why a node condition that works in SP shows vanilla anims to everyone else in MP |
| `animation-masking.md` | the hand-mask collision surface with other mods |
| `animation-clips.md` | clips, anim variables, limping, sound |
| `archery-skill-xp.md` | the perk and XP interception |
| `archery-traits.md` | the two creation traits -- why the ids must be registered, the vanilla icons, and why Archery and Fletching XP follow different boost rules |
| `archery-skill-aiming.md` | the per-weapon Aiming replacement |
| `muscle-strain.md` | bows tiring the arms -- and why `StrainModifier = 0` is the whole lever |
| `bow-anim-health-check.md` | detecting that our own clips never loaded -- and falling back before the archer freezes |
| `reload-speed.md` | how long a nock takes -- and why the table is in milliseconds rather than multipliers |
| `lethal-stealth.md` | the Lethal Stealth integration surface — prone, and what its API does not reach |
| `quiver.md` | the Leather Quiver -- the accept function, stowing, and the worn arrow bundle |
| `loot.md` | distribution injection |
| `translations.md` | the JSON translation files |
| `release-and-workshop.md` | Workshop staging and git facts |
| `skill-books.md` | the five Archery books -- the string join, the ladder, and why they ship no art |
| `bowyer-magazines.md` | the three recipe magazines -- why every Fletching recipe carries a gate pair, the Fast-recipe generator, and testing with Know All Recipes off |
| `archery-handbook.md` | the in-game reference panel -- live stats, the uncached `require`, and the keybind |
| `memory-project-history.md` | what was removed/renamed/rebuilt, and why |

The vault's `Documentation/archive/workspace-CLAUDE.md` is the old shared multi-mod workspace
guide, kept for its
cross-mod notes. It describes `Zomboid/mods/`, not this repo — read it only when you need
RadGunMod context.
