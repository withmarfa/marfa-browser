import BrowserCore
import Marfa
import MarfaIcons
import SwiftUI

/// The results of a search, best first.
///
/// The search field is the window's own.
struct SearchView: View {
    let model: ShellModel

    var body: some View {
        Group {
            if let problem = model.searchProblem {
                ContentUnavailableView(
                    Words.searchFailed, systemImage: "exclamationmark.triangle", description: Text(verbatim: problem))
            } else if model.isSearching && model.searchHits.isEmpty {
                ProgressView(Words.searching).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.searchHits.isEmpty {
                ContentUnavailableView(
                    Words.searchEmpty, systemImage: "magnifyingglass", description: Text(Words.searchEmptyHint))
            } else {
                List(model.searchHits) { hit in
                    Button {
                        model.open(hit.row.id)
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            TypeIcon(id: model.types.first { $0.id == hit.row.type }?.icon).frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: RowText.name(hit.row)).lineLimit(1)
                                if let excerpt = hit.excerpt {
                                    Text(excerpt.styled)
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer(minLength: 0)
                            Text(verbatim: model.typeNames.label(hit.row.type)).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

extension SearchExcerpt {
    /// The excerpt as text to show, with each match emphasised.
    var styled: AttributedString {
        runs.reduce(into: AttributedString()) { styled, run in
            var part = AttributedString(run.text)
            if run.isMatch { part.inlinePresentationIntent = .stronglyEmphasized }
            styled += part
        }
    }
}
