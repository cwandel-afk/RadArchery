# RadArchery — developer environment setup

Everything you need to clone this repo, edit it with working Lua intellisense, run the whole
offline audit suite green, and see your changes in game. There is **no build step** — the repo
*is* the mod.

Read `CLAUDE.md` after this; it is the authoring guide and it assumes the environment described
here already exists.

---

## 0. The short version

```powershell
# 1. Clone INTO the game's mods folder. The location is load-bearing (see §2).
cd $env:USERPROFILE\Zomboid\mods
git clone https://github.com/cwandel-afk/RadArchery.git RadArchery
cd RadArchery

# 2. Point the audits at your Project Zomboid install (see §4) if it is not at
#    D:\SteamLibrary\steamapps\common\ProjectZomboid.

# 3. Prove the environment works — every one of these should print OK / PASS / clean.
Get-ChildItem tools\*.py  | ForEach-Object { python $_.FullName }
Get-ChildItem tools\*.lua | ForEach-Object { luajit  $_.FullName }
```

Then launch Project Zomboid, enable **RadArchery** in the mods menu, and load a save.

---

## 1. Prerequisites

Versions are what the reference machine runs today; they are minimums, not pins.

| Tool | Version here | Why | Notes |
|---|---|---|---|
| **Project Zomboid** | Build 42, `versionMin=42.12.13` | The target, and the source of truth for the vanilla scripts and anims several audits read | Steam. The install path matters — §4 |
| **Git** | 2.43 | | `core.autocrlf` is fine; `workshop.txt` is pinned to LF by `.gitattributes` |
| **Python 3** | 3.12.1 | 16 of the 23 audits | **Standard library only.** Nothing to `pip install` — `icon-audit.py` parses PNG IHDR headers by hand precisely so there is no Pillow dependency |
| **LuaJIT** | 2.1 | The 7 `.lua` unit tests under `tools/` | Must be on `PATH` as `luajit`. Plain `lua5.1` also runs them, but the documented command is `luajit` |
| **JDK** (17+) | OpenJDK 17.0.10 | `javap` against `projectzomboid.jar` — §5 | Only needed when verifying engine behaviour, which this project requires you to do |
| **PowerShell** | Windows PowerShell 5.1 | `tools\sync-workshop.ps1`, `tools\resize-icons.ps1` | Built in. `resize-icons.ps1` uses `System.Drawing`, so no ImageMagick needed |
| **VS Code + EmmyLua** | `tangzx.emmylua` | Lua intellisense and type checking — §3 | Optional but strongly recommended |
| **Blender** | — | Only if you touch `.glb` animation clips or model meshes | The `.blend` sources are **not in this repo** — §6 |

Not required: any package manager, any Node toolchain, any Lua rock, Pillow, ImageMagick.

---

## 2. Where to clone — this is not a preference

Clone to **`%USERPROFILE%\Zomboid\mods\RadArchery`** (on the reference box,
`C:\Users\cwand\Zomboid\mods\RadArchery`).

Project Zomboid loads mods out of that folder directly, so the working copy is what the game
runs. No symlink, no copy, no build. `CLAUDE.md` mentions symlinking into
`ProjectZomboid/mods/` as an alternative; you do not need it if you clone here.

Four things break if you clone somewhere else:

- **`tools/sync-workshop.ps1`** resolves the Workshop folder as `<repo>\..\..\Workshop\RadArchery`
  and throws `Workshop folder not found` otherwise.
- **`tools/parity-audit.py`** looks for the MP test twin as a **sibling directory** (§8).
- **`tools/loot-audit-offline.lua`** reads `../RadGunMod` to report combined loot crowding when
  both mods are installed.
- The game will not see the mod at all, so nothing you change can be tested.

The folder name must stay `RadArchery` for the same reasons.

### The neighbourhood

`Zomboid/mods/` is an **ordinary directory, not a repo**. Each mod beside this one
(`RadGunMod`, `RadBags`, `RadVision`, `RadVehicleMod`, `RadArcheryMPTest`) is its own independent
git repo and never appears in this one's `git status`. Do not `git init` the parent.

---

## 3. Lua editing and intellisense

Lua here is **5.1** (the game embeds Kahlua). No Lua interpreter is needed for editing — only for
running the `tools/*.lua` tests.

**The type stubs are already vendored.** `library/Umbrella-42.17.0/` (2,881 files) is committed to
this repo. You do **not** download Umbrella; it is here and pinned to the version this mod was
written against.

`.emmyrc.json` at the repo root wires it up:

```json
{ "workspace": { "library": [ "library/Umbrella-42.17.0" ] } }
```

