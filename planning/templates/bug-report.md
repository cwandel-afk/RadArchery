# Bug: <one line, what goes wrong>

<!--
  Input for `/fix-bug <path to this file>`.
  Copy this file, fill in what you know, delete what you do not. Blank sections are fine — they
  become the clarifying questions. Wrong sections are not: a guess written as a fact here is
  carried through four agents before anyone checks it.
-->

## Symptom

<What you SEE or what console.txt PRINTS. Not why you think it happens — that goes in Suspicions.>

## Steps to reproduce

1.
2.
3.

**Reliability:** every time / intermittent / once  <if intermittent, say what seems to change it>

## Deployment

<!-- This one decides how the whole investigation is routed. Answer it if you answer nothing else. -->

- **Where:** single player / MP client / MP dedicated server
- **Who saw it:** me / another player watching me / both
- **Only RadArchery enabled?** yes / no / not tried

## Console output

<!--
  %USERPROFILE%\Zomboid\console.txt — VERBATIM, not paraphrased. Include the lines above and below
  the error, and the whole Kahlua stack if there is one. "Some nil error about the bow" has sent
  this project down the wrong path before.
  Note that scripts, perks.txt, sandbox-options.txt and translations parse at STARTUP, so their
  errors are near the top of the file; lua/server print output only appears once you are in-game.
-->

```
```

## Mods

<!--
  Display names, and versions if you have them. If you have not tested with mods off, say so.
  An empty list is read as "unknown", never as "vanilla only".
-->

-

## Extra info

- **Did it ever work?** <and what changed — a mod update, a game patch, one of our commits>
- **Which bow / arrow / item:** <one, a tier, or all of them>
- **Save:** new world / existing / dedicated server
- **Game build:**

## Suspicions

<Anything you noticed but could not prove. Clearly separated from Symptom on purpose — a hunch
that reads as an observation gets treated as one.>
