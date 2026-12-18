## What this changes

<!-- One or two sentences. Link the issue if there is one. -->

## Why

<!-- The bug it fixes or the feature it adds, and how you found it. -->

## Tested

- [ ] Single player, on a **new** save (scripts only parse at startup, so restart the game after script changes)
- [ ] Multiplayer / dedicated server (only if the change touches nocking, firing, recovery, animations or attachments)
- [ ] No new errors in `%USERPROFILE%\Zomboid\console.txt`
- [ ] Ran the offline audits in `tools/` that cover what I touched (see `CLAUDE.md` -> Essential commands)

## Save compatibility

- [ ] No `Base.*` item id was renamed or removed (an id rename breaks existing saves - there is no alias)
- [ ] No frozen order list changed (bow colors, crossbow held looks, slingshot looks)

## Notes for the reviewer

<!-- Anything odd, anything you are unsure about, screenshots or clips. -->
