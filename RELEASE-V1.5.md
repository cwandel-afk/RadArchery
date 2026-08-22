# RadArchery 1.5

The quiver release. Somewhere to put your arrows, and a bow that no longer forgets what it was
holding.

## Added

**The Leather Quiver.** Sew one at Tailoring 2, or loot one wherever compound bows turn up.

It wears on the hip, takes arrows and nothing else, and holds about 20 — 40 if you are
Organized — at 30% of their weight. Un-nock a bow and the arrow goes back into the quiver
rather than your pack.

It also shows. The bundle on your hip is the number of arrows actually in it:

| Arrows carried | Arrows on the model |
|---|---|
| 1 | 1 |
| 2 | 2 |
| 3 | 3 |
| 4 | 4 |
| 5–6 | 5 |
| 7–9 | 7 |
| 10 or more | 10 |

An empty quiver wears no arrows at all, and shooting your way down a quiverful steps it
back down the table as you go.

**A new Carbon Hunting Arrow**, remodelled and retextured. Bow models were re-scaled to match
and their in-hand fit re-tuned.

## Fixed

- **A bow saved mid-nock came back playing rifle animations.** The arrow survived the save but
  the drawn pose did not, so the first bow you equipped after loading in animated as a vanilla
  rifle. Bows now arrive in your hand empty, with the arrow returned.

- **The bow would seize up and refuse to reload.** After a stretch of shooting, `R` did
  nothing until you spammed it. It looked like a jam, but bows never jam — a bow put away
  with an arrow still on the string kept that arrow, so it read as already loaded and would
  not nock another. Un-equipping now hands the arrow back and empties the bow.

**Arrows weigh double.** That is what sets the quiver at 20.

---

## What's next

- More transitions, and smoothing the ones that are there
- Skill books, archery traits, possibly an archery occupation
- Draw and reload time
- More arrow types and better recipes
- **A crossbow**, with its own animations. Still the most-requested thing.

The quiver, the display bundle and both fixes were tested on a real multiplayer server before
release. Suggestions and bug reports are genuinely welcome — the nocked-bow bug above was a
player report.

**Discord:** https://discord.gg/EgNPzTQzH7

---

## Short version (Workshop change-note box)

> 1.5 - Adds the Leather Quiver. Sew one at Tailoring 2 or loot one wherever compound bows turn
> up. It wears on the hip, takes arrows and nothing else, holds about 20 at 30% of their
> weight, and shows the bundle you are actually carrying - seven models from one arrow up to
> ten or more. Un-nocking a bow puts the arrow back in the quiver instead of your pack. Arrows
> weigh double, which is what sets the quiver at 20. New Carbon Hunting Arrow model and
> texture, with the bows re-scaled to match. Fixed a bow saved mid-nock coming back on vanilla
> rifle animations, and the bow seizing up and refusing to reload after a stretch of shooting
> - it looked like a jam, but a bow put away while nocked kept its arrow and read as already
> loaded.
