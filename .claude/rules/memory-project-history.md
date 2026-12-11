---
paths:
  - "42/media/scripts/**/*.txt"
  - "42/media/models_x/**"
  - "42/media/textures/**"
---

# Project history — what was removed, renamed or rebuilt

> **Retired audits.** `nocked-arrow-audit.py`, `graph-audit.py` were removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Rolling record of past decisions. Read this before assuming a removed feature can be restored by
reverting a commit; several of them cannot.

## Origin

Standalone Build 42 archery mod (id: `RadArchery`), extracted from RadGunMod on 2026-07-27. No
dependency on RadGunMod.

## Quivers — cut before v1 (2026-08-07)

**Superseded: the Leather Quiver was built fresh on 2026-08-19 and is NOT this code revived.** It
is a container worn on `base:satchel` plus display-only arrow-bundle props on a mod-registered
body location, with the accept function in `lua/server` (vanilla's own
`lua/server/Items/AcceptItemFunction.lua` resets that global table, so `lua/shared` is wiped before
a world exists). Nothing below was restored; treat this section as history only.


Two arrow-only quivers (Hunting and Makeshift) were built and then cut before v1, untested and
unreleased. Their scripts, `lua/shared/RadArcheryQuiver.lua` (the `AcceptItemFunction` whitelist),
the `MakeMakeshiftQuiver` recipe, translations, loot entries and the `nocked-arrow-audit.py`
whitelist check were all removed — see that commit to restore them. They wore `base:fannypackback`
so they coexisted with a backpack.

## The compound line was rebuilt (2026-08-06)

`DiamondEdge320` and `HoytCarbonRX7` were removed entirely; they were stat blocks with no
compound-bow mesh of their own. Their replacements sit on real meshes and are structured for
cosmetic **color variants**: one mesh per tier, one texture per color. Existing saves holding
either removed item lose it — accepted.

The eight colors per tier arrived in two waves: Red, Blue, Green, Tan, White, Black and Yellow on
2026-08-07, plus Pink on 2026-08-11.

## The carved line replaced `MakeshiftBow` (2026-08-06)

Along with `WoodenArrow` -> `CarvedArrow` and the AmmoType rename `radarchery:wooden_arrow` ->
`radarchery:carved_arrow`.

## Arrow crafting reworked (2026-08-11)

Three arrows became six. Twigs were removed as an arrow source in response to near-unanimous v1.0
feedback — **do not add them back.** See `arrow-crafting.md`.

## The crossbow is fully gone (2026-08-07) -- and rebuilt (2026-10-20)

**Rebuilt 2026-10-20 as a loot-only, rifle-posed weapon with 11 bolts** (`crossbow.md`,
`2026-10-18-crossbow-plan.md`). That is new code and new art, **not a revert**: nothing from
4cedeac / 03a6f25 / 04cbb65 / a13b61b was restored except the old script as a stat reference. The
rebuild reuses the old names `RadArchery.Crossbows`, `radarchery:crossbow_bolt` and
`Load`/`UnloadCrossbow.xml`, with new contents; the bolts first reused the arrows' art by decision
(their own meshes followed the same day, *The loaded bolt and the bolt meshes* below). The
section below is the record of the deletion.

RadArchery ships no reference to one. The items, `Load`/`UnloadCrossbow.xml`,
`Bob_Reload_Crossbow.glb`, the three `RadArcheryCrossbow*.lua` handlers, `RadArchery.Crossbows`,
the `radarchery:crossbow_bolt` AmmoType, the bolt recipe, loot, tooltips and the `CrossbowFire`
sound event went on 2026-08-03; the leftover art followed on 2026-08-07. `Crossbow.fbx`/`.png`,
`Item_Crossbow.png`, `MakeshiftBow.fbx`/`.png` and the `model Crossbow` block were deleted
outright — all were orphaned.

The **bolt** art was not deleted but **renamed**, because three arrows and a nocked-arrow display
item render with it:

