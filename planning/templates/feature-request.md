# Feature: <one line, what the player ends up able to do>

<!--
  Input for `/new-feature <path to this file>`.
  Copy this file, fill in what you know, delete what you do not. A sentence or two is a legitimate
  request — Stage 0 exists to close the gap. What matters is that the decisions you HAVE made are
  written down, so nothing invents competing ones.
-->

## What it does

<From the player's side. "Arrows can be dipped in a poison" — not "add a modData field to arrows".
An implementation-shaped description usually hides a design decision nobody has made yet.>

## Why

<The problem it solves, or the thing it makes more fun. This is what a smaller version of the
feature gets judged against when the cost comes in higher than expected.>

## Scope

- **Applies to:** <one bow / a tier / all 19 bows / arrows / the quiver>
- **In:**
- **Explicitly out:** <the neighbouring thing you do NOT want built — this is the most useful line
  in the file>

## Already decided

<!-- Numbers, item names, recipe inputs, sandbox defaults. Anything here is treated as fixed. -->

-

## Multiplayer

- **Must work on a dedicated server?** yes / no / do not care
- **Do other players have to SEE it?** yes / no
  <!-- If yes, say so here. Nothing in this mod is networked implicitly, and retrofitting it is
       far more expensive than designing for it. -->

## Assets

<!--
  The pipeline cannot make art. A yes here is a hard dependency that gets sequenced, not a task.
-->

- **New icon?** yes / no        <!-- exactly 32x32 PNG -->
- **New model or texture?** yes / no
- **New animation clip?** yes / no   <!-- root motion IS ground speed; the rig objects must survive export -->
- **New sound?** yes / no

## Tuning

- **Sandbox option, or fixed?**
- **Is the player meant to FEEL the numbers?** yes / no
  <!-- If no, they need an offline test rather than a playtest: this mod has balance values that are
       invisible for ~15 shots, where a wrong coefficient plays identically to a right one. -->

## Prior art

<Anything you remember discussing, a design doc under planning/, or a mod that does something
similar. If this is a REBUILD of something that was removed, say so — memory-project-history.md
records what was cut, and a resurrection is a different job from a new build.>
