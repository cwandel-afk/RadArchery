---
paths:
  - "42/media/scripts/fixing/**/*.txt"
---

# Bow repair — the engine's `fixing` system, one fixer per block

> **Retired audits.** `bow-repair-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Bows wear out and can now be repaired. Added 2026-08-27. **Pure script data — this feature
ships no Lua at all**, and that is a design decision worth defending rather than an accident.

## Five families, five economies

| | repaired by | why |
|---|---|---|
| the 2 compound bows (`RadCompoundBow`, `RadHeavyCompoundBow`) | **only another compound bow** | scavenged machines; you cannot whittle one and you cannot tape one. Exactly what vanilla does for firearms — `Fix Pistol` takes a Pistol (`generated/fixing.txt`) |
| the 3 carved bows | **vanilla materials** — wood + cordage, wood glue, or duct tape | field-repairable on purpose; mirrors the carving line in `RadArcheryBowRecipes.txt` that makes them |
| `Base.RadRecurveBow` | **fiberglass tape** (50%), **epoxy** (35%), **duct tape** (20%) | its own family, built from its own crafting materials — the carved family's wood+cordage is the wrong material for a fiberglass-faced limb |
| `Base.RadHornBow` | **animal sinew** (50%), **glue** (35%), **duct tape** (20%) | same principle: horn and sinew, not wood |
| `Base.RadManufacturedRecurveBow` | **only another Manufactured Recurve** (50%), any colour | a loot-only factory bow, so the compounds' self-donor model; one block, no donor rung |

**The two 2026-09-22 bows each got their own family rather than joining either existing one.** They
are craftable bows, so the compound line's self-only-donor model is wrong for them; but they are
not wooden, so the carved line's donors are wrong too. Each bow is named in exactly **three**
`Require` lines and nowhere else. The first two blocks in each family also take a `GlobalItem =
Base.Sapling=1` (the replacement limb core); the duct-tape block does not.

Vanilla duct-tape repair was considered for the compounds and **deliberately rejected**. Do not
add `base:repairwithtape` or `base:repairwithglue` to any bow to "enable" it: those tags are
consumed by vanilla's own `FixWithDuctTape` / `FixWithGlue` recipes, so adding one silently opts
the bow into every tape and glue recipe the player has installed. That is the failure
`item-tags.md` exists to document, arrived at from the repair side.

## One fixer per block — the whole design

`FixingManager.getCondRepaired` ranks donors by **position inside their block**, not by kind
(`FixingManager.java:205-210`, confirmed in the **shipped jar** and not just the decompile —
`javap -c` shows the `indexOf` tableswitch over `50.0 / 20.0 / 10.0`, with the modifier multiply
at `:193`):

```java
switch (fixing.getFixers().indexOf(fixer)) {
    case 0 -> 50.0 * (1.0 / (haveBeenRepaired + 1));
    case 1 -> 20.0 * (1.0 / (haveBeenRepaired + 1));
    default -> 10.0 * (1.0 / (haveBeenRepaired + 1));
}
...
result *= fixing.getConditionModifier();     // :223
```

So a block listing several donors **cannot** say "these donors are worth the same". The first
lands on 50%, the second on 20% and every later one on 10% — an arbitrary split the player *sees*:
the option tooltip prints "potential repair X%" (`ISInventoryPaneContextMenu.lua:2470`). Until
2026-10-06, when each compound colour was its own item, one block listing all sixteen would have
put fourteen identical bows on 10%.

The fix is to give every block exactly one fixer, which puts it at index 0 — a flat 50 — and then
let `ConditionModifier` set the real number. Three engine facts make spreading the matrix over
many blocks present as one clean menu rather than a mess:

- **`Require` takes a list**, split on `;` (`Fixing.java:45-51`).
- **`getFixes` returns *every* block whose required list contains the item** (`:22-34`).
- **`ISInventoryPaneContextMenu` feeds them all into one submenu** (`:905-911`).

**The compound family is four blocks since 2026-10-06** — two self blocks
(`RadArcheryRepairCompoundBow`, `RadArcheryRepairCompoundBowHeavy`, `ConditionModifier = 1.0`) and
two donor blocks (`...Donor`, `...HeavyDonor`, `0.4`). It has exactly two rungs: **the same tier
repairs 50% whatever the colour, the other tier repairs 20%, and the engine's 10% rung is never
reached by this mod.** Colour is no longer an item identity (`bow-color-variants.md`), so it cannot
decide a rung: before 2026-10-06 another colour of the same tier was 20%, and the matrix took 32
blocks. Same-tier repair getting kinder was accepted when the colours collapsed.

**The Manufactured Recurve is a third self-only family of ONE block** (2026-10-07):
`RadArcheryRepairManufacturedRecurveBow`, whose `Require` and single `Fixer` are both
`Base.RadManufacturedRecurveBow` (the fixer at `Archery=3; Maintenance=1`), `ConditionModifier =
1.0` — 50%. There is no donor rung (neither a
compound nor the crafted `RadRecurveBow` mends it) and no materials: the crafted Recurve's
tape/epoxy economy belongs to a different bow. The consequence is accepted: **a lone Manufactured
Recurve cannot be repaired**; a second one of any colour is the only fixer. Verified in game
2026-10-07 — the Repair submenu lists the second bow as the only fixer, and none without it.

**DO NOT MERGE THE BLOCKS.** Folding a donor block into a self block, or two families' donors into
one block, is the obvious tidy-up, it looks like pure duplication removal, and it silently drops
every fixer after the first onto 20% or 10% with nothing in `console.txt`.
`tools/bow-repair-audit.py` used to fail on any block holding more than one `Fixer` for exactly this
reason; it is retired, so count the `Fixer =` lines per block by hand.

`ConditionModifier` defaults to **1.0** when omitted (`Fixing.java:22`), so an accidentally
deleted line is a silent upgrade to 50%, not an error. The self blocks state it explicitly even
though 1.0 is the default — it is the number the donor blocks are read against.

## Skills gate softly, and they also drive quality

There is no hard requirement in the `fixing` system — no "you cannot do this". Being **under** the
bar adds 30 points of failure chance per level and cuts the repair by 15 points per level; being
**over** it removes 5 points of failure per level and adds up to +25 to the repair
(`FixingManager.java:176-189`, `:211-219`).

Compound fixers carry `Archery=3; Maintenance=1`. **Archery is the real gate** — at Archery 0 a
repair fails essentially always and costs a condition point — while **Maintenance is the quality
driver**, so a non-archer mechanic still contributes. Success awards `Rand(3,6)` XP in *every*
skill named on the fixer (`:74-86`), so repairs feed both a little.

A custom perk works here: `Perks.FromString` is a registry lookup (`PerkFactory.java:386`) and
`CustomPerks` has already registered `Archery` from `42/media/perks.txt` by the time a repair
runs. **An unknown name returns the `MAX` sentinel rather than failing**, so a misspelled skill
neither gates nor awards — silently. The audit checks every skill name against the perks vanilla
itself uses plus this mod's own `perks.txt`.

One gate for both compound tiers is deliberate. Per-tier gates are a one-line change per block if
the heavy tier should ever cost more.

**Diminishing returns are the engine's** and need no help from us: every rung is divided by
`haveBeenRepaired + 1`, so a bow cannot be repaired indefinitely.

## Drainable fixers are priced in USES, not items

`Fixer = Base.Twine=1` spends **one use**, not the roll — `useFixer` branches on
`DrainableComboItem` and calls `UseAndSync()` `numberOfUse` times (`FixingManager.java:96-108`).
This is the `fixing` system's version of the cordage rule in `arrow-crafting.md`, and the same
trap: a whole roll consumed to spend a fifth of it.

The four cordages hold different amounts, so the counts equalise them at **five repairs per
item** — `Twine=1`, `DentalFloss=1`, `Thread_Sinew=2`, `Thread=4` against UseDeltas of
0.2 / 0.2 / 0.1 / 0.05. Left unpriced they would each cost one use, and thread — four times the
twine at a fifth of the weight — would trivially outclass every other binding in the mod. Duct
tape holds 4 uses and is charged 2, so a roll is two bodges.

`GlobalItem` is consumed **in addition** to whichever fixer was chosen (`fixItem:67-69`). That is
how the carved bows' two-ingredient repair is expressed — the `fixing` grammar has no
multi-item input row the way a `craftRecipe` does.

## The slingshot

Three single-fixer blocks, same rule (`slingshot.md`): the self-donor (`ConditionModifier 1.0`,
50%), `Base.RubberBand=2` (0.7, 35%) and `Base.DuctTape=2` (0.4, 20%, the carved bows' tape rung).
**No `base:repairwithtape` tag** on the slingshot.

## Traps

- **A merged block is the one edit that must never happen.** See above; it is silent, it looks
  like a simplification, and the audit is the only thing standing in front of it.
- **Every fixer renders a menu row even when the player has none of it**, greyed via
  `subOption.notAvailable = true` (`ISInventoryPaneContextMenu.lua:2418-2421`). A damaged compound
  bow therefore shows a 2-row submenu (16 rows before 2026-10-06). That is expected, not a bug —
  it doubles as a list of every bow that could fix this one.
- **Sacrificing an equipped, nocked bow reaches `useFixer`'s `HandWeapon` branch** (`:112-160`):
  it clears **both hand slots**, returns any weapon parts, and — because a nocked bow has
  `getCurrentAmmoCount() == 1` — spawns `CreateItem(getAmmoType())`. `getAmmoType()` resolves
  through `registries.lua` to **one item key per AmmoType**, so the arrow handed back is always
  `Base.RadCarvedArrow` whichever arrow was actually nocked. Engine-owned and identical to the path
  every vanilla firearm takes. The **hand-slot clear** is the half that touches this mod: it is an
  unequip the mod did not initiate, so verify it against the off-hand display arrow and the
  `Weapon` anim variable (`nocked-arrow-display.md`, `animation-variable-sync.md`) rather than
  assuming `RadArcheryUnequip.lua` covers it.
- **The fixing block's name is internal.** The submenu labels each row with the *fixer item's*
  name, and the tooltip with the broken item's, so no block name needs a translation key. Names
  must still be unique across every mod, hence the `RadArcheryRepair*` prefix.
- **`fixing` scripts parse at startup only**, like every other script. `/reloadlua` will not pick
  up an edit here — a full restart is required (`CLAUDE.md`).

## Audit

`python tools/bow-repair-audit.py` owns this: one fixer per block and a `ConditionModifier` in
(0, 1]; every item id in `Require` / `Fixer` / `GlobalItem` resolves against mod *and* vanilla
scripts; every skill name is a real perk; every bow in `RadArchery.Bows` is repairable by
something; the compound matrix is complete and colour-blind at exactly 50/20; no `(target, donor)`
pair is offered by two blocks; the two families never cross; and drainable fixers sharing a tier
buy the same number of repairs per item. It prints the full matrix and the drainable pricing
table, so a wrong number is visible without reading the script.

**Eleven negative tests were run against it and every check was confirmed to fire.** One of them
found a real defect in the audit itself — the matrix summary line crashed on a bow with no
self-donor, which killed the run *before* the findings printed.

**The audit cannot see multiplayer.** It proves the data is coherent, not that the repair menu
behaves on a server. Verify through `RadArcheryMPTest` — above all the hand-slot clear above, with
a second player watching, since an unequip this mod did not initiate is exactly the shape of the
bug in `animation-variable-sync.md`.
