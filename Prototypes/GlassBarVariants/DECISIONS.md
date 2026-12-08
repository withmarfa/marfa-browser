# Bottom bar decisions, 8 December 2026

August reviewed this prototype (round 3, "All bars, final pass") and locked these. They apply to every bar built on `BottomBar` in `BrowserDesign`. The prototype shows each one; `Final.swift` has the values.

## Locked

1. **The material stays.** The Glass setting already uses the system's regular Liquid Glass; Classic stays solid. No change to `floatingSurface`.
2. **One size of control across all bars.** The bar is 40 high (44 today). Every icon control shows a 28 round circle on hover, when on and when pressed, never the bar's full height. Today the bars have no hover effect; add one.
3. **Formatting bar:** today's controls in today's order, groups 8 apart, icons slightly larger than today (the prototype uses 14 for Bold and Italic, 16 for the rest; tune by eye).
4. **Folded formatting bar:** the Aa icon, which opens the bar. Keep the open arrow beside it, so both folded bars match (August's lean; he said it is fine either way).
5. **Audio player:** the recording's waveform replaces the slider between the two times, with the played part in grey, not the accent. An item with no waveform keeps today's slider.
6. **Folded audio player:** play or pause inside a ring that fills as it plays, no time, and the open arrow.
7. **Selection bar:** Move to Library is grey, 28 high, with corners of 8, not a pill. Close sits closer to its divider (6 before the rule, none after).

## Not decided

- The progress and context bars (round 2, "Progress and context"): a long delete, the first catch-up, adding files, a bulk move, a PDF's position. Shown, not chosen.
- Choosing Classic, Glass or Clear glass for single parts in Settings: an idea for later.

## Built with the prototype only

`floatingSurfaceOverride` in `WindowTint.swift` and the public `barIsFolded` in `BottomBar.swift` exist on this branch only so the prototype can draw variants. They are not part of the decision.
