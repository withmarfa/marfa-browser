import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The runs a connector reported, newest first: when each finished, what it did and how it ended.
///
/// It shows once the connector has run, with the newest five, and Show More adds twenty older ones at a time.
struct PluginRunsSection: View {
    let connector: ConnectorModel
    /// The settings the page fills, which a run's error gives no command-line advice for.
    let filled: Set<String>

    var body: some View {
        if let registration = connector.connector, !connector.runs.isEmpty {
            SurfaceSection(
                Text(Words.headingRuns.string),
                action: Text(Words.actionShowMore.string),
                onAction: connector.canShowMoreRuns
                    ? { @MainActor in Task { await connector.showMoreRuns(of: registration.id) } } : nil
            ) {
                ForEach(connector.runs) { run in
                    SurfaceRow(Text(verbatim: Words.moment(run.finishedAt))) {
                        if let line = Self.line(run, filled: filled) {
                            RowDetail(Text(verbatim: line), tone: run.outcome == .failed ? .needsYou : .quiet)
                        }
                    } trailing: {
                        RowStatus(
                            Text(verbatim: Self.outcome(run.outcome)),
                            tone: run.outcome == .failed ? .needsYou : .quiet)
                    }
                }
            }
        }
    }

    /// What the run did: its summary, or for a failed run its error, as ``Words/reported(_:filled:)`` words it.
    static func line(_ run: ConnectorRun, filled: Set<String>) -> String? {
        (run.outcome == .failed ? run.error ?? run.summary : run.summary).map { Words.reported($0, filled: filled) }
    }

    /// "Succeeded", "Failed", or the Marfa's own word for another outcome.
    static func outcome(_ outcome: ConnectorRun.Outcome) -> String {
        switch outcome {
        case .succeeded: Words.jobStatusSucceeded.string
        case .failed: Words.jobStatusFailed.string
        case .other(let word): word
        }
    }
}
