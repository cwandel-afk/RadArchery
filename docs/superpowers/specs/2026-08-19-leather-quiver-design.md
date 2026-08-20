# The Leather Quiver

Date: 2026-08-19
Status: approved, not yet implemented

An arrows-only wearable container that shows its contents on the character's back. First of a
planned quiver line; later types differentiate by capacity, weight and looks.

## What ships

| | |
|---|---|
| Item | `Base.LeatherQuiver`, display name **Leather Quiver** |
| Slot | `base:satchel` (`ItemBodyLocation.SATCHEL`) |
| Holds | mod arrows only, 15 maximum |
| Visible | yes — arrow bundle rendered on the character, in five count buckets |
| Obtained | crafted at Tailoring 2, and lootable |
| Mechanical effect | none beyond carrying — no nock-speed or bow-stat change |

Deliberately excluded: any accuracy, damage or reload modifier. Differentiation between quiver
types is capacity, weight and appearance only. Adding a modifier later is a separate change.

## Prior art in this repo

Two quivers (Hunting and Makeshift) were built and cut before v1 on 2026-08-07, commit `04cbb65`
— untested and unreleased. They wore `base:fannypackback` and restricted contents with a
hardcoded three-item Lua whitelist in `lua/shared/RadArcheryQuiver.lua`. That commit is worth
reading for the script skeleton, but this design supersedes it: the slot changes to
`base:satchel`, the whitelist becomes tag-based, and the visible-contents system is entirely new.

## Architecture: two items, not one

The feature is **one real container plus a display-only prop**, mirroring the engine-managed-part
pattern this mod already ships for the off-hand nocked arrow (`nocked-arrow-display.md`).

| | `Base.LeatherQuiver` | `Base.RadArcheryQuiverArrows_01` … `_05` |
|---|---|---|
| Role | the container | display prop |
| Body location | `base:satchel` | `radarchery:quiverarrows` (mod-registered) |
| Contents | up to 15 arrows | never holds anything |
| Player-visible | craft, loot, wear, drop | never lootable, craftable or droppable |
| Lifetime | player's; persists in saves | created and destroyed by Lua |
| In `getInventory()` | yes | **no** — worn slot only |

### Why the prop, rather than swapping the quiver

The obvious alternative is one quiver item per bucket, swapped as the count changes. It was
rejected: the quiver is a container, so replacing it means moving its contents on every arrow
drawn — with a container the player may have open, in multiplayer, on every nock. The prop holds
nothing, so swapping it costs nothing.

A per-instance `ClothingItem` override would avoid both, and does not exist.
`InventoryItem.getVisual()` re-reads it from the script on **every call**
(`InventoryItem.java:2314-2328`, `this.visual.setClothingItemName(clothingItem.mame)`), so any
Lua-set value is clobbered before it can render. `getClothingItem()` (`:2280-2298`) honours only
three alternates — `RightHand`, `LeftHand`, `WithoutDrainable` — none of them count-driven.

Weapon-style attachment slots (`ModelWeaponPart`) are not an option either: they exist for held
weapons, and a worn container has no equivalent.

### The three engine facts this rests on

- **A mod may register a body location.** `ItemBodyLocation.register(String)` is public
  (`ItemBodyLocation.java:141`) and routes through `Registries.ITEM_BODY_LOCATION` and
  `RegistryReset.createLocation` — the same shape as `ItemTag.register`, and therefore the same
  hook, `42/media/registries.lua`, which `ModRegistries.init()` runs before `ScriptManager.Load()`.
  The `base:` namespace is refused for mods, so the id must stay namespaced in `registries.lua`
  **and** in every `BodyLocation =` field naming it — a bare name silently resolves to `base:`,
  which is nothing. Same trap, same reason, as `item-tags.md`.
- **Swapping a worn item re-renders the character.** `setWornItem` ends in `resetModelNextFrame()`
  (`IsoGameCharacter.java:3814`).
- **Clothing models may be FBX.** Vanilla `Bag_DiceBag` and `Bag_PencilCase` point straight at
  `WorldItems\*.fbx` with `m_Static = false` and an empty `m_AttachBone`.

The location must also be added to the Human group —
`BodyLocations.getGroup("Human"):getOrCreateLocation(...)` — in a `lua/shared` file. Vanilla's
`BodyLocations.lua` opens with "Locations must be declared in render-order"; a mod-added location
appends last and so renders on top, which is correct for arrows sitting in a quiver.

## Registry

`RadArchery.Quivers` and the tier table live in `RadArcheryRegistry.lua` beside `BowStrain` and
`BowArrows`:

