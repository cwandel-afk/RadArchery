# RadArchery

A standalone Project Zomboid (Build 42) archery mod. Adds bows with recoverable
arrows and a full set of custom animations. No dependency on any other mod.

**Steam Workshop:** https://steamcommunity.com/sharedfiles/filedetails/?id=3775407541
(private — work in progress)

## Contents
- **Bows:** Makeshift Bow (craftable, low tier), Diamond Edge 320 (loot, mid), Hoyt Carbon RX-7 (loot, high)
- **Arrows:** Wooden Arrow (craftable), Carbon Hunting Arrow (loot, damage bonus)
- **Quivers:** Makeshift Quiver (craftable), Hunting Quiver (loot) — worn on the fannypack back slot

Bows have their own animation set covering idle, walk, run, sprint, crouch and low-crouch
movement, directional strafing aimed and unaimed, the aim hold, the release and the nock.

## Notes
- The crossbow and its bolts were removed and will return as a separate update.
- Item IDs live in `module Base` (e.g. `Base.WoodenArrow`).
- Bows train **Archery**, a skill this mod adds, rather than Aiming. Archery has ten levels on
  the same XP curve as every other skill and improves bow hit chance, critical chance and
  range as it rises. Firearms are unaffected and still train Aiming as normal.
