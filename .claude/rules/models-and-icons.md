---
paths:
  - "42/media/scripts/models/**/*.txt"
  - "42/media/clothing/**"
  - "42/media/fileGuidTable.xml"
  - "42/media/textures/**"
  - "tools/resize-icons.ps1"
---

# Asset and script filenames — `Class_Identity_Variant`

**Since 2026-09-23 every asset and script file this mod ships is named
`<Class>_<Identity>[_<Variant>]`**, where the class is one of `Arrow_`, `Tip_`, `Shaft_`, `Bow_`,
`Pack_` or `Quiver_`: `Arrow_Fletched.txt`, `Tip_Broadhead_Carbon.fbx`,
`Item_Bow_Compound_Heavy_Red.png`. The same stem is used for the script, the mesh, the world
texture and the icon, so one identity is one name across all four trees.

**Filenames deliberately no longer match item IDs.** `Bow_Carved_Crude.txt` defines
`Base.RadCrudeCarvedBow`; `Tip_Metal.txt` defines `Base.RadMetalArrowhead`. The `Rad` prefix belongs to
**new item IDs only** (`mod-inventory.md`) and must never appear in a filename. Do not "restore"
a filename to match its ID — that is the old scheme, and it sorted the roster by adjective rather
than by kind.

**One item per file gets the class prefix; many items per file keep the `RadArchery` namespace.**
`RadArcheryArrowPacks.txt`, `RadArcheryTipPacks.txt`, `RadArcheryNockedArrows.txt` and
`RadArcheryQuiverArrows.txt` hold several items each and are named for what they contain, not for
one item inside them. `Fletching.txt` is the deliberate exception at the other end: feathers are
not an arrow, tip, shaft, bow, pack or quiver, and forcing a class on it would be a lie.

**Never assume ID == filename in a tool.** Two audits did and broke on this rename;
`bow-balance-test.lua:54-76` now carries an explicit `BOW_FILE` id→filename map, which is the
pattern to copy. A tool that globs a directory and expects each stem to be an item ID will fail
silently or loudly here — both have happened.

**Frozen against this convention**, because renaming them breaks something that does not announce
itself: the 8 vanilla icons this mod borrows (`AntlerFlint`, `Shaft`, `Sword_Crude_Tip`,
`WoodenStick_Broken`, `ProtectiveCase_SmallBlack`, `Book13`, `MagazineHunting`,
`MagazineHunting2`); `RadArcheryTarget.glb`, `ArcheryTarget.png` and
`Build_RadArcheryTarget.png`, since the engine builds the `Build_` prefix itself; and all `lua/`.
**The 2026-10-02 Reforged naming cleanup lifted the rest of this list once**, because Reforged had no
saves to break: every `Base.*` id gained `Rad`, the quiver bundle meshes became
`Quiver_Bundle_01..10.fbx` (with their three-hop `ClothingItem` XML and `fileGuidTable.xml` rows
moved in step), and five AmmoType strings, the twelve MFD recipe names and every `Tooltip_<Id>` key
followed the new ids (`memory-project-history.md`). **After release they are frozen again** --
there is no alias for a `Base.*` id, so a rename then breaks every save holding the item.

**`model` block names, `StaticModel`, `WorldStaticModel`, `WeaponSprite` and the Lua registry keys
follow the ITEM ID, not the filename.** They must not be "corrected" to match a file. Until
2026-10-02 that left `model HuntingArrow` loading `Arrow_Hunting.fbx` for the Fletched Arrow; the
Reforged cleanup renamed the block to `model RadFletchedArrow` and the mesh to `Arrow_Fletched.fbx`,
so the two now agree because the item's name changed, not because a block was matched to a file.