```lua
RadArchery.QuiverBodyLocation = "radarchery:quiverarrows"

-- Capacity is per quiver type and is the ONLY place a limit is written. The accept
-- function reads it from the container's own entry, so a later quiver with a different
-- limit needs no code change -- and there is no second constant to drift from.
RadArchery.Quivers = {
    LeatherQuiver = { capacity = 15 },
}

-- Descending by `min`; first match wins. The top tier is open-ended, so a future
-- quiver with greater capacity needs no new mesh.
RadArchery.QuiverArrowTiers = {
    { min = 10, prop = "RadArcheryQuiverArrows_05" },
    { min = 5,  prop = "RadArcheryQuiverArrows_04" },
    { min = 3,  prop = "RadArcheryQuiverArrows_03" },
    { min = 2,  prop = "RadArcheryQuiverArrows_02" },
    { min = 1,  prop = "RadArcheryQuiverArrows_01" },
}
```

Buckets: 1, 2, 3–4, 5–9, 10+.

`RadArchery.quiverProp(n)` walks the table and returns the prop item name, or `nil` for `n <= 0`.
It takes a number and returns a string — no engine objects — so `luajit tools/quiver-prop-test.lua`
can assert every boundary offline. That purity is the point: a wrong boundary renders a plausible
bundle and plays identically to a right one, which is the failure class this codebase is built to
design against.

Names live once. The body location string, each quiver's capacity, and the prop names are read by the accept
function, the display handler and the audit from these constants — the discipline already applied
to `RadArcheryStrain.lua`'s command constants and `RadArcheryAnimVars.lua`'s variable names.

## Restricting contents to arrows

`AcceptItemFunction` is alive in B42 — `ItemContainer.java:300` resolves the named Lua function,
and vanilla uses it for `Wallet` and `KeyRing`.

```
AcceptItemFunction = AcceptItemFunction.RadArchery_Quiver
```

The function returns TRUE to **accept** (per vanilla `AcceptItemFunction.lua`) and enforces both
rules:

1. the item carries `radarchery:arrow`;
2. the container currently holds fewer than its own `RadArchery.Quivers[type].capacity`.

It resolves the type from the container's parent item, so one function serves every quiver
type the mod ever ships.

Tag rather than an item list, so the six current arrows and every arrow added later are picked up
without touching this file. `item-tags.md` states in as many words that `radarchery:arrow` exists
as exactly this interop seam. The **off-hand display arrows must never carry the tag** and do not —
that rule is unchanged and unaffected.

### Capacity will not cap the count

`Capacity` is a weight budget, not a slot count. An arrow weighs 0.025, so a nominal
`Capacity = 15` would hold hundreds. The 15-arrow limit comes from the accept function alone;
`Capacity` is set only so that 15 arrows fit and little else does.

### The accept function goes in `lua/shared`

Vanilla keeps its own in `lua/server/Items/`. That is wrong for us: the function is called on
whichever host runs the transfer, which includes the client UI, and `lua/server` never executes on
a dedicated-server client. The cut 2026-08-07 quiver had this right —
`lua/shared/RadArcheryQuiver.lua`.

## The display handler

`lua/client/RadArcheryQuiverDisplay.lua`, on `OnPlayerUpdate`, local player only:

```
worn item on base:satchel is a quiver in RadArchery.Quivers?
  no  -> ensure radarchery:quiverarrows is empty
  yes -> n    = arrows inside, counted by the radarchery:arrow tag
         want = RadArchery.quiverProp(n)          -- nil when n == 0
         ensure the worn prop is `want`
```

"Ensure" compares before writing and does nothing when already correct, so there is no
`setWornItem` per tick and therefore no `resetModelNextFrame` per tick.

The prop is created with `instanceItem()` and placed **straight into the worn slot**, never into
`getInventory()` — the same handling as `NockedArrowCarved`/`NockedArrowHunting`. This is also what
keeps it out of the player's inventory list. `Hidden = TRUE` is **not** the mechanism and will not
work: `Item.isHidden()` (`Item.java:509`, parsed at `:2546`) has only two consumers engine-wide,
both wash-blood context menus (`ISWorldObjectContextMenuLogic.java:4602, 4647`).

Listeners are removed before being re-registered, as elsewhere in the mod.

## Multiplayer

| | applies | notes |
|---|---|---|
| Single player | client handler | one character, renders locally |
| MP client | client handler | `setWornItem` → `SyncClothing`, server relays to all |
| MP server | — | `lua/client` never runs here; nothing needed |

`setWornItem` sends `SyncClothing` when a client changes worn items
(`IsoGameCharacter.java:3823-3824`); the server relays it to all clients
(`SyncClothingPacket.java:231`).

