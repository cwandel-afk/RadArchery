# RadArchery 1.4

A crafting and animation release. Three bugs that quietly cost you materials, six new clips,
and a lot more things you can build an arrow out of.

## Fixed

- **Arrows could be dismantled into gunpowder.** Every arrow in the mod carried the same
  `base:ammo` tag as a loose bullet, and vanilla has a recipe that turns anything wearing that
  tag into gunpowder with a pair of pliers. So a carbon hunting arrow was a gunpowder recipe.
  Arrows now carry a tag of their own and nothing in the game asks for them.
- **Crafting ate the whole roll.** Lashing an arrowhead on with twine spent one use and then
  *deleted the other four*. Same for dental floss, and same for the twine on all three carved
  bows. The craft worked and the arrow was correct, so the only sign was your twine going
  missing. A roll of twine now hafts five arrowheads, as it always said it did.
- **Item names were never translated.** Not once, in any release. Bows and arrows showed their
  English names in Italian, Portuguese and Chinese because the item-name file was keyed in a
  shape the game does not read — and English looked perfect throughout, since the fallback is
  the English name. Every other string was fine; it was only the item names.

## Added

**Diagonal strafing.** Strafing has nine directions and the bow only had five clips, so every
diagonal borrowed the sideways one — step back and to the left with a bow up and you sidestepped
left. Four new clips, forward and backward diagonals on both sides.

**Raising and lowering the bow.** Bringing the bow up and letting it back down were still the
vanilla rifle transitions. Two new clips. That is 30 authored bow clips now, up from 24.

**More things to make arrows out of.** The recipes did not change, only what they accept:

| Step | Now takes |
|---|---|
| Fletching | chicken or turkey feather, credit card, **or any ID card** — nine materials |
| Metal head | scrap metal **or any empty can** — tin, water ration, beer, pop |
| Lashing a head on | twine, dental floss, **sinew thread or thread** |

The cordages are priced by what they actually hold, so none of them is the obvious answer:

| Cordage | Arrowheads bound |
|---|---|
| Twine | 5 per roll |
| Dental floss | 5 per roll |
| Sinew thread | 10 |
| Thread | 10 per spool |

## For mod authors

Arrows now carry the item tag `radarchery:arrow`. It is there for you rather than for us —
nothing in this mod reads it — so a quiver or storage mod can match on the tag instead of
hardcoding six item IDs, and keeps working when a seventh arrow arrives.

---

## What's next

- More transitions, and smoothing the ones that are there
- Skill books, archery traits, possibly an archery occupation
- Draw and reload time
- More arrow types and better recipes
- **A crossbow**, with its own animations. Still the most-requested thing.

Suggestions welcome and bugs get fixed as fast as I can manage. The disappearing twine was a
player report, and noticing your cordage was going faster than it should is about as small as a
bug report gets — so please send them. Small ones are often the useful ones.

**Discord:** https://discord.gg/EgNPzTQzH7

---

## Short version (Workshop change-note box)

> 1.4 - Fixed arrows being dismantlable into gunpowder with a pair of pliers, thanks to a tag
> copied off vanilla's loose bullets. Fixed arrow and bow crafting destroying the whole roll of
> twine or dental floss to spend one use of it. Fixed item names never being translated - bows
> and arrows showed English names in Italian, Portuguese and Chinese, in every release so far.
> Added four diagonal strafe animations, so strafing on a diagonal no longer plays as a plain
> sidestep, and two clips for raising and lowering the bow, which were still the vanilla rifle
> ones - 30 authored bow clips now. Arrows can be fletched with any ID card, tipped with any
> empty can, and lashed together with sinew thread or thread as well as twine and floss, each
> priced by how much it actually holds. Arrows also carry a `radarchery:arrow` tag now, for
> quiver and storage mods to match on.
