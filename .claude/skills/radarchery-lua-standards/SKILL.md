---
name: radarchery-lua-standards
description: Use whenever you write, review, refactor or move Lua under 42/media/lua in RadArchery — any feature, bug fix or refactor that touches a .lua file, even a small one. Covers new files and their names, globals versus locals, Events.*.Add registrations, OnPlayerUpdate/OnTick and other hot-path handlers, timed actions, OnClientCommand handlers, file writing, and whether code belongs in client/, server/ or shared/. Read it before the first Lua edit, not after.
---

# RadArchery Lua Standards

## Overview

Kahlua is Lua 5.1 on the JVM, sharing one global table with every other Workshop mod. These
rules keep RadArchery from clobbering (or being clobbered by) other mods and from stuttering
under load. Engine claims cite `Class.method` in the shipped `projectzomboid.jar`, since its
bytecode has no source lines. Each carries a probe ID — `R<n>` is rules-table row n, `F<n>` a
folder fact — that `verify-claims.sh` re-proves. **After a game update, run
`/verify-lua-standards` before trusting this page.**

**Verified against:** 42.21.0 (`4a0e9546ec`), 2026-10-05 — all probes PASS; in game,
`print(loadstring)` printed `function 0x1144482768`.

## The rules

| # | Rule | Check |
|---|---|---|
| 1 | **Filenames start with `RadArchery`.** Lua files are keyed by lowercased path relative to the mod root (`media/lua/client/utils.lua`), and `LuaManager.LoadDirBase` runs each key once — so a second file at the same path, in any mod or in vanilla, is silently skipped or replaces it. Subfolders do separate files; the prefix is what makes a collision impossible. | `find 42/media/lua -name "*.lua" ! -name "RadArchery*"` is empty |
| 2 | **One global: `RadArchery`.** Everything hangs off it; file-private state is `local`. Open with `RadArchery = RadArchery or {}` when the file may load before the registry. The exceptions are the things the **engine looks up by name** — see the list below; that is the only reason a new global is allowed. | the grep under *Allowed extra globals* lists only names from that list |
| 3 | **Cache hot globals as locals** at file top (`local getPlayer = getPlayer`) when used in `OnPlayerUpdate`, `OnTick`, `OnRenderTick` or a per-item loop. A global read is a `KahluaThread.tableget` hash lookup; a cached one is an `UpValue.getValue` field read. The Java call that follows costs the same either way — so also **hoist Java calls out of loops** (`player:getInventory()` once, not per iteration). | read the handler |
| 4 | **Numeric `for` in hot paths.** `pairs`/`ipairs` call a Java iterator function per element (`TableLib.pairs`/`ipairs`); `for i = 1, #t do` is a VM opcode. Over a Java `ArrayList` use `for i = 0, list:size() - 1 do list:get(i) end` — **`pairs`/`ipairs` on any Java object throws "Expected a table"**. `pairs` stays fine for keyed tables and cold code. | read the handler |
| 5 | **Pass the function, never its result:** `Events.OnGameBoot.Add(RadArchery.onBoot)`. `Event$Add.call` keeps only a `LuaClosure` and **silently drops anything else** — `Add(RadArchery.onBoot())` runs it once at load, registers nothing, and raises no error. | `grep -rnE "\.Add\(\s*[A-Za-z_.:]+\([^)]*\)\s*\)" 42/media/lua` is empty |
| 6 | **No `loadstring`.** It *exists* in B42 (confirmed in game) — `J2SEPlatform.setupEnvironment` calls `LuaCompiler.register`, and nothing removes it. This is a project rule, not an engine limit: generated code escapes the MP Lua checksum and every audit. Put data in `RadArcheryRegistry.lua`. (`load`, `dofile`, `loadfile` really are absent.) | `grep -rn "loadstring" 42/media/lua` is empty |
| 7 | **`getFileWriter` writes under `Zomboid/Lua/`, never the mod folder.** It returns nil, silently, for a path containing `..` or an extension outside `ini cfg txt log json` (`LuaManager.ALLOWED_FILE_EXTENSIONS`). | check for nil |

## Which folder