**The prop reaches remote clients by a fallback path, and it is important to know which.**
`SyncClothingPacket.process()` (`:188-205`) first tries to cast the already-worn item to
`Clothing`; failing that it looks the id up in the receiving player's inventory; failing *that* it
calls `InventoryItemFactory.CreateItem(item.itemType)` and sets the id. Our prop is in nobody's
inventory, so it takes the third branch — which works, and is why the prop need not be in the
inventory to render on other machines.

The handler must **not** attempt to compute the prop for other players. `OnPlayerUpdate` does not
fire for remote characters at all — the trigger sits in the else-branch of
`if (this.updateRemotePlayer())` and a remote player returns early (`IsoPlayer.java:2238-2287`).
This is the trap already documented in `animation-variable-sync.md`; remote characters get the prop
from the packet, which is the correct and only route.

### The remote-client NPE

`SyncClothingPacket.java:202-205` calls `itemForAdd.getVisual().setTint(...)` with **no null
check**. `InventoryItem.getVisual()` returns null whenever the item's `ClothingItem` is missing or
not `isReady()` (`:2314-2328`). So a prop whose clothing XML fails to load does not render wrong —
**it crashes every remote client that sees the wearer.** Every prop item having a resolvable
`ClothingItem` with a model file behind it is therefore a hard audit check, not a note.

## Crafting

`42/media/scripts/crafting/RadArcheryQuiverRecipes.txt`. Modelled on vanilla `SewHideSatchel`
(`recipes_tailoring_leatherAndHide.txt:356`), one skill level lower — a quiver is a simpler object
than a shoulder bag, and `SewHideSatchel` outputs `Bag_HideSatchel`, which wears on the same
`base:satchel` slot.

```
craftRecipe SewLeatherQuiver
{
    timedAction     = SewingCloth,
    time            = 200,
    SkillRequired   = Tailoring:2,
    NeedToBeLearn   = false,
    xpAward         = Tailoring:15,
    category        = Tailoring,
    Tags            = AnySurfaceCraft,
    AllowBatchCraft = false,
    inputs
    {
        item 1 tags[base:scissors;base:sharpknife] mode:keep flags[IsNotDull;MayDegradeLight],
        item 1 tags[base:sewingneedle] mode:keep flags[MayDegradeLight],
        item 1 tags[base:leathercrudetannedmedium;base:leatherfurtannedmedium],
        item 2 tags[base:heavythread],
        item 1 [Base.LeatherStrips] mode:destroy,
    }
    outputs
    {
        item 1 Base.LeatherQuiver,
    }
}
```

Leather body, heavy thread stitching, leather strips for the shoulder strap.

`NeedToBeLearn = false` matches this mod's own bow recipes: always visible in the Tailoring tab,
greyed with its requirement until the player qualifies, so the item is discoverable from level 1.
Tailoring is unambiguously B42's leather skill — 145 recipes to Carving's 58, and all leather and
hide work lives there. No Archery requirement: a brand-new archer must be able to make the thing
that carries their arrows, and a tailor who never draws a bow can craft one to trade.

**`heavythread` carries no `mode:destroy`.** It is a drainable, and destroying a whole one to spend
two units is exactly what `recipe-consumption-audit.py` exists to catch. That audit governs this
recipe.

## Loot

A `QUIVER_LISTS` table in `lua/server/item/RadArcheryLoot.lua`, beside `BOW_LISTS` and
`ARROW_LISTS`, using the existing `addFlat` path:

```lua
local QUIVER_LISTS = {
    Hunter = 5, HuntingLockers = 5,
    RangerStorageGuns = 3, RangerLockers = 3,
    ClosetSportsEquipment = 3, CrateSports = 2,
    PawnShopGuns = 2, GunStoreAccessories = 2,
    CampingLockers = 1.5, CrateCamping = 1.5, SurvivalGear = 1.5,
}
```

Narrower than the bows on purpose: the quiver is **not** injected into the garage or generic
household lists. A bow leaning in a garage tells a story; a lone quiver in a junk crate does not.

Weights are independent percent chances per roll and may be fractional — see the long comment at
the head of `RadArcheryLoot.lua`. Every injection is recorded in `__RADARCHERY_LOOT_LOG` and
replayed by `RadArcheryLootAudit.lua`, so a misspelled list name fails loudly rather than silently
never spawning.

## Assets required

Six meshes and three textures. Paths follow the existing `models_x/` and `textures/` layout.

