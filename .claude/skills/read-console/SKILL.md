---
name: read-console
description: Use whenever the user has just run Project Zomboid with RadArchery and something needs reading from the log — "check the console", "anything in console.txt?", "it didn't work in game", "I restarted, what broke?", "the bow did nothing", "here's the server log", after an in-game or MP test, before writing a plan's Verification record, or when a bug report mentions an error. Pulls this mod's own errors out of console.txt, coop-console.txt, server-console.txt or an archived DebugLog, drops the thousands of engine and other-mod lines, and says which copy of the mod actually ran. Use it before guessing at an in-game failure, even if the user doesn't mention the log.
---

# Read the console

A Project Zomboid log is about 10,000 lines, and roughly 5,000 of them are `ERROR` lines that
have nothing to do with this mod: skeleton bone warnings, other mods' failed `require`s, vanilla
map data. Reading it raw buries the one line that matters. The scanner below cuts it down to
what is ours, then this page says how to read what is left.

Two things make this harder than finding errors:

- **The worst failure in this codebase is a silent no-op** (`CLAUDE.md`). A clean log is not
  proof that a feature worked. It only means nothing threw.
- **The code that ran may not be this tree.** A Workshop subscription, the staging folder, the
  twin or the frozen 1.9.1 mod can all be the copy the game loaded, and the loader never says
  which folder it used. An error's line number is a line in *that* copy.

## 1. Pick the log

| What the user ran | Log | Notes |
|---|---|---|
| Single player, or the client side of MP | `%USERPROFILE%/Zomboid/console.txt` | **Overwritten at every launch.** The same text **with a timestamp on every line** is `Zomboid/Logs/<date>_<time>_DebugLog.txt`; read that one when you need to know *when* something happened in the current launch |
| A game hosted from the client (co-op) | `%USERPROFILE%/Zomboid/coop-console.txt` | the server half of a hosted game |
| A dedicated server | `server-console.txt` in the server's `Zomboid/` folder | usually another machine: ask the user for the file or a paste |
| An earlier session | `Zomboid/Logs/logs_<date>/<date>_<time>_DebugLog.txt` | the game moves old DebugLogs here at the next launch; pick by date and time |

An MP problem wants **both** halves, the client's `console.txt` and the server log. A
server-side failure (loot, timed actions, the target re-check, strain) is only in the server
log; a desync shows as a difference between the two.