| was | is now | used by |
|---|---|---|
| `CrossbowBolt.fbx` / `.png`, `Item_CrossbowBolt.png` | `HuntingArrow.*` | `CarbonHuntingArrow`, `NockedArrowHunting`, and the `Icon` on all three arrows |
| `MakeshiftArrow.fbx` / `.png` | `CarvedArrow.*` | `CarvedArrow`, `TippedCarvedArrow`, `NockedArrowCarved` |

**Both "is now" names above were renamed again on 2026-09-23** by the `Class_Identity_Variant`
convention (`models-and-icons.md`): `HuntingArrow.*` → `Arrow_Hunting.*`, `CarvedArrow.*` →
`Arrow_Carved.*`. The **item IDs in the "used by" column did not change** and must not be — the
whole convention moves filenames only. That rename pass renamed 149 files across both trees; if
you are chasing a name from before 2026-09-23, expect it to have moved and check the plan's
appendices (`2026-09-22-asset-filename-convention-plan.md`) rather than assuming it was deleted.

### When the crossbow comes back

**It needs new art** — `Crossbow.fbx` and `Item_Crossbow.png` went on 2026-08-07, and the last
piece, `Crossbow.png`, was deleted on 2026-09-23 after surviving that sweep unreferenced for six
weeks (it was still tracked, so it is recoverable from history). The bolt art was renamed to
`HuntingArrow`, and again to `Arrow_Hunting`, because the arrows render with it. **Do not expect to
revert a commit and have a crossbow.** It was iron-sighted by design; the firearm scopes it once
mounted stayed in RadGunMod, so do not add `ModelWeaponPart … Scope` lines unless building an
archery-native optic system. Give it its own fire sound rather than reusing `BowRelease`, and
re-register `radarchery:crossbow_bolt` in `42/media/registries.lua` (plus a tracer registrar —
see `ammo-types.md`). See the 2026-08-07 commit for the model block's `attachment world` values.

## The `femaleIdle_*` twins are gone for good (2026-08-18)

Fourteen `femaleIdle_*` node files were deleted when every bow anim node moved into the uniform
`m_ConditionPriority 500` band: each twin existed only to `x_extends` its base plus `isFemale ==
true` at `m_ConditionPriority 150`, to out-condition FemaleIdle node-by-node. At 500 the base
already outranks FemaleIdle's `m_ConditionPriority 0` outright, so the twin could never again be
selected — dead weight, not a defence. `x_extends` no longer appears anywhere in this mod.

**They were also, unknowingly, a Linux server boot error.** Every one of the fourteen threw
`PZXmlParserException` / `FileNotFoundException` out of `refreshAnimSets` when a dedicated server
on ext4 started up, because the engine lowercases the path it builds for an `x_extends` target
and the mod cache sits under the game base — see `animation-nodes.md`, "Why `x_extends`
FileNotFounds on a Linux server". The deletion fixed that as a side effect; `graph-audit.py` now
fails on `x_extends` or `x_include` outright so it cannot come back by another route.

**Reverting the commit would restore files that are dead against the current bases** — the twins'
`x_extends` chains point at bases whose blend spaces, triangles, events and transitions have kept
moving, so a resurrected twin would not merely be redundant, it could be wrong. If a genuinely
different pose for a female-posed character is ever wanted, re-derive a fresh node from the current
base rather than reviving a deleted one. See `.claude/rules/animation-nodes.md` for the full
mechanism.

## Arrowhead materials (2026-09-01, 2026-09-02)

Stone, bone and metal arrowheads were added on 2026-09-01. Bodkin and broadhead followed on
2026-09-02, behind a forge-gated Blacksmithing tier. See `arrow-crafting.md`.

## The American Bowyer magazine (2026-09-16)

The first recipe magazine. See `bowyer-magazines.md`.

## Broken arrows (2026-09-20)

A lost recovery roll now breaks an arrow rather than losing it, so each arrow gained a Broken
twin. See `arrow-recovery.md`.

## Manufactured arrowheads and the carbon pair (2026-09-21)

Bullet Point and Broadhead Carbon, plus the loot-only pre-fletched Carbon Arrow Shaft and the five
sealed packs that carry that chain (four tip cases and the Carbon Arrow Shaft Pack). The two carbon
arrows became the strongest in the mod and craftable only from loot, and `pinpointCarbon` was
nerfed to 2.0/2.6 to seat them, leaving `broadhead` and `pinpointCarbon` a deliberate tie. See
`bow-damage-model.md`.

