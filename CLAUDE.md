# CLAUDE.md — RadArchery Restrung

Standalone Project Zomboid **Build 42** archery mod (id: `RadArcheryRestrung`, folder still `RadArchery`) — bows, arrows, arrow
crafting and a custom Archery skill. No dependency on RadGunMod. Item IDs stay in `module Base`.

**This is RadArchery Restrung** (`RadArcheryRestrung`, Workshop `3828438336`, 2.0, new saves only;
called RadArchery Reforged, `RadArcheryReforged`, until 2026-10-27). The original
`RadArchery` (Workshop `3775407541`) is frozen forever at 1.9.1 (`9cee394`) as a static copy with no
link to this repo; nothing here ships into it.

**What ships:** 8 bow items — 3 carved (Carving: no gate / 3 / 5), 2 craftable on **Fletching** 4
and 7 (`RadRecurveBow`, `RadHornBow`, plus their intermediates), 2 compounds rolling one of 8
colours, and the loot-only `RadManufacturedRecurveBow` rolling one of 4. 11 arrows plus 10 Broken
twins (a lost recovery roll breaks an arrow; the Firecracker Arrow shares the Fletched one's),
repaired through the right-click Arrow Repair Modal. Seven arrowhead materials (bodkin/broadhead
behind a forge-gated Blacksmithing tier), the loot-only Carbon Arrow Shaft and its five sealed
packs, the Leather Quiver, three recipe magazines and two creation traits. One loot-only,
rifle-posed **crossbow** (`RadCrossbow`, cock then load) firing 11 bolts with 10 Broken twins --
not a bow, no Archery unless the `CrossbowUsesArchery` option is on (`crossbow.md`). The bolts draw their own meshes everywhere, and the loaded
bolt shows on the crossbow's rail to every player. An interrupted cock shows "Not cocked" over the
player, behind an Options -> Mods tick box (default on). A fourth, standalone magazine, the
lootable *Unidentified Flying Bolts* field guide, is no recipe magazine: read once, the crossbow
cocks in 0.65x the time for good (`crossbow.md`). One loot-only **slingshot** (`RadSlingshot`) on
the bow path, firing loot-only marbles (also in 20-marble pouches), harder loot-only steel ball
bearings (also in 20-bearing packs) and weaker rocks chiselled from a vanilla Stone, all three landing
on the ground, never in a zombie, recovered 80 / 90 / 60%: Archery, or Aiming behind `SlingshotUsesAiming` (default off), its own aim, strafe
and release poses, Drawn while aiming and Rest otherwise, hip holsters only
(`slingshot.md`, `slingshot-drawn-look.md`). It also fires loot-only **shotgun primers** (also in
20-primer packs, found only where guns and gun ammo are) that do next to no damage and go off with
one bang wherever they stop, leaving nothing (`shotgun-primer.md`).

**Standing rules from past changes:**
- **Every `Base.*` id is prefixed `Rad`; recipe names are not** (`mod-inventory.md` — the rename
  surface spans six registry tables). **A `Base.*` id has no alias, so any id rename after release
  breaks saves.**
- **A bow colour is rolled per instance on one item**, through the by-index fields; the
  colour-index order is frozen once saves exist (`bow-color-variants.md`).
- **The crossbow and the original quivers were deleted on purpose** and cannot be restored by
  reverting a commit; the Leather Quiver is a rebuild, and the crossbow was rebuilt 2026-10 as a
  loot-only rifle-posed weapon (`memory-project-history.md`).
- **The crossbow is in `Crossbows`, never `Bows`**; a handler serves it only by testing
  `Launchers`, and it gets no Archery except behind `CrossbowUsesArchery`, default off
  (`weaponUsesArchery`). Its 13 held-look values are frozen once saves exist; they map to 2 model
  blocks (`crossbow.md`).
- **The slingshot is in `Slingshots`, never `Bows`**, and its marbles in `SlingshotAmmo`, never
  `BowArrows`; it shares the bow path only through `RadArchery.BowLike` / `isBowLike`, and
  `ammoRowFor` keeps the two ammo families exclusive on the host. Its look order (0 Rest, 1 Drawn)
  is frozen once saves exist, and `RadArcherySlingshotLook` must stay non-empty while one is held:
  six AnimSet nodes gate on it (`slingshot.md`).
- `broadhead` and `pinpointCarbon` tie on damage, and Horn ties the light Compound, on purpose
  (`bow-damage-model.md`).
- Trait ids must be registered in `registries.lua` or the trait script NPEs at parse
  (`archery-traits.md`).
- `Bow_ManufacturedRecurve*` and `Bow_Recurve*` are different bows — the second stem is the crafted
  one.

`memory-project-history.md` holds the dated record of what was added, removed, renamed or rebuilt,
and why.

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
14; the table below is the current set. An audit earns its place only if the thing it guards, when broken, stops **core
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
| `python tools/arrow-selection-audit.py` | the nock path and the crossbow's three actions, and the rack door `x` opens into it (catches MP-only silent failures); the slingshot's ground-only marble and bang-flagged primer skip the broken-twin count |
| `python tools/bow-reload-audit.py` | the nock-speed table -- roster (bows and the slingshot), agreement with the `BowStrain` ladder, and that the derived clip speed stays watchable |
| `luajit tools/bow-reload-test.lua` | the nock curve and its corners -- 1.55 s at Archery 0 with a heavy compound, 0.62 s at Archery 10 with a crude bow; and the crossbow field guide's cock factor -- the 0.65 pin, the clip at exactly 0.65x, the step corners and that the glue cannot compound |
| `python tools/reload-timing-audit.py` | server nock/un-nock and crossbow cock/load timers still match their clips, and none re-divides by `ReloadSpeed`; and that the field guide's call sits once in the cock's `initVars`, between `setReloadSpeed` and the step, and never in load or unload |
| `python tools/shot-ammo-sync-audit.py` | the client spends its own arrow, bolt or marble on the shot -- else a bow, crossbow or slingshot that loses condition is unreloadable for the session (MP only) |
| `luajit tools/shot-ammo-sync-test.lua` | replays the two-host packet order behind that bug, with and without the fix |
| `luajit tools/loaded-arrow-test.lua` | `RadArchery.loadedArrow` -- the nocked state itself; the marble, bearing, rock and primer in `AmmoByItemKey`, `ammoRowFor`'s exclusivity, their own-AmmoType fallbacks, the four-round preference, and the two-mesh slingshot's list lengths and Drawn muzzle |
| `luajit tools/recover-chance-test.lua` | `RadArchery.getRecoverChance`, and the missed-arrow break chance, walk and landing step; the ground-only rows' own chances (marble 80, bearing 90, rock 60); `ammoBangs` and exactly one bang row, in `SlingshotAmmo`; and the pure sight-band functions, `bowSightRange` and `crossbowSightRange` (`archery-skill-aiming.md`) |
| `luajit tools/arrow-recovery-test.lua` | where the recovered arrow ends up, in all three deployments -- the hit-reaction to body-part mapping and its torso fallback, the 24-anchor registrar (both naming layers, no duplicate adds), the guarded fall-back to the vanilla anchors, the occupied-slot fallback, and the ground drop's `[0,1]` offset and object-not-string overload contract; plus where a missed shot lands (walls, low fences, windows, upper floors), the miss command in all three deployments, and the once-per-shot decide step; and that a crossbow Archery Target hit awards Archery XP only with `CrossbowUsesArchery` on; and that a marble, bearing or rock lands on the ground on a hit and a miss by its row's chance, and on a target by the target slider; and the slingshot's target XP -- Archery with `SlingshotUsesAiming` off, reduced Aiming capped on the Aiming level with it on; and the primer's bang -- `bangPrimer`'s per-deployment trap shape beside the unchanged firecracker's, and one bang with nothing left and no roll at the zombie, miss and target |
| `python tools/muzzle-attachment-audit.py` | every bow's (−Z) and crossbow's (+Y) `muzzle` aims down the bore (else hits are culled before damage) -- including every `WeaponSpritesByIndex` model, and that the by-index lists are the same length |
| `luajit tools/loot-audit-offline.lua` | loot injection + combined weight with RadGunMod, and that a skill book is reachable in every camping/fishing/hunting store and library; and that the crossbow field guide is in every crossbow list and both shop lists, and nowhere the crossbow never goes; and that the slingshot, marbles and marble pouches go together, never in `GunStoreCases`; and that shotgun primers and their packs go together, only in the 11 gun and ammo lists; and that bearings and their packs go together, only in their 12 lists and rarer than marbles, and the rock is never loot |
| `luajit tools/loot-sandbox-scaling-test.lua` | the five sandbox loot percent sliders — the multiplicative math and that every category reaches all four injection roots (container, vehicle, outfit, books); the books slider covers the crossbow field guide too |
| `luajit tools/bow-balance-test.lua` | `RadArchery.shotsToKill` -- the damage model's shots-to-kill curve, including the x100 script-scale conversion (`bow-damage-model.md`); plus the crossbow's script duplicates, its per-bolt shots-to-kill table (5 / 4 / 3 / 2 by tier) and rifle ceiling, the `CrossbowUsesArchery` mirror (under the 95 cap, and the revert to script values when off), the `usesArchery` predicate and the option reader (`archery-skill-aiming.md`); and the slingshot's script duplicates, head shots to kill and lighter nock and strain (`slingshot.md`); and `SlingshotUsesAiming` -- the slingshot's Aiming script duplicates, the predicate's slingshot corner and the Archery/Aiming exclusivity, the option reader, the 0.5 scale and `aimingXpAmount` against vanilla's formula, the pure fold under the 95 cap, and head shots under either skill (`archery-skill-aiming.md`); and the shotgun primer -- its row, its head-shot floor, and that the hidden bang script is instant, noise-only and never `OBSOLETE` (`shotgun-primer.md`); and the bearing and rock -- their rows, head shots strictly ordered rock > marble > bearing at every Archery level, no `Tags` on any new item, and the chisel recipe's shape (`slingshot.md`); and the script and registry sight band for all 10 weapons and the engine distance-term corners (`archery-skill-aiming.md`) |
| `luajit tools/bowyer-magazine-gate-test.lua` | the magazine recipe-visibility truth table -- which slow/Fast/Shortcut recipe a player is shown, as real booleans (`bowyer-magazines.md`) |
| `luajit tools/handbook-tier-test.lua` | `RadArchery.tierByMin`/`tierByMax` and every Handbook tier band's boundary values (`archery-handbook.md`); and that the primer, the bearing, the rock and both packs route to the Slingshot page |
| `luajit tools/mod-compat-hook-test.lua` | `RadArchery.installTableHook` never forms a delegate cycle with another mod's hook, across every known load order |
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
  `~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid` was regenerated from 42.23 RC4 (pre-release) on
  2026-12-11 (Vineflower 1.11.1) and drifts again with every game update — for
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
| `slingshot.md` | the slingshot -- `Slingshots` vs `Bows` and the shared `BowLike` path, the exclusive `SlingshotAmmo`, ground-only marbles, the invisible loaded marble, the head-shot model, its own attachment type, the pouch and loot |
| `slingshot-drawn-look.md` | the slingshot's Rest/Drawn mesh -- the synced look variable, Rest through release and reload, observers' two paths, and the world-model tag |
| `shotgun-primer.md` | the slingshot's shotgun primer -- the hidden `RadPrimerBang` trap profile (never `OBSOLETE`), the `bang` flag, the branch order at the three stop points, the shared trap builder, the `file =` sound that worked, the damage and the gun-list loot |
| `crossbow.md` | the crossbow -- `Launchers` vs `Bows`, the cocked flag, bolts as a parallel table, the 13 synced held looks over 2 model blocks, the loaded bolt on the rail (a client-local attached item), the bolts' own model blocks, its three actions, and the field guide that shortens the cock |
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
