# Setup

The setup window and This Mac. The root `AGENTS.md` still governs, including what a Debug build may reach. Read this
file before you change signing in, setting up or claiming a Marfa, or `LocalPrograms`.

- `SetupFlow` and `SetupView`: signing in, setting up a Marfa on this Mac and claiming one elsewhere.
- `ThisMacPage`: the page of Your Marfa that looks after Marfa and the connector host on this Mac. It adds
  `YourMarfaSection.thisMac` (declared in `BrowserCore`).
- `LocalPrograms`: the app-wide holder of those programs and of every install, update, stop and removal under way on
  them, over marfa-swift's `MarfaInstall`.
- `ThisMacHost`: the connector host as a plugin's page asks for it (`ThisMacConnectorHost`, declared in
  `BrowserCore`), over the same `LocalPrograms`: what a plugin needs of it, and Run on This Mac, which installs and
  links a host as This Mac's Install does.
- `AppleBridge`: the Apple bridge this app carries in `Contents/Helpers` (`ThisMacAppleBridge`, declared in
  `BrowserCore`), over apple-bridge's `AppleBridgeControl` behind `BridgeCarrying`, so tests use a fake. This Mac's
  Apple Bridge section (`BridgeSection`) and the walk-through a plugin's page opens (`BridgeWalkThrough`) draw it.
- `AppRoot` gives the package the sign-in, the address check, the open Marfa and closing a Marfa (`SetupServices`,
  `ThisMacContext`).

## Sign-in

- **The setup window is a `Window` scene of its own.** It opens when no Marfa is open or a sign-in has ended, and from
  the desk's "Use a Different Marfa…".
- **It reads the typed address first** (`Server.checkAddress()`), so the person never chooses between signing in and
  claiming. The password and setup code are only ever typed on Marfa's own page.
- **A Marfa it installs is claimed through its one-time setup link** (`Connection.signIn(throughSetupLink:using:)`).
- **The sign-in asks for the owner's access** (`AppRoot.client(redirect:)`, with `.owner(name:redirect:)`) and no more.
  The browser returns to the app's bundle identifier as a URL scheme, which `App/Info.plist` claims.
- **`App/Info.plist` also claims the `marfa` scheme** with the Editor role, in Debug and Release, so the system opens
  `marfa://` links in the app and a build under test can try them. A Debug build does not take the links from an app the
  person chose: macOS keeps the default app for a scheme by bundle identifier, and the app never takes the default
  without asking (`DefaultLinkOffer`).
- **`AppRoot.open(url:)` is the one call every incoming URL goes through,** and `ItemLinks` decides what a link does.

## This Mac

- **This Mac shows Marfa on this Mac when one is installed, and the connector host always.** It is reached from the
  Marfa mark and the palette until Your Marfa has its sidebar.
- **Every install, update, stop and removal runs in `LocalPrograms`, never in the view,** so leaving the page or closing
  the window does not stop it. A quit during work that must finish (installing, updating or removing a program) asks
  first, then stops it and waits for it to end.
- **An install checks the release's proof of who made it before anything runs** (`requireReleaseProof`, on by
  default), for Marfa in the setup window and for the connector host on This Mac. When Marfa's proof could not be
  downloaded (`proofUnavailable`), nothing is installed and S13c asks: Try Again, the default, installs with the proof;
  Install Anyway installs the release it asked about (`InstallConfiguration.release`) with the proof off, that once; and
  Cancel installs nothing. The connector host is never installed without its proof, since its install script would
  then run unchecked with the Marfa's one-time link, so its row offers only Try Again and Cancel. A proof that does not
  hold (`proofFailed`) is refused, with no way past it. Updates do not go through this check: Marfa's is the server's
  own, and the host's is its own `update`.
- **Marfa updates through the server's own update,** offered only when the Marfa open in the window is this Mac's.
- **Removing the Marfa open in the window closes it first,** as "Use a Different Marfa…" does, and the setup window
  shows once it is removed.