## The craftable bow ladder (2026-09-22)

`Base.RadRecurveBow` and `Base.RadHornBow`, plus their two intermediates: the first bows gated on
**Fletching** (4 and 7), and the first in the Fletching tab. Horn deliberately ties the light
Compound on damage and pays for it in strain. The same change retuned Carving's carved line to
no gate / 3 / 5, and raised every Fletching XP award (a complete arrow went from ~17–20 XP to
~36–42). It also started the `Rad` prefix on new `Base.*` ids, which the 2026-10-02 naming cleanup
extended to all of them.

## The Arrow Repair Modal (2026-09-29)

Broken arrows are repaired through a right-click window rather than a recipe.

## RadArchery became RadArchery Reforged (2026-10-01)

This repo's mod id changed from `RadArchery` to **`RadArcheryReforged`** (name "RadArchery
Reforged", `modversion=2.0`); the folder, the Lua global `RadArchery`, the `CommandModule` strings,
every `Base.*` id and `pack=`/`tiledef=radarchery 4729` did **not** change (the ids changed the
next day — see the naming cleanup below). The original mod —
Workshop `3775407541` — is **frozen forever at 1.9.1**, commit `9cee394` on local branch
`release/1.9.x`. Its staging folder `Zomboid/Workshop/RadArchery/` was turned from junctions into
this repo into a plain `git archive 9cee394` copy, so nothing here can ever ship into it again.

The 1.9.1 save-break notice (`RadArcherySaveBreakNotice.lua`, the `SaveBreakNotice*` registry
block, three `IGUI_RadArchery_SaveBreakNotice*` keys per language, and its rule page) was **removed
by design**: the Workshop listing's "this mod is for new games" text replaced it. Do not restore it
by reverting a commit without re-deciding whether a notice is wanted at all.

Neither staging folder ever shows in the in-game mod list — the engine scans only Steam
subscriptions and `Zomboid/mods/` (`ZomboidFileSystem.java:477`). To play the frozen mod locally,
subscribe to `3775407541`; never enable it alongside this one (same ids, globals, tile sheet).

## The Reforged naming cleanup (2026-10-02)

**Every `Base.*` id gained the `Rad` prefix** — 87 of the 103 items. Until then the prefix applied
only to items added from 2026-09-22 on. These followed the new ids:
- the model blocks and their `StaticModel`/`WorldStaticModel` references;
- the `RadArchery.BowArrows` row keys (`fine` → `fletched`, `hunting` → `pinpointCarbon`, …);
- five AmmoType strings and five sandbox keys;
- the quiver `ClothingItem` XMLs and their meshes (`Quiver_Bundle_NN.fbx`);
- the two sound files;
- the twelve MFD recipe names, in all five locales' `Recipes.json`;
- every `Tooltip_<Id>` key.

**The mechanism:** a `Base.*` id has no alias, so a renamed id is a missing item in any save that
held it. **It was free only because Reforged was unlisted with no saves.** After release, the ids
are frozen again. That includes `RadPinpointCarbonArrow`, which was the frozen `CarbonHuntingArrow`.
The frozen 1.9.1 mod keeps every old id.

**One display name changed on purpose:** `TippedCarvedArrow` → `RadMetalTippedArrow`,
"Metal-Tipped Arrow", to match Stone- and Bone-Tipped. Every other visible name stayed.

**A precedent was reversed:** `Tooltip_*` keys used to be exempt from an id rename. They now
follow the id. Recipe names still do not, apart from the twelve MFD ones.

**`bow-strain-audit.py` and `bow-strain-test.lua` were deleted from `tools/`**, not renamed. Both
had been retired on 2026-09-01, and both hard-coded every bow id, so keeping them meant porting
dead code through the whole rename.

**The traps the sweep could not see:** two sets of id-shaped stems built by concatenation, both
found and fixed. They were the strain family stems, and the loot module's `TIER_PREFIX` and
skill-book prefixes; a miss there means loot that never spawns. `mod-inventory.md` has the full
rename surface.

