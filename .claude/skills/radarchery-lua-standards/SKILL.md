---
name: radarchery-lua-standards
description: Use when writing, reviewing or moving any Lua file under 42/media/lua in RadArchery — adding a new file, a new global or function, an Events.*.Add registration, an OnPlayerUpdate/OnTick handler, or deciding whether code belongs in client/, server/ or shared/.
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
| 2 | **One global: `RadArchery`.** Everything hangs off it; file-private state is `local`. Open with `RadArchery = RadArchery or {}` when the file may load before the registry. | see exceptions below |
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

- `RadArcheryBowyer*Gate` in `RadArcheryRegistry.lua` — recipe scripts resolve callbacks by global name.
- `AcceptItemFunction.*`, `keyBinding` — extending vanilla tables, guarded with `X = X or {}`.
- A `function name()` whose `local name` is declared earlier in the file is a local, not a global
  (`RadArcheryHookGuard.lua:10`/`:64`).

## Red flags — stop and fix before continuing

- A new file not named `RadArchery*`
- `function foo(` or `foo =` at column 0 with no earlier `local foo`
- `pairs(` over a Java list, or a `getPlayer()`/`getCell()` call inside a per-item loop
- `Events.X.Add(something())`
- "Clients don't load server/, so this is safe there"
- `if not isServer()` where nothing else covers singleplayer
- A timed action outside `shared/TimedActions/`

## Common mistakes

| Mistake | Fix |
|---|---|
| Overwriting a vanilla global (`ISInventoryPane.foo = ...`) without keeping the original | wrap and call through; register it in `RadArcheryHookGuard` |
| Same-arity Java overload picked wrong by Kahlua | call the unambiguous overload; see CLAUDE.md |
| Trusting a style guide or AI summary over the jar | `javap -c -p -cp projectzomboid.jar <class>`; the decompile is older than the install |
