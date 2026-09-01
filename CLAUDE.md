# CLAUDE.md — RadArchery

Standalone Project Zomboid **Build 42** archery mod (id: `RadArchery`) — bows, arrows, arrow
crafting and a custom Archery skill. No dependency on RadGunMod. Item IDs stay in `module Base`.

Ships 19 bow items (5 distinct bows: 3 carved, 2 compound × 8 cosmetic colors), 6 arrows and
the Leather Quiver. No crossbow — it was removed and cannot be restored by reverting a commit.
Quivers were also cut before v1; the Leather Quiver added 2026-08-19 is a **rebuild**, not that
code revived — see `memory-project-history.md`.

## Layout

```
42/media/          # all shipped game content
  scripts/         # item defs (.txt): ammo/ bows/ crafting/ fixing/ models/ sounds/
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
| `Documentation/` | `docs/` | `dev-setup.md`, `pipeline-stages.md`, `parity-allow-table.md`, `loot-table.csv`, `Discord/` |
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

| Command | Checks |
|---|---|
| `python tools/archery-skill-audit.py` | perks, sandbox options, Archery translations, bow stat drift |
| `python tools/arrow-selection-audit.py` | the nock path, and the rack door `x` opens into it (catches MP-only silent failures) |
| `python tools/reload-timing-audit.py` | server nock/un-nock timers still match the bow clip, and neither re-divides by `ReloadSpeed` |
| `python tools/bow-reload-audit.py` | the nock-speed table -- roster, colour tiers, agreement with the `BowStrain` ladder, and that the derived clip speed stays watchable |
| `luajit tools/bow-reload-test.lua` | the nock curve and its corners -- 1.55 s at Archery 0 with a heavy compound, 0.62 s at Archery 10 with a crude bow |
| `python tools/shot-ammo-sync-audit.py` | the client spends its own arrow on the shot -- else a bow that loses condition is unreloadable for the session (MP only) |
| `python tools/tracer-config-audit.py` | every AmmoType is script-declared (else firing crashes) |
| `python tools/muzzle-attachment-audit.py` | every bow's `muzzle` aims down the bore (else hits are culled) |
| `luajit tools/muzzle-flash-test.lua` | bows put their muzzle-flash light out in the one frame it can be done |
| `python tools/nocked-arrow-audit.py` | off-hand display arrow items, models, attachment block |
| `python tools/quiver-audit.py` | the quiver end to end — incl. that every clothing item is *reachable*, not merely present |
| `python tools/anim-audit.py` | clip names, presence, non-zero duration; node references; the `Dummy01` / `Translation_Data` rig objects (a second rig in the Blender scene renames them; the archer then renders enormous and crawls in place); and **root motion** -- clip length, duplicate clips, and every blend corner's root travel against vanilla's, since the clip's travel IS the character's ground speed and a wrong one animates perfectly |
| `python tools/graph-audit.py` | anim graph, incl. the masking shadows and the prone pose set. Add `--ship` before uploading: it fails on a node still wired to an `aBob_*` scratch clip |
| `python tools/node-selection-audit.py` | node selection *with other anim mods installed* |
| `python tools/anim-var-sync-audit.py` | the mod's anim variables reach OTHER players (else only the archer sees bow anims) |
| `python tools/translation-audit.py` | non-EN languages against EN |
| `python tools/item-tag-audit.py` | every item tag resolves, and no vanilla recipe eats an item for carrying one |
| `python tools/recipe-consumption-audit.py` | no recipe row destroys a whole drainable (twine, floss) to spend one use of it |
| `python tools/bulk-recipe-audit.py` | the 24 bulk arrow batches against the 8 singles they restate -- linear time/xp, gates, and a discount ladder that rises and stays under 15% |
| `python tools/bow-repair-audit.py` | bow repair end to end -- one fixer per block (a merged block silently drops 14 of the 16 bows onto the engine's 10% rung), the compound matrix, skill names that resolve, and drainables priced in uses |
| `python tools/skillbook-audit.py` | the Archery skill books -- the free-string join between item and `SkillBook` table, the multiplier ladder re-derived from the installed game, and the loot placement's wiring (the placement itself is the loot audit's) |
| `python tools/icon-audit.py` | every `Icon =` resolves to an existing 32×32 PNG |
| `luajit tools/loot-audit-offline.lua` | loot injection + combined weight with RadGunMod, and that a skill book is reachable in every camping/fishing/hunting store and library |
| `luajit tools/recover-chance-test.lua` | `RadArchery.getRecoverChance` |
| `luajit tools/arrow-recovery-test.lua` | where the recovered arrow is created, in all three deployments |
| `luajit tools/loaded-arrow-test.lua` | `RadArchery.loadedArrow` |
| `luajit tools/shot-ammo-sync-test.lua` | replays the two-host packet order behind that bug, with and without the fix |
| `luajit tools/quiver-prop-test.lua` | which arrow bundle shows at which arrow count |
| `luajit tools/xp-award-test.lua` | the Archery award in all three deployments (SP / MP client / MP server) |
| `luajit tools/offhand-test.lua` | who owns the off-hand slot — incl. recovering the two-hand grip from a slot another mod emptied |
| `python tools/prone-audit.py` | prone-with-a-bow end to end (a direct `RET_LTS` call crashes every install WITHOUT Lethal Stealth) |
| `luajit tools/prone-test.lua` | `RadArchery.isProne` — above all, that it is inert without Lethal Stealth |
| `python tools/bow-strain-audit.py` | bow muscle strain is wired end to end (a missed bow strains nothing, silently) |
| `luajit tools/bow-strain-test.lua` | the strain curve and its calibration -- ~15 shots to the Pain moodle at Archery 0 |
| `python tools/parity-audit.py` | this mod has not drifted from its MP test twin (see below) |
| `python tools/comment-audit.py` | shipped comments -- block and line length, bare doc names, and the `//` / unpaired `/*` that drop a whole script file at parse time. **Blocks a release on `scripts/*.txt` only**; Lua defects are advisory until the tree is clean, then `--all`. `/cleanup-comments` clears them |
| `powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1` | stages the Workshop upload — run before every upload |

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

