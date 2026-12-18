# RadArchery Restrung

A standalone Project Zomboid (Build 42) archery mod: bows, arrows, a crossbow, a slingshot, arrow
crafting and two new skills, Archery and Fletching. No dependency on any other mod.

**This mod is for new games.** It picks up where RadArchery
(https://steamcommunity.com/sharedfiles/filedetails/?id=3775407541) left off at 1.9.1. If you have
a save on RadArchery, stay there - it is frozen at 1.9.1 and keeps working. Never enable the two
together: they define the same items.

**Steam Workshop:** https://steamcommunity.com/sharedfiles/filedetails/?id=3828438336
**Discord:** https://discord.gg/5eKgSQFfZa

Version 2.0.2. The Workshop listing is `workshop.txt` in this repo; `tools/sync-workshop.ps1`
stages it. Keep it in step with this page when items change.

## Contents

- **Bows (8):**
  - Crude Carved Bow, Carved Bow and Fine Carved Bow, carved with the Carving skill (no level,
    then 3, then 5)
  - Recurve Bow and Horn Bow, built from parts at Fletching 4 and 7
  - Compound Bow and Heavy Compound Bow, found, each in one of 8 colors
  - Manufactured Recurve Bow, found, in one of 4 colors
- **Arrows (11):** Carved, Fletched, Stone-Tipped, Bone-Tipped, Metal-Tipped, Bodkin, Broadhead,
  Pinpoint Carbon, Bullet Point Carbon, Broadhead Carbon and Firecracker. Crafted from shafts,
  fletching and heads; the carbon shafts and heads are found, loose or in sealed packs.
- **Crossbow:** found. R once draws the string, R again loads one of 11 bolts, and it aims and fires like
  a rifle. Bolts are crafted from the arrows' materials.
- **Slingshot:** found. Fires marbles, steel ball bearings, rocks chiselled from a stone, and
  shotgun primers that go off with a bang where they land.
- **Leather Quiver:** sewn at Tailoring 2, or found in brown, gray or green. Holds about 20 arrows
  and shows the bundle on your character.
- **Archery Target:** built at Carpentry 2. Trains Archery and holds the arrows you land in it;
  it can be picked up and moved.
- **Books:** five Archery and five Fletching skill books, three recipe magazines, and the
  *Unidentified Flying Bolts* field guide, which makes drawing the crossbow string faster.
- **Traits:** Amateur Archer and Bowyer.
- **Archery Handbook:** an in-game reference for every system and item, opened with its keybind
  or by right-clicking any RadArchery item.

## How it plays

- **Archery** replaces Aiming for bows and the slingshot: it raises hit chance, crit chance and
  range, and speeds up nocking (about 1.55 s on a heavy compound at Archery 0, 0.62 s on a crude
  bow at Archery 10).
- **Pick your arrow** from the reload radial, tap-R or the right-click menu; the bow remembers it.
- **Arrows come back.** A hit arrow lodges where the zombie was struck, and you loot it from the
  corpse. A lost recovery roll leaves a Broken arrow, which you repair from its right-click menu.
  A missed arrow lands on the ground.
- **Drawing tires your arms**, by the bow's draw weight, eased by Archery.
- **Bows can be repaired** and slung across your back like a rifle.
- **Sandbox options:** arrow recovery, arrow breakage, muscle strain and loot sliders, plus
  *Crossbow Uses Archery* and *Slingshot Uses Aiming* (both off by default).

## Compatibility

- **Multiplayer** is supported.
- **Languages:** English, French, Spanish, Italian, Brazilian Portuguese and Simplified Chinese.
  The Handbook is in English, French, Spanish and Chinese; Italian and Brazilian Portuguese show
  it in English.
- **Lethal Stealth** gives the bow its own prone and crawling poses. **Fancy Handwork** and
  **Brutal Hands** keep posing your hands.
- Tested with **Hot Brass**, **Gunworks**, **Tactical Hold** and **3D Gun Racks**.

## Project status

**RadArchery Restrung is no longer actively developed.** The source is public and MIT-licensed
(`LICENSE`), so you can fork it, change it, or publish your own version. Pull requests are welcome,
and good ones may be merged into the Workshop mod when time allows. See `CONTRIBUTING.md`.

The MIT license covers everything in this repository - code, scripts, animations, models,
textures, icons, sounds and text - except `library/Umbrella-42.17.0/` (third-party Umbrella type
stubs, under their authors' own terms) and Project Zomboid itself.

## For modders

- Item ids live in `module Base` and all start with `Rad` (`Base.RadCarvedArrow`).
- Arrows carry the tag `radarchery:arrow`, so a quiver or storage mod can match on it instead of a
  list of ids.
- If you take anything from this mod - code, animations, models, textures, sounds or recipes -
  keep the copyright notice from `LICENSE`, credit RadArchery Restrung, and link back to the
  Workshop page. If you publish your own version, give it a different mod id and never enable it
  alongside this one, because both define the same items.
