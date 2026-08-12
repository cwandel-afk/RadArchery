# RadVision Implementation Plan

**Goal:** Ship RadVision V1 — a standalone client-side Build 42 mod that outlines every zombie the
engine already considers visible to the player, in a configurable color, so buildings drawn in
front of them can no longer hide them.

**Spec:** `docs/superpowers/specs/2026-07-30-radvision-design.md`

**Architecture:** New top-level mod folder `mods/RadVision/`. Three client Lua units —
`RadVisionSettings` (defaults/validation/persistence), `RadVisionOutline` (per-tick outline pass),
`zz_RadVisionModOptions` (PZAPI options page) — plus an offline Lua test harness copied from
RadBags. No scripts, no textures, no models, no server code, no network traffic.

**Tech stack:** PZ Build 42, Lua 5.1 (Kahlua), JSON translations, `PZAPI.ModOptions`.

## Global constraints

- **Repo root:** `C:/Users/cwand/Zomboid/mods` (one git repo, no remote). Branch: `radvision`.
- **Client-only.** Nothing goes in `media/lua/server/`. This mod has no world or save state.
- **No placeholder assets.** RadVision needs no textures or models; do not create any.
- **`mod.info` floor:** `versionMin=42.12.13`, matching RadBags/RadGunMod.
- **Load order matters.** Client Lua loads alphabetically; the options file is `zz_`-prefixed so
  it runs after `RadVisionSettings.lua` and can seed widgets from saved values.
- **Never verify by looking at zombies.** The per-zombie decision must be exercised by
  `tests/outline_spec.lua` against fakes. In-game checking is confirmation, not verification.
- **Commit after each task.** Do not push.

---

### Task 1: Branch and scaffold

**Files:** `RadVision/mod.info`, `RadVision/42/mod.info`, directory skeleton.

- [ ] Create branch `radvision` from `main`.
- [ ] Create `RadVision/42/media/lua/client/RadVision/`,
      `RadVision/42/media/lua/shared/Translate/EN/`, `RadVision/tests/`.
- [ ] Write both `mod.info` files (identical, per B42 convention).
- [ ] Verify: `ls RadVision` shows `mod.info` and `42/`.

### Task 2: RadVisionSettings

**Files:** `RadVision/42/media/lua/client/RadVision/RadVisionSettings.lua`

- [ ] `defaults = { enabled = true, outlineColor = { r=1.0, g=0.85, b=0.15, a=1.0 } }`.
- [ ] Pure helpers: `serialize`, `deserialize`, `merge` — `merge` fills missing keys from
      defaults, drops unknown keys, rejects wrong-typed values, and recurses into `outlineColor`
      so a partial or garbage color table degrades per-channel instead of wholesale.
- [ ] `load()` / `get()` / `save()` over `RadVision_settings.txt` via `getFileReader`/`getFileWriter`.
- [ ] Produces: the settings store both other units read.

### Task 3: RadVisionOutline

**Files:** `RadVision/42/media/lua/client/RadVision/RadVisionOutline.lua`

- [ ] Pure predicate `shouldOutline(zombie, playerIndex)` — nil-safe; false if
      `isTargetAlphaZero(playerIndex)` (engine says not visible); false if
      `isOutlineHighlight(playerIndex)` (vanilla melee outline owns the target); else true.
- [ ] `run(player)` — bail on disabled / nil / dead player / nil cell; read playerIndex and color
      once; walk `getCell():getZombieList()` 0-indexed; apply flag + color to passing zombies.
- [ ] `install()` on `OnGameStart` — capability-probe `getCell` and the four `IsoObject` methods;
      register `Events.OnPlayerUpdate` only if all present.
- [ ] Circuit breaker: one `pcall` per tick (not per zombie), consecutive-failure counter reset
      on a clean tick, deactivate after 5.
- [ ] Consumes: `RadVisionSettings`. Produces: the runtime behavior.

### Task 4: Mod Options page

**Files:** `RadVision/42/media/lua/client/RadVision/zz_RadVisionModOptions.lua`,
`RadVision/42/media/lua/shared/Translate/EN/IG_UI.json`

- [ ] Feature-detect `PZAPI.ModOptions` and `addColorPicker`; skip cleanly if absent.
- [ ] `addTickBox` for enable, `addColorPicker` for outline color, seeded from saved values.
- [ ] `opt.apply` mirrors widget values into `RadVisionSettings` and calls `save()`.
- [ ] `IG_UI.json` with `HEADER_IG_UI_EN_RadVision` marker plus the option labels; Lua uses the
      `getText(k) ~= k` fallback pattern so labels work even if translations fail to load.

### Task 5: Offline tests

**Files:** `RadVision/tests/run.lua`, `settings_spec.lua`, `outline_spec.lua`

- [ ] Copy the RadBags harness (`describe`/`it`/`assertEqual`/`assertTrue`, non-zero exit on failure).
- [ ] `settings_spec` — round-trip; merge fills/rejects/drops; nested color survives; nil and
      garbage input yield full defaults.
- [ ] `outline_spec` — fake zombies: visible outlines; alpha-zero skipped; already-flagged
      skipped; nil handled; per-playerIndex independence.
- [ ] Verify: `luajit RadVision/tests/run.lua` exits 0 with every test passing.

### Task 6: Docs and handoff

- [ ] `RadVision/README.md` — what it does, why, the settings, the fake-dead limitation.
- [ ] `RadVision/CLAUDE.md` — mod-specific guidance, matching the RadArchery precedent.
- [ ] Note RadVision in the workspace `CLAUDE.md` alongside the other Rad* mods.
- [ ] Report to user for in-game testing (spec §Testing, steps 1–8).
