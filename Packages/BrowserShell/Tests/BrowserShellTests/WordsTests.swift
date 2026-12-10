import Foundation
import Testing

/// Compares the words in the code with the catalogs, in both directions.
///
/// A word is its own English text, so one missing from a catalog shows as its own key and no run could tell.
@Suite struct WordsTests {
    @Test func theCatalogsHoldExactlyTheWordsTheCodeAsks() throws {
        let package = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sources = package.appending(path: "Sources/BrowserShell", directoryHint: .isDirectory)

        var asked: [String: Set<String>] = [:]
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let code = try String(contentsOf: file, encoding: .utf8)
            for match in code.matches(of: /localized:\s*"((?:[^"\\]|\\.)*)"(?:,\s*table:\s*"(\w+)")?/) {
                asked[String(match.2 ?? "Localizable"), default: []].insert(Self.key(String(match.1), escaped: true))
            }
        }

        var held: [String: Set<String>] = [:]
        let resources = sources.appending(path: "Resources", directoryHint: .isDirectory)
        for file in try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
        where file.pathExtension == "xcstrings" {
            let catalog = try #require(
                JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            let strings = try #require(catalog["strings"] as? [String: [String: Any]])
            for (key, entry) in strings {
                #expect(entry["localizations"] != nil, "\(key) has no words in \(file.lastPathComponent)")
            }
            held[file.deletingPathExtension().lastPathComponent] = Set(
                strings.keys.map { Self.key($0, escaped: false) })
        }

        #expect(Set(asked.keys) == Set(held.keys))
        for table in held.keys {
            #expect(asked[table, default: []].subtracting(held[table]!).sorted() == [], "in the code, not in \(table)")
            #expect(held[table]!.subtracting(asked[table, default: []]).sorted() == [], "in \(table), not in the code")
        }
    }

    /// A key with its values left as `%`, so `\(count)` in the code and `%lld` in the catalog compare equal.
    private static func key(_ text: String, escaped: Bool) -> String {
        var key = text
        if escaped {
            key = key.replacing(/\\\((?:[^()]|\([^()]*\))*\)/, with: "%").replacing("\\\"", with: "\"")
        }
        return key.replacing(/%(\d+\$)?(lld|@|d|f|lf)/, with: "%")
    }
}