**A planned AnimSet filename casing pass (Task 14) was dropped.** Those filenames feed only a debug
log, and `reload-timing-audit.py` hard-codes two of them, so any future casing plan must cover it.

Verified in SP on 2026-10-03, and on an MP server with a second player watching on 2026-10-05.
Ported to the twin as `73045fc`. Plan: `2026-10-02-reforged-naming-cleanup-plan.md`.

## The Lua standards pass (2026-10-05)

**Every shipped Lua file was brought into line with `radarchery-lua-standards`, with no behaviour
change.** The arrow-selection table became `RadArchery.Select`, and the two loot flags became
`RadArchery.lootDone` and `RadArchery.lootLog`. The Handbook and Arrow Repair window classes became
file-local, reached only through their `RadArchery.*` facades. Hot paths cache single-signature
function globals as file-top locals, four array loops became numeric `for`, and the repair surface
scan calls `getCell()` once instead of per square. Overloaded engine globals (`sendClientCommand`,
`ZombRand`), wrapped vanilla functions and `RadArchery.*` functions are deliberately not cached.

Verified in SP and on an MP dedicated server (no second player watching) on 2026-10-05. Ported to
the twin as `d0844d3`, merged there at `c43e8f0`. Plan: `2026-10-05-lua-standards-pass-plan.md`.

## The compounds became two items (2026-10-06)

**The sixteen compound colour items were collapsed into two**, `Base.RadCompoundBow` and
`Base.RadHeavyCompoundBow`, each rolling one of eight colours when it spawns; the mod went from 21
bow items to 7. Colours had been separate items because `ModelScript` holds a single `textureName`,
so one colour needed one `model` block — and that was read as one item. The engine's by-index item
fields (`WeaponSpritesByIndex`, `WorldStaticModelsByIndex`, `IconsForTexture`) answer that
constraint by choosing which model block to draw, per instance (`bow-color-variants.md`).

**Removed ids**, deleted rather than aliased: `RadCompoundBow<Color>` and
`RadHeavyCompoundBow<Color>` for Red, Blue, Green, Tan, White, Black, Yellow and Pink. It was free
**only** because Reforged had no saves yet: a `Base.*` id has no alias (`mod-inventory.md`). With
them went the per-colour registry rows, loot entries (`COLORS`, `BOW_COLORS`), translation keys and
28 of the 32 compound fixing blocks. Same-tier repair rose from 20% to 50% for a different colour,
and the chance of at least one compound per loot roll rose by a second-order amount; both accepted.
The 2026-10-07 loot-only Manufactured Recurve (`RadManufacturedRecurveBow`, four colours) reuses this pattern.

Verified in SP and on an MP dedicated server with a second player watching on 2026-10-07. Developed
on main's `feat/single-item-compound-colours` and mirrored to the twin's
`port/single-item-compound-colours`. Plan: `2026-10-06-single-item-compound-colours-plan.md`.

## The Firecracker Arrow (2026-10-06)

`Base.RadFirecrackerArrow`, the first **special arrow**: a Fletched Arrow rigged with a
firecracker, taught only by a third magazine (Special Delivery), nocked only with a lighter or
matches carried. Where it stops, the SP host or the server builds the vanilla firecracker
`IsoTrap` (`place()` on a server, because a bare `triggerExplosion()` there is silent), spends one
igniter use, and always leaves a Broken Fletched Arrow. The third magazine took every
`MAGAZINE_SHARE` from 0.03 to 0.02 to stay under the 25% book-list cap. See `firecracker-arrow.md`.

## The Manufactured Recurve Bow (2026-10-07)

`Base.RadManufacturedRecurveBow` took the mod from 7 bow items to 8: a loot-only factory recurve on
the single-item colour pattern, rolling one of four colours (Camo, Carbon, Purple, Yellow, frozen in
that order). It ties Horn and the light Compound on damage, sits between the crafted Recurve and
the light Compound on range, hit, crit and nock, has no let-off, and is repaired only by a second
one. It is injected at 0.75x the light compound's weight, capped on `PawnShopGuns` and
`GunStoreRifles`, where RadGunMod already crowds the 25% combined limit. See `mod-inventory.md`,
`bow-color-variants.md` and `loot.md`.

