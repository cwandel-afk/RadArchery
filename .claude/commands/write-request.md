---
description: Turn a rough idea into a filled-in feature request or bug report in the vault — one cheap grounding pass, then the doc /new-feature or /fix-bug consumes
argument-hint: [describe the feature or bug, in as little as one sentence]
---

Turn the idea in **$1** into a filled-in request doc in the Obsidian vault, grounded in what the game
and this mod actually contain.

**This command sits upstream of the pipeline, not inside it.** `/new-feature` and `/fix-bug` both
*consume* a request doc and neither writes one — that gap is what this closes. **It ends at the
written doc.** You do not scope beyond the one confirm round below, you do not design, you do not
plan. Stage 0 belongs to `/new-feature`.

If `$1` is empty, ask what the idea is.

## Pick the template and the destination

| The idea is | Template | Destination |
|---|---|---|
| something the player ends up able to do | `Planning/templates/feature-request.md` | `Planning/features/<Name>.md` |
| something that already works wrongly | `Planning/templates/bug-report.md` | `Planning/bugs/<Name>.md` |
| restructuring with no player-visible change | `Planning/templates/feature-request.md` | `Planning/refactor/<Name>.md` |

Title Case with spaces — `Arrow Tip Packs.md`, not a dated slug. Dated names belong to
`Planning/imp. plans/`, which is `sherlock-stacktrace`'s output, not yours.

**List the destination folder before you write.** `Planning/features/Recurve Bow.md` already existed
as an untouched copy of the template; a blind write would have duplicated or clobbered it.

- Exists, but is an unfilled template copy → **fill it in place**, same path.
- Exists with real content → read it, say what is already there, ask before overwriting.
- Absent → create it.

Read the template, and skim one filled sibling for voice (`Arrow Tip Packs.md` is a real one). Keep
the template's HTML comments — the filled examples do.

## Reaching the vault

`C:/Users/cwand/OneDrive/Documents/Obsidian Vaults/RadArchery`

Use the `obsidian` MCP server if it connected; **fall back to `Read`/`Write` against that absolute
path when it did not**, which happens often. Quote shell paths — `Planning/imp. plans` has a space
and a period. The vault is not in git; OneDrive is the only backup. Write a `.md` — **never an
artifact or an HTML page.**

## Ground it — one small pass, then confirm

**Keep this cheap.** The point is to catch the handful of facts that would send a design somewhere
impossible, not to survey the game.

**Budget: one roster extraction plus roughly three targeted greps.** If that does not settle a
question, stop and write it into `## Open` — do not widen the search.

Extract the item roster once, then grep the result instead of the scripts:

```sh
cd "/d/SteamLibrary/steamapps/common/ProjectZomboid/media/scripts/generated/items" \
  && grep -h -E "^\s*item\s+" *.txt | sed 's/item[[:space:]]*//' | tr -d '\r' | sort -u \
  > "$SCRATCH/vanilla_items.txt"      # ~5,092 names, one call
```

B42 moved these. `media/items/` holds only `items.xml`, and `media/scripts/` holds only
`entities/ generated/ ragdolls/ xui` — both decoys. Vanilla recipes are `generated/recipes/`; the
mod's own grammar is `42/media/scripts/crafting/`.

**Verify only the IDs the request actually names.** Grep the name list, not the definitions. Pull a
full item block only when one specific field decides something, and get citations with
`grep -n "item Epoxy$" *.txt` rather than dumping.

**Depth is Stage 1's job, not yours.** `/new-feature` runs `radarchery-mod-explorer` and
`decompiled-zomboid-explorer` as subagents with their own context. Anything needing a real sweep —
the engine, call sites, how a system actually behaves — belongs to them. Hand it over in `## Open`.

Two traps that justify the pass:

- **Verify IDs resolve; never trust a name.** `Base.Bullhorn` is a megaphone. `Base.HairDryer` is
  electronics scrap with no heat behaviour.
- **Prove absences.** "No horn item in the 5,092-name roster" reshapes a design; "I didn't see one"
  does not. Absences have been the most valuable output of this pass every time — no wood species,
  no fiberglass sheet, no bow form.

**Then show what you found and ask your confirm round** — the one or two questions that genuinely
fork the doc, together, before writing. Skip the pass entirely if the user says to, and note in the
doc that you did.

## The one discipline that matters

**A finding is not a decision.** You verified `Base.Epoxy` exists; the user did not thereby decide
the recipe uses it.

- **`## Already decided`** takes only what the user settled. Put verified facts under a labelled
  subheading inside it — *"Vanilla materials confirmed to exist (checked `<date>`)"* — with
  `file.txt:line` citations, and say outright that they constrain the design rather than being
  choices. Give proven absences their own subheading; they are usually the load-bearing half.
- **Add `## Open — to be closed at Stage 0`** listing every decision you did *not* make, with a
  recommendation where you have one.

Nothing in the doc should be a number, item ID or gate the user never said and you never verified.

## Fill the rest properly

- **`## Explicitly out`** is the most useful line in the template. Name the neighbouring thing most
  likely to get built by accident — colour variants, new anim clips, a wider roster.
- **Check project memory and `memory-project-history.md`** for constraints the design would trip
  over, and write them in. The two-handed grip penalty (every bow shot permanently halved; decided
  2026-09-18 to stay) and the closed arrow roster recur. A request that is really a **resurrection**
  must say so.
- **If a sibling request overlaps**, settle the relationship now and record it in **both** docs.
  Two requests that each claim the same tier will get contradictory answers from two cold sessions.
- **Never propose a new audit.** The set is closed, core functionality only (`CLAUDE.md`).
- **Cite rule pages by bare name** — `arrow-crafting.md`, never a path.
- Close with a one-line provenance note: what was verified, on what date, what the user chose, and
  that the open items were left deliberately.

## When the user revises the doc

They will change one field. **Trace what it drags with it and record the consequences as decided**
— this is the highest-value thing this command does.

Moving the horn bow from Carving to Fletching also moved its crafting tab *and* pulled it into the
magazine system, because every `category = Fletching` recipe in `RadArcheryBowRecipes.txt` carries
the `OnAddToMenu` / `OnTest` gate pair while the `Carving` bow recipes carry none. Neither was asked
for; both follow necessarily. Surface the new open questions a revision creates, too.

## Hand off

Give the path, what came from verified fact versus what was left open, and the next command:

- feature or refactor → `/new-feature "<path>"`
- bug → `/fix-bug "<path>"`

Both start a fresh pipeline that re-reads the doc, so it has to stand alone.

**Checkpoint:** one line — proceeding, or the concern. Required output, not a suggestion.
