# Brainstorm: Easter Rabbit in the Dropdown

**Date:** 2026-12-20
**Status:** idea

Split off from brainstorm 49 (seasonal snow) so it can be explored on its own later.

## Problem Framing

For one week starting Easter Sunday (Mar 28 to Apr 4 in 2027), a small rabbit hops through the dropdown searching for about 4 eggs hidden at random spots. It follows the same rules as the Christmas effects from #49: the same "Seasonal animations" off switch, the hidden test mode, Reduce Motion respected, no CPU use while the dropdown is closed, numbers and clicks never blocked.

Known cost from the first discussion: the rabbit is the most expensive of the seasonal ideas, mostly because of the artwork and a convincing hop, not the code. It should reuse the `Seasonal` module and the `.snowCatcher()`-style shape markers from #49 (eggs could hide behind or on marked shapes).

## Approaches Considered

Not explored yet.

## Decision

Not decided. Revisit after #49 has shipped and once it is clear whether brainstorm 36 (dropdown in a real `NSMenu`) changes how seasonal effects are drawn.

## Key Requirements

- Easter window computed from the Western Easter date, local calendar, one week from Easter Sunday.
- Rabbit artwork in the same silhouette style as the Santa asset, so it can be tinted for light and dark panels.

## Open Questions
- What the rabbit does when it finds an egg, and what happens once all eggs are found
- Whether the user can click eggs, or it is purely watched
- Whether artwork needs several frames for the hop, and how to get consistent frames from an image model
- Whether brainstorm 36 lands first, which would change the drawing approach
