# RadArchery 1.5

The quiver release. Somewhere to put your arrows, and a bow that no longer forgets what it was
holding.

## Added

**The Leather Quiver.** Sew one at Tailoring 2 from tanned leather, heavy thread and leather
strips, or find one where the compound bows already turn up — hunting cabins and ranger
stations first, then gun stores, pawn shops, sporting-goods and camping stock.

It rides on the hip, takes arrows and nothing else, and holds about 20 of them — 40 if you are
Organized — at 30% of their weight. Un-nock a bow and the arrow goes back into the quiver
rather than into your pack, so the arrows you pull out of a corpse have somewhere to live that
is not your main inventory.

**And you can see it.** The quiver sits on your character with a bundle of arrows that matches
what is actually inside it — seven meshes covering 1, 2, 3, 4, 5–6, 7–9 and 10 or more. Shoot
your way down a quiverful and it empties out as you go.

**A new Carbon Hunting Arrow**, remodelled and retextured. The bow models were re-scaled at the
same time and their in-hand fit re-tuned to match.

## Fixed

- **A bow saved with an arrow on the string came back playing rifle animations.** Log out
  holding a nocked bow and the arrow count survived in the save, but the drawn pose did not —
  so the first bow you equipped after a restart animated as a vanilla rifle, and every bow
  after it was fine. That "broken once per session" shape is exactly how it was reported. A bow
  now arrives in your hand empty, with the arrow returned to your quiver or your pack.

- **Un-nocking could quietly stop using the quiver.** The quiver used to refuse arrows past a
  fixed count of 15, but the limit only ever bound un-nocking — dragging arrows in by hand
  ignored it entirely on a multiplayer server. Fill one past 15 that way and every arrow you
  took back out of a bow went to your main inventory instead. The count limit is gone; weight
  is the only limit now, and it applies to both routes the same.

---

## What's next

- More transitions, and smoothing the ones that are there
- Skill books, archery traits, possibly an archery occupation
- Draw and reload time
- More arrow types and better recipes
- **A crossbow**, with its own animations. Still the most-requested thing.

The quiver, the display bundle and both fixes above were tested on a real multiplayer server
before release, as bow and animation changes always are.

Suggestions welcome and bugs get fixed as fast as I can manage — the nocked-bow animation bug
above was a player report, and "it only happens on the first bow after I load in" was the
detail that cracked it. Please send them.

**Discord:** https://discord.gg/EgNPzTQzH7

---

## Short version (Workshop change-note box)

> 1.5 - Adds the Leather Quiver. Sew one at Tailoring 2 or find one wherever compound bows
> turn up. It wears on the hip, accepts arrows and nothing else, holds about 20 at 30% of
> their weight, and shows on your character with a bundle of arrows that matches what is
> actually in it - seven meshes from a single arrow up to ten or more. Un-nocking a bow puts
> the arrow back in the quiver instead of your pack. New Carbon Hunting Arrow model and
> texture, with the bow models re-scaled and their in-hand fit re-tuned to match. Fixed a bow
> saved with an arrow nocked coming back as a vanilla rifle animation on the first bow equipped
> after loading in. Fixed the quiver's old 15-arrow limit, which bound un-nocking but not
> dragging, so a quiver filled past it quietly stopped receiving un-nocked arrows.