## Archery traits added (2026-10-08)

Amateur Archer and Bowyer, the mod's first character-creation traits, verified in SP and on a
dedicated server. Icons reuse vanilla Target Shooter and Hiker rather than shipping art. See
`archery-traits.md`.

## Arrows lodge by body part (2026-10-08)

The second attempt shipped: the zombie's hit reaction picks head, arm, leg or torso, and the arrow
lodges on one of 24 mod-owned anchors registered at runtime, verified in SP and on a dedicated
server with a watcher. The 2026-09-23 attempt died because `BallisticsController` is not
Lua-exposed; this one reads a `String` that is, and the reaction reaches the server in the hit
packet. It reverses the 2026-09-20 torso-only decision on purpose. The anchor geometry is a
contributor's, credited in the Workshop description and release notes only, never in code. See
`arrow-recovery.md`.

## Bow Animation Rework (2026-10-14)

Transition clips replace vanilla's rifle ones at 22 sites in the locomotion nodes, and twelve new
flattened nodes give the bow its own get-ups, vaults, shoves and sit loop; the 34 existing clips
were re-exported and 22 added. Verified in single player; the dedicated-server and watcher pass is
owed before 2.0. Left vanilla on purpose: the sit-down, the quick stand-up, a failed sprint vault,
and every unticked entry in the vault's transition TODO. The aimed shove plays whole-body even
from behind, by the user's call. See `animation-nodes.md` and `animation-clips.md`.

## The aim-release snap (2026-10-17)

Releasing aim while walking along the aim snapped the archer about 90 degrees. The `aim-strafe`
overlay played the side-on stance clip `Bob_RadBow_Aim` over a plain-walk base. The engine's twist
correction hid the mismatch while aiming, then stopped in one frame at release. Zeroing the
overlay's bone weights proved it, but that arms-down build was rejected as a fix. Shipped: the
overlay's own clip `Bob_RadBow_AimStrafe`, and the release transition's `m_blendInTime` cut from
0.3 to 0.01 with `Bob_Rad_WalkAimToWalk_Bow` re-exported from the aimed pose. Verified in SP and on
a server with a watcher; sideways and backward releases keep a minimal snap, accepted. See
`animation-clips.md`.

## Transition blend-outs and the walking draw (2026-10-17)

The bow raise had never been visible: with no `m_blendOutTime`, its transition faded the clip out
over the aim node's 1.00 s blend, longer than the clip. Every clip transition now sets one (the
three raises, both sneak idle -> sneak run, two sneak idle -> sprint, run -> stop). A walking draw
(`Bob_Rad_StrafeToAim_Bow`, a walk -> aim-overlay transition) worked, but it changed the feel of
strafing and aiming, so it was removed and the clip deleted. Aiming while walking keeps the
crossfade by decision. See `animation-clips.md`.

## The loaded bolt and the bolt meshes (2026-10-20)

The baked-bolt `Crossbow_Standard_Loaded` mesh was retired: the 11 Loaded held-look blocks now use
the Cocked mesh, and the bolt actually loaded is drawn on the rail as a client-local entry in the
attached-item list, driven by the synced look index (`RadArcheryCrossbowLook.lua`,
`RadArcheryCrossbowBoltLocation.lua`). The same day the bolts stopped borrowing arrow models:
nine `Bolt_*.fbx` meshes and ten bolt `model` blocks in `scripts/models/RadArcheryBoltModels.txt`,
the only blocks carrying the rail block `Bip01_Prop1` (it was briefly on the ten arrow models and
was removed from them). All 21 bolt scripts point at them; icons stay the arrows'. Verified in SP
and on a dedicated server with a watcher; no mesh re-export. See `crossbow.md`,
`2026-10-20-crossbow-bolt-meshes-plan.md`.

## The crossbow collapsed to two model blocks (2026-10-20)

