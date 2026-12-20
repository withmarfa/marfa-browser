# BrowserDesign

The design system: tokens, words, icons, the custom parts that screens share, and the environment values Settings sets.
The root `AGENTS.md` governs; read this file before you change a screen or add a part. It depends on no other package.

## What a screen takes from here

- **Tokens:** `DesignColor` (color sets with light and dark values, and `PageWordColor` for the words of a part drawn
  in a web page), `TextStyle` (ten styles), `Spacing`, `RowHeight`, `ControlWidth`, `PartSize`, `IconSize`,
  `PageWidth`, `Radius`, `ShadowToken`, `ControlFade` and `Motion` (the one duration, curve and distance for a part
  that comes and goes, and the shorter fade of a part used all day). Write no color and no number on a screen that a
  token covers. The accent is the system's tint, and `appAccent(_:)` sets the app's own.
- **Words:** `Words`, whose cases are the keys of `Localizable.xcstrings`, holds the words of the shared parts and of
  more than one screen. Another package keeps its own words in its own `Words` and `Localizable.xcstrings`. Type no
  words into a view. Add a word to a catalog and to its `Words` together. Each package's `WordsTests` fails when
  they differ. Words the Marfa sends, such as a setting's or a type's description, are drawn with
  `Text(marfaWords:)`, which shows a span in backticks in the code font, without the backticks.
- **Icons:** `Symbol` names the SF Symbols that controls use. `TypeIcon` draws an item type's icon, in the color of the
  type's `TypeFamily`. An icon ID is `lucide:<name>` or `simple-icons:<name>`, and a bare name is Lucide; `MarfaIcon`
  resolves an ID to its set (`IconSet` holds one pinned release, drawn stroked for Lucide and filled for Simple Icons).
  `MarfaIconView(_:fallback:)` draws any Marfa icon ID, such as a plugin's mark, with a `Symbol` for a missing or
  unknown one. `Scripts/lucide-icons.py` and `Scripts/simple-icons.py` write each set's drawings from the release that
  Marfa pins; `Lucide-LICENSE.txt` and `SimpleIcons-LICENSE.txt` beside them are the license notices. Simple Icons'
  marks are trademarks of their owners.
