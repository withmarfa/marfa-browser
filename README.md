# Marfa Browser

Marfa Browser is a Mac app for browsing, reading, editing, and looking after your own [Marfa](https://marfa.so). To learn
what Marfa is and how to use it, see the [Marfa docs](https://docs.marfa.so).

## Download

Download the disk image from the [latest release](https://github.com/withmarfa/marfa-browser/releases/latest), open
it, and drag Marfa Browser to your Applications folder. The app then updates itself with
[Sparkle](https://sparkle-project.org).

## Requirements

- macOS 27 on a Mac with Apple silicon
- A Marfa to sign in to

## Build from source

You need Xcode 27.

1. Clone the repository, and open `MarfaBrowser.xcworkspace`.
1. Run the `MarfaBrowser` scheme.

A Debug build signs in through the browser and keeps the sign-in only while it runs, never in the keychain. To sign in
with an API key instead, duplicate the `MarfaBrowser` scheme, clear **Shared** for the copy, and add `MARFA_API_URL` and
`MARFA_API_KEY` under **Run > Arguments > Environment Variables**. Don't set them in the shared scheme, because it is
committed. A Debug build installs Marfa on this Mac only into a test folder that `MARFA_INSTALL_TEST_ROOT`,
`MARFA_INSTALL_TEST_NAME` and `MARFA_INSTALL_TEST_PORT` name.

To build against a marfa-swift change that is not released, run `Scripts/local-marfa-swift <marfa-swift checkout>`. Run
`Scripts/local-marfa-swift --undo` to go back to the pinned release.

A Debug build shows as Marfa Browser Debug and has its own bundle identifier, so it keeps its settings and local copies
apart from an installed Marfa Browser.

To contribute, read [AGENTS.md](AGENTS.md). It covers the layout of the code, the rules, and how to build, test, and
release the app.

## License

Marfa Browser is under the [Apache License 2.0](LICENSE). The app draws item types with icons from
[Lucide](https://lucide.dev) (ISC License) and some from Feather (MIT License). The notice is in
[Lucide-LICENSE.txt](Packages/BrowserDesign/Sources/BrowserDesign/Resources/Lucide-LICENSE.txt), and it ships inside the
app.

It also draws the brand marks of plugins and sources from [Simple Icons](https://simpleicons.org) (CC0 1.0 Universal).
The notice is in
[SimpleIcons-LICENSE.txt](Packages/BrowserDesign/Sources/BrowserDesign/Resources/SimpleIcons-LICENSE.txt). Each mark is a
trademark of its owner, and the license does not grant rights to a mark.