Once the bolt moved to the rail, the 11 `RadCrossbow_Loaded_*` blocks in `Crossbow_Standard.txt`
were byte-identical copies of `RadCrossbow_Cocked`, kept only because `applyLook` passed the look
index straight to `setModelIndex`. They were deleted. The look index (0..12, synced, frozen) and
the model index (0 uncocked, 1 cocked) are now separate, joined by the pure
`RadArchery.crossbowModelIndex`; the three by-index lists are 2 long. The look values did not
change. A crossbow saved loaded by a pre-collapse test build (model index 2..12) throws at load,
accepted because no real saves existed. Verified in SP and on a dedicated server with a watcher:
the crossbow looks as it did. See `crossbow.md`, `2026-10-20-crossbow-two-model-collapse-plan.md`.

## The crossbow can use Archery, behind a toggle (2026-10-21)

The 2026-10-17 decision that Archery does not apply to the crossbow stays the default, but is now
optional: the boolean sandbox option `RadArchery.CrossbowUsesArchery`, **default off**, makes the
crossbow's zombie and Archery Target hits train Archery instead of Aiming, and makes Archery set
its hit and crit chance at exactly the strength Aiming gives. It is behind a toggle because some
players count the crossbow as archery kit, while the shipped design treats it as a rifle. The
crossbow stays out of `Bows`: a third predicate, `RadArchery.weaponUsesArchery`, serves the three
sites. Reloading, nock speed and strain are untouched, and earned XP is never migrated. Off, the
fold writes the script's values back, which a save needs because `hitChance` persists. Verified in
SP and on a dedicated server. See `crossbow.md`, `archery-skill-aiming.md`,
`2026-10-21-crossbow-uses-archery-plan.md`.

## The crossbow field guide (2026-10-21)

`Base.RadMagazineUnidentifiedFlyingBolts`, "Unidentified Flying Bolts", an Unknown Lifeform
field guide, added as a standalone lootable magazine: read once, the crossbow's cock clip plays in
0.65x the time for good. It is not a recipe magazine and has no gate. The lever is one multiply of
vanilla's racking `ReloadSpeed`, between `setReloadSpeed` and the step read in the cock action's
`initVars`; observers get the faster clip through the engine's own State param, with no sync code.
Fixed factor, no sandbox option, strain per cock unchanged, load and unload untouched. It loots at
half the crossbow's weight in its lists plus two vanilla shop lists, outside `BOOK_LISTS` because
`CampingStoreBooks` is at the cap. Vanilla Strange History art, no asset shipped. The marker and
the id are frozen once saves exist. Verified in SP and on a dedicated server with a second player
watching; the server's debug line showed its own known list holding the marker. Credited to
Unknown Lifeform in `workshop.txt` CREDITS and owed a 2.0 release-notes line, never in code. See `crossbow.md`,
`2026-10-21-unidentified-flying-bolts-plan.md`.

## The slingshot (2026-10-22 .. 2026-10-23)

`Base.RadSlingshot` and `Base.RadMarble`, a loot-only family on the bow path (`slingshot.md`):
`Slingshots` beside `Bows`, joined through `RadArchery.BowLike`, with its own `SlingshotAmmo`
table and `ammoRowFor` making ammo exclusive on the host. Marbles land on the ground only, at a
fixed 80%, and the loaded marble is an invisible off-hand display. Damage was nerfed after the
first SP pass (0.36/0.44 -> 0.22/0.27), the nock sped up (1340 -> 1118 ms, no quiver bonus) and
strain halved (1.00 -> 0.58). Then, the same week:

- **Two meshes** (2026-10-22): Rest and Drawn by model index, synced through a fifth anim variable,
  `RadArcherySlingshotLook`; belt and ground are Rest by the `UseWorldStaticModel` tag
  (`slingshot-drawn-look.md`). Rest also through a release and a reload (2026-10-23).
- **Own poses** (2026-10-23): six slingshot-only AnimSet nodes, each a bow node plus
  `RadArcherySlingshotLook STRNEQ ""`, on three new clips; every bow unchanged
  (`animation-nodes.md`).
- **Own sound, holster and art**: `SlingshotRelease`; an `AttachmentType` of its own so only the
  hip holsters take it; the marble's own mesh and icon; the Pouch of Marbles (20, vanilla DiceBag
  art, in loot beside loose marbles); a Handbook page.

