# RadArchery 1.4.1

A hotfix. One bug, reported by a player, that had been quietly downgrading arrows since 1.2.

## Fixed

- **Un-nocking with `X` gave you back a carved arrow, whatever you had nocked.** Take the arrow
  back out of your bow with the `X` key — the vanilla "Rack Firearm" binding — and a carbon
  hunting arrow came back as a plain carved one. Same for right-click → *Unload Round From*. The
  arrow was never destroyed, but the good one was gone and a worse one took its place, so the
  only way to notice was to count your arrows and know what you had put in.

  The mod already handled this correctly on the reload radial's un-nock slice; `X` is a
  completely separate path in the game and it was still asking the *bow* what kind of arrow it
  held. Every bow answers "carved" to that question, because which arrow is actually nocked has
  been tracked separately since 1.2 — which is exactly when this started. Both routes now ask
  the same question and get the same answer.

  While it was being fixed: un-nocking with `X` also played the **pistol** unload animation
  rather than the bow's own. It now plays the bow one, the same as the radial does.

Nothing else changed. No content, no balance, no animations beyond that one correction, and
nothing that touches an existing save.

---

Multiplayer tested on a real server before release, as bow and animation changes always are.

Suggestions welcome and bugs get fixed as fast as I can manage. This one was a player report,
and it is a good example of the kind worth sending: nothing crashed, nothing vanished, and the
game never said a word — an arrow just quietly came back as the wrong arrow.

**Discord:** https://discord.gg/EgNPzTQzH7

---

## Short version (Workshop change-note box)

> 1.4.1 - Hotfix. Fixed un-nocking an arrow with the X key (and right-click, Unload Round From)
> always handing back a plain carved arrow no matter what was actually nocked, so taking a
> carbon hunting arrow back out of your bow quietly downgraded it. The reload radial's un-nock
> was already correct; X was a separate path that had been asking the bow instead, and every bow
> answers "carved". Present since 1.2. X also un-nocked using the pistol animation instead of
> the bow's own, which is fixed with it. No other changes.