**One item with several colour models names its blocks `<Id>_<Colour>`** — `RadCompoundBow_Red` ..
`RadCompoundBow_Pink` and `RadHeavyCompoundBow_<Colour>`, eight per tier in `Bow_Compound.txt` /
`Bow_Compound_Heavy.txt` since 2026-10-06. The underscore keeps them from reading as an item id. The
file, mesh, texture and icon stems are unchanged: `Bow_Compound[_Heavy]`,
`Bow_Compound[_Heavy]_<Colour>.png`, `Item_Bow_Compound[_Heavy]_<Colour>.png`
(`bow-color-variants.md`). **The Manufactured Recurve (2026-10-07) follows the same pattern** with
four: blocks `RadManufacturedRecurveBow_Camo` / `_Carbon` / `_Purple` / `_Yellow` in
`Bow_ManufacturedRecurve.txt`, one mesh `Bow_ManufacturedRecurve.fbx`, world textures
`Bow_ManufacturedRecurve_<Colour>.png` and icons `Item_Bow_ManufacturedRecurve_<Colour>.png`, the
icons listed in `IconsForTexture` **without** the `Item_` prefix, which is the engine's. Its stem is
`Bow_ManufacturedRecurve`, not `Bow_Recurve_*`: `Bow_Recurve` is the crafted `RadRecurveBow`.

# Model blocks

> **Retired audits.** `quiver-audit.py`, `icon-audit.py` were removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**Two shared model blocks** live in `scripts/models/RadArcheryModels.txt`, because more than one
script references each: `model RadFletchedArrow` (`Arrow_Fletched.txt` and its Broken twin
`Arrow_Fletched_Broken.txt`) and `model RadCarbonArrowShaft` (the Fletched Arrow's mesh with
`Arrow_Carbon.png`). Everything else declares its model beside its item. `model RadCarvedArrow` stays in `ammo/Arrow_Carved.txt` even though the nocked arrow
shares its mesh, because the *block* has one consumer.

**The ten bolt blocks are shared too, in their own file** `scripts/models/RadArcheryBoltModels.txt`
(2026-10-20). Every one has at least two consumers -- the intact bolt and its Broken twin, and
`RadFletchedBolt` a third, the Firecracker Bolt -- so by the rule above none belongs beside its
item. The arrows' layout (block in the intact arrow's file, Broken twin pointing at it) is a
leftover of the Broken twins arriving later, not the rule. A file of its own, rather than
appending to `RadArcheryModels.txt`, because the attachment editor strips the whole file it saves
(below): tuning a bolt can then never eat the arrow blocks' comments. Each bolt block carries the
arrow twin's `world`, `belt_right`, `belt_left` and `wrench_right` copied as-is, plus the crossbow
rail `Bip01_Prop1` (`crossbow.md`). **`RadCarvedBolt` wraps the Fletched Bolt's mesh**
(`Bolt_Fletched`) with `Arrow_Carved.png` -- there is no `Bolt_Carved.fbx` -- the same
mesh-plus-other-texture trick as `RadCarbonArrowShaft`; observed correct in game.

**Two files must never declare a `model` block of the same name** -- the five carved-line
arrows are visually identical and all reuse `model RadCarvedArrow`, so `Arrow_Fletched.txt`,
`Arrow_Carved_Tipped.txt`, `Arrow_Stone.txt` and `Arrow_Bone.txt` deliberately declare no
model block at all. Adding one "for completeness" collides with the block they already share.

Check by hand after adding a block -- this must print nothing (`muzzle-attachment-audit.py`
silently keeps the last of two same-named blocks). The `$` anchor keeps a comment line that
happens to start with the word "model" from matching:

```bash
grep -rhE '^[[:space:]]*model[[:space:]]+[A-Za-z0-9_]+[[:space:]]*$' 42/media/scripts \
  | sed -E 's/^[[:space:]]*model[[:space:]]+([A-Za-z0-9_]+).*/\1/' | sort | uniq -d
```

The three carved bows are the exception: they carry their own meshes (`Bow_Carved_Crude` /
`Bow_Carved` / `Bow_Carved_Fine`) and, since 2026-08-06, their own icons.