Verified in SP and on a dedicated server with a second player watching. Out of scope and recorded:
`bow-balance-test.lua`'s `HP = 150` disagrees with the engine's 180-210 Normal-toughness health
(`bow-damage-model.md`), and the head-shot model reads ~1.28x weaker than play. Plans:
`2026-10-22-slingshot-plan.md`, `2026-10-22-two-mesh-slingshot-plan.md`,
`2026-10-23-slingshot-aim-pose-plan.md`.

## The slingshot can use Aiming, behind a toggle (2026-10-23)

The slingshot's "Archery, always" stays the default, but is now optional: the boolean sandbox
option `RadArchery.SlingshotUsesAiming`, **default off**, makes its zombie and Archery Target hits
train Aiming at half a firearm hit's rate instead of Archery, and makes Aiming, not Archery, set
its accuracy and critical chance as for a firearm. It is behind a toggle because some players see
the slingshot as a toy, not archery kit. The mirror image of `CrossbowUsesArchery`: the slingshot
stays in `Slingshots` and on the bow path, and the existing predicate gained a third flag. The
zombie award hands vanilla's own Aiming listener half the `hitCount`; the target counts its cap on
Aiming. Nock speed and strain stay on Archery, and earned XP is never migrated. **Mid-run, the
user also dropped the marble-load XP in both modes** (it had paid 0.25 Archery); bows keep it, so
the slingshot now trains from hits only. Verified in SP and on a dedicated server. See
`slingshot.md`, `archery-skill-xp.md`, `archery-skill-aiming.md`,
`2026-10-23-slingshot-uses-aiming-plan.md`.

## The shotgun primer (2026-10-25 .. 2026-10-26)

