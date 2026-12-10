import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Observation
import SwiftUI

extension UnkeptTextReport {
    var title: String {
        guard let item else { return String(localized: "Some Text Isn’t Saved", bundle: .module) }
        return String(localized: "Some Text in “\(item)” Isn’t Saved", bundle: .module)
    }

    var message: String {
        let reasons = failures.map { "\($0.name): \($0.reason)" }.joined(separator: "\n")
        guard let text else { return reasons }
        return reasons + "\n\n" + text
    }
}

/// The reports of text that editors and other text fields could not keep as they went, and the window that shows them.
///
/// Each window says when it appears, becomes active and closes. A report shows in the window active last when it came,
/// and stays there while that window is open. When that window closes, its reports move to the window active last, or
/// each to an alert of its own when no window is open, so a report is never lost with a window.
///
/// The window may be minimised, on another Space or hidden, so a report counts as read only once the person dismisses
/// it, or reads it in a quit's alert and chooses Quit Anyway. Until then it is registered with `UnsavedText` and every
/// flush fails with it, so a quit or a sign-out asks and lists it.
///
/// A quit takes the report's alert away without reading it (``hideForQuit(_:in:)``), so the quit's alert can ask instead.
/// When the quit does not happen, the report shows again.
@MainActor
@Observable
public final class UnkeptTextReports {
    /// The reports not yet read, the one showing first.
    public private(set) var waiting: [UnkeptTextReport] = []
    /// The first report not yet read, which the window that ``holder`` names shows unless a quit took it away.
    public var current: UnkeptTextReport? { waiting.first }
    /// The report a quit took away, until the quit stops.
    public private(set) var hiddenByQuit: UUID?
    /// The report the window that ``holder`` names shows now.
    public var shown: UnkeptTextReport? {
        guard let current, current.id != hiddenByQuit else { return nil }
        return current
    }
    /// The window that shows the reports: the one that held them when they came, otherwise the window active last.
    /// `nil` when no window is open.
    public var holder: UUID? { pinned ?? windows.last }

    @ObservationIgnored private let standalone: @MainActor (UnkeptTextReport) async -> Void
    @ObservationIgnored private let unsavedText: UnsavedText?
    /// The open windows, the one active last at the end.
    private var windows: [UUID] = []
    private var pinned: UUID?
    /// What each waiting report registered with `UnsavedText`.
    @ObservationIgnored private var registrations: [UUID: [UnsavedText.Registration]] = [:]
    /// The alerts of their own still waiting for the person, by the order they were told in.
    @ObservationIgnored private var answering: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var alertsTold = 0
    /// The reports on screen whose text a late save kept.
    private var saved: Set<UUID> = []

    /// - Parameters:
    ///   - unsavedText: Where a report waits to be read, so a quit or a sign-out asks about it. A text field that goes
    ///     without keeping its text (`UnsavedText.letGo`) is reported here too.
    ///   - standalone: Shows a report in an alert of its own, when no window is open. It returns once the person has
    ///     read it, and the app's other work goes on until then.
    public init(
        unsavedText: UnsavedText? = nil,
        standalone: @escaping @MainActor (UnkeptTextReport) async -> Void = { await UnkeptTextReports.alert($0) }
    ) {
        self.unsavedText = unsavedText
        self.standalone = standalone
        unsavedText?.tellNotKept = { [weak self] in self?.tell($0) }
    }

    /// Shows `report` in the window active last, or in an alert of its own when no window is open.
    public func tell(_ report: UnkeptTextReport) {
        if saved.contains(report.id), holder == nil {
            // Its text is saved: with no window left to show that in, there is nothing to tell.
            read(report.id)
            return
        }
        guard let window = holder else {
            // The report counts as read only once the person answers: until then its places stay registered.
            // Each alert waits for the one told before it, so they show one after another in the order they came.
            let number = alertsTold
            alertsTold += 1
            let before = answering[number - 1]
            answering[number] = Task {
                await before?.value
                await standalone(report)
                release(report.id)
                for field in report.fields { unsavedText?.unregister(field) }
                answering[number] = nil
            }
            return
        }
        pinned = window
        waiting.append(report)
        hold(report)
    }

