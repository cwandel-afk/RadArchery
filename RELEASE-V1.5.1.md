# RadArchery 1.5.1

A compatibility hotfix. One bug, reported after 1.5 shipped, that only appears when you also run
**Gunworks Framework (SWMG)** or **Guns of Marz**.

## Fixed

- **With Gunworks Framework or Guns of Marz installed, the bow would not load.** Press R, the
  nock animation played in full — and then nothing. No arrow appeared in your off hand, the bow
  read as empty, and you could not shoot. Reloading looked broken; it was not.

  The arrow was actually being nocked correctly every single time. It was then being taken back
  out again, roughly a tenth of a second later, before you ever saw it.

  Those mods refresh a weapon's on-screen model at the end of a reload by briefly taking it out
  of your hands and putting it straight back. That is fine for a gun. RadArchery, though, has
  handed your arrow back whenever a bow leaves your hand since 1.5 — that is what fixed the
  "bow seizes up and refuses to reload" bug in that release — and it could not tell the
  difference between you unequipping the bow and another mod flicking it in and out to redraw
  it. So it dutifully un-nocked the arrow it had just nocked.

  RadArchery's reload now stays off that code path entirely, so nothing else can reach in and
  empty the bow as it finishes. Un-nocking is fixed the same way, in the same breath.

Nothing else changed. No content, no balance, no animations, no recipes, and nothing that
touches an existing save. If you do not run either of those mods, 1.5.1 behaves exactly like
1.5.

## Notes

Neither mod was doing anything wrong, and nothing here needs a change on their side — a
framework has no way to know a bow is on the other end of a firearm hook. If you hit something
similar with another weapon-framework mod, please report it; this class of bug is invisible
unless the two mods are installed together, which is exactly why it got past release.

Reproduced in single player and fixed against a live game, with the offline audit suite extended
so the fix cannot be removed by accident later.

**Discord:** https://discord.gg/EgNPzTQzH7

---

## Short version (Workshop change-note box)

> 1.5.1 - Compatibility hotfix. Fixed bows refusing to load when Gunworks Framework (SWMG) or
> Guns of Marz is installed: the nock animation played, no arrow reached your off hand, and the
> bow could not be fired. The arrow was being nocked correctly and then immediately removed —
> those mods briefly unequip and re-equip a weapon to refresh its model after a reload, and
> RadArchery read that as you putting the bow away, which hands your arrow back. The reload no
> longer sits on that path. No other changes, and nothing that affects an existing save.
