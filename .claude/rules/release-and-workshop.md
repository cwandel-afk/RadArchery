---
paths:
  - "tools/sync-workshop.ps1"
  - "preview.png"
  - "42/preview.png"
  - "mod.info"
  - "42/mod.info"
  - "README.md"
---

# Staging a Workshop upload

`powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1` stages the Steam Workshop
upload. **Run it before every upload.** The Workshop item lives at
`Zomboid/Workshop/RadArcheryRestrung/` (outside this repo; mod id `RadArcheryRestrung`, Workshop id `3828438336`, first uploaded
**unlisted** 2026-10-27 — `visibility=unlisted` in `workshop.txt` is what keeps a re-sync from
flipping it public). A Workshop id is assigned only at an item's first upload: with no `id=` line
the uploader creates a new item and writes the id into the **staged** `workshop.txt` only
(`SteamWorkshopItem.java:577-655`), so it had to be copied back into this repo by hand.

**`Zomboid/Workshop/RadArchery/` is the FROZEN original** (id `3775407541`, 1.9.1). Since 2026-10-01
it is a plain `git archive 9cee394` copy with no junctions; never point `sync-workshop.ps1` at it
again — the script's junction check throws there by design (`memory-project-history.md`).

**`RadArcheryReforged` (`3811905927`) is gone.** It was this repo's identity from 2026-10-01 to
2026-10-27, never listed, and was deleted once Restrung was verified; its staging folder went with
it. **Never delete a staging folder with a recursive delete while its junctions exist** -- unlink
`42` and `common` first (`rmdir` on the junction), or the delete walks into this repo.

The staging layout is deliberate:

- `Contents/mods/RadArcheryRestrung/42` is a **junction** to this repo's `42/`, so all game content is
  always live and can never be stale.
- `Contents/mods/RadArcheryRestrung/common` is a **junction** too, since 2026-09-14. `spriteModels.txt`
  lives under `common/media/`, not `42/media/`, and without it the archery target reaches
  subscribers as a flat sprite with no error (`archery-target.md`).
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

## preview.png must be 256x256 or 512x512, square

`SteamWorkshopItem.validatePreviewImage` (`SteamWorkshopItem.java:487-505`) accepts a PNG only if
it is **square and exactly 256x256 or 512x512**, and at most **1024000 bytes**. `validateContents`
calls it at line 520 and returns `PreviewDimensions` / `PreviewFileSize` / `PreviewFormat`
**before** the upload starts, so a wrong-sized image does not degrade -- it refuses the whole
item. There is no 1024x1024 tier; Steam itself would take one, the game will not.

This bit on 2026-09-09, and the way it presented is the part worth remembering: the art was
re-exported at 1024x1024 into both this repo and the twin, uploads kept succeeding, and the
listing thumbnails simply never changed. Two faults were hiding each other. The staged copies at
the Workshop root were still the Aug 7 512x512 image because `sync-workshop.ps1` had not been run
since -- and because `Contents/mods/*/42` is a junction, the *content* went up fresh every time,
so nothing about the upload looked wrong. `n_SetItemPreview` (`SteamWorkshop.java:160`) kept
re-sending a byte-identical old PNG, and Steam correctly did nothing with it. Had the sync been
run, the upload would have failed loudly instead.

**`sync-workshop.ps1` now gates on this**, alongside the comment audit and the description-length
check, and like them it runs before any copying so a blocked run leaves the upload folder exactly
as it was. It reads the dimensions out of the PNG IHDR chunk directly, so it needs nothing
installed. The end-of-script MD5 verify cannot cover this: it proves the staged copy matches the
source, which is no help when the source itself is the unusable file.

If the thumbnail still looks stale on the Steam page after a good upload, hard-refresh -- the CDN
caches it browser-side.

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