If the user has relaunched the game since the test, `console.txt` already holds the new launch.
Use the DebugLog from the test's time instead. `Zomboid/Logs/<date>_<time>_connections.txt`
tells a join (to someone's server) from a hosted game, when the user doesn't say.

**An old log ran old code.** Map it to the tree at that time (`git log --until=<date> -1`, and
remember uncommitted work may have run too) before reading any `file:line`, and check whether
the code has since been fixed or deleted (`git log --since=<date> -- <file>`) before sending
anything to `/fix-bug`. When a bug's start or end matters, scan the neighbouring DebugLogs in
the same folder: the launch where an error first and last appears brackets the change.

## 2. Run the scanner

```
python .claude/skills/read-console/scripts/scan.py                  # console.txt, every load pass
python .claude/skills/read-console/scripts/scan.py --last           # only the latest load pass
python .claude/skills/read-console/scripts/scan.py <log> [<log> …]  # any other log, several at once
```

Flags: `--info` also lists our non-error prints (hook banners, probes, the loot audit).
`--others N` lists the N most frequent other-mod Lua exceptions. `--server` treats a log as a
server log; a file named `coop-console` or `server-console` gets that automatically.

A log holds several **load passes**: the game reloads its mod list at the main menu, on entering
a world and on joining a server. The scanner reports each one separately. The last pass is
usually the one the user tested, but a failure at the main menu sits in an earlier pass.

How to read each line it prints:

| Line | Meaning |
|---|---|
| `== pass N … mods: X` | which of our mods loaded in that pass: `RadArcheryRestrung` (this repo), `RadArcheryMPTest` (the twin), `RadArchery` (the **frozen 1.9.1** mod) or `RadArcheryReforged` (this repo's id until 2026-10-27; after that a **stale copy**, its Workshop item deleted) |
| `!! … loaded TOGETHER` | two of ours in one game. They share every `Base.*` id and Lua global, so **nothing else in that pass means anything**. Stop and tell the user |
| `note: RadArchery is the FROZEN 1.9.1 mod` | the user tested the old mod, not this repo. Ask whether that was intended before reading on. For a log from before 2026-10-01 the scanner says instead that the id **was** this repo then |
| `hooks: 5/5` | the five hook banners the client prints at every Lua load since 2026-09-07. `MISSING` in a client log with our mod loaded means our client Lua did not run, or a different copy ran |
| `save: Sandbox/<name> (created …)` | the world that loaded, and when it was made. A world made before a rename carries the old ids and sandbox keys, so compare its age with the change under test |
| `world: NOT loaded in this pass` | the pass never reached a world, so `server/` Lua and anything on world load never ran. "No errors" there proves nothing about them |
| `!! the server TERMINATED` | the server log ends in a shutdown; the last error before it is printed, from whatever source. A crash before the world loads means the test never happened |
| `!! a path shows our mod loaded from …` | a path in the log names a Steam subscription or the Workshop staging folder as the copy that ran. A staging folder may symlink back into `mods/`, so it can be the live tree **at the time of the launch**; a later commit is still not in it |
| `!! the server sent Workshop item <id>` | joining a server downloaded one of our Workshop items; the next pass runs that copy, whatever the local folder holds. No stack frame is needed to know it |
| `!! ran Lua that is in NEITHER checkout` | a stack frame names a file that neither RadArchery nor the twin has. The copy that ran is a Workshop subscription, the staging folder or an older build |
| `ERROR` / `WARN  xN  line L  file:line  message` | one kind of failure of ours, at the first log line where it appeared. `xN` counts log records, and one failure is often logged two or three ways, so read it as "seen", not "happened N times". `file:line` is the deepest frame in our code |
| `ids (n): …` | the item ids or sandbox keys that one entry covers |
| `frames:` | our call chain, innermost first |
| `hint:` | the usual cause, and the rule page that explains it |
| `known xN: …` | ours, expected, and harmless; the reason is printed. Never report these as findings |
| `engine/other mods: …` | counted, not read. They are not ours |

To see the raw lines behind an entry, read the log at that line number (`Read` with `offset`).
The scanner shows the top of a trace, not all of it.

## 3. Triage, in this order

1. **Which mod, and which copy, ran.** Check the pass header, the `!!` lines and the hook count
   before any error. If the copy that ran is not the tree under test, every other finding is
   about some other code. Say so first, and point the user at the cause:
   - a Workshop subscription to our own mod shadows the local folder (memory:
     `workshop-copy-shadows-local-dev-tree`). The tell is a path under
     `steamapps\workshop\content\108600\` in a frame or exception, or a stray Lua file;
   - a path under `Zomboid\Workshop\…\Contents\mods\` means the **staging** folder loaded;
   - testing the twin means RadArchery must be disabled, and the reverse.

   One launch often loads **different** mods of ours in sequence: the frozen mod at the main
   menu, the twin after joining a server, Restrung after a mod-list change. That is not the
   `TOGETHER` problem, but it means "the console" covers several tests. Name the pass you read.
2. **Items the save lost** (`cannot create item` / `skipped bytes`). The game deleted a saved
   item whose id this build does not define. With an old world that is expected; with a world
   made on the current build it is a save break, the worst kind of bug here
   (`mod-inventory.md`: a `Base.*` id has no alias). Say which, from the `save:` line's age.
3. **Parse errors** (`KahluaException: <file>.lua:<line>: … expected near …`). The whole file
   failed to load, so everything it defines is nil. A later `tried to call nil` is fallout
   **only if its call chain reaches something that file defines**. Check the frames: a second
   error in an unrelated file is a second bug, and blaming the parse error for it sends the user
   after the wrong one.
4. **Runtime Lua exceptions** in our files. Open `file:line` in the copy that ran: this repo, or
   `../RadArcheryMPTest` when the pass loaded the twin. If the line no longer matches the
   message, the session ran older code. **Scripts, `perks.txt`, `sandbox-options.txt` and
   translations parse at startup only**, and `/reloadlua` with no filename is a silent no-op
   (`CLAUDE.md`). Ask whether the user fully restarted.
5. **Script, animation and sandbox warnings.** Each carries a hint naming its rule page. A
   `couldn't find "c:\…\animsets\…"` with a lowercased path is the `x_extends` / `x_include`
   trap (`animation-nodes.md`), and it breaks a Linux server even when the local game is fine.
6. **Other mods and the engine**, when ours is clean but the bug needs other mods, or when our
   code throws only in one modlist or one save. Run `--others 5` (vanilla Lua frames are
   included) and name the suspects. They are suspects, not proof. The next step is the
   `mod-conflict-explorer` agent with those mods **named**; it never sweeps every mod. To rule
   ours out of an engine crash, check that no frame in its trace is ours and that the failing
   vanilla file is not one we hook (`grep -rn <function> 42/media/lua`).

Server-side Lua runs only once a world loads, so its prints (`XP hook installed`, …) appear
deep in the log, among the `WorldGen` warnings. Their absence from a pass that never reached
the world is normal. The `OnClientCommand` installers (`archery target installed`,
`bow strain installed`, `prone un-nock installed`, `vehicle un-nock installed`) are guarded to
the MP server, so they never print in single player or in a client's log. The scanner marks a
pass that never reached a world; a hosted server that crashes while generating it is the usual
cause.

## 4. When the log is clean

A clean log answers "did anything throw", nothing more. If the user's complaint is that
something *didn't happen*:

- Say plainly that nothing threw, and that the log cannot show a silent no-op.
- `--info` shows which of our prints did fire. A missing install line (`… NOT installed`,
  `DEGRADED`) is printed by our own code exactly when a hook could not attach.
- `RadArchery.Debug = true` in `RadArcheryRegistry.lua` turns on verbose logging and the loot
  audit on world load. Suggest it for a retest, and remind the user it must be off again before
  anything ships.

## 5. Report

Keep it short. The user wants the verdict, not the log.

- [ ] The log and pass read, and which mod (and copy) ran.
- [ ] Each finding: severity, count, `file:line`, the message in one line, the hint's rule page,
      and the next step. Don't paste raw traces beyond the top frames.
- [ ] The known-harmless lines, as one count, so the user knows they were seen and dismissed.
- [ ] What the log could not tell you: no server log, a launch that was not the test, a
      feature that fails silently.

Reading the log is diagnosis only. Don't edit code because of it unless the user asks. A real
bug goes to `/fix-bug`, written from the vault's `Planning/templates/bug-report.md` with the
scanner's lines pasted in. Never edit or delete a log file.

## Known lines, so you don't chase them

The scanner already files these under `known`. They are listed here so a raw read doesn't
re-raise them:

- `no such sound "null" in item Base.Rad…Bow`: every bow sets `SwingSound = null` and
  `ImpactSound = null` on purpose.
- `adding unknown item param "Type"`: every item keeps a legacy `Type =` line beside
  `ItemType`, and `Item.java` has no branch for it (`skill-books.md`). It is logged only with
  DetailedInfo logging on.
- `NoSuchFileException … \media\actiongroups` or `\media\AnimSets` under `common\` or a version
  folder: the engine probing for optional folders a mod doesn't ship.
- In a server log, `Missing translation` and `Could not find icon`: a server loads no textures
  and not every translation. Check a client log before calling either a bug.
- `unknown SandboxOption "RadArchery.<old key>"` for a key that is **not** in this tree's
  `sandbox-options.txt`: the world or server settings were made with an older build, usually the
  frozen 1.9.1 keys. The scanner checks the key; a **current** key stays an `ERROR`.
- `Learnable CraftRecipe RadArcheryBowyerMag<n>Learned does not exist`: the two magazine
  markers are synthetic names, not recipes, on purpose (`bowyer-magazines.md`).
