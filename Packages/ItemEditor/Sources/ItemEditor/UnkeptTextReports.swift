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
/// Each browser window says when it appears, becomes active and closes. A report shows in the window active last when
/// it came, and stays there while that window is open. When that window closes, its reports move to the window active
/// last, or each to an alert of its own when no window is open, so a report is never lost with a window.
@MainActor
@Observable
public final class UnkeptTextReports {
    /// The reports not yet read, the one showing first.
    public private(set) var waiting: [UnkeptTextReport] = []
    /// The report showing in the window that ``holder`` names.
    public var current: UnkeptTextReport? { waiting.first }
    /// The window that shows the reports: the one that held them when they came, otherwise the window active last.
    /// `nil` when no window is open.
    public var holder: UUID? { pinned ?? windows.last }

    @ObservationIgnored private let standalone: @MainActor (UnkeptTextReport) -> Void
    /// The open windows, the one active last at the end.
    private var windows: [UUID] = []
    private var pinned: UUID?

    /// - Parameter standalone: Shows a report in an alert of its own, when no window is open.
    public init(standalone: @escaping @MainActor (UnkeptTextReport) -> Void = UnkeptTextReports.alert) {
        self.standalone = standalone
    }

    /// Shows `report` in the window active last, or in an alert of its own when no window is open.
    public func tell(_ report: UnkeptTextReport) {
        guard let window = holder else {
            standalone(report)
            return
        }
        pinned = window
        waiting.append(report)
    }

    /// Clears the report showing, once the person has read it.
    ///
    /// A dismissal meant for another report does nothing.
    public func dismiss(_ id: UUID) {
        guard current?.id == id else { return }
        waiting.removeFirst()
        if waiting.isEmpty { pinned = nil }
    }

    /// A browser window appeared, which makes it the window active last.
    public func windowAppeared(_ id: UUID) {
        windowActivated(id)
    }

    public func windowActivated(_ id: UUID) {
        windows.removeAll { $0 == id }
        windows.append(id)
    }

    /// A browser window closed.
    ///
    /// The reports it showed move to the window active last, or to alerts of their own.
    public func windowClosed(_ id: UUID) {
        windows.removeAll { $0 == id }
        guard id == pinned else { return }
        pinned = nil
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
    /// The app puts this on each browser window.
    public func unkeptTextReports(_ reports: UnkeptTextReports) -> some View {
        modifier(UnkeptTextAlert(reports: reports))
    }
}

private struct UnkeptTextAlert: ViewModifier {
    let reports: UnkeptTextReports
    @State private var window = UUID()
    @Environment(\.appearsActive) private var appearsActive

    func body(content: Content) -> some View {
        let shown = reports.holder == window ? reports.current : nil
        content
            .alert(
                shown?.title ?? "",
                isPresented: Binding(
                    get: { shown != nil },
                    set: { if !$0, let shown { reports.dismiss(shown.id) } }),
                presenting: shown
            ) { report in
                Button(String(localized: "OK", bundle: .module)) {}
                if !report.files.isEmpty {
                    Button(String(localized: "Show in Finder", bundle: .module)) {
                        NSWorkspace.shared.activateFileViewerSelecting(report.files)
                    }
                }
            } message: { report in
                Text(report.message)
            }
            .onAppear { reports.windowAppeared(window) }
            .onChange(of: appearsActive) { _, active in
                if active { reports.windowActivated(window) }
            }
            .onDisappear { reports.windowClosed(window) }
    }
}
