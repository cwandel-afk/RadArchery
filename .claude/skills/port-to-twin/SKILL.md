---
name: port-to-twin
description: Use when moving committed work between RadArchery and its MP test twin RadArcheryMPTest, in either direction — mirroring a merged RadArchery feature or fix into the twin, bringing an MP-verified bow, attachment or animation fix from the twin back to RadArchery, or clearing drift that python tools/parity-audit.py reports. Also when the user says "port it", "port to the twin", "sync the twin", or a plan's release tail names the twin port. Ships a copy script that applies adds, edits, deletions and renames and skips the files allowed to differ.
---

# Port between the twins

`RadArcheryMPTest` is a full copy of this mod with its own identity, used to test on a real
server. A server test there counts for RadArchery **only while the two trees match**. When they
stop matching, nothing warns you: the next fix gets "MP tested" against a stale baseline. That
has happened: the muzzle fix reached RadArchery for all 19 bows while the twin kept the broken
offsets on 18. Porting is how the trees stay matched. It is a step of its own with its own commit.

| Direction | When | Source → destination |
|---|---|---|
| **main → twin** | after RadArchery work merges: features, fixes, agents, commands, `tools/` | `RadArchery` → `RadArcheryMPTest` |
| **twin → main** | after the user confirms an MP fix **in game**, never before | `RadArcheryMPTest` → `RadArchery` |

Both repos sit side by side in `C:/Users/cwand/Zomboid/mods/`. Below, **SRC** is the repo you are
porting from and **DEST** the one you are porting to.

## 1. Put both repos in the right state, then check parity

`parity-audit.py` compares **working trees**, and the script's staleness check reads SRC's
`HEAD`. Both checks mean something only once the checkouts are right:

- **SRC is checked out on the branch that holds the range.** For main → twin that is RadArchery
  `main`. For twin → main it is the twin's verified branch, or twin `main` once that branch is
  merged into it. Merging first is cleaner: the twin's `main` then stays the tested baseline.
- **DEST is on its own `main`**, before you branch in step 3.

Then:

```
python tools/parity-audit.py
git -C ../RadArchery status --short
git -C ../RadArcheryMPTest status --short
```

Check status in **both** repos, whichever way you are porting.

- **Drift that isn't part of this port is its own problem.** Report it, and port it first as a
  separate commit if the user agrees. A port commit that also carries unrelated drift can't be
  reviewed or reverted on its own.
- **An uncommitted file in either repo that matches the other twin is a port someone never
  finished.** Parity reads it as aligned, so only `status` shows it. The script marks it
  `UNCOMMITTED … an unfinished port`. Name it to the user, and commit it only if they say so.

## 2. Pin down the range: committed work only

- One merge commit stands for its whole branch (`aab703b`); the script diffs it against its first
  parent. A branch of several commits is `main..<branch>`. Run `git log --oneline <range>` and
  check that it is the whole change and nothing more.
- **Never port uncommitted work.** The script reads content from git, not from the working tree,
  so an uncommitted edit never rides along. If the work isn't committed, commit it in SRC first.
  (One session nearly copied a `.fbx` re-export the user was still in the middle of writing.)

**twin → main, before anything else:**

- [ ] The user confirmed the fix **in game**. Ask which build they tested, and whether the
      Workshop upload was built from this range. A server test of some other commit verifies
      nothing.
- [ ] **Debug off.** The twin often runs with `RadArchery.Debug = true` for a server test. Read
      the range's diff for that line **and for any added `print` calls** (the script warns only
      on the flag). Turning them off is a twin commit (`chore(mptest): debug off before port`) on
      the verified branch. Ask before making it, then extend the range to include it.

## 3. Branch the destination

- **Twin:** `git -C ../RadArcheryMPTest checkout -b port/<topic> main` for any port of mod
  content. A one-file tooling port (an agent or a command) has gone straight onto twin `main`
  before; that is fine.
- **RadArchery:** `git checkout -b fix/<topic> main`. Never commit onto `main` directly.
  **The script writes into whatever branch DEST has checked out**, so branch before you run it.

## 4. Run the script: dry run first

```
python .claude/skills/port-to-twin/scripts/port.py <SRC> <rev-or-range> --dry-run
python .claude/skills/port-to-twin/scripts/port.py <SRC> <rev-or-range>
```

`<SRC>` is a path: `.` from RadArchery for main → twin, or `../RadArcheryMPTest` for twin → main.
The script lives only in RadArchery (`.claude/skills/` is not ported), so always run it from there.

It prints every file in the range:

| Line | Meaning | What to do |
|---|---|---|
| `WRITE` / `DELETE` | applied, or would be on a dry run | check the list against `git diff --name-status <range>` |
| `ok … already ported` | DEST already matches | nothing |
| `ok … UNCOMMITTED … unfinished port` | DEST matches but never committed it | ask the user (step 1) |
| `skip` | on parity-audit's `ALLOW` list (`mod.info`, `42/mod.info`, `workshop.txt`, `README.md`, `CLAUDE.md`, `preview.png`, `tools/sync-workshop.ps1`, `.claude/settings.local.json`, `.claude/commands/verify-lua-standards.md`, `.claude/rules/`, `.claude/skills/`, …) | nothing; these differ on purpose, but see step 7 for rule pages |
| `REFUSE … uncommitted changes` | DEST has a real local edit there | stop; ask the user |
| `REFUSE … range is stale` | DEST already matches SRC's `HEAD` | already ported, or later commits cover it; check SRC's checkout (step 1) and choose a newer range |
| `REFUSE … has its own edits` | DEST changed this file, and the port would wipe that change | **stop and report.** Use `--force` only after the user says those edits can go |
| `WARN … RadArchery.Debug = true` | debug logging is about to ship | step 2 |

