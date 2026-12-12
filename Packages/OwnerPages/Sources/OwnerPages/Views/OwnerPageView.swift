import AuthenticationServices
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// The access of the page being drawn, which decides whether its write controls may act. ``OwnerPageView`` sets it.
extension EnvironmentValues {
    @Entry var ownerAccess: OwnerPageAccess = .open
    /// What the sign-in holds, which a write control checks for its own permission. ``OwnerPageView`` sets it.
    @Entry var ownerGrants = LentGrants(held: nil, scopes: nil)
}

extension View {
    /// Dims a control that writes to the Marfa unless the Marfa answers and the sign-in holds every permission in `needs`,
    /// and says why in its tip.
    ///
    /// A control with no `needs` only waits for the Marfa to answer, such as a copy's sync that asks the server with no
    /// owner permission. The tip is the offline line while the Marfa is not answering, and the not-allowed words for the
    /// first permission in `needs` the sign-in lacks.
    func ownerWriteControl(needs: InstancePermission...) -> some View {
        modifier(OwnerWriteControl(needs: needs))
    }

    /// The same as ``ownerWriteControl(needs:)`` for a set of permissions chosen at run time, such as one that needs
    /// `connectors.manage` only for a plugin with a connector.
    func ownerWriteControl(needing: [InstancePermission]) -> some View {
        modifier(OwnerWriteControl(needs: needing))
    }
}

/// Decides whether a control that writes to the Marfa may act, and the tip that says why not.
enum OwnerWriteGate {
    /// The tip of a control that cannot act with `access`, `grants` and the `needs` it asks for, or `nil` when it may act.
    ///
    /// The page's access only says whether the Marfa answers; each control is held to its own permissions, not the page's.
    /// The tip names the first permission in `needs`, in order, that the sign-in is known to lack.
    static func blockedTip(
        for access: OwnerPageAccess, needs: [InstancePermission], grants: any OwnerGrants
    ) -> String? {
        switch access {
        case .open, .needsPermission: break
        case .opening, .noMarfa, .signedOut, .notAnswering: return Words.failureOffline.string
        }
        guard let lacking = needs.first(where: { grants.grants($0) == false }) else { return nil }
        return Words.permissionNotAllowedTo(Words.allowedTo(lacking))
    }
}

private struct OwnerWriteControl: ViewModifier {
    @Environment(\.ownerAccess) private var access
    @Environment(\.ownerGrants) private var grants
    let needs: [InstancePermission]

    @ViewBuilder func body(content: Content) -> some View {
        if let tip = OwnerWriteGate.blockedTip(for: access, needs: needs, grants: grants) {
            content.disabled(true).help(Text(verbatim: tip))
        } else {
            content
        }
    }
}

/// What a page of Your Marfa draws in place of its content, or the content itself.
enum OwnerPageShows: Hashable, Sendable {
    /// The page's content, with a notice above it where the access or the connection needs one.
    case content
    /// The first read is under way and nothing has been read yet.
    case reading
    /// The page's message in place of its content, such as the reason it cannot open.
    case message
    /// The first read failed and nothing is held: the failure in place of the content, with Try Again.
    case failure(OwnerFailure)

    /// What a page shows, from its access and what it has read.
    ///
    /// A page with something read draws it at once, whatever its read is doing, so a refresh changes it in place, and a
    /// failed refresh shows its failure under that content. A page with nothing read waits for its first read, shows the
    /// failure of a first read that did not work, and a page that cannot reach its Marfa says so in its message.
    static func of(access: OwnerPageAccess, load: OwnerLoad, hasContent: Bool) -> OwnerPageShows {
        switch access {
        case .opening, .noMarfa, .signedOut:
            return .message
        case .notAnswering:
            return hasContent ? .content : .message
        case .needsPermission:
            // A page the sign-in lacks the access for shows what it can with its notice, and starts no read.
            return .content
        case .open:
            if hasContent { return .content }
            if let failure = load.failure { return .failure(failure) }
            switch load {
            case .notLoaded, .loading: return .reading
            case .loaded, .failed: return .content
            }
        }
    }
}

/// The frame every page of Your Marfa draws: its head at once, then its content by state, with a notice above the
/// content when the Marfa cannot be reached or the sign-in was given less access than the page needs.
struct OwnerPageView<Head: View, Content: View>: View {
    let surface: OwnerSurface
    /// The access the page is gated by.
    ///
    /// A page that every sign-in may open uses `.account`.
    let page: OwnerPage
    let width: PageWidth
    /// Whether the page holds something it has read, so it can draw it before a refresh ends.
    let hasContent: Bool
    let load: OwnerLoad
    /// Reads the page again, from the Try Again button and when the connection returns.
    let reload: () async -> Void
    @ViewBuilder let head: () -> Head
    @ViewBuilder let content: () -> Content

