---
paths:
  - "42/media/scripts/models/**/*.txt"
  - "42/media/textures/**"
  - "tools/icon-audit.py"
  - "tools/resize-icons.ps1"
---

# Model blocks

**One shared arrow model block:** `model HuntingArrow` lives in
`scripts/models/RadArcheryModels.txt` because two scripts reference it — `CarbonHuntingArrow`
(as `WorldStaticModel`) and `RadArcheryNockedArrows.txt`. Everything else declares its model
beside its item. `model CarvedArrow` stays in `ammo/CarvedArrow.txt` even though the nocked arrow
shares its mesh, because the *block* has one consumer.

The three carved bows are the exception: they carry their own meshes (`CarvedBow_Crude` /
`CarvedBow` / `CarvedBow_Fine`) and, since 2026-08-06, their own icons.

**`Icon = X` resolves to `textures/Item_X.png`**, so `Icon = CarvedBow_Crude` reads
`Item_CarvedBow_Crude.png` — the `Item_` prefix belongs to the filename only and must never
appear in the field. A missing icon file is silent: the item shows a blank slot, no error.

# Inventory icons must be exactly 32×32, and the hotbar is why

`ISHotbar:render()` draws an attached item's icon with the **unscaled** `drawTexture` overload
and derives **both position terms from the texture's own dimensions** (`ISHotbar.lua:51-52`).
With `slotWidth 60`, `slotPad 10`, `margins 10`, `height 82` (`:850-862`), a 32×32 icon lands at
`y = (82-32)/2 = 25` — exactly the slot's vertical centre. The 256×256 icons this mod shipped in
v1.0 landed at `x = slotX + 128` (about two slots right, the pitch is 70) and `y = -87`, drawn at
4.3× the slot: the "giant icon in the wrong slot" report.

**Bigger is never better** — `ISInventoryPane.lua:2289` scales item icons to
`math.min(itemHgt - 2, 32)`, hard-capped at 32px regardless of UI scale, so above 32×32 the
extra pixels are never displayed anywhere in the game.

Resize with `powershell -ExecutionPolicy Bypass -File tools\resize-icons.ps1`, check with
`python tools/icon-audit.py`.

**Do not "fix" this by overriding `ISHotbar:render()`** — a vanilla file-override, the same
conflict class as RadBags vs CleanUI, and it would fight the UI mods that mask the bug.
**Test hotbar changes with all UI mods disabled**; testing under one is what hid this for a whole
release.

RadGunMod still ships 64×64 icons and has a milder form of the same bug (half a slot right, 64px
in a 60px slot) — unfixed, its own change. The workspace `CLAUDE.md`'s "typically 64×64" line is
wrong and is where that came from.

## Audit

`python tools/icon-audit.py` checks that every `Icon = X` field resolves to a
`textures/Item_X.png` that exists and is exactly 32×32, reading the PNG IHDR directly so it needs
no PIL or ImageMagick (neither is installed; note `C:\Windows\system32\convert.exe` is the
Windows FAT utility, not ImageMagick). It carries its own negative tests. Both failures it
catches are silent in game.