    /// Returns once the person has answered every alert of its own, and each report in them is released.
    func answered() async {
        while let task = answering.values.first { await task.value }
    }

    /// Keeps `report` registered with `UnsavedText` until the person reads it: through the fields it stands for, which
    /// are still registered, or else one place of its own for each of its failures.
    private func hold(_ report: UnkeptTextReport) {
        guard let unsavedText, registrations[report.id] == nil else { return }
        let id = report.id
        if !report.fields.isEmpty {
            registrations[id] = report.fields
            for field in report.fields {
                unsavedText.observe(
                    field, wentAhead: { [weak self] in self?.read(id) },
                    quitStopped: { [weak self] in self?.showAgain() },
                    kept: { [weak self] in self?.fieldKept(in: id) })
            }
            return
        }
        let failures =
            report.failures.isEmpty
            ? [FlushReport.Failure(name: report.item ?? report.title, reason: report.title)]
            : report.failures.map { failure in
                guard let item = report.item else { return failure }
                return FlushReport.Failure(
                    name: String(localized: "\(failure.name) in “\(item)”", bundle: .module), reason: failure.reason)
            }
        registrations[id] = failures.map { failure in
            unsavedText.register(
                failure.name, flush: { .failed(reason: failure.reason) },
                wentAhead: { [weak self] in self?.read(id) },
                quitStopped: { [weak self] in self?.showAgain() })
        }
    }

    private func release(_ id: UUID) {
        for registration in registrations.removeValue(forKey: id) ?? [] { unsavedText?.unregister(registration) }
    }

    /// Whether every field the report stood for was saved after it came, so it now says the text is saved.
    public func isSaved(_ id: UUID) -> Bool { saved.contains(id) }

    /// The report's title: that text is not saved, or that it is, once a late save kept it.
    public func title(of report: UnkeptTextReport) -> String {
        guard isSaved(report.id) else { return report.title }
        guard let item = report.item else { return String(localized: "The Text Is Saved", bundle: .module) }
        return String(localized: "The Text in “\(item)” Is Saved", bundle: .module)
    }

    /// The report's message, which holds no text to copy once a late save kept it.
    public func message(of report: UnkeptTextReport) -> String {
        guard isSaved(report.id) else { return report.message }
        return String(localized: "It finished saving after the window closed.", bundle: .module)
    }

    /// A field the report `id` stands for was kept by a save that landed after the report came.
    ///
    /// Once every such field is kept, a report on screen says the text is saved, so it does not vanish while the person
    /// reads it, and a report not on screen goes.
    private func fieldKept(in id: UUID) {
        guard let unsavedText, let report = waiting.first(where: { $0.id == id }),
            !report.fields.contains(where: unsavedText.holds)
        else { return }
        registrations[id] = nil
        if shown?.id == id {
            saved.insert(id)
        } else {
            read(id)
        }
    }

    /// Clears the report showing, once the person has read it.
    ///
    /// A dismissal meant for another report does nothing.
    public func dismiss(_ id: UUID) {
        guard current?.id == id else { return }
        read(id)
    }

    /// Clears the report `id` wherever it waits: the person read it, in its alert or in a quit's.
    private func read(_ id: UUID) {
        guard waiting.contains(where: { $0.id == id }) else { return }
        waiting.removeAll { $0.id == id }
        saved.remove(id)
        release(id)
        if hiddenByQuit == id { hiddenByQuit = nil }
        if waiting.isEmpty { pinned = nil }
    }

    /// A quit took away the alert of the report showing in `window`, without the person reading it.
    ///
    /// The report stays waiting and registered, so the quit's alert lists it. A call for a report no longer showing,
    /// such as one a button has just dismissed, or from a window that no longer holds the report, such as one whose
    /// report moved to another window as it closed, does nothing.
    public func hideForQuit(_ id: UUID, in window: UUID) {
        guard holder == window, shown?.id == id else { return }
        hiddenByQuit = id
    }

