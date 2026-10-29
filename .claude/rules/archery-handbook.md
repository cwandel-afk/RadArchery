---
paths:
  - "42/media/lua/client/RadArcheryHandbook*.lua"
  - "42/media/lua/shared/RadArcheryHandbook*.lua"
  - "42/media/textures/Handbook/**"
---

# The Archery Handbook

A 14-page in-game reference panel (12 at launch 2026-09-24; Crossbow and Slingshot since). An
`ISCollapsableWindow` with an `ISScrollingListBox` of pages on the left and one `ISRichTextPanel`
body on the right, modelled on vanilla's `SurvivalGuide.lua` minus the video panel and the joypad
machinery. Six files:

| File | Holds |
|---|---|
| `shared/RadArcheryHandbookData.lua` | pure data and pure functions — tier bands, the keybind's two string values |
| `shared/RadArcheryHandbookKeybind.lua` | the one keybind's `keyBinding` rows |
| `client/RadArcheryHandbookPanel.lua` | the window, `registerPage`, banner sizing |
| `client/RadArcheryHandbookPagesRoster.lua` | the seven "what exists" pages |
| `client/RadArcheryHandbookPagesSystems.lua` | the seven "how it works" pages |
| `client/RadArcheryHandbookAccess.lua` | the two entry points — keybind and context menu |

**The window class is file-local** (`local RadArcheryHandbookPanel`, since the 2026-10-05 Lua
standards pass). Every other file reaches it only through the `RadArchery.HandbookPanel` facade
(`open`, `toggle`, `registerPage`, `pages`), after `require "RadArcheryHandbookPanel"`.

**Nothing here is networked and nothing draws while the panel is closed.** `lua/client` is
checksum-only on a dedicated server (`GameServer.java:1453`), and other players see nothing when
one player opens it.

## Every number on a page is generated at build time, never hand-typed

`build()` re-runs on each page selection rather than being snapshotted, and reads from the
registry or from the **SCRIPT template** via `getScriptManager():getItem(id)` — never from an
equipped instance, whose condition and modData would make the stat wrong. That is the whole
contract: a rebalance in `RadArcheryRegistry.lua` or a `scripts/` retune cannot leave a stat on a
Handbook page stale, so **never hard-code a number into a page body**. Prose with a placeholder
substituted in is the pattern; a literal is a bug waiting for the next retune.

Three supporting rules that follow from it:

- **Never build a display name or an asset path from an item id.** Asset stems and display names
  both diverge from the id on purpose (`mod-inventory.md`, `models-and-icons.md`). Names come from
  `script:getDisplayName()`, icons from `script:getIcon()`.
- **A missing item is MARKED, not an error.** `notInstalled()` renders a row saying so, because the
  page enumerates a roster that a future edit can outlive.
- **A detonating arrow shows two lines in place of Recovery** (2026-10-06, both verified in game).
  `arrowRows` in `RadArcheryHandbookPagesRoster.lua` asks `RadArchery.arrowDetonates(entry)` and
  renders `IGUI_RadArcheryHandbook_Field_Detonates` ("Goes off where it stops:") with the `Yes`
  tier, then `IGUI_RadArcheryHandbook_Field_Ignition` (needs a lighter or matches to nock; a dud if
  none is carried when it lands). A `0%` recovery line would read as a bug, since the row never
  rolls. Both keys are in all six `IG_UI.json`. `ARROW_ORDER` pins `firecracker` right after
  `fletched`, and `RadArchery.HandbookMagazines` carries the third magazine
  (`firecracker-arrow.md`).
- **The crossbow field guide** (2026-10-21, verified SP and on a dedicated server;
  `crossbow.md`). `RadArchery.HandbookMagazines` has a fourth row,
  `Base.RadMagazineUnidentifiedFlyingBolts`, with an English-literal note like its siblings, so
  `handbookPageForItem` opens Skill books & Magazines on its right-click and the page lists it.
  `crossbowRows` adds one line after Muscle strain, `IGUI_RadArcheryHandbook_Field_CockTime` +
  `IGUI_RadArcheryHandbook_CockTimeValue` ("x%1 once %2 has been read"), built from
  `RadArchery.CrossbowCockMagTimeFactor` and the magazine's display name, so a retune cannot leave
  it stale. **It reads no player state**: the Handbook has no player dependency, and the
  magazine's own tooltip says "Already read". The two keys and the `Body_SkillBooksMagazines`
  paragraph are in CN, EN, ES and FR only; IT and PTBR carry no full Handbook block and fall back
  to English (`translations.md`).

## `require` has NO cache, so `registerPage` must be idempotent

`require` (`LuaManager.java:4944-4959`) resolves the name against `LuaManager.paths` and calls
`RunLua` **every time** — there is no `package.loaded` equivalent and the file body re-runs on each
call. `PagesRoster` requires `PagesSystems`, and the loader also runs `PagesSystems` on its own, so
a `registerPage` built on `table.insert` would register those seven pages **twice**. It matches on
`id` and overwrites instead.

**The `require` is load-bearing, not tidiness.** `LoadDirBase` sorts its file list
`String.CASE_INSENSITIVE_ORDER` (`LuaManager.java:1186`), so `PagesRoster` loads *before*
`PagesSystems` on name order alone. Without the explicit require, "Start here" — a Systems page —
would not be first in the list box. Adding a page file whose name sorts earlier re-opens this;
require what must precede it rather than renaming files to game the sort.