**`Icon = X` resolves to `textures/Item_X.png`**, so `Icon = Bow_Carved_Crude` reads
`Item_Bow_Carved_Crude.png` — the `Item_` prefix belongs to the filename only and must never
appear in the field. A missing icon file is silent: the item shows a blank slot, no error.
**`Build_*` icons are the exception and resolve WITHOUT the `Item_` prefix**, which is why
`Build_RadArcheryTarget.png` is named as it is.

## A model block with no `texture =` falls back to the MESH name — usually fine, silently not here

`ModelScript.getTextureName()` (`ModelScript.java:156`) returns the mesh name whenever `texture` is
blank:

```java
return StringUtils.isNullOrWhitespace(this.textureName) ? this.meshName : this.textureName;
```

424 of vanilla's 1732 model blocks declare no texture and render correctly, because the mesh name
*is* a real texture path for them. So an absent `texture` line is not itself a defect — it is only
a defect when that fallback path does not exist, and **nothing tells you which case you are in.**
`checkTexture` (`:270-276`) warns on a *declared* texture that is missing; a null one is never
checked, so `console.txt` stays empty and the item renders as red-and-white checkerboard on the
ground.

**Borrowing a vanilla model by name inherits that hole.** `ProtectiveCaseSmall_Ground` has no
texture line and no texture at its mesh path — vanilla's only consumer,
`Bag_ProtectiveCaseSmall`, is a `base:container` whose `ClothingItem` `textureChoices` supplies
the skin instead. The four manufactured tip cases are `base:normal` with no clothing asset, so they shipped
checkerboard on 2026-09-21 and it went unseen until one was dropped.

The fix is a block of our own, under a **new** name, wrapping the vanilla mesh only to name the
texture — never a redeclaration of the vanilla block, which would drag its real consumer along and
collide under the same-name rule above:

```
model ArrowheadMFDCase_Ground
{
    mesh    = WorldItems/Clothing/ProtectiveCaseSmall_Ground,
    texture = Clothes/Bag/ProtectiveCaseSmall,
    scale   = 0.125,
}
```

**Before pointing an item at a vanilla model, open that block.** If it has no `texture` line,
check that a texture exists at the mesh path; where it does not, wrap it. The seven vanilla models
this mod borrows were swept on 2026-09-21 and this was the only one affected — the others name
their textures outright.

## A missing `Icon =` FIELD is a crash on drop, and the item is then gone

A missing icon **file** is silent. A missing `Icon =` **field** is not: the item cannot be
dropped, and the attempt destroys it.

Dropping constructs an `IsoWorldInventoryObject`, whose constructor calls `updateSprite`, which
dereferences `InventoryItem.getTex()`. With no `Icon` field the item never resolved an inventory
texture, `getTex()` returns null, and the constructor throws — so the world object is never
finished, the item vanishes from the world, and there is nothing on the floor to pick back up.
The call path, from the live install:

```
IsoWorldInventoryObject.updateSprite  <-  IsoWorldInventoryObject.<init>  <-  IsoGridSquare.AddWorldInventoryItem
NullPointerException: "zombie.inventory.InventoryItem.getTex()" is null
```

Observed 2026-09-01 on the three arrowheads, which shipped icon-less for one task.

**This is NOT the `WorldStaticModel`, and that was the first and wrong hypothesis.** A missing
model block only decides whether a 3D prop renders in place of a flat sprite; its absence does not
throw. The three arrowheads were missing both fields at once, which is exactly the shape of
evidence that sends you at the model.

**The decompile is misleading here — do not "verify" this against it and conclude it is not
real.** The decompiled `updateSprite` carries a null-guarded ternary at the corresponding spot and
its line numbering does not match the shipped build. The evidence for this entry is the runtime
stack trace above, from the install, which per `CLAUDE.md` outranks the decompile when the two
disagree.

