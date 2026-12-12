import AuthenticationServices
import BrowserDesign
import SwiftUI

/// Whether the write controls of the page being drawn may act. ``OwnerPageView`` sets it from the page's access.
extension EnvironmentValues {
    @Entry var ownerWritesAllowed: Bool = true
}

extension View {
    /// Dims a control that writes to the Marfa while the page cannot write, and says why in its tip.
    func ownerWriteControl(tip: Text) -> some View {
        modifier(OwnerWriteControl(tip: tip))
    }
}

private struct OwnerWriteControl: ViewModifier {
    @Environment(\.ownerWritesAllowed) private var allowed
    let tip: Text

    @ViewBuilder func body(content: Content) -> some View {
        if allowed {
            content
        } else {
            content.disabled(true).help(tip)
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
        let writes = access == .open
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
        .environment(\.ownerWritesAllowed, writes)
        .task(id: surface.sync.state) {
            // A connection that comes back, or a sign-in that changes, reads the page again.
            if surface.sync.state == .connected { await reload() }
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
        case .opening, .noMarfa, .signedOut, .open:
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
