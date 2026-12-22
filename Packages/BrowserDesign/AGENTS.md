# BrowserDesign

The design system: tokens, words, icons, the parts that screens share, and the environment values Settings sets. The
root `AGENTS.md` still governs. It depends on no other package.

## What a screen takes from here

- **Write no color and no number on a screen that a token covers** (`Tokens/`). The accent is the system's tint, and
  `appAccent(_:)` sets the app's own.
- **Type no words into a view.** `Words` here holds the words of shared parts and of more than one screen; another
  package keeps its own. Add a word to `Localizable.xcstrings` and `Words` together.
- **Draw words the Marfa sends,** such as a setting's description, with `Text(marfaWords:)`, which sets backticked spans
  in the code font.
- **Use the system's control wherever the system has one.** `StatusPopover` and `FilterEditor` are only the content of
  the system `popover`, and `fixedPanel` uses the system `inspector`.
- **Your Marfa's `SectionList` is the one exception:** the system's list with a grey fill for the current page
  (`.currentPlace`), to match the bar, and a focus ring that shows it has the keyboard. The Settings window keeps the
  system's selection.
- **A part with no system equivalent is built once in `Parts/`,** with previews in light and dark, and never styled on a
  screen. The `GalleryRenderTests` gallery draws every one.
- **`FindBar` is ours on purpose:** `PDFView` has no find bar on the Mac, `WKWebView` is not a documented
  `NSTextFinderClient`, and InkKit's find must search only the note's text and open folded parts.
- **A gallery card's face keeps one size at every text size,** as a picture does, while its caption grows.
- **Icon sets are generated, never edited by hand.** `Scripts/lucide-icons.py` and `Scripts/simple-icons.py` write them
  from the releases Marfa pins. Keep the two license files beside them. A bare icon name is Lucide.

## Spacing, the edge and button roles

- **The scale is 2, 4, 6, 8, 12, 16, 24, 32 and 48.** A gap with a job uses its role in `Spacing` (`headingGap`,
  `gutter`, `groupBreak`, `section`, `textEdge`), not the step. An inset that only one part draws is a private constant
  of that part, not a token.
- **The edge rule.** Words sit 12 in from their group's edge, on both sides. A fill or a capsule round words reaches the
  edge. A card's face starts on the text edge.
- **Headings.** `PageTitle` is 48 under the page's top, or 8 under `PageCrumb`, which is 48 under the top. Every
  `GroupHeading` after a list's first keeps `groupBreak` above and `headingGap` below.
- **A page's head: only the title sets its color.** A bordered button builds its fill from the foreground style around
  it, so a color set over the controls draws them as if hovered. `PageTitle`'s controls reach the page's edge;
  `MarfaHead`'s end 12 in, in line with the row buttons under them.
- **Button roles, one style each:**
  - The main action of a view is `CommandButton(.main)`.
  - A page's command, such as New Type or Empty Bin…, is `.standard` at the large size, with `symbol: .plus` when it
    makes something.
  - Navigation in a page, such as Show All, is `.plain` words.
  - A toggle or a menu is an `IconButton` or `IconMenu`.
  - A destructive role is always the standard capsule with red words.
- **Words end in an ellipsis when the command asks something before it acts.**

## The window's bar

- **The bar is one of two** (Settings > Appearance > Toolbar). The Standard bar is the design's own, and the window
  keeps no toolbar; the Native bar is the system's toolbar.
- **Every slot on either bar is always there,** and a control with nothing to do is dimmed (`barFade()`; an `IconButton`
  fades itself), so nothing on the bar moves on its own.
- **The main window never joins a window tab group,** because AppKit's tab bar would cover the Standard bar.
- **The app's menus take their items through `menuItemIcons()`.** On macOS 27 a menu shows no symbol for a `Label`
  otherwise.

## Interface text size

Everything that holds text follows `interfaceTextSize` (11 to 24 points, 13 by default), except an item's own text and
title.

- **Use `scaledFrame` in place of `frame` for a height or width that holds text.** A frame that must stay fixed carries
  a comment that says why.
- **The system ignores the environment's font on a bordered button, a pop-up or a menu button.** Put `controlFont()` on
  its label, and `interfaceControlSize()` around pop-ups, switches and fields. Both set nothing at 13, so the system's
  own controls stay as they are.
- **Use `NameAndControls` where a name and controls share a row,** so the controls go under the name instead of cutting
  it.

## Render tests

Render tests draw screens without a window, in light and dark. Set the variable to an output folder and run
`swift test --disable-keychain --package-path Packages/<package> --filter <suite>`.

| Variable | Package | Suites |
| --- | --- | --- |
| `BROWSER_DESIGN_RENDER_DIR` | `BrowserDesign` | `GalleryRenderTests`, `FloatingNoticeTests` |
| `ITEM_EDITOR_RENDER_DIR` | `ItemEditor` | `FormattingBarRenderTests`, `EditorHeadingRenderTests`, `NoticeRenderTests` |
| `APP_SETTINGS_RENDER_DIR` | `AppSettings` | `SettingsRenderTests` |
| `BROWSER_SHELL_RENDER_DIR` | `BrowserShell` | `ShellRenderTests`, `SheetRenderTests`, `StatusRenderTests`, `NewItemRenderTests` |
| `BROWSER_SHELL_ITEM_RENDER_DIR` | `BrowserShell` | `ItemRenderTests`, `ItemWindowRenderTests`, `ItemPageFitTests` |
| `SETUP_RENDER_DIR` | `Setup` | `SetupRenderTests` |
| `THIS_MAC_RENDER_DIR` | `Setup` | `ThisMacRenderTests`, `BridgeRenderTests` |
| `OWNER_PAGES_RENDER_DIR` | `OwnerPages` | `OwnerPagesRenderTests`, `PluginPagesRenderTests`, `SidebarRenderTests` |
| `BROWSER_LIVE_RENDER_DIR` | `LiveScreens` | `LiveScreensTests`, which needs a test Marfa (`Scripts/AGENTS.md`) |

- **Draw a new picture at 11, 13 and 24 points** with `OffscreenRender.writeAtEachTextSize`, so a frame that holds text
  and does not follow the size shows.
- **Draw, and read drawn pixels, only through `TestSupport`'s `OffscreenRender` and `OffscreenHost`.** AppKit's
  `cacheDisplay` draws the shadow of a flipped view above its part.
- **The Native bar and the window's own buttons are not drawn,** because they are the system's. `WindowButtonsTests` and
  `NativeToolbarOrderTests` check their places.
