# Setup

The setup window, This Mac and the programs the app looks after on this Mac: Marfa, the connector host and the Apple
bridge. The root `AGENTS.md` still governs.

## Sign-in

- **The setup window reads the typed address first,** so the person never chooses between signing in and claiming.
- **The password and setup code are only ever typed on Marfa's own page.** A Marfa the app installs is claimed through
  its one-time setup link.
- **The sign-in asks for the owner's access and no more.** The browser returns to the app's bundle identifier as a URL
  scheme.
- **The app also claims the `marfa` scheme, in Debug too,** so a build under test can try links. It never becomes the
  default for them without asking (`DefaultLinkOffer`), and a Debug build never asks at launch.
- **`AppRoot.open(url:)` is the one call every incoming URL goes through.** `ItemLinks` decides what a link does.

## Programs on this Mac

- **Every install, update, stop and removal runs in `LocalPrograms`, never in the view,** so leaving the page or closing
  the window does not stop it. A quit asks first, then stops the work and waits for it to end.
- **People set these programs up in Terminal too, so read again before changing one.** This Mac and setup's
  On This Mac read when they appear and when the app becomes active. Install, Update, Remove, and the bridge's Turn On
  and Restart read that program first, and do nothing unless `ProgramFacts` are as shown.
- **There is one Marfa per person on a Mac, whatever set it up.** Setup offers the one that is there (`SetupFlow.offer`)
  and installs only when there is none, or beside one whose folder is missing. An app that quit during its first install
  leaves a Marfa with no owner, which setup gives its setup link.
- **Every action takes the `FoundMarfa` that was shown.** Show its own folder and log, never the configuration's.
- **Homebrew updates and removes what it installed.** The package gives its command only by refusing the call, so
  `askHomebrew(to:)` reads the Mac again first: the call would act on any other Marfa.
- **A start is refused when the programs are another release than the Marfa was last on,** as after `brew upgrade`.
  Offer its update (`startNeedsUpdate`). One that never served is refused too, so `startMarfa` upgrades it instead.
- **Never say that a missing folder was deleted.** It can be on a disk that isn't connected.
- **The folder a removal kept is recorded in the app's settings** (`keptFolder`), because nothing else on the Mac names
  it. Setting up again goes on in it. Homebrew's removal is recorded when its command is shown. Say that the folder
  holds a Marfa's data only when that Marfa served.
- **A confirmed action is held against the facts taken when it was asked** (`ThisMacPage.Asked`), because a read can end
  beneath the open question.
- **How a host install ended stays shown** while a read finds only what that install left.
- **An install checks the release's proof of who made it before anything runs.**
  - A proof that does not hold (`proofFailed`) is refused, with no way past it.
  - A proof this app is too old to check (`proofOutdated`) says to update the app, and offers no Try Again. Never say
    whether such a release is genuine.
  - When Marfa's proof could not be downloaded (`proofUnavailable`), nothing is installed until the person chooses. Try
    Again is the default. Install Anyway installs only the release it asked about, that once.
  - The connector host is never installed without its proof, because its install script would run unchecked with the
    Marfa's one-time link.
- **Making the connector host can ask the owner to confirm it's them,** through the page's session, once. When they do
  not, the Marfa makes no host and nothing is installed. A quit does not wait for the sign-in, but it waits a short time
  for a host the Marfa is already making, so the Marfa can forget it.
- **This Mac updates Marfa through the server's own update,** offered only when the Marfa open in the window is this
  Mac's. Setup replaces the programs itself, once the person agrees, when the Marfa is older than the app opens.
- **Removing the Marfa open in the window closes it first.**
- **A connector host just installed is not running yet,** because its script returns before the service first runs.
  Until it starts or `hostStartLimit` passes, do not say it isn't running (`followStart`).
- **A host the Marfa still lists after a removal or an unfinished install stays on record** until its Marfa forgets it.
  Try Again has the Marfa forget it before it installs another. Terminal can remove a host from both, so a read asks the
  open Marfa before it says that Marfa still lists one (`hostGone`).
- **Ask the Marfa to forget a host only when a read says this Mac's host is not linked to it.** When the read fails,
  forget nothing.
- **A Debug build works only in the test root and test home,** and installs the host with `--no-service`. It refuses to
  remove a host while the person's own launchd job, `so.marfa.connector-host`, is loaded, because the host's `uninstall`
  can stop that job whatever home it runs with.

## The Apple bridge

- **The app carries no bridge.** The connector host installs the person's one bridge and, unless its automatic updates
  are off, updates it every day, whether the app, the host's command line or an earlier version of this app set it up.
  The app turns on the copy that is there as it is. It has the host install one when there is none
  (`LocalPrograms.installBridge`), after updating a host that is too old to, and the newest one after an **Update** of
  the host (`updateHost`) on a Mac that has a bridge.
- **Only the person's Remove uninstalls a bridge,** because an uninstall makes macOS forget its permissions.
- **The bridge is never turned on unasked,** and the app does nothing to it at launch.
- **Only an install needs the connector host and a connection.** Everything else works on the installed copy without them.
- **A quit during an install stops the host and leaves no half-installed bridge.** The host runs the bridge's own
  `install` in a session of its own, which swaps the whole copy in at once and then ends by itself.
- **A Release build looks after the person's own bridge,** a launchd service that outlives the app. **A Debug build never
  does, and never has the host install one,** because a host installs into the person's own home whatever home it has. It
  runs the bridge that `MARFA_INSTALL_TEST_BRIDGE` names as its own child in `MARFA_INSTALL_TEST_HOME`, and without both
  it has none. Run `swift build --disable-keychain` in a checkout of withmarfa/apple-bridge, and name its
  `.build/debug/apple-bridge`. A release build ignores the test home and serves the person's own, so the app refuses a
  program in an app bundle or a `release` folder of `.build`. Never name one built anywhere else.
- **The bridge serves the Marfa this Mac's connector host is linked to.** A plugin's page approves and revokes only
  while the host is known not to be linked to another Marfa; it waits while that can't be read.
- **A plugin's key passes from the bridge to the Marfa in memory only.** Never show, log or keep it. It comes into force
  only when the Marfa takes it, so a refused store leaves the old key in force.
- **Revoke in the bridge first,** then ask the Marfa to remove the key, and say so when the Marfa keeps it.
- **This Mac's Revoke leaves the key in the open Marfa** when the host is linked to another Marfa or another host runs
  the plugin. Removing a plugin revokes it in the bridge only when the open Marfa holds its key.
- **The port is the bridge's own setting.** A port change sends the Marfa nothing: the connector host reads the port
  from the bridge's settings.
