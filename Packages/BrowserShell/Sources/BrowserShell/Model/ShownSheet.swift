import BrowserCore
import SwiftUI

/// A sheet whose text writes Marfa data, as its view and its window see it.
@MainActor
protocol SheetText: AnyObject {
    /// The sheet's view appeared.
    func appear()
    /// The person dismissed the sheet other than by its buttons, such as with Escape.
    func dismissedByPerson()
    /// The sheet's view went.
    @discardableResult
    func disappear() -> Task<Void, Never>?
}

/// The sheet with text that a browser window shows, so a dismissal the person chooses cancels it.
///
/// SwiftUI dismisses a sheet on Escape by setting its binding to `nil`, before the sheet's view goes and without
/// running the sheet's Cancel button. A binding from ``ShellSheets/dismissing(_:)`` tells the shown sheet first, so its
/// view going finds it already off the list of unsaved text and saves nothing. A sheet the app takes away, such as when
/// its window or its Marfa closes, sets no binding, so its view going saves what it holds, as every text field does.
@MainActor
final class ShownSheet {
    private weak var sheet: (any SheetText)?

    /// The sheet's view appeared: the sheet registers its text and becomes the one a dismissal cancels.
    func appeared(_ sheet: any SheetText) {
        sheet.appear()
        self.sheet = sheet
    }

    /// The sheet's view went: a later dismissal no longer reaches it, and it saves what it still holds.
    @discardableResult
    func went(_ sheet: any SheetText) -> Task<Void, Never>? {
        if self.sheet === sheet { self.sheet = nil }
        return sheet.disappear()
    }

    /// The person dismissed the sheet that shows.
    func dismissedByPerson() {
        let sheet = sheet
        self.sheet = nil
        sheet?.dismissedByPerson()
    }
}

extension ShellSheets {
    /// A binding that presents a sheet with text from `path`, and cancels the sheet when SwiftUI dismisses it.
    ///
    /// A quit ends a sheet through the same binding, which is not the person's choice: while the app quits, the sheet
    /// is not cancelled, so its view going saves what it holds, or shares the save already under way.
    ///
    /// The app's own code closes a sheet by setting the property, not through the binding.
    func dismissing<Value>(_ path: ReferenceWritableKeyPath<ShellSheets, Value?>) -> Binding<Value?> {
        Binding(
            get: { self[keyPath: path] },
            set: { value in
                if value == nil, self[keyPath: path] != nil, !self.services.unsavedText.quitting {
                    self.shownSheet.dismissedByPerson()
                }
                self[keyPath: path] = value
            })
    }
}

extension View {
    /// Tells `sheet` when its view appears and goes, and lets the window cancel it when the person dismisses it.
    ///
    /// While a save is under way the person cannot dismiss the sheet, as its Cancel button is unavailable. The sheet
    /// never refuses a quit: the quit saves it first and ends it as it goes (``quitEndsSheet()``).
    func sheetText(_ sheet: any SheetText, shown: ShownSheet, isSaving: Bool) -> some View {
        onAppear { shown.appeared(sheet) }
            .onDisappear { shown.went(sheet) }
            .interactiveDismissDisabled(isSaving)
            .quitEndsSheet()
    }

    /// Lets a quit end this sheet instead of being refused, from within the sheet's content.
    ///
    /// A SwiftUI sheet with more than one button refuses a quit without a word. A quit saves a sheet's text before it
    /// reaches `terminate(_:)`, and the sheet can still be closing then, so the sheet would stop a quit that has
    /// already saved it.
    func quitEndsSheet() -> some View {
        presentationPreventsAppTermination(false)
    }
}