- **Parts with no system equivalent** are built once here, with previews in light and dark, and never styled on a
  screen: the page on its desk (`Desk`, `PageSheet`, `PageColumn`, `PageContainer`), the window's bar (`BarRow` and its
  controls), `BottomBar` (the formatting bar, the players and the selection bar are built on it), `SelectionBar`,
  `FindBar` (one find for a note and a PDF: `PDFView` has no find bar on the Mac, `WKWebView` is not a documented
  `NSTextFinderClient`, and InkKit's find searches only the note's text and opens folded parts), `ListRow`,
  `SectionList` (the system list of sections in groups, for Settings and Your Marfa), `Panel`, the notices (`Notice`,
  `FloatingNotice`, `Advice`), `SurfaceGroup`, `SurfaceSection`, `SurfaceRow` and
  `ChoiceRow` (the settings rows), `ItemBar` and `ItemHeading`, the palette parts, `QuickAdd`, `PlainTextArea` (text held
  byte for byte: a new item's, before the item exists, and a connector setting that spans lines), and the setup
  window's parts (`SetupWindow`, `LabelField`, `WaitLine`, `Steps`). `GalleryCard` is an item's card in the gallery,
  on Home and in Collections, with a `CardFace` the caller chooses; its mat, sheet and chip, a calendar page's red and
  a map's pin are its own color sets, and its face keeps one size at every text size, as a picture does, while its
  caption grows. The `GalleryRenderTests` gallery lists every part.
- **Use the system's control wherever the system has one.** `StatusPopover` and `FilterEditor` are only the content of
  the system `popover`, and `fixedPanel(isPresented:onCustomise:content:)` uses the system `inspector`. An item page
  shows the floating `Panel` below `PartSize.wideDesk` and the fixed one on a desk at least that wide.
  One exception: Your Marfa's `SectionList` takes the `.currentPlace` look, a grey fill for the page you are on, as
  the bar shows its current place, where the system list would fill it with the accent. It is still the system's
  sidebar list: a click or the Up and Down Arrows go to a section, a focus ring in the accent shows the list has the
  keyboard, and VoiceOver hears the current row as selected and is told the row an arrow reaches. The Settings window
  keeps the system's selection. `keyboardRing(_:radius:)` draws that ring, on any list that takes the keyboard.
- **An item page's heading scrolls away with the text,** and `ItemBar` then shows the item's title: a page says so with
  `scrolledItemTitle(_:)` or `itemHeading(scrollsAwayAs:)`, and the bar's owner reads it with
  `readsScrolledItemTitle(into:)`.

## Spacing, the edge and button roles

- **The scale is 2, 4, 6, 8, 12, 16, 24, 32 and 48** (`Spacing.step4` and up, `tight` for 2). A gap with a job uses
  its role: `headingGap` (8) from a section's or a group's heading to the box of what it heads, and from a crumb to its
  title; `gutter` (24) between a gallery's cards, across and down (Home's line of cards is 16 apart); `groupBreak` (24)
  above every group heading after a list's first; `section` (32) between a page's sections, down the page and side by
  side; `textEdge` (12). Off the scale are only `dialogInset` (20, the Mac's own), `related` (10, inside a row) and the
  few optical insets `Spacing` names. An inset that only one part draws is a private constant of that part, not a token.
- **The edge rule.** Words sit 12 in from their group's edge, on both sides: a title, a heading, a row's words, and
  words at a row's end such as Show All. A fill or a capsule round words (a row's fill, a bordered button, an icon
  button's circle, a field) reaches the edge. A card's face starts on the text edge.
- **Headings.** `PageTitle` is 48 under the page's top, or under `PageCrumb`, which is 48 under the top and 8 above
  its title; one crumb serves every page. `SectionHeading` puts its name, count and action on the name's first
  baseline, at least 24 high. `GroupHeading` is for groups inside one list; the first sits at the list's top, every
  later one keeps `groupBreak` above and `headingGap` below.
- **A page's head.** Only the title sets its colour: a bordered button builds its fill from the foreground style around
  it, so a colour set over the controls draws them as if hovered. A command in a head is always the large size, 28
  high (`commandsAreLarge`); a command that makes something takes `symbol: .plus`, a 13-point icon. `PageTitle`'s
  controls reach the page's edge, since all of them are boxed; `MarfaHead`'s end 12 in, on the edge the row buttons of
  Your Marfa's boxed groups end on.
- **Button roles, one style each.** The main action of a view is `CommandButton(.main)`; a page's command, such as
  New Type or Empty Bin…, is `.standard` at the large size; navigation in a page, such as Show All, is `.plain` words;
  a toggle or a menu is an `IconButton` or `IconMenu`. A destructive role is always the standard capsule with red words,
  whatever kind is passed. Words end in an ellipsis when the command asks something before it acts.

## What Settings sets

The `windowTint`, `interfaceStyle`, `windowBar`, `typeIconStyle`, `menuIcons`, `interfaceTextSize` and `appAccent`
environment values. The app's own menus take their items through `menuItemIcons()`, which shows each command's symbol
or draws the items as the Mac does (no symbol for a `Label` on macOS 27).

### The window's bar

- **The bar is one of two** (`WindowBar`, Settings > Appearance > Toolbar). The Standard bar is the design's own, drawn
  on the `Desk` as `BarRow`: the window keeps no toolbar, its content takes the window's top, and
  `windowButtons(centredIn:room:)` moves the window's buttons into the bar with AppKit. The Native bar is the system's
  toolbar with no background, its items the same controls, over a page that fills the window.
- **Every slot on either bar is always there,** and a control with nothing to do is dimmed (`barFade()`; an
  `IconButton` fades itself), so nothing on the bar moves on its own.
- **The main window has no sidebar and never joins a window tab group,** where AppKit's tab bar would cover the Standard
  bar (`BrowserWindows.add(_:)`).

### Interface text size

Settings > Appearance sets `interfaceTextSize` (11 to 24 points, 13 by default). Everything that holds text follows it,
except an item's own text and title. `TextStyle` follows it in proportion to its 13-point base (`textStyle(_:)` reads
it).

- `scaledFrame` gives a height or width that holds text (`height:`, `minHeight:`, `maxHeight:`, `width:`, `minWidth:`),
  so it grows with the text. Use it in place of `frame` for such a token. A frame that must stay fixed at every size
  carries a comment that says why.
- The system sizes a bordered button, a pop-up or a menu button by its control size and ignores the environment's font.
  `controlFont()` on its label makes the control follow the text, and `interfaceControlSize()` on the view around it does
  the same for pop-ups, switches and fields. Both set nothing at 13, so the system's own controls stay as they are;
  with `isSmall`, a small control keeps the small size at 13.
- `barCommandMenu()` draws a menu that has a primary action as the bar's capsule command, at any text size.
- Icons beside words and the Standard bar grow with the text too.
- A page's title and a `fillingTrailing()` row keep their name whole: when the controls beside it would leave it too
  little room, they go under it (`NameAndControls`).

