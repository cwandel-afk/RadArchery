---
description: Re-prove the radarchery-lua-standards skill against the installed Project Zomboid jar after a game update, and rewrite any claim that drifted
---

Re-verify every engine claim in the `radarchery-lua-standards` skill against the **installed**
game, and rewrite the skill where the game changed. Run it after every Project Zomboid update, and
before trusting the skill on a build newer than its `Verified against` line.

The skill lives at `.claude/skills/radarchery-lua-standards/`: `SKILL.md` holds the claims,
`verify-claims.sh` holds one probe per claim. Probe IDs match the skill — `R<n>` is row n of the
rules table, `F<n>` a folder fact. `R2` is a project rule and has no probe.

This is not an audit in `tools/` and must never become one: it guards a skill page, not core
functionality (CLAUDE.md). It edits only the two skill files — never shipped code.

## 1. Decide whether a run is needed

- Read the installed build: `grep -m1 "version=" "$USERPROFILE/Zomboid/console.txt"`.
- Read `Verified against` in `SKILL.md`. Same build → say so and stop unless asked to force.
- `console.txt` is rewritten every launch, so the build is only current if the game was started
  after the update. If the user has not launched since, ask them to.

## 2. Run the probes

```bash
bash .claude/skills/radarchery-lua-standards/verify-claims.sh
```

Set `PZ_INSTALL` if the game is not at `D:/SteamLibrary/steamapps/common/ProjectZomboid`, and
`PROBE_DIR` to a folder in the scratchpad so the extracted classes are kept for step 3.

Every line is one of:

| Result | Means | Do |
|---|---|---|
| `PASS` | the claim still holds on this build | nothing |
| `DRIFT` | the probe's pattern no longer matches | step 3 — it is **not yet** proof the claim is false |
| `PROBE-BROKEN` | a class or file is missing, so the probe could not look | find where it moved (step 3), fix the probe first |
| `INFO` | numbers quoted in the skill (timed-action counts, build) | update the skill if they changed |

All `PASS` and no `INFO` change → go to step 5.

## 3. Investigate each DRIFT and PROBE-BROKEN — read the bytecode, do not infer

A probe matches text in a `javap` dump, so a renamed method or a refactor looks exactly like a
changed behaviour. For each one:

- Disassemble the class the probe names: `javap -c -p -cp "$PROBE_DIR" <class>`, and read the
  method in full — not a grep of it.
- If the class moved, find it: `unzip -Z1 "$PZ_INSTALL/projectzomboid.jar" | grep -i <name>`.
- Decide which it is, and write down the bytecode lines that prove it:
  - **Probe stale, claim true** → fix the probe's pattern in `verify-claims.sh`.
  - **Claim changed** → rewrite the skill (step 4), then fix the probe to assert the new behaviour.
- The decompile under `ZomboidModStuff/DecompiledZomboid` is older than the install. Use it only to
  find where to look; the jar is the evidence.
- Never mark something verified by reasoning, a forum post or another AI's summary. Unproven →
  say so in the report and leave the old text marked `UNVERIFIED on <build>`.

## 4. Rewrite the skill

- Change only the rows that drifted. Keep the table shape, the probe IDs and the `Check` column.
- **Project rules stay even when their engine reason dies.** R1 (filename prefix), R2 (one global)
  and R6 (no `loadstring`) are this repo's choices — if the engine fact under one changes, rewrite
  the *reason*, not the rule. Dropping or reversing a rule is the user's decision: ask.
- A claim that became false and carries no rule (e.g. a folder fact) is corrected in place.
- If a change flips a red flag or an allowed global, update those lists too.
- Re-run the skill's `Check` column against `42/media/lua`. **Report** new violations; do not fix
  shipped code from this command — that is a separate task.

## 5. Hand back the in-game checks

The jar cannot prove what Lua sees at runtime. Ask the user to run these in the debug console and
read the answer from `console.txt` (it is logged as `LOG  : Lua ... > <value>`):

| Check | Expect |
|---|---|
| `print(loadstring)` | `function 0x...` (R6) |
| `print(load, dofile, loadfile)` | `nil nil nil` (R6) |

A changed answer is a DRIFT: go back to step 3.

## 6. Stamp and report

- Re-run `verify-claims.sh` until every line is `PASS`.
- Update `Verified against` in `SKILL.md` with the build, its hash and today's date, plus the
  in-game results.
- Report: a table of every probe, with its old result, what you found, and the action taken; the
  skill rows rewritten; any new `Check` violations; anything left `UNVERIFIED`.
- Do not commit. Show `git diff .claude/skills/radarchery-lua-standards/` and let the user decide.

Checkpoint: end the report with one line — `proceeding` if everything passes and is stamped, or
the concern that stopped you.