Install the [**EmmyLua**](https://marketplace.visualstudio.com/items?itemName=tangzx.emmylua)
extension (`tangzx.emmylua`) and it picks that up on open. Umbrella's own README calls EmmyLua the
recommended server — its stubs use generics that LuaLS does not fully support.

> **`.vscode/settings.json` is the older LuaLS (`sumneko.lua`) config and it is machine-specific.**
> It hardcodes absolute paths under `c:\Users\cwand\.vscode\extensions\...` and refers to a
> `${addons}/umbrella-unstable` LuaLS addon rather than the vendored copy. If you use EmmyLua,
> ignore it. If you prefer LuaLS, fix those paths locally — and do not run both language servers
> at once, they will double-report every diagnostic.

**Kahlua trap worth knowing on day one:** beware same-arity Java overloads. This mod has lost a
release *twice* to Kahlua silently picking the wrong one (`ItemContainer.AddItem`,
`IsoPlayer.isLocalPlayer`, and `setVariable(String,String|boolean|float)`). Intellisense will not
save you here.

---

## 4. Pointing the audits at your Project Zomboid install

**This is the only genuinely non-portable part of the repo.** Several audits read the real vanilla
scripts, animation sets and `projectzomboid.jar`, and most of them hardcode
`D:/SteamLibrary/steamapps/common/ProjectZomboid` as the first candidate.

Find your install: Steam → right-click Project Zomboid → Manage → Browse local files.

### What each tool does when the install is somewhere else

| Tool | Path constant | Behaviour if not found |
|---|---|---|
| `graph-audit.py` | `VAN`, line 45 | **Crashes** — `FileNotFoundError` on `VAN.iterdir()`. Fix this one first |
| `node-selection-audit.py` | `VAN` / `WORKSHOP`, lines 54–55 | Prints `SKIP: vanilla AnimSets not found`, exits 0 |
| `anim-audit.py` | `DEFAULT_VANILLA_ANIMS`, line 54 | Vanilla clip presence check goes quiet |
| `translation-audit.py` | `VANILLA_TRANSLATE`, line 72 | Degrades to a note; folder-name validation does not run |
| `item-tag-audit.py` | `PZ_CANDIDATES`, lines 67–69 | Prints an explicit `NOTE: … vanilla checks did NOT run` |
| `recipe-consumption-audit.py` | `PZ_CANDIDATES`, lines 53–55 | Same explicit note |
| `loot-audit-offline.lua` | `PZ_CANDIDATES`, line 17 | Exits 2 with `Set PZ_HOME to the install folder` |

Note the pattern: **most of these degrade quietly and still print a green result.** A vacuously
passing audit is exactly the failure mode this codebase is built to design against, so make sure
you have actually wired the path up rather than assuming green means checked.

### Two of them read an environment variable

```powershell
$env:RADARCHERY_VANILLA_ANIMS = "E:\Steam\steamapps\common\ProjectZomboid\media\anims_X\Bob"  # anim-audit.py
$env:PZ_HOME                  = "E:\Steam\steamapps\common\ProjectZomboid"                    # loot-audit-offline.lua
```

Use `setx` if you want them to survive a new shell.

### The rest need a source edit

`item-tag-audit.py`, `recipe-consumption-audit.py` and `loot-audit-offline.lua` already carry a
list of candidates and try each in turn — **add** your path rather than replacing the existing
entries, so the file keeps working on every box:

```python
PZ_CANDIDATES = [
    Path(r"E:/Steam/steamapps/common/ProjectZomboid"),   # <- yours, added
    Path(r"D:/SteamLibrary/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files/Steam/steamapps/common/ProjectZomboid"),
]
```

`graph-audit.py`, `node-selection-audit.py` and `translation-audit.py` hold a single `Path(...)`
constant with no candidate list — edit it in place.

**If you commit those edits, port them to `RadArcheryMPTest` too**, or `tools/parity-audit.py`
will report drift (§8). Additive candidate entries are the friendly way to do this; replacing
`D:/SteamLibrary` outright will break the audits on the reference machine.

---

## 5. The decompiled engine, and the jar

`CLAUDE.md` makes this a hard convention:

> **Ground every engine claim in the decompiled engine or shipped vanilla scripts**, never in
> another mod. Cite `File.java:line` when you rely on a behaviour.

There are two artefacts, and they are not interchangeable.

**The decompiled tree** — on the reference box at
`~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid/zombie` (~35 MB). It is browsable and
greppable, which is what makes it useful. It is **not in this repo** and it is **older than the
current install**, so it is a map, not the territory.

Make your own: decompile `<PZ install>/projectzomboid.jar` with
[Vineflower](https://github.com/Vineflower/vineflower) (or CFR / FernFlower) into a folder of your
choosing. The tree root is the `zombie` package. Any location works — nothing in the repo reads it
programmatically; only humans and the planning docs reference it.

**The jar itself is the authority.** For anything load-bearing, check the shipped bytecode:

```bash
javap -c -cp "D:/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar" zombie.core.Translator
javap -p -c -cp projectzomboid.jar 'zombie.Lua.LuaManager$Exposer'
```

Several rules in `.claude/rules/` note explicitly that they were verified against the jar rather
than the decompile — `animation-variable-sync.md`, `muzzle-flash.md`, `translations.md`,
`animation-nodes.md` — because on those points the decompile was stale or wrong.

> **Never reference or copy from the GaelGunStore mod.** Its assets do not exist here, so values
> borrowed from it resolve to nothing and break silently. Standing rule, not a preference.

---

## 6. Art and animation sources (only if you touch them)

The `.blend` files, the Community Rig and the Krita `.kra` preview sources live **outside the
repo**, in `~/OneDrive/Documents/ZomboidModStuff/` on the reference box: `CarvedBows.blend`,
`CompoundBow.blend`, `VanillaLocomotion_Blender/`, `ProjectZomboid_CommunityRig-main/`,
`RadArcheryPreview.kra`.

You need them only to re-export a mesh or an animation clip. Ask for a copy if that is your task —
they cannot be reconstructed from the shipped `.glb` files.

Two rules that bite immediately if you do export something:

- **A `.glb` clip's internal action name must equal its filename.** The engine resolves clips by
  internal name and merges every clip in a `.glb` into one global map.
- **Re-exporting `Bob_RadReload_Bow` at a different length is a multiplayer change**, not an art
  one — run `python tools/reload-timing-audit.py` afterwards, which re-derives the timing rather
  than trusting it.

Inventory icons must be **exactly 32×32** — `tools\resize-icons.ps1`, then `tools/icon-audit.py`.
See `.claude/rules/models-and-icons.md` for why bigger is never better.

---

## 7. Verifying the environment

Run everything. All 23 should be green: the Python audits print `OK` / `clean` / `0 problems`, the
Lua tests print `OK` / `PASS`.

```powershell
Get-ChildItem tools\*.py  | ForEach-Object { Write-Host "== $($_.Name)"; python $_.FullName }
Get-ChildItem tools\*.lua | ForEach-Object { Write-Host "== $($_.Name)"; luajit  $_.FullName }
```

Bash equivalent:

```bash
for f in tools/*.py;  do echo "== $f"; python "$f" || echo "FAILED"; done
for f in tools/*.lua; do echo "== $f"; luajit  "$f" || echo "FAILED"; done
```

Several audits deliberately run **negative tests** on themselves and print lines like
`icon file missing … detected` — that is the audit proving its own checks fire, not a defect.

What each tool covers is tabulated in `CLAUDE.md` under *Essential commands*. Run the ones
relevant to what you touched before every commit; the whole suite takes well under a minute.

---

## 8. The MP test twin — `RadArcheryMPTest`

**You can skip this until you touch bows, model attachments or animations.** `parity-audit.py`
skips cleanly when the twin is not checked out, so a fresh clone of RadArchery alone is not a
broken build.

Risky bow, model-attachment and animation changes are developed in the sibling mod
`RadArcheryMPTest`, tested on a real multiplayer server, and only then ported here — those bugs
reproduce only with a server and a **full restart**, because scripts parse at startup only.

`RadArcheryMPTest` is a copy of this repo living at `Zomboid/mods/RadArcheryMPTest`, with its own
mod identity (`id=RadArcheryMPTest`, a "PRIVATE TEST BUILD" description) and its own Workshop
item. It is **not a separate GitHub project**: its only remote is `upstream` pointing at the
RadArchery repo, with the push URL deliberately set to the literal string
`DISABLED-do-not-push-MPTest-to-the-public-RadArchery-repo`. Ask the maintainer for a copy rather
than constructing one.

```bash
python tools/parity-audit.py    # run BEFORE starting a fix, not just after
```

The audit walks both trees and fails on any file that differs, is missing on one side, or is new
on one side, except the handful in its `ALLOW` table (mod identity, the Workshop listing and
upload script, local Claude settings). Everything else differing is a missed port.

**Run it before starting**, because the failure mode is silent: the trees drift and the next fix
gets developed against a stale baseline. That has already happened once — the muzzle fix was
ported here for all 19 bows while the twin kept the broken offsets on 18 of them, so any bow but
`CompoundBowBlack` would have been "MP tested" with its hits still culled.

---

## 9. Running and iterating in game

1. Launch Project Zomboid, **Mods** → enable **RadArchery**, load or start a save.
2. Spawn items with the **debug spawner** — the `` ` `` key.
3. Watch **`%USERPROFILE%\Zomboid\console.txt`** for parse and Lua errors. This is where silent
   failures surface, and the first thing to check when something "just doesn't happen".
4. Set `RadArchery.Debug = true` in `42/media/lua/shared/RadArcheryRegistry.lua` for verbose
   logging plus an automatic loot audit on world load.

### Reloading without a restart

```
/reloadlua "RadArcheryBow.lua"     # takes a FILENAME
/reloadalllua                      # re-runs everything
```

- **A bare `/reloadlua` is a silent no-op.** Always pass the filename.
- **Neither reloads `scripts/`, `perks.txt`, `sandbox-options.txt` or translations.** Those parse
  at startup only — testing them needs a full restart of the game.
- **Server-side Lua does not run at the main menu.** Files under `42/media/lua/server/` execute on
  world load, so their `print` output reaches `console.txt` only once you are in-game, buried
  among the `WorldGen` warnings.

### Deployment matrix

Three deployments behave differently and code has to account for all of them: single player, MP
client, MP dedicated server. `lua/client/` never executes on a dedicated server; `lua/server/`
runs in all three. `sendClientCommand` **loops back in single player**. The offline `.lua` tests
under `tools/` exercise all three paths precisely because the difference is invisible locally —
see `.claude/rules/muscle-strain.md` for the worked example.

---

## 10. Publishing (maintainer only)

```powershell
powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1
```

This stages the Steam Workshop upload and must be run before every upload. It needs
`Zomboid/Workshop/RadArchery/` to exist — a folder only the maintainer's machine has, tied to
Workshop item `3775407541`. Without it the script throws `Workshop folder not found` and does
nothing, which is the correct outcome on a contributor's box.

`origin` is `github.com/cwandel-afk/RadArchery` (private). Branch, commit and push normally; `main`
is the mainline. See `.claude/rules/release-and-workshop.md` — including why `CLAUDE.md` and
`.claude/` are deliberately not shipped to subscribers.

---

## 11. Where to read next

- **`CLAUDE.md`** — the authoring guide. Layout, the full audit table, conventions, and the index
  of topic rules. Read it before your first change.
- **`.claude/rules/*.md`** — 23 topic rules, each covering one subsystem and the traps in it. They
  load automatically in Claude Code when you touch matching files; read the relevant one by hand
  otherwise. Start with `mod-inventory.md` for the item roster and `memory-project-history.md` for
  what was removed or rebuilt and why.
- **`README.md`** — the player-facing description. Useful for understanding intended behaviour.
- **`planning/`** and **`docs/superpowers/`** — per-feature design and plan documents.
- **`docs/archive/workspace-CLAUDE.md`** — the old shared multi-mod workspace guide. Describes
  `Zomboid/mods/`, not this repo; read it only when you need RadGunMod context.

### The one principle to absorb first

> **The worst failure mode in this codebase is a silent no-op that reports success.**

Prefer an offline audit over verifying by playing. Where an engine call's success cannot be
observed, confirm it by counting state before and after — never by its return value. Almost every
tool in `tools/` exists because something failed silently and shipped.

---

## 12. Troubleshooting

| Symptom | Cause |
|---|---|
| `FileNotFoundError … AnimSets\player` from `graph-audit.py` | PZ install path — §4. This is the one audit that crashes rather than skipping |
| `Could not find Project Zomboid. Set PZ_HOME` | `loot-audit-offline.lua` — set `PZ_HOME` |
| `NOTE: Project Zomboid install not found` | `item-tag-audit.py` / `recipe-consumption-audit.py` ran, but their vanilla checks did not. Green here does **not** mean checked |
| `Workshop folder not found` | `sync-workshop.ps1` on a non-maintainer box — expected, see §10 |
| `luajit: command not found` | LuaJIT not on `PATH` |
| Mod does not appear in the in-game mods list | Wrong clone location — §2. Must be `%USERPROFILE%\Zomboid\mods\RadArchery` |
| Script / perk / sandbox / translation change has no effect | Those parse at startup only. Restart the game; `/reloadlua` will not do it |
| `/reloadlua` appears to do nothing | It needs a filename in quotes; bare is a silent no-op |
| Lua diagnostics doubled or contradictory | Both EmmyLua and LuaLS active — §3 |
| `parity-audit.py` reports drift on a file you just added | Port it to `RadArcheryMPTest`, or add it to `ALLOW` with a reason — §8 |
| Works in single player but not on a server | Read `.claude/rules/animation-variable-sync.md` and `muscle-strain.md`. This has bitten the mod repeatedly and is never visible locally |
