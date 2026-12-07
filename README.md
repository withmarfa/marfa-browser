# Marfa Browser

Marfa Browser is a Mac app for browsing, reading, editing and looking after your [Marfa](https://marfa.so). It is built on
[marfa-swift](https://github.com/withmarfa/marfa-swift), runs on macOS 27 on Apple silicon, and updates itself with
[Sparkle](https://sparkle-project.org).

**Marfa Browser is in early development.** The app signs in to a Marfa and opens a local copy of it, and the rest is being
built. There is no release to download yet.

## What the browser window does

The window has a bar and an optional sidebar. The bar holds **Back** and **Forward**, the four places (Home, Items,
Views and Collections), the window's search field, the Marfa's status when it is offline or catching up or when changes
wait or were refused, **Display**, **New** and **Your Marfa**. Items holds every other list: All Items, the Library, the
Feed, a type, a tag and the Bin. When the window is too narrow for the bar, macOS moves what does not fit into the bar's
overflow menu. The sidebar lists the same places, the types, tags, saved views and collections. **Back** and **Forward**
walk through the places and items you opened.

- **Home:** your favourites (the first twelve), the newest items in the Library, the Feed and All Items, each with
  **Show All**, and the Marfa's address and how many items it holds. A Marfa with no items yet shows the ways to bring
  items in instead.
- **Status:** the button shows when the link is down or the first catch-up runs, whenever a change was refused, and for
  a change that has waited more than five seconds, so it does not flicker as you type. Its popover shows how far the
  catch-up has come, the changes waiting to send and the changes your Marfa refused, each with its item and the reason;
  the headline and the numbers count those rows. A refused change keeps its text on this Mac. Its menu offers **Copy
  Text** (its title and text, exactly as written, for any type), **Open Item** only where the item is in your copy (it
  shows your Marfa's version, not your words) and **Send Again** only where this Mac set the change aside for a reason a
  second send can clear. A change set aside after your Marfa was restored, or made for another Marfa, stays held with
  its reason and **Copy Text** only.

- **Lists:** each place is a List or a Gallery. A list draws only the rows on screen, so a Marfa of tens of thousands of
  items scrolls without reading them all. The tabs over a list narrow it to one type. **Filter** adds conditions on the
  tier, type and tags, all of which must match or any one of them, and shows each as a token you can remove.
  **Display** sorts a list by created, edited or date, shows or hides archived items, and chooses its columns (type,
  source and tier), their labels and whether rows are grouped by day; each Marfa keeps its own choice. A saved view
  lists archived items when the view asks for them. A Gallery groups its cards under day headings in the same way, and a
  picture's card shows the picture.
- **Selection and actions:** select several items with the keyboard or the pointer. The bar under the list moves the
  items to the Library or the Feed, tags them, archives them or moves them to the Bin; in the Bin it restores them or
  deletes them permanently. The context menu of a row or a card offers the same, with favourites and the item's link. A
  selection follows the items, not their rows, so it holds when the list changes under it.
- **Deleting:** a delete moves an item to the Bin with what belongs to it, such as its children and attached files. When
  other items go with it, or when you delete more than 20 items at once, the app shows what goes and asks first. Any
  other delete goes ahead, and **Undo** or **Restore** brings back everything that went. A long delete shows its
  progress with **Cancel**, and what it already moved stays in the Bin. Nothing goes that you were not shown: an item
  that changed since, so that more would go with it, stays where it is, and the app names it. An item that can't be
  deleted, such as one deleted elsewhere, is named with the reason, and the others still go. Deleting permanently, and
  emptying the Bin, always ask first. When you delete chosen items permanently, an item that changed after you were asked
  is kept.
- **Opening an item:** an item opens in the full pane, beside the list or in its own window, as the setting says. The
  context menu always offers its own window. An open item keeps its editor while the list reads again. A picture, PDF,
  saved web page, recording or video opens in a viewer instead of the editor; a saved web page opens with its scripts
  turned off. The item's panel shows whether it is in the Library or the Feed, when it was created and edited, its
  source, the size, pages, dimensions or length of a file, the properties of a task, person, company or bookmark, the
  headings of its text, what it links to and its tags. The panel floats over the page in a window narrower than 1600
  points and sits fixed beside it in a wider one. The star in the item bar adds or removes the favourite tag. A recording
  shows its waveform under its title, with the part played in the accent colour, and a slider in the bottom bar to move
  through it; a transcript follows, with the line being played marked. A video sits in a rounded inset. A conversation
  shows its messages, read-only.
- **Commands:** every command is in the menu bar with its shortcut. **Command List** (Command-K) runs a command or goes to
  a place; **Search** (Shift-Command-F) finds items by the words they hold and shows the matching words in bold. The
  shortcuts that delete and restore work only while the list has the keyboard focus, so Command-Delete still deletes to
  the start of the line while you type. A key held down deletes once. You can change any shortcut, or give a command
  none, in Settings under Shortcuts.
- **App icon:** Settings under Appearance can give Marfa Browser another icon colour in the Dock. It changes the Dock
  icon only while the app is open; Finder, Launchpad and Spotlight keep the app's own icon. Choosing the standard icon
  hands the Dock back to the app's own icon, with its dark, clear and tinted looks.
- **Files:** press Space for Quick Look, drag files in to add them, drag an item's file out, or use Share.
- **Offline:** a list keeps working from the local copy and says so. What only the server can do, such as deleting for
  good, waits until the Marfa can be reached. A delete made offline asks first, because the app can't show what goes with
  the item.

[AGENTS.md](AGENTS.md) says how the repository is laid out, the rules for the code and how to build, test and release the
app.

## Build and run the app

You need a Mac with Xcode 27 and a Marfa to connect to.

A Debug build never touches your login keychain and never looks for updates. It signs in with an API key from the
environment instead of the browser.

1. Open `MarfaBrowser.xcodeproj` in Xcode, and choose **Product > Scheme > Manage Schemes**.
1. Duplicate the `MarfaBrowser` scheme, and clear **Shared** for the copy. The shared scheme is committed, so a key in it
   would reach Git.
1. Edit the copy. Under **Run > Arguments > Environment Variables**, add `MARFA_API_URL` (the address of your Marfa) and
   `MARFA_API_KEY` (a test key).
1. Run the copy.

To build and run the tests from the command line, with no signing:

```sh
xcodebuild test -workspace MarfaBrowser.xcworkspace -scheme 'MarfaBrowser Tests' -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath path/to/derived \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
```

A Release build asks for the address of a Marfa and signs in with your browser. It asks for the owner's access, so that
the app can look after your whole Marfa. The browser returns to the app through the `com.withmarfa.browser` URL scheme.
The app also opens `marfa://` links. A link opens in the browser window you used last, even when an item window is in
front, and opens one new browser window only when none is open.

Signing out never drops a change. The app saves every text field first, then looks for changes your Marfa has not taken.
If there are any, it asks what to do with them and says how many of each kind there are. You can send the ones still
waiting, or keep them all on this Mac, where the ones that can still be sent go after you sign in again. You can also
discard the ones that will never be sent: those your Marfa refused, those the app set aside, and those that depend on
one of them. A change your sign-in lacks the permission for stays on this Mac. If discarding leaves a change in a state
the app didn't describe, such as a change that can now be sent, or discards nothing, the app asks again and says what is
left. Discarding a change can free another one to be sent, such as an edit of an item whose creation already reached
your Marfa. If the app sends a change you chose to discard before it checks what is left, it asks again and says how
many reached your Marfa, as long as it still holds your Marfa's answer to them. The question appears in the window you used last, or in an alert of its own when no window is open. Closing that
window counts as staying signed in, and the app says so. If signing out doesn't happen for any reason you didn't choose,
the app tells you why. The app saves every text field again just before it signs out, so text you type while you choose
is kept.

## Releases

A release is a git tag. Pushing a `v*` tag on `main` runs the release workflow, which signs the app with a Developer ID,
notarizes it, makes a disk image, updates the Sparkle appcast and uploads the files to a Cloudflare R2 bucket. A tag such
as `v1.2.3-rc1` is a candidate that goes to the beta channel only.

The workflow reads its credentials from the `release` environment's secrets. The keychain access group and the identifier
of the provisioning profile that allows it are not secret, so they are repository variables named `KEYCHAIN_ACCESS_GROUP`
and `PROVISIONING_PROFILE_ID`. [AGENTS.md](AGENTS.md) lists every name.

## Third-party notices

The app draws item types with icons from [Lucide](https://lucide.dev), which is under the ISC License, with some icons
from Feather under the MIT License. The notice is in
[Lucide-LICENSE.txt](Packages/BrowserDesign/Sources/BrowserDesign/Resources/Lucide-LICENSE.txt), and it ships inside the
app.