    /// Shows again the report a quit took away, once the quit has stopped.
    public func showAgain() {
        hiddenByQuit = nil
    }

    /// A window appeared, which makes it the window active last.
    public func windowAppeared(_ id: UUID) {
        windowActivated(id)
    }

    public func windowActivated(_ id: UUID) {
        windows.removeAll { $0 == id }
        windows.append(id)
    }

    /// A window closed.
    ///
    /// The reports it showed move to the window active last, or to alerts of their own, and show there.
    public func windowClosed(_ id: UUID) {
        windows.removeAll { $0 == id }
        guard id == pinned else { return }
        pinned = nil
        hiddenByQuit = nil
        let moving = waiting
        waiting = []
        for report in moving { tell(report) }
    }

    /// Shows `report` in an alert of its own, with Show in Finder when files hold the text, or Copy Text when the report
    /// holds it.
    public static func alert(
        _ report: UnkeptTextReport, presenter: StandaloneAlert.Presenter? = nil
    ) async {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = report.title
        alert.informativeText = report.message
        alert.addButton(withTitle: String(localized: "OK", bundle: .module))
        if !report.files.isEmpty {
            alert.addButton(withTitle: String(localized: "Show in Finder", bundle: .module))
        } else if report.text != nil {
            alert.addButton(withTitle: String(localized: "Copy Text", bundle: .module))
        }
        guard await StandaloneAlert.show(alert, presenter: presenter) == .alertSecondButtonReturn else { return }
        reachText(of: report)
    }

    /// Shows the files that hold the report's text, or puts the text it holds on the pasteboard.
    static func reachText(of report: UnkeptTextReport) {
        if !report.files.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(report.files)
        } else if let text = report.text {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

extension View {
    /// Shows the reports of text that editors and other text fields could not keep as they went, when this window holds
    /// them.
    ///
    /// The app puts this on each window that can show an editor, so a report shows where the person is working.
    public func unkeptTextReports(_ reports: UnkeptTextReports) -> some View {
        modifier(UnkeptTextAlert(reports: reports))
    }
}

private struct UnkeptTextAlert: ViewModifier {
    let reports: UnkeptTextReports
    @State private var window = UUID()
    @Environment(\.appearsActive) private var appearsActive

    func body(content: Content) -> some View {
        let shown = reports.holder == window ? reports.shown : nil
        content
            .alert(
                shown.map(reports.title(of:)) ?? "",
                // Only a button reads the report. A quit sets this false after taking the alert away; after a button
                // the report has gone already, and hiding it does nothing.
                isPresented: Binding(
                    get: { shown != nil },
                    set: { if !$0, let shown { reports.hideForQuit(shown.id, in: window) } }),
                presenting: shown
            ) { report in
                Button(String(localized: "OK", bundle: .module)) { reports.dismiss(report.id) }
                if reports.isSaved(report.id) {
                    // The text is saved: there is nothing to reach.
                } else if !report.files.isEmpty {
                    Button(String(localized: "Show in Finder", bundle: .module)) {
                        reports.dismiss(report.id)
                        UnkeptTextReports.reachText(of: report)
                    }
                } else if report.text != nil {
                    Button(String(localized: "Copy Text", bundle: .module)) {
                        reports.dismiss(report.id)
                        UnkeptTextReports.reachText(of: report)
                    }
                }
            } message: { report in
                Text(reports.message(of: report))
            }
            // With two buttons the alert would refuse a quit without a word. It lets the quit's alert ask instead.
            .dialogPreventsAppTermination(false)
            .onAppear { reports.windowAppeared(window) }
            .onChange(of: appearsActive) { _, active in
                if active { reports.windowActivated(window) }
            }
            .onDisappear { reports.windowClosed(window) }
    }
}
