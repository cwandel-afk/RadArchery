# RadArchery 1.3

Multiplayer and compatibility fixes, plus one new feature: bows now tire your arms.

## Fixed

- **Other players saw a rifle instead of your bow on a server.** Animations are worked out on
  each player's own machine, and the flag saying *this is a bow* was never sent over the
  network. It's synced now. It couldn't happen in single player or to the person holding the
  bow, which is why it went unspotted so long.
- **Bows threw a gunshot muzzle flash.** Firing at night lit the street up like a rifle shot,
  which rather defeats the point. Yours and other players'.
- **Arrow recovery was 0% in multiplayer** - every server, every setting, carbon hunting arrows
  included. The roll ran on the wrong machine and lodged the arrow into a copy of the zombie
  that gets thrown away.
- **Shoving with a bow in hand minted a free arrow**, repeatable at will.

## Added

**Muscle fatigue.** Drawing a bow tires your arms, keyed to draw weight and eased by Archery.
(The game already strained your arms for bow shots - off *Aiming*, the one skill this mod took
away from bows, and off a handling stat that improves with bow quality, which made the heavy
compound the least tiring bow in the mod.)

Shots before the Pain moodle, at Archery 0 / Strength 5:

| Bow | Shots |
|---|---|
| Crude Carved | ~17 |
| Carved | ~15 |
| Fine Carved | ~14 |
| Compound | ~13 |
| Heavy Compound | ~11 |

Archery 10 doubles those; Strength 10 doubles them again. New sandbox slider **Bow Muscle
Strain** (0-1000%, default 100); 0 turns it off, and it multiplies with the game's own Muscle
Strain Factor. No effect on accuracy or damage.

## Compatibility

Bow animation nodes now sit in a priority band above every other mod's, so pose selection never
reaches the tiebreak that was losing them - which is how crouch-aim went to Lethal Stealth and
fourteen movement poses to Female Idle Stance Fix. Bows keep their own animations now, whatever
else you run. Deliberately kept:

- **Lethal Stealth** still owns every prone posture - RadArchery ships no prone bow clip.
- **Fancy Handwork** and **Brutal Hands** still pose your hands over the bow; the hand masks are
  untouched.
- **Female Idle Stance Fix** - the fourteen compat nodes shipped for it are gone, and nothing is
  lost. The ordinary nodes win on their own now, female and male alike.

## Server admins - animation errors in your log

Fourteen files (`femaleIdle_*_bow.xml`) were **deleted** this release, and Steam doesn't remove
deleted files when it updates a mod. If your server already had RadArchery they're still sitting
there, still throwing parse errors at startup on Linux.

They're **harmless** - nothing references those nodes any more. To clear them, delete every
`femaleIdle_*_bow.xml` under `RadArchery/42/media/AnimSets/player/` in the server's copy, or
delete the cached mod folder and let Steam re-download it.

---

## What's next

- Smoother animations and proper transitions
- Skill books, archery traits, possibly an archery occupation
- Draw and reload time, to go with the new fatigue
- More arrow types and better recipes
- **A crossbow**, with its own animations. Still the most-requested thing.

Suggestions welcome and bugs get fixed as fast as I can manage - multiplayer reports especially,
since nearly everything here only went wrong on a server.

**Discord:** https://discord.gg/EgNPzTQzH7

---

## Short version (Workshop change-note box)

> 1.3 - Fixed other players seeing a rifle instead of your bow on multiplayer servers. Fixed
> bows throwing a gunshot muzzle flash at night. Fixed arrow recovery being 0% on every server,
> and shoving with a bow minting free arrows. Bow animations now outrank every other mod's, so
> Lethal Stealth and Female Idle Stance Fix can't take bow poses off you - while Lethal Stealth
> keeps its prone poses and Fancy Handwork and Brutal Hands keep posing your hands. Added bow
> muscle fatigue: drawing a bow tires your arms, scaled to draw weight and eased by Archery,
> with a sandbox slider. Linux server admins: fourteen animation files were deleted this release
> and Steam won't remove them for you - the startup errors they cause are harmless, delete
> `femaleIdle_*_bow.xml` from the server's copy to clear them.