Added; nothing removed. `Base.RadShotgunPrimer`, a second slingshot round, loot-only and found
only where guns and gun ammo are (11 lists, never the slingshot's toy and sport lists), with a
20-primer pack. It does next to no damage (`damageMulti 0.06`, ~189 / ~147 mean head shots at
Archery 0 / 10) and wherever it stops -- zombie, miss landing, Archery Target -- goes off with one
bang (noise range 30) and leaves nothing. The bang is a hidden `HandWeapon`, `Base.RadPrimerBang`,
built into an `IsoTrap` by the firecracker's trap builder, now the file-local `placeAndTrigger`
shared by `detonateFirecracker` and the new `bangPrimer`; the firecracker's behaviour is
unchanged. A new row flag, `bang`, rather than `detonates` or `groundOnly`. The user's own bang
plays as a `file =` clip through the trap's emitter at `volume = 0.35`, set by ear; the audible
distance was never measured. The user's mesh, texture and icon art for both items. Verified in SP
and on a dedicated server with a second player watching (no doubled sound). Also corrected:
`slingshot.md` and `arrow-recovery.md` had a marble's Archery Target drop as a fixed 80; it rolls
the `TargetArrowRecovery` slider (default 90). `MarbleByItemKey` now holds every slingshot round
and was not renamed. See `shotgun-primer.md`, `2026-10-25-shotgun-primers-plan.md`.

## Slingshot ammo tiers: the bearing and the rock (2026-10-26)

Added; nothing removed. Two more ground-only slingshot rounds, one tier either side of the marble:
the loot-only steel ball bearing `Base.RadBallBearing` (`damageMulti 2.7`, recovered 90%, loose or
in a 20-bearing pack, in 12 toy, sport, mechanics and hunting lists) and the craft-only
`Base.RadSlingshotRock` (`damageMulti 1.6`, recovered 60%), five chiselled from one vanilla Stone
with any of the four chisels by `ChiselSlingshotRocks`. Each has its own AmmoType and registrar;
both reuse the marble's invisible display. No handler changed: the recovery chance is the row's
`recoverChance`, the Archery Target still rolls its own slider for every round, and tap-R now
prefers bearing, marble, rock, primer. No item carries a `Tags` line. During the run the user gave
the rock its own `RadSlingshotRock` model block on vanilla's Stone mesh at `scale = 0.1333` instead
of vanilla's `Stone` block by name; the user's bearing and pack art replaced the placeholders.
Verified in SP and on a dedicated server with a second player watching; the head-shot order and
recovery rates were reported as passing, with no counts recorded. Also corrected: `slingshot.md`
and `arrow-recovery.md` had the marble's 80 as "fixed"; it is the row's value. See `slingshot.md`,
`loot.md`, `2026-10-26-slingshot-ammo-tiers-plan.md`.

## RadArchery Reforged became RadArchery Restrung (2026-10-27)

The mod id changed from `RadArcheryReforged` to **`RadArcheryRestrung`** (name "RadArchery
Restrung"), on a **new Workshop item `3828438336`**. These followed:
- both `mod.info` files;
- `RadArchery.ModOptionsId`;
- `IGUI_RadArchery_ModOptionsTitle` in all six languages;
- `workshop.txt`'s title and prose;
- the README;
- `sync-workshop.ps1`, whose staging folder is now `Zomboid/Workshop/RadArcheryRestrung/`;
- `read-console`'s id tables.

**Unchanged:** every `Base.*` id, recipe name, translation key and file stem; the `RadArchery`
Lua global; the repo folder; `pack=` and `tiledef=radarchery 4729`; `modversion=2.0`; and the
twin's own identity. "RadArchery" stays the family name. The twin took the registry and
translation lines only.

**It was free for the same reason as the naming cleanup:** Reforged (`3811905927`) was never
listed and had no saves. A save records its mods by id (`<save>/mods.txt`,
`GameLoadingState.java:449-456`), so after a public release an id change orphans every save.

**`3811905927` and its staging folder were deleted**, rather than given a pointer description,
once Restrung was verified in SP. An old item must never be updated by an upload from the game
while its staging folder's `42`/`common` are junctions into this repo: the upload would ship the
current tree under the old id.

## Crossbow bolt balance and Crackling Crackshots (2026-10-29)

The bolts' compressed ladder (`BoltDamageCompression = 1/9`, the Fletched Bolt exactly an MSR7T)
was replaced by literal multipliers giving 5 / 4 / 3 / 2 body shots by tier, the two carbon bolts
above the rifle on purpose (`crossbow.md`). Built 2026-10-21 and parked for player feedback, then
pulled into 2.0 on that feedback; the in-game shot count was waived by the user.

Magazine 3 (`Base.RadMagazineBowyerSpecialArrows`, id unchanged) was renamed from "The American
Bowyer: Special Delivery" to **"Crackling Crackshots, by Ada Harding"** and given its first
tooltip (`bowyer-magazines.md`).

## Bows had no sight band (2026-12-11)

Every one of the ten weapons (8 bows, the crossbow, the slingshot) had a **0 / 0 sight band** from
the day it shipped: no script set `MinSightRange` / `MaxSightRange`, the engine copies the script's
omitted 0 over `HandWeapon`'s 2 / 6, and this mod's rule page wrongly said the band could not be
reached from Lua. Accuracy therefore fell to the 5% floor from about 5 tiles out, and crit chance
sat on its 10 floor at range. Each script now ships an Archery-0 band (the server copy's) and
`RadArcheryAiming.lua` writes the live one every tick from two pure registry functions: bows and the
slingshot 0.4 x effective range (the vanilla Pistol's ratio), the crossbow the MSR7T's 2 / 10,
mirrored on Archery behind `CrossbowUsesArchery`. **The builds differ in what the player saw:** on
42.22 a failed zombie roll also did no damage, so the report read "no damage past about five
tiles"; on 42.23 RC4 a failed zombie roll still damages, and the cliff showed as the crit floor, no
`OnWeaponHitXp` and lost animal hits. Verified in SP on 42.23 RC4 (readouts exact, combat judged in
game); the server check was waived. See `archery-skill-aiming.md`, `bow-damage-model.md`,
`2026-12-11-bow-sight-range-plan.md`.

## Deleted handlers

- `RadArcheryBowFireLock.lua` — deleted 2026-08-03 when the fire node moved to an upper-body mask.
- `RadArcheryBowReload.lua` / `RadArcheryBowUnload.lua` — absorbed 2026-08-13 into the two
  timed-action classes' `start` methods. See `arrow-nocking.md`.
- `RadArcherySaveBreakNotice.lua` — removed 2026-10-01 with the move to RadArchery Reforged (above).
