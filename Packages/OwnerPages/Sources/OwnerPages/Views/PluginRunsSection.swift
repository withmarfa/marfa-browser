import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The runs a connector reported, newest first: when each finished, what it did and how it ended.
///
/// It shows once the connector has run, with the newest five, and Show More adds twenty older ones at a time.
struct PluginRunsSection: View {
    let connector: ConnectorModel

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
                        if let line = Self.line(run) {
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

    /// What the run did: its summary, or for a failed run its error.
    static func line(_ run: ConnectorRun) -> String? {
        run.outcome == .failed ? run.error ?? run.summary : run.summary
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
