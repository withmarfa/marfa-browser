# BrowserDesign

The design's parts, tokens and environment values. The root `AGENTS.md` holds the rules for all packages; this file holds
what the interface text size asks of a part.

## Interface text size

Settings > Appearance sets `interfaceTextSize` (11 to 24 points, 13 by default). Everything that holds text follows it,
except an item's own text and title.

- `scaledFrame` gives a height or width that holds text (`height:`, `minHeight:`, `maxHeight:`, `width:`, `minWidth:`),
  so it grows with the text. Use it in place of `frame` for such a token. A frame that must stay fixed at every size
  carries a comment that says why.
- The system sizes a bordered button, a pop-up or a menu button by its control size and ignores the environment's font.
  `controlFont()` on its label makes the control follow the text, and `interfaceControlSize()` on the view around it does
  the same for pop-ups, switches and fields. Both set nothing at 13, so the system's own controls stay as they are.
- `barCommandMenu()` draws a menu that has a primary action as the bar's capsule command, at any text size.
- Icons beside words and the Standard bar grow with the text too.

## Render tests

Every render test of `BrowserDesign`, `BrowserShell`, `AppSettings` and `Setup` draws each picture at 11, 13 and 24
points, so a frame that holds text and does not follow the size shows. A name ends in its size (`Bar-light-24pt.png`),
except at 13. `ItemRenderTests` and `ThisMacRenderTests` draw only 13. There is no `BROWSER_TEXT_SIZE` setting: a test
that draws a new picture loops over the sizes as the package's other render tests do.