**Every droppable item this mod ships carries an `Icon =`, and that is what keeps it safe** — not
any check, since `icon-audit.py` only ever validated icons that were declared. The only icon-less
scripts are `ammo/RadArcheryTracerRegistrars.txt` and `quivers/RadArcheryQuiverArrows.txt`, whose
items are parser-only registrars and display-only props: neither ever reaches a player inventory,
so neither can reach this path. A new item script that can be held must declare an icon before it
is craftable, not after.

## The in-game attachment editor rewrites the whole FILE, not just the block

`AttachmentEditorState.writeScript` deletes every comment in the script it saves -- and the scope
is the **file**, not the `model` block being edited. It has already destroyed the header comment
of `ammo/RadArcheryArrowPacks.txt` on a pass that tuned only `RadPinpointCarbonArrowPack`, and the `muzzle`
and `rifle_back` documentation before that (`muzzle-attachment.md`, `bow-back-attachment.md`).
**It did it again on 2026-09-01**, eating `materials/Tip_Metal.txt`'s header comment on the
pass that tuned the three arrowheads' ground placement; the comment was restored by hand. The
functional fields survived that rewrite intact — `Icon`, `WorldStaticModel`, the mesh name's
casing and the texture's — so a diff that looks clean on the fields is not evidence the comments
are still there.

**After every in-game attachment pass, diff the file and restore what the editor ate.** Do not
assume it left the rest of the file alone. Tuning ground placement in the editor is still the
right method -- `Debug menu -> Dev -> Attachment` -- because no offline audit can judge how a
prop sits on the floor; the recovery step is what is easy to forget.

**For a value shared by many blocks, tune ONE block and fan out by text edit.** The crossbow
rail was tuned on 2026-10-20 on `RadFletchedBolt` / `Bip01_Prop1` alone; the save stripped every
comment in `RadArcheryBoltModels.txt` (expect exactly that file to come back bare), the comments
were restored from the last commit, and the tuned `offset` / `rotate` were copied into the other
nine blocks by hand -- never by nine more editor passes. All 11 bolts then sat right on the rail
with no per-bolt exception.

## An ATTACHED item renders from `StaticModel`, not `WorldStaticModel`

> Where an arrow lodges, and the 24 mod-owned body anchors whose `rotate` sets its pose: see
> `arrow-recovery.md`, *Body-part lodging*.

An item stuck to a character — an arrow lodged in a zombie, a blade snapped off in a body — goes
through a **different resolution path** from the same item lying on the ground, and an item that
renders perfectly on the floor can be completely invisible when attached.

`AttachedModelNames.initFrom` is the sole gate (`AttachedModelNames.java:39-40`). It reads
`getStaticModelException()` and, when that is null or whitespace, skips the item with **no error
and no log line** — so no render entry is ever built and the live-character
(`AnimatedModel.java:634-654`) and corpse (`DeadBodyAtlas.java:768/825`,
`FBORenderCorpses.java:206`) draws have nothing to work with. `getStaticModelException()`
(`InventoryItem.java:4075`) returns `getWorldStaticModel()` **only** under the
`USE_WORLD_STATIC_MODEL` tag, and otherwise `getStaticModel()` (`:4057-4065`), which ends at the
script's own `StaticModel =` field.

**Choosing between them:**

- **Same value in both fields** when the item should look identical everywhere — on the ground, in
  a preview, and stuck in a body. This is the common case and it needs no tag. Vanilla's forged
  blade materials are the precedent: `KitchenKnifeBlade`, `MeatCleaverBlade`, `HuntingKnifeBlade`
  and `MacheteBlade` each set `StaticModel` and `WorldStaticModel` to the same name and carry no
  tag at all. **All 8 of this mod's arrows follow this pattern** (`arrow-recovery.md`).
