---
description: Regenerate the decompiled Project Zomboid engine tree from the installed projectzomboid.jar after a game update, keeping the previous tree as a dated backup
---

Rebuild `~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid/zombie` from the **installed**
jar with Vineflower, so `File.java:line` citations and the `decompiled-zomboid-explorer` agent
read the current build. Run it after every Project Zomboid update. It touches only the decompile
folder and the two "last regenerated" notes — never shipped code.

Paths (override if the box differs; the vault's `Documentation/dev-setup.md` §5 has the same
recipe for humans):

```bash
JAR="D:/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar"
DEST="$HOME/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid"
VF_VER=1.11.1
```

`S` below is this session's scratchpad directory — never decompile inside the repo or `DEST`.

## 1. Decide whether a run is needed

- Current tree's build: `grep -n "new GameVersion(" "$DEST/zombie/core/Core.java"`.
- Compare mtimes: `ls -la --time-style=long-iso "$JAR" "$DEST/zombie/core/Core.java"`.
- Jar not newer than the tree → say so and stop unless the user asks to force.

## 2. Fetch Vineflower and check it

```bash
mkdir -p "$S/vf" && cd "$S/vf"
curl -sSfLO https://repo1.maven.org/maven2/org/vineflower/vineflower/$VF_VER/vineflower-$VF_VER.jar
curl -sSfL  https://repo1.maven.org/maven2/org/vineflower/vineflower/$VF_VER/vineflower-$VF_VER.jar.sha1; echo
sha1sum vineflower-$VF_VER.jar
```

The two hashes must match; if not, stop and report. A newer Vineflower is fine if the user asks —
check Maven Central for the version, and update `VF_VER` here and in `dev-setup.md`.

## 3. Decompile (run in the background, ~10 min)

```bash
mkdir -p "$S/out"
java -Xmx4g -jar "$S/vf/vineflower-$VF_VER.jar" --only=zombie/ --log-level=warn "$JAR" "$S/out" > "$S/vf.log" 2>&1
```

`--only=zombie/` decompiles just the engine; the bundled libraries are copied out as raw
resources and ignored.

## 4. Check the output before swapping

- `find "$S/out/zombie" -name "*.java" | wc -l` — compare with the old tree's count; a big drop
  means something failed.
- `grep -rl "\$VF: Couldn't be decompiled" "$S/out/zombie" | wc -l` — list any hits to the user.
- `grep "WARN\|ERROR" "$S/vf.log"` — warnings in bundled libraries (okhttp etc.) are noise; any
  naming a `zombie/` class gets reported.
- New build: `grep -n "new GameVersion(" "$S/out/zombie/core/Core.java"`.

## 5. Swap, keeping the old tree

```bash
OLD_DATE=$(date -r "$DEST/zombie/core/Core.java" +%Y-%m-%d)
mv "$DEST/zombie" "$DEST/zombie.$OLD_DATE" && cp -r "$S/out/zombie" "$DEST/zombie"
```

If `zombie.$OLD_DATE` already exists, stop and ask. Offer to delete older `zombie.<date>`
backups (ask first — never delete one unprompted); keep at most the one just made.

## 6. Update the "last regenerated" notes

- `CLAUDE.md`, the **Ground every engine claim** convention: the build and date it was
  regenerated from.
- Vault `Documentation/dev-setup.md` §5 (filesystem path
  `C:/Users/cwand/OneDrive/Documents/Obsidian Vaults/RadArchery`): the same build/date and the
  backup folder name.
- Grep the memory folder for "decompile" and fix any memory that calls the tree stale on a point
  the new tree now gets right.

Do not commit unless asked.

## 7. Report

New build, file count (old → new), failures, the backup folder name, and the follow-ups: run
`/verify-lua-standards` for the new build, and note that the Umbrella Lua stubs in `library/`
are pinned to their own version and are not refreshed by this command.
