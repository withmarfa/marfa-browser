import AppKit
import BrowserCore
import Foundation
import Observation
import SwiftUI

/// Text an editor could not save when it closed, for the person to read at once.
public struct UnkeptTextReport: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// The item's title, or Untitled.
    public var item: String
    /// Each field that could not keep its text, with the reason and where the text is now.
    public var failures: [FlushReport.Failure]
    /// The files that hold the text, for Show in Finder.
    public var files: [URL]

    public init(id: UUID = UUID(), item: String, failures: [FlushReport.Failure], files: [URL]) {
        self.id = id
        self.item = item
        self.failures = failures
        self.files = files
    }

    var title: String {
        String(localized: "Some Text in “\(item)” Isn’t Saved", bundle: .module)
    }

    var message: String {
        failures.map { "\($0.name): \($0.reason)" }.joined(separator: "\n")
    }
}

/// The reports of text that editors could not save as they closed, and the browser window that shows them.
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

    @ObservationIgnored private let standalone: @MainActor (UnkeptTextReport) -> Void
    @ObservationIgnored private let unsavedText: UnsavedText?
    /// The open windows, the one active last at the end.
    private var windows: [UUID] = []
    private var pinned: UUID?
    /// What each waiting report registered with `UnsavedText`.
    @ObservationIgnored private var registrations: [UUID: [UnsavedText.Registration]] = [:]

    /// - Parameters:
    ///   - unsavedText: Where a report waits to be read, so a quit or a sign-out asks about it.
    ///   - standalone: Shows a report in an alert of its own, when no window is open. It returns once the person has
    ///     read it.
    public init(
        unsavedText: UnsavedText? = nil,
        standalone: @escaping @MainActor (UnkeptTextReport) -> Void = UnkeptTextReports.alert
    ) {
        self.unsavedText = unsavedText
        self.standalone = standalone
    }

    /// Shows `report` in the window active last, or in an alert of its own when no window is open.
    public func tell(_ report: UnkeptTextReport) {
        guard let window = holder else {
            standalone(report)
            release(report.id)
            return
        }
        pinned = window
        waiting.append(report)
        hold(report)
    }

    /// Registers `report` with `UnsavedText`, one field for each of its failures, until the person reads it.
    private func hold(_ report: UnkeptTextReport) {
        guard let unsavedText, registrations[report.id] == nil else { return }
        let failures =
            report.failures.isEmpty
            ? [FlushReport.Failure(name: report.item, reason: report.title)]
            : report.failures.map {
                FlushReport.Failure(
                    name: String(localized: "\($0.name) in “\(report.item)”", bundle: .module), reason: $0.reason)
            }
        let id = report.id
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

    /// Shows `report` in an alert of its own, with Show in Finder when files hold the text.
    public static func alert(_ report: UnkeptTextReport) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = report.title
        alert.informativeText = report.message
        alert.addButton(withTitle: String(localized: "OK", bundle: .module))
        if !report.files.isEmpty {
            alert.addButton(withTitle: String(localized: "Show in Finder", bundle: .module))
        }
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting(report.files)
        }
    }
}

extension View {
    /// Shows the reports of text that editors could not save as they closed, when this window holds them.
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
                shown?.title ?? "",
                // Only a button reads the report. A quit sets this false after taking the alert away; after a button
                // the report has gone already, and hiding it does nothing.
                isPresented: Binding(
                    get: { shown != nil },
                    set: { if !$0, let shown { reports.hideForQuit(shown.id, in: window) } }),
                presenting: shown
            ) { report in
                Button(String(localized: "OK", bundle: .module)) { reports.dismiss(report.id) }
                if !report.files.isEmpty {
                    Button(String(localized: "Show in Finder", bundle: .module)) {
                        reports.dismiss(report.id)
                        NSWorkspace.shared.activateFileViewerSelecting(report.files)
                    }
                }
            } message: { report in
                Text(report.message)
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
