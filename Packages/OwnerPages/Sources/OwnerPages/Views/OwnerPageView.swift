import AuthenticationServices
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// The access of the page being drawn, which decides whether its write controls may act. ``OwnerPageView`` sets it.
extension EnvironmentValues {
    @Entry var ownerAccess: OwnerPageAccess = .open
}

extension View {
    /// Dims a control that writes to the Marfa unless its page can write, and says why in its tip.
    ///
    /// The tip is the offline line while the Marfa is not answering, and `lessAccess` when the sign-in lacks the
    /// permission the page needs, so a caller gives only the words for the less-access case.
    func ownerWriteControl(lessAccess: String) -> some View {
        modifier(OwnerWriteControl(lessAccess: lessAccess))
    }
}

/// Decides whether a control that writes to the Marfa may act on a page with an access, and the tip that says why not.
enum OwnerWriteGate {
    /// The tip of a control that cannot act on a page with `access`, or `nil` when it may act.
    static func blockedTip(for access: OwnerPageAccess, lessAccess: String) -> String? {
        switch access {
        case .open: nil
        case .needsPermission: lessAccess
        case .opening, .noMarfa, .signedOut, .notAnswering: Words.failureOffline.string
        }
    }
}

private struct OwnerWriteControl: ViewModifier {
    @Environment(\.ownerAccess) private var access
    let lessAccess: String

    @ViewBuilder func body(content: Content) -> some View {
        if let tip = OwnerWriteGate.blockedTip(for: access, lessAccess: lessAccess) {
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

    /// What a page shows, from its access and what it has read.
    ///
    /// A page with something read draws it at once, whatever its read is doing, so a refresh changes it in place. A page
    /// with nothing read waits for its first read, and a page that cannot reach its Marfa says so in its message.
    static func of(access: OwnerPageAccess, load: OwnerLoad, hasContent: Bool) -> OwnerPageShows {
        switch access {
        case .opening, .noMarfa, .signedOut:
            return .message
        case .notAnswering:
            return hasContent ? .content : .message
        case .needsPermission:
            // The page shows what it can with the notice above it; a read it may not make is never started.
            return .content
        case .open:
            if hasContent { return .content }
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
        // A sign-in that allows more reads the page again, and so does a connection that comes back. A page whose first
        // read was held back by a missing permission leaves its reading state here.
        .task(id: self.surface.grants) {
            if self.surface.sync.state == .connected { await reload() }
        }
        .onChange(of: self.surface.sync.state) { _, state in
            if state == .connected { Task { await reload() } }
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
