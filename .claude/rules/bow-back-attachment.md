---
paths:
  - "42/media/scripts/bows/**/*.txt"
  - "42/media/models_x/**"
---

# Bows on the back — `AttachmentType = Rifle`

**Bows slot onto the back via `AttachmentType = Rifle`, and nothing else.** Every bow script
carries it, right after `SwingAnim`. That one field is the whole feature: the `Back` hotbar
slot (`ISHotbarAttachDefinition.lua`) maps `Rifle` -> `"Rifle On Back"`, `AttachedLocations.lua`
maps that to the attachment name `rifle_back`, and the transform lives on the **character**
model's `Bip01_BackPack` bone (`scripts/generated/models_characters.txt`), not on the item.
Vanilla rifles declare no `rifle_back` block of their own and neither do the bows. The `Bag`
replacement set swaps in `rifle_back_bag` automatically when a backpack is worn.

**Correcting the fit** is done with an `attachment rifle_back` / `rifle_back_bag` block on
**the bow's own** model. The engine composes
`bone(Bip01_BackPack) x characterAttachment x itemAttachment` (`AnimatedModel.java:1461-1487`);
the self transform is never inverted, because `invertAttachmentSelfTransform` is a static
`boolean` that nothing ever assigns. So the item block is a plain post-multiply in the bow's
own space. Every bow now carries both blocks, all zeros — identity, since `ModelAttachment`
defaults `scale` to `1.0` (`ModelAttachment.java:16`) — so the tuning surface exists and is
labelled. **Do not re-export the FBX, and do not touch `world`, `muzzle` or `Bip01_Prop1`.**

- **The two blocks need separate tuning.** `rifle_back` (no backpack) is character-side
  `offset -0.022 -0.101 0.049, rotate -49 11 0`; `rifle_back_bag` is
  `offset -0.002 -0.076 0.104, rotate -170 -80 -73`. The poses are nothing alike, so a bow
  that sits right bare-backed can still be wrong with a pack on.
- **Tune it in-game, don't compute it.** Debug menu -> Dev -> Attachment, select the bow, drag
  the gizmo, Save — `AttachmentEditorState.writeScript` rewrites the block straight back into
  the bow's own script file. Eight colours share one mesh, so each compound tier is **one** fit
  (`Bow_Compound`, `Bow_Compound_Heavy`). **But the fit lives in each of the eight `model`
  blocks per tier** (`RadCompoundBow_<Colour>`, `bow-color-variants.md`), and the editor
  rewrites one block at a time — the one the bow in hand rolled. Copy the result into the other
  blocks of that script by hand (seven for a compound, three for the four-colour
  `Bow_ManufacturedRecurve`); every block of one script must stay identical, or a bow's back fit
  depends on its colour. The Manufactured Recurve needed no tuning: `RadRecurveBow`'s attachment
  values, copied as starting values, sat right on its new mesh in game on 2026-10-07, held and on
  the back with and without a backpack.
- **Fit is tuned and confirmed good in game** on all bows, both with and without a
  backpack, as of 2026-08-07 (the two Pink variants added 2026-08-11 carry their tier's
  numbers verbatim and share its mesh, so they inherit that result). Treat the current
  `rifle_back` / `rifle_back_bag` numbers in the bow scripts as correct — do not re-derive or
  "clean up" the ones that are still all zeros, which is identity and is the right answer for
  those bows.
