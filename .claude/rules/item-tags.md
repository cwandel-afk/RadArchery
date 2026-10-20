---
paths:
  - "42/media/scripts/**/*.txt"
  - "42/media/registries.lua"
---

# Item tags — a closed registry, and a recipe that ate our arrows

> **Retired audits.** `item-tag-audit.py`, `translation-audit.py` were removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Every arrow in the mod could be disassembled into gunpowder. Shipped that way; found and fixed
2026-08-19.

## What shipped

All six arrows then in the mod carried `Tags = base:ammo`, copied off the vanilla loose-bullet
item template.
That tag has **exactly one consumer in the entire game** — vanilla `craftRecipe GatherGunpowder`
(`media/scripts/generated/recipes/recipes_ammunition.txt`):

```
inputs
{
    item 1 tags[base:pliers;base:visegrips] mode:keep,
    item 1 tags[base:ammo] mode:destroy,      <-- matches by TAG, not by item list
}
outputs { item 1 Base.GunPowder flags[HasOneUse], }
```

Tag inputs match every item carrying the tag, so pliers plus any arrow produced gunpowder and
destroyed the arrow. Nothing else reads it: `ItemTag.AMMO` (`ItemTag.java:15`) has **zero engine
consumers**, and in vanilla only the nine loose-bullet items carry it.

Not the cause, and worth not re-investigating: `DisplayCategory = Ammo` is a UI tab label — no
generated recipe filters on it — and `Type` / `ItemType` carry no crafting meaning here.

## You cannot invent a tag from an item script

The registry is closed. `ItemTag`'s 459 constants all come from a **private** `registerBase`, and
`Item.doParam` only ever *looks tags up*:

```java
this.itemTags.add(ItemTag.get(ResourceLocation.of(tag)));   // Item.java:2829
// ItemTag.java:473 -> Registries.ITEM_TAG.get(id) -> Registry.java:42, a plain map get
```

An unregistered name returns **null**, and `HashSet.add(null)` takes it without complaint. There
is no warning anywhere in the engine for an unknown tag. The item then holds a null tag:
`hasTag()` is false forever, and `ItemFilterScript.java:201` NPEs on
`Registries.ITEM_TAG.getLocation(t).getPath()` the moment a tag-based item filter iterates the
set. Silent, and a latent crash rather than merely inert.

Recipes resolve the same way (`InputScript.java:736`), so an unregistered tag cannot be used as a
recipe input either.

## `registries.lua` is the hook — it runs before scripts parse

`ModRegistries.init()` executes each enabled mod's `media/registries.lua`, and it runs **ahead of**
script parsing. Verified in the shipped jar, not just the decompile — `GameWindow.initShared()`:

```
127: invokestatic  zombie/scripting/objects/ModRegistries.init:()V
145: invokevirtual zombie/scripting/ScriptManager.Load:()V
```

So `ItemTag.register("radarchery:arrow")` there exists by the time a `Tags =` field names it. This
is the same slot, and the same lifecycle, as the `AmmoType.register` calls already in that file.

- **Namespaced or nothing.** `ItemTag.register` passes `allowDefaultNamespace = false` and
  `RegistryReset.createLocation` throws `IllegalArgumentException` on the `base` namespace. The id
  must be namespaced **in the `Tags` field too** — `ResourceLocation.of` defaults a bare name to
  `base`, so `Tags = arrow` silently becomes `base:arrow`, which is nothing.
- **Everything is lowercased** (`ResourceLocation.java:19-26`). `Tags = Firearm` is `base:firearm`.
- **Re-registered every boot by design.** `Registry.reset()` drops every non-`base` entry
  (`Registry.java:58-68`, fired from `Core.java:3902` / `IngameState.java:958`); `registries.lua`
  re-adds them next boot. Nothing to do, but do not expect a mod tag to persist across that.
- **Never guard the call** with `if ItemTag then`. That turns a missing engine method into a silent
  no-op reporting success — same rule as `addVariableToSyncList` in `animation-variable-sync.md`.
- **No translation needed.** `ItemTag.getTranslationName()` has no consumer in engine Java or Lua,
  and vanilla ships no tag translation keys.

## The rule

`radarchery:arrow` sits on **exactly the eight items in `RadArchery.BowArrows`**, and no vanilla tag
sits on any arrow. Nothing in the mod consumes the tag today — internal code addresses arrows by
item ID (`RadArchery.BowArrows`, and `item 1 [Base.RadFletchedArrow]` in the upgrade recipes). It
exists as the interop seam: a third-party quiver or storage mod can write `tags[radarchery:arrow]`
and pick up all eight, plus any arrow added later, without hardcoding our IDs.

**The off-hand display arrows must never carry it.** `RadNockedArrowCarved` / `RadNockedArrowFletched` are
engine-managed props created straight into the secondary hand slot; a tag would offer them to
recipes as real arrows. See `nocked-arrow-display.md`.

**Bolts carry no tag at all** (2026-10-20), nor do their Broken twins: a bolt is not quiver
admissible and must never match an arrow recipe input (`crossbow.md`).

Before adding any tag to any item, check what consumes it — in vanilla scripts *and* in the engine.
A tag is a promise to every recipe in every mod the player has installed, not a label.

## Audit

`python tools/item-tag-audit.py` owns this: every tag the mod carries resolves (base names read out
of the shipped jar's `ItemTag` registry by parsing `<clinit>`; namespaced ones against
`registries.lua`), no tag we carry is a consumed input to any vanilla recipe, registrations are
namespaced and unguarded and live in `registries.lua`, no registration is dead, and the arrow tag
covers the `BowArrows` roster exactly. Nine negative tests were run against it and every check was
confirmed to fire.

The vanilla half degrades to a loud NOTE when the game install is absent, as `translation-audit.py`
does; the mod-only checks always run.
