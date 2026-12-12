import BrowserCore
import BrowserDesign
import SwiftUI

/// What the window shows for the place it is at, on the desk: the bar, then Home, a list or Your Marfa, and the open
/// item.
///
/// Each page is a sheet. The place's sheet is always the first, so a list keeps its place in the view tree, and with it
/// its scroll position and the filter row, as an item opens beside it, fills the page and goes. It is folded to a column
/// beside an item, and hidden while an item or a new item's page fills the page; a page that is not a list is not made
/// then. The item takes a second sheet after it. The bar is the Standard bar, which the desk shows only while the window has it.
struct PageView: View {
    let model: ShellModel
    let homeAttention: @MainActor () -> AnyView

    var body: some View {
        Desk {
            StandardBar(model: model)
        } content: {
            PageSheet(width: model.placeIsHidden ? nil : placeWidth, isHidden: model.placeIsHidden) { placePage }
            // A new item’s page stands where its item will open, and Add turns it into the item’s page there.
            if let page = model.sheets.newItem {
                PageSheet { NewItemPage(shell: model, page: page) }
            } else if model.navigation.openItemID != nil {
                PageSheet { ItemPage(model: model) }
            }
        }
        .motion(value: model.sheets.newItem?.id)
    }

    /// The place folds to a column while an item or a new item's page stands beside it.
    private var placeWidth: CGFloat? {
        let hasPageBeside = model.sheets.newItem != nil || model.navigation.openItemID != nil
        return hasPageBeside ? PartSize.foldedList : nil
    }

    /// The page of the place.
    ///
    /// Only a list stays made while an item fills the page, so its place and filters are there when the item closes. Home
    /// and Your Marfa are made again, which keeps their reads and text fields from running unseen.
    @ViewBuilder private var placePage: some View {
        switch model.place {
        case .home:
            if !model.placeIsHidden { HomeView(model: model, attention: homeAttention) }
        case .yourMarfa(let section):
            if !model.placeIsHidden {
                YourMarfaFrame(model: model, section: section, counts: model.services.panes.yourMarfaCounts())
            }
        case .views:
            if !model.placeIsHidden { NoViewsPage(model: model) }
        default:
            ListPage(model: model)
        }
    }
}

/// The short message at the foot of the window, with the button that undoes the action it names, or opens the item it
/// names.
struct NoticeBar: View {
    let model: ShellModel

    var body: some View {
        if let notice = model.notice {
            FloatingNotice(
                Text(verbatim: notice.text), tone: notice.kind == .problem ? .problem : .done,
                actions: actions(for: notice)
            ) {
                model.dismissNotice()
            }
            .padding(.horizontal, Spacing.step16)
            .padding(.bottom, Spacing.step16)
            .transition(.motion(from: .bottom))
        }
    }

    private func actions(for notice: ShellNotice) -> [FloatingNotice.Action] {
        var actions: [FloatingNotice.Action] = []
        if let undo = notice.undo {
            actions.append(.init(Text(verbatim: undo.title)) { Task { await model.undo(undo) } })
        }
        if let itemID = notice.opens {
            actions.append(.init(Text(verbatim: Words.noticeOpen.string)) { model.openFromNotice(itemID) })
        }
        return actions
    }
}