- **The `USE_WORLD_STATIC_MODEL` tag** only when the hand and world models must genuinely
  **differ**. It is a real engine tag (`ItemTag.java:450`), so none of the closed-registry hazard
  in `item-tags.md` applies to it — it is simply the wrong tool unless there are two models.
  Vanilla uses it for exactly that: `KnifeButterfly` carries an open-blade `WeaponSpritesByIndex`
  for the hand and a closed-blade `WorldStaticModelsByIndex` for the world, and the tag is what
  makes the attached/world view prefer the closed one.

**Nothing audits this**, and nothing can — attached-item rendering is pure engine Java with no Lua
surface any audit tool reaches. It is verified by attaching one and looking.

**A missing item-side `attachment <location>` block does NOT cull the render.** There is no such
secondary gate anywhere in `initFrom` or its consumers; the item renders at identity transform
relative to the bone instead, which rarely looks right by chance. So bad *placement* and absent
*model* are different failures with different fixes — check which one you have before tuning
offsets. `AttachedModelNames` composes `bone x characterAttachment x itemAttachment`
(`AnimatedModel.java:1461-1487`), the same composition `bow-back-attachment.md` documents for
`rifle_back`.

# Worn models are a different world from `model` blocks

A `model` block and a `ClothingItem` share nothing but the mesh file. The ground item resolves
through `WorldStaticModel` -> the item script's own `model` block; the **worn** item resolves
through `ClothingItem` -> `clothing/clothingItems/<name>.xml`. **A correct ground model is not
evidence about the worn one** — the Leather Quiver rendered perfectly on the floor while being
invisible on the character, through three separate defects at once. Fixing one never fixes the
other.

## `fileGuidTable.xml` is mandatory, and its absence is silent

**A mod that ships clothing MUST ship `42/media/fileGuidTable.xml`.** `ClothingItem = Foo` is not
resolved by looking for `Foo.xml`. `OutfitManager.java:423-428` builds the path
`media/clothing/clothingItems/Foo.xml`, asks `ZomboidFileSystem.getGuidFromFilePath` for its
GUID, and:

```java
if (guid != null) { ... scriptItem.setClothingItemAsset(clothingItem); }
```

**skips the assignment entirely when the lookup misses.** That map is built only from
`fileGuidTable.xml` files — the game's own plus each mod's, read from `<mod>/media/` and
`<mod>/<version>/media/` (`ZomboidFileSystem.java:1063-1084`). The `FileNotFoundException` for a
mod that has none is **caught and discarded at `:1071` with no log line.**

Downstream the failure stays quiet: `Item.clothingItemAsset` is null, so
`InventoryItem.getVisual()` returns null (`InventoryItem.java:2314-2317`), and
`WornItems.getItemVisuals:162` skips any worn item with a null visual. The item equips, the
inventory shows it worn, the tooltip is right, and nothing renders. `console.txt` is empty.

Each mod's GUIDs are prefixed with the mod id at load (`FileGuidTable.setModID`), so they cannot
collide with vanilla — but two rows sharing a GUID *within* the table collapse in `guidToPath`
(`FileGuidTable.java:32`), and one item then silently loads the other's mesh. Keep each row's
GUID identical to the `<m_GUID>` in the XML it points at.

## The model path is rooted at `media/models_x` already

`<m_MaleModel>models_x\Quiver_Leather.fbx</m_MaleModel>` loads nothing.
`FileTask_AbstractLoadModel.checkExtensionType:67-73` prepends `media/models_x/` to any value
that does not already contain `media/`, so naming the directory again yields
`media/models_x/models_x/...`; every extension fallback at `:90-105` doubles it too, and the
loader returns `None` without a word. Write `Quiver_Leather.fbx` or bare `Quiver_Leather`. Vanilla's
full `media\models_X\...` form also works, via the `contains("media/")` branch, but no mod needs
it. Textures are `media/textures/<textureChoices>.png` (`Model.java:92`).

## An unrigged mesh needs `m_AttachBone`

