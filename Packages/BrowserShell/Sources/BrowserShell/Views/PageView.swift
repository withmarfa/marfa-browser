import BrowserCore
import BrowserDesign
import SwiftUI

/// What the window shows for the place it is at, on the desk: the bar, then Home, a list, a search or Your Marfa, and
/// the open item.
///
/// Each page is a sheet. An item beside the list takes a second sheet, with the list folded to a column. The bar is the
/// Standard bar, which the desk shows only while the window has it.
struct PageView: View {
    let model: ShellModel
    let homeAttention: @MainActor () -> AnyView

    var body: some View {
        Desk {
            StandardBar(model: model)
        } content: {
            if model.navigation.openItemID != nil, model.itemFillsPage {
                PageSheet { ItemPage(model: model) }
            } else if model.isItemBesideList {
                PageSheet(width: PartSize.foldedList) { placePage }
                PageSheet { ItemPage(model: model) }
            } else {
                PageSheet { placePage }
            }
        }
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

/// The short message at the foot of the window, with the button that undoes the action it names.
struct NoticeBar: View {
    let model: ShellModel

    var body: some View {
        if let notice = model.notice {
            HStack(spacing: Spacing.textEdge) {
                SymbolIcon(notice.kind == .problem ? .warning : .check)
                    .foregroundStyle(notice.kind == .problem ? DesignColor.destructive : DesignColor.textSecondary)
                Text(verbatim: notice.text).lineLimit(2)
                Spacer(minLength: 0)
                if let undo = notice.undo {
                    Button(undo.title) { Task { await model.undo(undo) } }
                }
                IconButton(.close, .dismiss, size: .small) { model.dismissNotice() }
            }
            .textStyle(.body)
            .padding(.horizontal, Spacing.statusInset)
            .padding(.vertical, Spacing.step8)
            .floatingSurface(in: .rect(cornerRadius: Radius.float), shadow: .float)
            .padding(.horizontal, Spacing.step16)
            .padding(.bottom, Spacing.step16)
            .transition(.motion(from: .bottom))
        }
    }
}
