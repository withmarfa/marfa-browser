import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI

/// The system control for the kind of a property, drawn the same on a saved item's panel and on the New page.
///
/// Escape puts the value back and closes the control, whatever its kind. A pop-up and a switch take no typing, so the
/// control holds the keyboard itself for Escape to reach. A date-and-time field has Add Time and Remove Time beside the
/// date, under it where the panel is too narrow for both.
struct PropertyInput: View {
    let label: String
    let kind: PropertyKind
    /// What the control holds now, or `nil` for a date not chosen yet.
    let entry: PropertyEntry?
    /// What an empty text field says.
    let placeholder: Text
    let choiceWords: (String) -> String
    var popUpWidth: PopUpWidth = .full
    /// Whether the control takes the keyboard as it appears, as the one control of a saved item's panel does.
    var takesFocus = false
    /// Gives the keyboard to a text field once, as the New page asks for one.
    var keyboardRequest: Int?
    /// Takes what the person typed or chose.
    let set: @MainActor (PropertyEntry) -> Void
    /// Return in a field.
    var submit: (@MainActor () -> Void)?
    /// A pop-up or a switch was changed.
    var chose: (@MainActor () -> Void)?
    /// The control appeared, or took the keyboard: where Escape puts the value back to.
    var began: (@MainActor () -> Void)?
    /// Whether the control holds the keyboard, which a page reads to leave Escape to the control.
    var holdsKeyboard: (@MainActor (Bool) -> Void)?
    /// Escape.
    let cancel: @MainActor () -> Void
    /// The field lost the keyboard.
    var leftField: (@MainActor () -> Void)?
    @FocusState private var isFocused: Bool

    var body: some View {
        content
            .onSubmit { submit?() }
            .onKeyPress(.return) {
                guard isDate, let submit else { return .ignored }
                submit()
                return .handled
            }
            .onExitCommand {
                cancel()
                // The keyboard goes, so the next Escape is the window's.
                isFocused = false
            }
            .onAppear {
                began?()
                if takesFocus { isFocused = true }
            }
            .onChange(of: isFocused) { was, now in
                holdsKeyboard?(now)
                if now { began?() }
                if was, !now { leftField?() }
            }
            .onDisappear { holdsKeyboard?(false) }
    }

    @ViewBuilder private var content: some View {
        if kind == .dateTime, let entry, let hasTime = entry.hasTime {
            FlowLayout(spacing: Spacing.step8) {
                control
                Button(hasTime ? Words.removeTime.string : Words.addTime.string) { set(entry.withTime(!hasTime)) }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .lineLimit(1)
                    .fixedSize()
            }
        } else {
            control
        }
    }

    private var isDate: Bool { kind == .date || kind == .dateTime }

    @ViewBuilder private var control: some View {
        switch kind {
        case .text, .number, .url, .email:
            BoxedTextField(placeholder, text: text, isMultiline: kind == .text)
                .takesKeyboard(once: keyboardRequest)
                .focused($isFocused)
        case .date, .dateTime:
            if let entry, entry.hasTime != nil {
                DatePicker(
                    selection: date(entry),
                    displayedComponents: entry.hasTime == true ? [.date, .hourAndMinute] : .date
                ) { Text(verbatim: label) }
                .datePickerStyle(.field)
                .labelsHidden()
                .focused($isFocused)
            } else {
                Button(DesignWords.choose.string) { set(kind.entry(for: nil)) }
            }
        case .choice(let choices):
            PopUp(Text(verbatim: label), selection: word, width: popUpWidth) {
                Text(DesignWords.choose).tag("")
                ForEach(choices) { choice in
                    Text(verbatim: choiceWords(choice.value)).tag(choice.value)
                }
                if case .text(let now)? = entry, !now.isEmpty, !choices.contains(where: { $0.value == now }) {
                    Text(verbatim: now).tag(now)
                }
            }
            .holdsKeyboard($isFocused)
        case .boolean:
            Toggle(isOn: flag) { Text(verbatim: label) }
                .labelsHidden()
                .toggleStyle(.switch)
                .holdsKeyboard($isFocused)
        }
    }

    private var text: Binding<String> {
        Binding(
            get: { if case .text(let text)? = entry { text } else { "" } },
            set: { set(.text($0)) })
    }

    private func date(_ entry: PropertyEntry) -> Binding<Date> {
        Binding(
            get: {
                switch entry {
                case .date(let date), .day(let date): date
                case .text, .flag: .now
                }
            },
            set: { set(entry.hasTime == false ? .day($0) : .date($0)) })
    }

    private var word: Binding<String> {
        Binding(
            get: { if case .text(let word)? = entry { word } else { "" } },
            set: { word in
                set(.text(word))
                chose?()
            })
    }

    private var flag: Binding<Bool> {
        Binding(
            get: { if case .flag(let flag)? = entry { flag } else { false } },
            set: { flag in
                set(.flag(flag))
                chose?()
            })
    }
}

extension View {
    /// Makes this control a place the keyboard can be, so Escape has somewhere to go while the control is open.
    ///
    /// With Full Keyboard Access on, a switch or a pop-up already takes the keyboard and is one stop for Tab, so it
    /// only reports it. With it off, the control takes the keyboard only when it is made focusable, which then is its
    /// one stop.
    @ViewBuilder fileprivate func holdsKeyboard(_ isFocused: FocusState<Bool>.Binding) -> some View {
        if NSApplication.shared.isFullKeyboardAccessEnabled {
            focused(isFocused)
        } else {
            focusable().focused(isFocused)
        }
    }
}