- **A connector host just installed is read again until its service starts it** (`followStart`), once each
  `pollInterval`, for at most `hostStartLimit` (60 seconds, longer than the host's first request to its Marfa may
  take). The install script returns before the host first runs, so until then This Mac and a plugin's page do not say
  it isn't running. A Try Again that finds the host linked here after all waits the same way.
- **The connector host's Marfa lists the host until it is asked to forget it.** A host taken off this Mac, or made for
  an install that did not finish, that its Marfa still lists is kept in the app's settings, one for each Marfa, and
  shown with Try Again until its Marfa forgets it. One made for an install that did not finish shows, here and on a
  plugin's page, as how that install ended, with its log where it has one, while the app runs and until it links here.
  Its Try Again has the Marfa forget the host first, says why when the Marfa does not, and installs only once it has;
  after a proof that failed, it only has the Marfa forget the host.
- **After an install that did not finish, the Marfa is asked to forget its host only when a read of the host on this
  Mac says it is not linked here.** When the read fails, nothing is forgotten and Try Again reads again. A quit waits at
  most `forgetLimitAtQuit` (5 seconds) for that step, and the host stays on record.
- **A Debug build installs and removes only in the test root** (`MARFA_INSTALL_TEST_ROOT`, with
  `MARFA_INSTALL_TEST_NAME` and `MARFA_INSTALL_TEST_PORT`) and, for the host, the test home
  (`MARFA_INSTALL_TEST_HOME`), where it always installs with `--no-service`. The host's `uninstall` and `status` in
  plugins v0.0.29 and earlier act on the launchd job `so.marfa.connector-host` (`LaunchJob`) whatever home they run
  with, so a Debug build refuses to remove a host while that job is loaded.

## The Apple bridge

- **The bridge is never turned on unasked.** It turns on from This Mac's switch or a plugin's walk-through; at launch,
  `AppRoot` calls `turnOnAtLaunch()`, which updates the bridge only while it is already on, so an update of the app
  updates the bridge. A newer copy installed by another build is left alone.
- **A Release build runs the person's own bridge** as a per-user launchd service (`BridgeService`), which installs a
  copy of the helper outside the app and outlives it. **A Debug build never does:** with `MARFA_INSTALL_TEST_HOME` it
  runs the carried helper as its own child in that home until it quits, and without it the bridge is not carried. The
  child takes a free port the first time and keeps it in the home's `bridge.json`, and a child that ignores the stop is
  killed by its process ID.
- **The bridge serves the Marfa this Mac's connector host is linked to.** A plugin's page approves, approves again and
  revokes only while the host is known not to be linked to another Marfa (one being removed included), says why when
  it is, and waits while it can't be read. Removing a plugin revokes it in the bridge only when the open Marfa holds
  its key.
- **A plugin's key passes from the bridge to the Marfa in memory only.** `approve` gives it to the page's store once,
  and puts it in force only when the Marfa takes it, so a refused store leaves the old key in force. Nothing here
  shows, logs or keeps it.
- **Revoking revokes in the bridge first,** then asks the Marfa to remove the key, and says so when the Marfa keeps it.
  It waits off the main actor for an approve under way. This Mac's Revoke leaves the key in the open Marfa when the
  host is linked to another Marfa or another host runs the plugin.
- **A port change tells the Marfa only once the bridge has moved,** and only for the approved plugins this Mac's host
  runs. When that Marfa isn't open, or the telling fails, the port row says that Marfa wasn't told.
- **On return to the app, the bridge checks its permissions again** while a permission an approved plugin needs is
  off, or after the person was sent to System Settings or a macOS prompt.

## Render tests

Set `SETUP_RENDER_DIR` and run `SetupRenderTests` to draw every setup step without a window. Set `THIS_MAC_RENDER_DIR`
and run `ThisMacRenderTests` to draw every state of This Mac, and `BridgeRenderTests` for its Apple Bridge section and
the walk-through. Run each with
`swift test --disable-keychain --package-path Packages/Setup --filter <suite>`.