If anything is refused, nothing is written, so a port is never left half-applied.

Deletions and renames are the part a hand port misses. On 2026-09-23 the twin still held seven
scripts for item ids main had renamed long before. The script applies a `D` as a delete, and an
`R` as a delete plus a write.

## 5. Verify in the destination

Run these **in DEST**. They are the same tools, but a port can break a file that passed in SRC
when DEST differed. Report every result.

- [ ] `python tools/parity-audit.py` shows drift 0, or only the lines you reported in step 1.
- [ ] `python tools/comment-audit.py`, always.
- [ ] **The range touches `RadArcheryRegistry.lua` or shared Lua:** run the whole core audit set
      in `CLAUDE.md`. Almost every tool loads the registry.
- [ ] **Bows / nock timing:** `muzzle-attachment-audit.py`, `bow-reload-audit.py`,
      `luajit tools/bow-reload-test.lua`, `reload-timing-audit.py`.
- [ ] **Arrows:** `tracer-config-audit.py`, `arrow-selection-audit.py`.
      **Loot:** `luajit tools/loot-audit-offline.lua`.
- [ ] **An AnimSet XML:** `grep -rn "<x_extends\|<x_include" 42/media/AnimSets/` must print nothing
      (`animation-nodes.md`; no audit checks this any more).
- [ ] **Translations:** no audit checks them. Parse every touched `.json` by hand
      (`python -c "import json,sys; json.load(open(sys.argv[1],encoding='utf-8'))" <file>`) and
      check that none has a BOM.
- [ ] **A test's expected value changes in the range** (a corner like 1550 ms): say so. Never
      edit a test to make the port pass.
- [ ] `git -C <DEST> status --short` lists exactly the files the script printed, plus the
      unrelated dirty files you already noted.

## 6. Commit and merge

Stage **explicit paths**, the deleted ones included. `git add -- <path> …` stages a deletion too,
and naming each path keeps DEST's unrelated dirty files out. Every commit ends with the session's
`Co-Authored-By` trailer.

**main → twin:**

```
port(radarchery): <what the branch did — for a merge commit, the subject of its ^2, not "Merge branch …">

Port of RadArchery <sha>: <one line on what moved>. <Anything left out, and why.>
```

Then, on twin `main`, run `git merge --no-ff port/<topic>`. **Never push the twin.** Its push URL is
deliberately `DISABLED-do-not-push-MPTest-to-the-public-RadArchery-repo`, so a failed push there
is the guard working.

**twin → main:** a normal RadArchery commit (`fix(radarchery): …`) whose body says it was
MP-verified in `RadArcheryMPTest <sha>`. Merge on the user's word, and push only when they ask.
If the verified twin branch isn't merged into twin `main` yet, offer that too, so the twin's
baseline holds the tested fix.

## 7. Documentation (twin → main)

`.claude/rules/` is skipped. If the twin session updated a rule page, that update did **not**
come across. Documentation lands in RadArchery after the in-game verification (`CLAUDE.md`
Conventions), so name the rule-page and `CLAUDE.md` updates as a follow-up task. Write them in
RadArchery, never copy them over the twin's.

## 8. Hand back

**main → twin, when the port feeds a server test:**

- [ ] **Twin Workshop re-upload** (item `3783042290`). This is the user's step: it publishes, and
      it uses the twin's own `tools/sync-workshop.ps1`, which differs on purpose. Never run one
      twin's upload script against the other.
- [ ] **Full server restart.** Scripts, translations and `sandbox-options.txt` parse at startup
      only.
- [ ] **Never enable both mods together.** They define the same `Base.*` ids and the same Lua
      globals, so disable RadArchery before testing the twin.
- [ ] **A deleted item script** means that item vanishes from an existing test world. Say so.
- [ ] If the server shows none of the change, a Workshop subscription may be shadowing the local
      tree. The loader never logs which folder it used; the tell is the missing
      `hook: installed (ours)` lines after `Game booting`.

**twin → main:**

- [ ] Ask whether to merge and whether to push.
- [ ] Ask whether to merge the twin's verified branch into twin `main`.
- [ ] Name the documentation task from step 7.

## What is not a port

- **Twin-only stale files** (`ONLY IN RadArcheryMPTest` lines that predate the range) need a
  resync decision. Never delete them in bulk. Decide file by file: grep for `Base.<id>` used as
  an *item*. Recipe names and `Tooltip_` keys keep the old words on purpose.
- **Adding an `ALLOW` entry** is a design decision, with the reason written into the table. It is
  never a way around a port you didn't want to make. Editing `parity-audit.py` itself is drift
  until that edit is ported too.