`PopTemplateManager.addClothingItem:88-93` branches on it: **empty** -> `newAdditionalModelInstance`,
the *skinned* path, which binds the mesh to the character's `animPlayer` and expects vertices
weighted to the skeleton; **non-empty** -> `newStaticInstance`, the rigid-prop path. Vanilla's
bags can leave it blank because their meshes live under `models_X/Skinned/` and are rigged. **Every
mesh this mod ships is a static prop**, so every clothing XML here must name a bone.

Valid names are the `SkeletonBone` enum; an unknown one does not raise, because
`SkeletonBone.getBoneOrdinal` falls back to `None` via `tryParseEnum`, so a typo attaches the
model to nothing. `Bip01_BackPack` is the back; the quiver moved to `Bip01_Pelvis` on 2026-08-20
to carry at the hip. **All eight quiver clothing items must name the same bone** — body and arrow
bundles are drawn independently and only look like one object because they share a bone and their
mesh origins agree, so moving seven of eight detaches the arrows at exactly the arrow counts nobody
re-tested. `quiver-audit.py` fails on any disagreement.

## Placement is baked into the mesh here, and that is the system's real limit

The clothing XML has **no offset, rotate or scale**. A clothing model lands at its bone's origin,
full stop, so repositioning or resizing one means re-exporting it. That is the whole reason
`m_AttachBone` choice matters so much: it is the only placement knob there is.

The **attachment** system is the one that owns transforms —
`AttachmentType` (item script) → `ISHotbarAttachDefinition.lua` → `AttachedLocations.lua` →
an `attachment <name>` block with `offset` / `rotate` / `bone` on the character model, plus an
optional block of the same name on the item. It is also the only one of the two that applies
`ModelScript.scale`: `ModelManager.addStaticForcedTex:1306` calls `applyModelScriptScale`, while
neither clothing renderer does (`PopTemplateManager.addClothingItem` → `newStaticInstance:1190`,
`AnimatedModel.addClothingItem` → `addStatic:671`). So `scale = 0.01` in a `model` block is
honoured for an attached item and **ignored for a worn one**.

That makes the attachment system tempting for anything needing fine placement — it is what the
bows use (`bow-back-attachment.md`), and it is tunable in-game with the gizmo. **But it is a
hotbar slot, not a worn slot**: an attached item does not occupy a `BodyLocation`, and only one
item can hold a given AttachedLocation at a time, which is why the quiver's five arrow bundles
cannot simply follow it there. Do not treat the two systems as interchangeable.

`m_Static` is **not** part of this decision — it is read only by `ItemModelRenderer:373` and
`WorldItemAtlas:729`, and the latter's clothing branch requires `attachBone == "Bip01_Head"`, so
neither touches a back-worn item.

## In multiplayer a visual-less clothing item is a crash, not a blank spot

Everything above fails *silently* -- in single player. On a server the same null visual is fatal
on **both** ends of the wire, so know which end before reading a stack trace.

**Worn items sync themselves.** `IsoGameCharacter.setWornItem:3819-3826` sends `SyncClothing` the
moment the item goes on -- `sendToAll` from a server, `send` from a client -- with nothing asked of
mod Lua. So if the quiver's arrow bundles fail to appear on another player's screen, **"we forgot
to send it" is not the explanation.** That was the anim-variable bug
(`animation-variable-sync.md`); reaching for it here sends you the wrong way.

**The sender throws first.** The packet enumerates every worn item and builds one
`ItemDescription` each (`SyncClothingPacket.java:55-57`). That constructor null-guards two of its
three reads and not the third:

```java
this.baseTexture   = ...getVisual() == null ? -1 : ...getVisual().getBaseTexture();  // :255
this.textureChoice = ...getVisual() == null ? -1 : ...getVisual().getTextureChoice();  // :256
this.tint          = item.getItem().getVisual().getTint();                           // :257
```

`getVisual()` returns null whenever `clothingItemAsset` is null or not ready
(`InventoryItem.java:2326-2328`) -- precisely the state a missing `fileGuidTable.xml` row
produces. On an MP client the throw lands while *building* the packet, and it repeats on **every**
clothing change while the item is worn, not just the equip that started it.