## Render tests

Render tests draw screens without a window, in light and dark. Set the folder variable and run the suite with
`swift test --disable-keychain --package-path <package> --filter <suite>`.

| Variable | Suite | Draws |
| --- | --- | --- |
| `BROWSER_DESIGN_RENDER_DIR` | `GalleryRenderTests`, `FloatingNoticeTests` (`BrowserDesign`) | Every part, and the notices at narrow widths |
| `ITEM_EDITOR_RENDER_DIR` | `FormattingBarRenderTests`, `EditorHeadingRenderTests`, `NoticeRenderTests` (`ItemEditor`) | The formatting bar, the heading and the notices |
| `APP_SETTINGS_RENDER_DIR` | `SettingsRenderTests` (`AppSettings`) | The settings panes; the sidebar list is not drawn |
| `BROWSER_SHELL_RENDER_DIR` | `ShellRenderTests`, `SheetRenderTests`, `StatusRenderTests`, `NewItemRenderTests` (`BrowserShell`) | The window's pages and sheets, and every face of a gallery card (`drawsCardFaces`), with made-up items |
| `BROWSER_SHELL_ITEM_RENDER_DIR` | `ItemRenderTests`, `ItemWindowRenderTests`, `ItemPageFitTests` (`BrowserShell`) | An item's page and its window, and a table and an item in the Bin in a window-sized frame |
| `SETUP_RENDER_DIR`, `THIS_MAC_RENDER_DIR` | `SetupRenderTests`, `ThisMacRenderTests`, `BridgeRenderTests` (`Setup`) | Every setup step, every state of This Mac, This Mac's Apple Bridge section and each step of the bridge's walk-through |
| `OWNER_PAGES_RENDER_DIR` | `OwnerPagesRenderTests`, `PluginPagesRenderTests`, `SidebarRenderTests` (`OwnerPages`) | The Overview, Storage, Jobs, Activity, Settings and Folders pages, You, Sign-ins, Apps and Keys with the New Key and Disconnect sheets, Types (with a parent under the pointer, its subtypes shown and hidden, and the keyboard on a type) with a type's page, the New Type sheet and Tags, the list of Your Marfa's sections with and without focus, and the less-access and offline states of Overview and Storage; Plugins, Browse Plugins (with a search), a plugin's page and Hosts, and a connector's path from Set Up to its runs (Run on This Mac, the host's install, its failure and a release whose proof fails, Waiting for its first run, Asked to run), and Apple Reminders' path with its Apple Bridge section (no host, this Mac's host linked to another Marfa, the bridge off, its port in use by another program and by another bridge, a permission off, not approved, a run that failed before approval, waiting, active, no data, and a host on another Mac); Webhooks and Backups, each empty, the New Webhook and secret sheets, and a restore's alert and its report; all with a made-up Marfa |
| `BROWSER_LIVE_RENDER_DIR` | `LiveScreens` | The same screens with a test Marfa's items (see Live tests in the root file) |

The window's own buttons and the Native bar are the system's and not drawn; `WindowButtonsTests` and
`NativeToolbarOrderTests` check where they sit in a window never shown.

Every render test of `BrowserDesign`, `BrowserShell`, `AppSettings` and `Setup` draws each picture at 11, 13 and 24
points, so a frame that holds text and does not follow the size shows. A name ends in its size (`Bar-light-24pt.png`),
except at 13. `ThisMacRenderTests` draws only 13. There is no `BROWSER_TEXT_SIZE` setting: the sizes are
`OffscreenRender.textSizes`, and a test that draws a new picture uses `OffscreenRender.writeAtEachTextSize`.

Every render test, and every test that reads drawn pixels, draws through `OffscreenRender` and `OffscreenHost` in
`Packages/TestSupport`, and keeps no copy of the steps. A test that waits before it draws makes an `OffscreenHost`, calls
its `layout()` between its pauses, and calls `write(to:)`. A test that makes its own window calls
`OffscreenRender.bitmap(of:)`. They draw shadows below their part, as the app does: `NSHostingView` is flipped, and Core
Graphics places a shadow's offset in the context's base space, so `cacheDisplay` draws it above. `OffscreenRender` draws
a flipped view without AppKit's flip and turns the rows over; `OffscreenRenderTests` checks the size, the colors, the
orientation and the shadow. A view that is not flipped, such as a window's frame in the Settings pictures, is drawn as
AppKit draws it, so a shadow inside its hosting view still falls the old way there.
