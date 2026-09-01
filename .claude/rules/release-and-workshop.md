---
paths:
  - "tools/sync-workshop.ps1"
  - "mod.info"
  - "42/mod.info"
  - "README.md"
  - "RELEASE-*.md"
---

# Staging a Workshop upload

`powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1` stages the Steam Workshop
upload. **Run it before every upload.** The Workshop item lives at `Zomboid/Workshop/RadArchery/`
(outside this repo; id `3775407541`), and the layout is deliberate:

- `Contents/mods/RadArchery/42` is a **junction** to this repo's `42/`, so all game content is
  always live and can never be stale.
- `mod.info`, `preview.png` and `README.md` are **copies**, because the folder can no
  longer be one junction to the repo root — that shipped the then-existing `planning/` and `tools/`
  to subscribers.
- `preview.png` also exists at the **Workshop root**, and that is the copy Steam uses for the
  listing thumbnail.
- **`CLAUDE.md` is deliberately NOT shipped** (excluded 2026-08-13; it was a copy until then).
  It is the authoring guide for this repo — decompiled-engine notes, invariants and warnings to
  future maintainers — none of which means anything to a subscriber. `README.md` is the
  player-facing document. The same reasoning excludes `.claude/`.

Those copies are the whole reason the script exists: the root `preview.png` silently shipped a
stale 256x256 thumbnail **twice**, because nothing links it to the repo and `git status` cannot
see a Workshop folder that is not in the repo. The script re-creates the junction if missing,
re-copies every shipped file, then verifies each one by MD5 against its source and exits non-zero
on any mismatch. It also prints what it excluded, so a new top-level directory shows up as
excluded and you notice it. Editors leaving `preview.png~` behind are excluded automatically —
under the old whole-repo junction that backup shipped too.

**Un-shipping a file takes only its removal from `$rootFiles`, because the script prunes.** Before
2026-08-13 it copied in but never deleted, so dropping a name would have left the last copy sitting
in the upload folder shipping forever — the same silent-staleness bug as the stale thumbnail, in a
new costume. The prune step deletes any loose file in the destination that is no longer listed
(files only; it must never touch the `42` junction) and reports what it removed. Removing
`CLAUDE.md` is what surfaced this, and the prune is what actually got it out of the upload folder.

# Git

**This directory is a standalone git repo, and it is the working copy.** `origin` is
`github.com/cwandel-afk/RadArchery` (private, created 2026-08-10). Commit and push normally:

```bash
git push origin main
```

There is no longer any workspace repo. `Zomboid/mods` was a single repo holding all five mods
until 2026-08-12, when each was split out into its own; `Zomboid/mods` itself is now an ordinary
directory with no `.git` at all, and `RadArchery/`, `RadBags/`, `RadGunMod/`, `RadVehicleMod/` and
`RadVision/` are five independent repos. Sibling mods are therefore reachable on disk
(`../RadGunMod`, which `tools/loot-audit-offline.lua` still reads) but are **not** part of this
repo's history and never appear in its `git status`.

**Nothing here is a mirror, and `git subtree` plays no part.** Between 2026-08-10 and 2026-08-12
this repo was a push-only subtree split of the workspace repo, edited only via `Zomboid/mods` and
updated with `git push radarchery "$(git subtree split --prefix=RadArchery)":main`. That is dead:
the source repo it split from no longer exists, there is no `radarchery` remote, and running that
command today would fail. Edit files here and push here. The split is why the history reaches all
the way back to 2026-07-27 with files at the repo root rather than under `RadArchery/`.