    @Environment(\.webAuthenticationSession) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let access = surface.access(page)
        let shows = OwnerPageShows.of(access: access, load: load, hasContent: hasContent)
        Group {
            switch shows {
            case .content:
                PageContainer(width, spacing: Spacing.pageSection) {
                    head()
                    notice(for: access)
                    readFailure()
                    content()
                } foot: {
                    EmptyView()
                }
                .transition(.opacity)
            case .reading:
                PageContainer(width) {
                    head()
                } message: {
                    LoadingSpinner(Text(Words.stateReading.string))
                } foot: {
                    EmptyView()
                }
                .transition(.opacity)
            case .failure(let failure):
                PageContainer(width) {
                    head()
                } message: {
                    failureNotice(failure)
                } foot: {
                    EmptyView()
                }
                .transition(.opacity)
            case .message:
                PageContainer(width) {
                    head()
                } message: {
                    message(for: access)
                } foot: {
                    EmptyView()
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.fade(reduceMotion: reduceMotion), value: shows)
        .environment(\.ownerAccess, access)
        .environment(\.ownerGrants, surface.grants)
        // A sign-in that allows more reads the page again, and so does a connection that comes back. A page whose first
        // read was held back by a missing permission leaves its reading state here.
        .task(id: self.surface.grants) {
            if self.surface.sync.state == .connected { await reload() }
        }
        .onChange(of: self.surface.sync.state) { _, state in
            if state == .connected { Task { await reload() } }
        }
    }

    /// The failure of a read that did not work while something is held, under the content it still shows.
    @ViewBuilder private func readFailure() -> some View {
        if let failure = load.failure {
            failureNotice(failure)
        }
    }

    /// The failure of a read, in the owner's words, with Try Again to read the page again.
    private func failureNotice(_ failure: OwnerFailure) -> some View {
        Notices {
            Notice(
                Text(Words.stateFailed.string),
                detail: Text(verbatim: failure.message),
                actionTitle: Text(Words.actionTryAgain.string),
                onAction: { Task { await reload() } })
        }
    }

    /// The notice above the content: the Marfa cannot be reached, or the sign-in does not allow the page.
    @ViewBuilder private func notice(for access: OwnerPageAccess) -> some View {
        switch access {
        case .notAnswering:
            Notices {
                Notice(
                    Text(Words.noticeCantConnect.string),
                    detail: Text(access.line(for: page, serverName: surface.instanceHost)),
                    actionTitle: Text(Words.actionTryAgain.string),
                    onAction: { Task { await reload() } })
            }
        case .needsPermission:
            Notices {
                Notice(
                    Text(Words.noticeNotAllowed.string),
                    detail: Text(access.line(for: page, serverName: surface.instanceHost)),
                    actionTitle: Text(Words.actionSignInAgain.string),
                    onAction: { Task { await surface.signInAgain(using: session) } })
            }
        case .open:
            // A write the Marfa refused for a permission the sign-in lacks, which asks the owner to allow it.
            if let asked = surface.asks.permissions.min(by: { $0.rawValue < $1.rawValue }) {
                Notices {
                    Notice(
                        Text(Words.noticeNotAllowed.string),
                        detail: Text(verbatim: Words.permissionNotAllowedTo(Words.allowedTo(asked))),
                        actionTitle: Text(Words.actionSignInAgain.string),
                        onAction: { Task { await surface.signInAgain(using: session) } })
                }
            }
        case .opening, .noMarfa, .signedOut:
            EmptyView()
        }
    }

    /// The message that stands in place of the content.
    @ViewBuilder private func message(for access: OwnerPageAccess) -> some View {
        switch access {
        case .notAnswering:
            Notices {
                Notice(
                    Text(Words.noticeCantConnect.string),
                    detail: Text(access.line(for: page, serverName: surface.instanceHost)),
                    actionTitle: Text(Words.actionTryAgain.string),
                    onAction: { Task { await reload() } })
            }
        case .opening, .noMarfa, .signedOut, .needsPermission, .open:
            EmptyState(Text(access.line(for: page, serverName: surface.instanceHost)))
        }
    }
}