| File | Count | Notes |
|---|---|---|
| `models_x/LeatherQuiver.fbx` | 1 | worn quiver body, no arrows |
| `textures/LeatherQuiver.png` | 1 | |
| `textures/Item_LeatherQuiver.png` | 1 | inventory icon, **exactly 32×32** |
| `models_x/QuiverArrows_01.fbx` … `_05.fbx` | 5 | arrow bundles, one per count bucket |
| `textures/QuiverArrows.png` | 1 | one texture shared by all five bundles |

`LeatherQuiver.fbx` may double as the `WorldStaticModel` for the dropped item, or a separate
ground mesh may be supplied.

`icon-audit.py` fails on an icon that is not exactly 32×32 (`models-and-icons.md`).

**The bundles must be authored in the quiver's coordinate space, not the character's.** Both are
worn models on the same rig, so a bundle exported at the origin lands wherever the quiver mesh puts
it. Getting this wrong shows as arrows floating beside the character — loud, at least, rather than
silent.

Bundles are generic and do not depict which arrow type is carried. Five buckets × six arrow types
would be 30 meshes for a distinction invisible at PZ's zoom.

## Translations

EN is authoritative; `translation-audit.py` checks CN, IT and PTBR against it.

| File | Keys |
|---|---|
| `ItemName.json` | `Base.LeatherQuiver` = "Leather Quiver", plus an EN name for each of the five props. The props are never in the inventory and so should never be shown, but naming them costs one line each and means a leak surfaces readable text instead of a raw item id. |
| `Recipes.json` | `Recipe_SewLeatherQuiver` |
| `Tooltip.json` | `Tooltip_LeatherQuiver` |

## Audits

New: **`tools/quiver-audit.py`**

- every `QuiverArrows_NN` item referenced by `QuiverArrowTiers` exists, and every prop item
  shipped is referenced by a tier — no orphans in either direction
- every prop resolves a `ClothingItem`, every referenced clothing XML exists, and every model
  file behind it exists — **the remote-client NPE guard, the most important check in the file**
- `QuiverArrowTiers` is strictly descending by `min`; the bottom tier is `min = 1`, so no carried
  arrow renders an empty quiver; no count between 1 and the largest quiver capacity falls through unmatched
- `radarchery:quiverarrows` is registered in `registries.lua`, namespaced and **unguarded** — no
  `if ItemBodyLocation then`, for the reason given in `item-tags.md` and
  `animation-variable-sync.md`
- the location is added to the Human body-location group from `lua/shared`
- the accept function lives in `lua/shared`, not `lua/server`
- the accept function reads its cap from `RadArchery.Quivers`, never as a literal, and every
  quiver item shipped has a registry entry with a capacity
- neither the quiver nor the props carry a vanilla tag consumed by any vanilla recipe — the
  `GatherGunpowder` lesson from `item-tags.md`
- the handler reads the body-location string from the registry constant, never as a literal

New: **`luajit tools/quiver-prop-test.lua`** — `RadArchery.quiverProp` at every boundary: 0 → nil,
1, 2, 3, 4, 5, 9, 10, 15, and above capacity.

Extended: `icon-audit.py` (new icon), `translation-audit.py` (new keys),
`recipe-consumption-audit.py` (new recipe), `item-tag-audit.py` (new items).

**No audit can see multiplayer.** They prove the wiring exists, not that the packet arrives.

## Testing

1. Offline audits, all green.
2. Single player: craft at Tailoring 2, wear, load arrows, watch the bundle change across every
   boundary — 0/1/2/3/5/10 — then unequip, drop, and reload the save.
3. Confirm the props never appear in the inventory list and cannot be dropped or looted.
4. Confirm nocking still draws arrows from the worn quiver. `getItemCountRecurse` already searches
   bags, and `RadArcheryArrowSelect.lua:38` relies on that today; **verify `getSomeType` recurses
   the same way** — a count that sees the quiver paired with a fetch that does not would be a
   silent no-op reporting success.
5. **`RadArcheryMPTest` on a real server, with a second player watching**, before porting here.
   The prop's entire visual path is new network plumbing this mod has never had. "The wearer sees
   it, nobody else does" is a failure this mod has shipped once already
   (`animation-variable-sync.md`).
6. `python tools/parity-audit.py` before starting and after porting.

## Open question

Whether PZ's clothing or paperdoll UI surfaces an unknown body location. The prop is expected to
stay invisible because it is never added to `getInventory()` — how the nocked arrow behaves today —
but this is confirmable only in game. If the location does surface, the fix is to make it
non-interactive: a small change, not a redesign.

## Follow-on work, explicitly not in this change

- Further quiver types, differentiated by capacity, weight and appearance.
- Any mechanical modifier (nock speed, accuracy). Considered and deliberately left out.
- Arrow-type-specific bundle art.