## The keybind: press edge, unbound by default, and never reassign `keyBinding`

- **`OnKeyStartPressed` is the press edge** — `down[n] && !lastDown[n]`
  (`GameKeyboard.java:72-81`). Despite the names, `OnKeyPressed` is the **release** edge and
  `OnKeyKeepPressed` is the repeating one. A toggle belongs on the press edge or it fires on
  key-up.
- **Shipped UNBOUND (`Keyboard.KEY_NONE`)**, the convention vanilla uses for `PanCamera` and
  `Toggle UI`, which removes any default-key collision with another mod outright. This is safe
  because an unbound name resolves to `KEYBINDING_EMPTY`, whose `keyValue()` is **0**
  (`Core.java:388`, `:2855-2861`), and the key loop starts at `n = 1` — so the handler can never
  fire until the player binds it under Options > Key Bindings.
- **NEVER write `keyBinding = {}`.** Only vanilla may, and it loads first
  (`LuaManager.java:1180-1182`). A copy of that line in a mod wipes every other mod's bindings
  with **nothing in `console.txt`** — use `keyBinding = keyBinding or {}`.
- A row with a `value` in brackets and **no `key` field** is a section header, not a bind
  (`MainOptions.lua:2170`); ours is `[RadArchery]`.
- `keyBinding` parses at startup only. `MainOptions.loadKeys()` will not see a change without a
  **full restart** — `/reloadlua` is no help here.

## Banners are sized from the texture, and a missing one is skipped

Banner art lives in `textures/Handbook/` so twelve files do not bury the 108 item icons. A banner
is sized from **its own dimensions against the live body width**, so neither a window resize nor a
banner authored at a different height can push it past the margin and get clipped. A missing
banner renders as nothing rather than throwing, because `getTexture` returns `nil`
(`models-and-icons.md`) — which is what lets an unfinished art pass still ship a readable page.

Item icons on a page are passed to `<IMAGE:>` as **bare names**, never constructed paths; that is
the only form that reaches the eight vanilla atlas icons this mod borrows, which have no file under
our own `textures/`. The mechanism is in `models-and-icons.md`.

## The Slingshot page

The 14th page, and the second outside the bow roster after the crossbow's (`slingshot.md`). The
slingshot's rows use the **bow** tier bands (it is on the bow ladder) plus a "Head shots to kill"
line from `headShotsToKill`; the marble shows damage and recovery with **no tier**, since its x2.1
is not on the arrow scale; the pouch is listed under Packs from
`RadArchery.HandbookSlingshotPacks`. `handbookPageForItem` routes `Slingshots`,
`MarbleByItemKey` and `HandbookSlingshotPacks` to `"slingshot"`; the banner is the Bows one.
`handbook-tier-test.lua` keeps `Bows == 8` and asserts those routes.

**The shotgun primer** (2026-10-25, verified in SP) is listed from `SlingshotAmmoPreference`
(marble, then primer) through the same `marbleRows`. For a row where `RadArchery.ammoBangs` is
true it renders Damage, then the existing `IGUI_RadArcheryHandbook_Field_Detonates` ("Goes off
where it stops:") with `Yes`, and returns: **no Recovery line and no Lands-on-the-ground line**,
and no new translation key. The marble's rows and the head-shot row (still the marble's) are
unchanged; `RadShotgunPrimerPack` is under Packs from `HandbookSlingshotPacks`. One sentence of
`Body_Slingshot` and `Body_SlingshotAiming` in all six `IG_UI.json` now names both rounds
(marbles drop to the ground, primers bang and leave nothing). `handbook-tier-test.lua` routes the
primer and its pack to `"slingshot"` and the bang profile and registrar to nothing
(`shotgun-primer.md`).

**The bearing and the rock** (2026-10-26, verified in SP) needed no page code: `buildSlingshot`
loops `SlingshotAmmoPreference`, so the page lists bearing, marble, rock, primer in that order, and
`marbleRows` prints `Damage x2.70 / x2.10 / x1.60`, `Recovery 90% / 80% / 60%` and "Lands on the
ground: Yes" for the first three. The head-shot row is still the marble's. `RadBallBearingPack` is
the third Packs row in `HandbookSlingshotPacks` (pouch, primer pack, bearing pack). Both body
strings, in all six `IG_UI.json`, now name bearings, marbles and chiselled rocks as dropping to the
ground and say a fired round "can sometimes be picked up again". `handbook-tier-test.lua` routes
the bearing, its pack and the rock to `"slingshot"` and both new registrars to nothing.

**The page follows `SlingshotUsesAiming`** (2026-10-23, observed in SP: it reads exactly as before
while the option is off). While it is on, `buildSlingshot` uses
`IGUI_RadArcheryHandbook_Body_SlingshotAiming` (names Aiming, half a firearm's rate) and the head
shots line uses `IGUI_RadArcheryHandbook_HeadShotsValueAiming` ("at Aiming 10"), its numbers from
`RadArchery.slingshotHeadShotsToKill(..., aimingOn, ...)`, which adds Aiming's 6 crit per level
instead of the Archery ladder. Off, that function equals `headShotsToKill` level for level
(`bow-balance-test.lua` pins it). The hit / crit / range rows show the level-0 base, the same in
both modes, so they never switch. `buildSlingshot` reads the option itself when it runs.

Related: [[slingshot]], [[models-and-icons]], [[mod-inventory]], [[archery-skill-xp]], [[muscle-strain]],
[[crossbow]].
