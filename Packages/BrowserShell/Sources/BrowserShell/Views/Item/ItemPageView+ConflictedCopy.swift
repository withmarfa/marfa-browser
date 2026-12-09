import BrowserCore
import BrowserDesign
import SwiftUI

extension ItemPageView {
    /// The mark of a conflicted copy, with a way to its original where the original is here.
    func conflictedCopyNote(_ original: ConflictedCopyOriginal) -> some View {
        let openItem = context.actions.openItem
        return Notices {
            switch original {
            case .here(let item):
                Notice(
                    Text(DesignWords.conflictedCopy), actionTitle: Text(verbatim: ItemWords.openOriginal),
                    onAction: openItem.map { open in { open(item.id) } })
            case .inBin:
                Notice(Text(DesignWords.conflictedCopy), detail: Text(verbatim: ItemWords.originalInBin))
            case .notOnThisMac:
                Notice(Text(DesignWords.conflictedCopy), detail: Text(verbatim: ItemWords.originalNotOnThisMac))
            }
        }
        .padding(.horizontal, Spacing.step16)
        .padding(.bottom, Spacing.step8)
    }
}