**The server throws on receipt.** `process():200-204` writes through `getVisual()` four times
unguarded, plus once more at `:208`, all under `if (player.remote)`. `processClient` guards its
call with `if (GameClient.client)`; **`processServer:225-226` does not guard at all**, and a
dedicated server has no local player, so `remote` is true for every player on it. The line that
merely renders nothing in single player takes the server down.

So the GUID-table row is not a polish item: **untested mod clothing is a server-stability risk.**
`quiver-audit.py` checking the table is the guard, and it is cheap exactly because the in-game
symptom is not.

# Inventory icons must be exactly 32×32, and the hotbar is why

*Item* icons only. Character-trait icons are 18×18, named by the engine from the trait id, and
this mod reuses vanilla ones through `Texture =` (`archery-traits.md`).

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

**Not every PNG in `textures/` is an inventory icon.** `Build_RadArcheryTarget.png` is a
build-menu entity icon and is **48×48**, like vanilla's `Build_CrateWood.png`. Do not resize it
(`archery-target.md`).

**Do not "fix" this by overriding `ISHotbar:render()`** — a vanilla file-override, the same
conflict class as RadBags vs CleanUI, and it would fight the UI mods that mask the bug.
**Test hotbar changes with all UI mods disabled**; testing under one is what hid this for a whole
release.

RadGunMod still ships 64×64 icons and has a milder form of the same bug (half a slot right, 64px
in a 60px slot) — unfixed, its own change. The workspace `CLAUDE.md`'s "typically 64×64" line is
wrong and is where that came from.

## `getTexture` takes a BARE name, strips to the basename, and never throws

Two engine facts that any UI drawing our art depends on, both in `Texture.getSharedTextureInternal`:

- **A name is reduced to its basename before the atlas lookup** (`Texture.java:551-561`): the
  string is slashes-normalised, a trailing `.png` is cut, everything up to the last `/` is
  dropped, and what remains is handed to `TexturePackPage.getTexture`. So `Item_Bow_Horn` and
  `media/textures/Item_Bow_Horn.png` resolve to the **same** atlas entry. Passing a bare name is
  therefore not a shortcut — it is the only form that reaches an atlas entry with **no file under
  our own `textures/`**, which is how the skill books and tip cases borrow eight vanilla icons.
  A constructed path works for our own PNGs and silently returns nothing for those eight.
- **A missing texture returns `nil` rather than throwing** (`Texture.java:479-484`):
  `getSharedTexture` wraps the load in a try/catch, logs to `DebugType.FileIO` and returns null.
  A `nil` check is enough; there is nothing to `pcall`. This is what lets a half-finished art pass
  leave every Handbook page readable instead of erroring (`archery-handbook.md`).

**Icons are declared by the SCRIPT, never guessed from the id.** `Icon = X` resolves to `Item_X`,
and since the filename convention landed the two diverge on purpose — read `getIcon()` off
`getScriptManager():getItem(id)` and prefix `Item_`. **The compounds' inventory icons reach the
engine through `IconsForTexture`, not `Icon`** (2026-10-06): `synchWithVisual` picks
`Item_<IconsForTexture[modelIndex]>` per instance, so all eight colours' icons are live although
`Icon =` names only the Red one, which is the fallback and what the Handbook shows
(`bow-color-variants.md`). An icon check that reads only `Icon =` sees one of the eight. The
Manufactured Recurve works the same way with four icons; its `Icon =` (and the Handbook) is Camo.

## Audit

`python tools/icon-audit.py` checks that every `Icon = X` field resolves to a
`textures/Item_X.png` that exists and is exactly 32×32, reading the PNG IHDR directly so it needs
no PIL or ImageMagick (neither is installed; note `C:\Windows\system32\convert.exe` is the
Windows FAT utility, not ImageMagick). It carries its own negative tests. Both failures it
catches are silent in game.