| Folder | Loaded by | Put here |
|---|---|---|
| `shared/` | everyone, first | registry, formulas, `TimedActions/`, anything both sides `require` |
| `client/` | SP and MP clients. A dedicated server loads it with `onlyChecksum = true`, which skips `RunLua` (`GameServer.doMinimumInit` → `LoadDirBase("client", true)`) **F2** | UI, context menus, rendering, input, `sendClientCommand` callers |
| `server/` | dedicated server **and every client**, on world load — not at the main menu (`GameLoadingState.enter` → `LoadDirBase("server")`, unguarded) **F1** | `OnClientCommand` handlers, loot injection, persistence |

- **`server/` is NOT server-only.** Code that must run only on the authority guards with
  `if isClient() then return end` — `isClient()` is `GameClient.client`, false in SP (F3).
- **`if not isServer()` means "MP server only — skip SP".** `isServer()` is `GameServer.server`,
  also false in SP (F3). That is correct only when the client half handles SP itself, as every
  `server/RadArchery*Command.lua` `OnClientCommand` handler does; anywhere else it drops SP.
- **Timed actions go in `shared/TimedActions/`** (F4). Vanilla's `ISBaseTimedAction` lives there, as do
  143 of its actions (21 remain in `client/`); a client-only action cannot run on the server.

## Allowed extra globals (closed list — add to it only with a reason)

```
grep -rnE '^(function +[A-Za-z_][A-Za-z0-9_]*\s*\(|[A-Za-z_][A-Za-z0-9_]*\s*=[^=])' 42/media/lua   | grep -vE ':(function )?(RadArchery|AcceptItemFunction|keyBinding)[.:]|:RadArchery = '
```

Today it prints exactly the names below plus the older globals listed after them, and
`reportHooks` (a local declared earlier). Anything else is new and needs a reason.
Each of these exists because the engine finds it **by name**, and a `local` would be invisible
to it. That lookup fails silently, so making one of these local is a bug, not a cleanup.

- **Timed actions:** `RadArcheryXxxAction = ISBaseTimedAction:derive("RadArcheryXxxAction")` (or any
  other action base, e.g. `ISReloadWeaponAction`),
  global, with the variable name **identical** to the `derive` string. In MP the server rebuilds
  the action from the packet's type string: `NetTimedAction.parse` calls `LuaManager.get(type)`
  and `getFunctionObject(type .. ".new")` (**F5**). A local or mismatched name works in SP and
  silently never runs on a server. Existing: `RadArcheryNockAction`, `RadArcheryUnnockAction`,
  `RadArcheryArrowRepairAction`.
- **Callbacks a script names:** `RadArcheryBowyer*Gate` in `RadArcheryRegistry.lua` (recipe
  gates), `RadArcheryTargetBuild.OnCreate` (the entity script's `OnCreate =`). The script parser
  resolves the dotted name in the global table.
- `AcceptItemFunction.*`, `keyBinding` — extending vanilla tables, guarded with `X = X or {}`.
- A `function name()` whose `local name` is declared earlier in the file is a local, not a global
  (`RadArcheryHookGuard.lua:10`/`:64`).

**Older globals that predate this rule — don't copy them.** The Rule 2 grep also lists these.
Nothing looks them up by name; they are globals only because they were written that way. New
code puts the equivalent on `RadArchery` (`RadArchery.HandbookPanel = ISCollapsableWindow:derive(…)`)
or keeps it `local` and `return`s it from a `require`d file. Renaming them is a refactor of its
own, never a side effect of other work:
`RadArcherySelect`, `RadArcheryHandbookPanel`, `RadArcheryArrowRepairModal`,
`_G.__RADARCHERY_LOOT_DONE` / `_G.__RADARCHERY_LOOT_LOG`.

## Red flags — stop and fix before continuing

- A new file not named `RadArchery*`
- `function foo(` or `foo =` at column 0 with no earlier `local foo`
- `pairs(` over a Java list, or a `getPlayer()`/`getCell()` call inside a per-item loop
- `Events.X.Add(something())`
- "Clients don't load server/, so this is safe there"
- `if not isServer()` where nothing else covers singleplayer
- A timed action outside `shared/TimedActions/`
- A timed action declared `local`, or whose global name differs from its `derive("…")` string

## Common mistakes

| Mistake | Fix |
|---|---|
| Overwriting a vanilla global (`ISInventoryPane.foo = ...`) without keeping the original | wrap and call through; register it in `RadArcheryHookGuard` |
| Same-arity Java overload picked wrong by Kahlua | call the unambiguous overload; see CLAUDE.md |
| Trusting a style guide or AI summary over the jar | `javap -c -p -cp projectzomboid.jar <class>`; the decompile is older than the install |