Two slash commands drive the same five agents through the same five stages —
`/fix-bug <report.md>` and `/new-feature <request.md>`. Write the input from
the vault's `Planning/templates/bug-report.md` or `feature-request.md`; they exist because input
quality decides whether Stage 0 is one question or five.

| Stage | Agent | Does |
|---|---|---|
| 1 | `decompiled-zomboid-explorer` | locates engine + vanilla content, cited `File.java:line` |
| 1 | `radarchery-mod-explorer` | locates this mod's files, tables and rule pages |
| 1 | `mod-conflict-explorer` | locates collisions in **named** third-party mods — never sweeps |
| 2 | `sherlock-stacktrace` | proves the cause / finds the lever, writes the plan doc |
| 3 | `radarchery-implementer` | executes the plan, runs the audits, ticks the boxes |

**The vault's `Documentation/pipeline-stages.md` holds the half the two commands share** — Stage 3, the hand-back, the
`## Verification` record and the hard rules. Each command keeps only what differs: how the work is
scoped, which locator is asked what, and what `sherlock-stacktrace` must prove before it plans.

Three things the pipeline is built around, all of them earned:

- **Both commands are skippable, and skipping is stated rather than silent.** A plan doc for a
  one-line recipe fix is how a process gets abandoned instead of used; each command carries its own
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
  banned and `graph-audit.py` fails on them (`animation-nodes.md`). Directory names walked
  literally must match vanilla's casing exactly: `media/AnimSets/player/<state>` is the only such
  path this mod ships (`AnimationSet.java:52`, `AnimState.java:75`).
- Behaviour is data-driven from `lua/shared/RadArcheryRegistry.lua`. Set `RadArchery.Debug = true`
  there for verbose logging and an automatic loot audit on world load.
- Lua is 5.1 (Kahlua). **Beware same-arity Java overloads** — this mod has lost a release twice to
  Kahlua silently picking the wrong one.
- Umbrella type stubs for the PZ Lua API: `library/Umbrella-42.17.0/library`.

## Detailed rules

Topic rules live in `.claude/rules/` and load when you touch the matching files:

| Rule | Covers |
|---|---|
| `mod-inventory.md` | item roster and cross-cutting script invariants |
| `arrow-crafting.md` | the upgrade chain, recipe grammar traps, `Recipes.json` |
| `ammo-types.md` | tracer registrars — a missing one is a hard crash on fire |
| `arrow-nocking.md` | modData nocking, timed actions, arrow selection UI |
| `nocked-arrow-display.md` | the off-hand display arrow |
| `arrow-recovery.md` | lodging arrows in zombies, sandbox recovery chances |
| `bow-back-attachment.md` | `AttachmentType = Rifle` and back-slot fit |
| `muzzle-attachment.md` | the `muzzle` block — it controls hit registration, not visuals |
| `muzzle-flash.md` | putting the gunshot light out — and why the arrow tracer cannot be one |
| `bow-color-variants.md` | adding a compound color |
| `bow-repair.md` | the `fixing` blocks -- why every block holds exactly ONE fixer |
| `item-tags.md` | the `Tags` field -- a closed registry, and the recipe that ate our arrows |
| `models-and-icons.md` | model blocks, and why icons must be exactly 32×32 |
| `animation-nodes.md` | node naming and how selection *actually* ranks |
| `animation-variable-sync.md` | why a node condition that works in SP shows vanilla anims to everyone else in MP |
| `animation-masking.md` | the hand-mask collision surface with other mods |
| `animation-clips.md` | clips, anim variables, limping, sound |
| `archery-skill-xp.md` | the perk and XP interception |
| `archery-skill-aiming.md` | the per-weapon Aiming replacement |
| `muscle-strain.md` | bows tiring the arms -- and why `StrainModifier = 0` is the whole lever |
| `reload-speed.md` | how long a nock takes -- and why the table is in milliseconds rather than multipliers |
| `lethal-stealth.md` | the Lethal Stealth integration surface — prone, and what its API does not reach |
| `loot.md` | distribution injection |
| `translations.md` | the JSON translation files |
| `release-and-workshop.md` | Workshop staging and git facts |
| `skill-books.md` | the five Archery books -- the string join, the ladder, and why they ship no art |
| `memory-project-history.md` | what was removed/renamed/rebuilt, and why |

The vault's `Documentation/archive/workspace-CLAUDE.md` is the old shared multi-mod workspace
guide, kept for its
cross-mod notes. It describes `Zomboid/mods/`, not this repo — read it only when you need
RadGunMod context.
