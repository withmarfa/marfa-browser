import BrowserCore
import SwiftUI

/// What the window shows for the place it is at: Home, a list, a search or Your Marfa, and the open item.
struct PageView: View {
    let model: ShellModel
    let homeAttention: @MainActor () -> AnyView

    var body: some View {
        Group {
            if model.navigation.openItemID != nil, model.itemFillsPage {
                ItemPage(model: model)
            } else if model.isItemBesideList {
                HSplitView {
                    placePage.frame(minWidth: 260, idealWidth: 320, maxWidth: 420)
                    ItemPage(model: model).frame(minWidth: 380)
                }
            } else {
                placePage
            }
        }
        .overlay(alignment: .top) { LinkBanner(link: model.link) }
    }

    @ViewBuilder private var placePage: some View {
        switch model.place {
        case .home:
            HomeView(model: model, attention: homeAttention)
        case .search:
            SearchView(model: model)
        case .yourMarfa(let section):
            model.services.panes.yourMarfa(section)
        default:
            ListPage(model: model)
        }
    }
}

/// A plain note that the Marfa cannot be reached, or that the copy has stopped following it.
struct LinkBanner: View {
    let link: LinkState

    var body: some View {
        if let text = Words.linkNotice(link) {
            Text(text)
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .padding(.top, 8)
                .accessibilityAddTraits(.isStaticText)
        }
    }
}

/// The short message at the foot of the window, with the button that undoes the action it names.
struct NoticeBar: View {
    let model: ShellModel

    var body: some View {
        if let notice = model.notice {
            HStack(spacing: 12) {
                Image(systemName: notice.kind == .problem ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(notice.kind == .problem ? Color.red : Color.secondary)
                Text(verbatim: notice.text).lineLimit(2)
                Spacer(minLength: 0)
                if let undo = notice.undo {
                    Button(undo.title) { Task { await model.undo(undo) } }
                }
                Button(Words.dismiss, systemImage: "xmark") { model.dismissNotice() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.bar)
            .transition(.move(edge: .bottom))
        }
    }
}
