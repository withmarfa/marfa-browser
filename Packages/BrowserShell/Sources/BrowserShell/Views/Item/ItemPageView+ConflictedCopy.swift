import BrowserCore
import BrowserDesign
import SwiftUI

extension ItemPageView {
    /// The mark of a conflicted copy, with a way to its original where the original is here.
    func conflictedCopyNote(_ original: ConflictedCopyOriginal) -> some View {
        let openItem = context.actions.openItem
        let detail = Self.conflictedCopyDetail(original, canOpen: openItem != nil).map { Text(verbatim: $0) }
        return Notices {
            if case .here(let item) = original, let open = openItem {
                Notice(
                    Text(DesignWords.conflictedCopy), detail: detail,
                    actionTitle: Text(verbatim: Words.openOriginal.string), onAction: { open(item.id) })
            } else {
                Notice(Text(DesignWords.conflictedCopy), detail: detail)
            }
        }
        .padding(.horizontal, Spacing.step16)
        .padding(.bottom, Spacing.step8)
    }

    /// The line that tells where the original is, or `nil` where the notice's button opens it.
    ///
    /// A page that cannot open an item, such as the one in an item's own window, says where the original opens from.
    static func conflictedCopyDetail(_ original: ConflictedCopyOriginal, canOpen: Bool) -> String? {
        switch original {
        case .here: canOpen ? nil : Words.openOriginalFromMainWindow.string
        case .inBin: Words.originalInBin.string
        case .notOnThisMac: Words.originalNotOnThisMac.string
        }
    }
}
