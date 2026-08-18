# RadArchery 1.2

A bug-fix release. Most of what people reported after 1.1 turned out to only happen in
multiplayer or only with certain other mods installed, which is why it all looked so random.
Thank you to everyone who sent a mod list — that's what cracked it.

## Fixed

- **The bow that would only use Carved Arrows.** This is the bug from 1.1 I asked for help with. It's gone.
- **Arrows firing backward, and shots that hit nothing.** Every bow was aiming down the wrong axis. Shots go where you're pointing now.
- **No Archery XP in multiplayer.** It was awarding nothing at all on a server. Fixed.
- **The nock and un-nock animation playing twice**, every single reload, on servers.
- **Un-nocking handing back the wrong arrow.** You get back what was actually on the string.
- **Leg injuries being ignored.** With Female Idle Stance Fix installed, you'd keep striding
  along on a busted leg instead of limping.
- **Bow fire sounds bleeding between split-screen players.**

## Compatibility

- **Fancy Handwork** and **Brutal Hands** — no longer re-pose the bow and the nocked arrow.
- **Female Idle Stance Fix** — female characters hold and move with the bow properly standing, moving, crouched and strafing.
- **Lethal Stealth** — RadArchery now stays out of the way of its prone poses. And it wont interfere with RadArchery animations.

## Added

- **Pick your arrow.** The bow no longer decides for you. There are three ways to load a
  specific arrow:
  - **Hold `R`** for the reload radial and you get one slice per arrow type you're carrying, each
    named and showing how many you have — *Nock Carbon Hunting Arrow, 14*. Pick the one you want.
    There's a slice for taking the current arrow back off the string too.
  - **Tap `R`** to nock the arrow you last chose. If you're out of it, it falls back to the best
    arrow you're carrying.
  - **Right-click any arrow** in your inventory, with the bow in your hands, and choose
    *Nock in (bow)*.

  The bow **remembers** what you picked, so tap-`R` keeps reaching for it — save your carbon
  hunting arrows for when they matter and plink with carved ones the rest of the time, without
  re-picking every shot. Arrows in your **bags** count: they're offered in the radial and pulled
  out for you when you nock. Slices stay in the same order as you burn through arrows, so the one
  you want doesn't move under your cursor. Gamepad reload works the same as tap-`R`.
- **Nock and un-nock are named** in the reload menus instead of showing up as a generic reload.
- **Simplified Chinese**, contributed by the community. Thank you. That's four languages now:
  English, Italian, Brazilian Portuguese and Simplified Chinese.

One older fix that never got announced: if your character's legs went far too fast while
sprinting with a bow, that was sorted back in 1.1.

---

## What's next

Now that the bugs are hopefully cleared out, the next release is the quality-of-life pass:

- Smoother animations, and proper transitions between them
- Skill books and archery traits, and possibly an archery occupation
- More realistic muscle fatigue, draw time and reload time
- More arrow types and better recipes
- **A crossbow.** Easily the most-requested thing, and it's coming — with its own animations.
- Possibly more bows or specific branded bows

As always: suggestions are welcome, bugs get fixed as fast as I can manage.

**Discord:** https://discord.gg/EgNPzTQzH7

---

## Short version (Workshop change-note box)

> 1.2 — Fixed the bow that would only use Carved Arrows. Fixed arrows firing backward and shots
> that hit nothing. Fixed Archery XP not being awarded in multiplayer, and the reload animation
> playing twice. Fixed leg injuries being ignored, and the bow being re-posed by Fancy Handwork,
> Brutal Hands and Female Idle Stance Fix. You can now pick your arrow by name from the reload
> radial, tap-R or right-click. Added Simplified Chinese.
