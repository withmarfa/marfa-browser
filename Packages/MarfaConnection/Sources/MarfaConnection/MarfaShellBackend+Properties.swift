import BrowserCore
import Foundation
import Marfa

extension MarfaShellBackend {
    /// Writes the one property at the version the person read, through the keeper.
    ///
    /// The edit names only that property and is `exact`, so a copy or a server that holds a later version refuses it
    /// and nothing is merged onto what the person did not see. The item's other properties and its text are not part
    /// of the write.
    ///
    /// While the copy takes a new sign-in, the write waits for it: the copy made nothing, so it is sent again.
    public func setProperty(
        _ name: String, to value: JSONValue?, of itemID: String, readAt version: Int64
    ) async -> PropertyWrite {
        let edit =
            value.map { Edit(properties: [name: $0], baseVersion: version, exact: true) }
            ?? Edit(clearProperties: [name], baseVersion: version, exact: true)
        do {
            _ = try await KeyChange.retrying(for: nil) {
                try await keeper.write { copy in try await copy.items.updateAsRead(itemID, edit) }
            }
            return .saved
        } catch MarfaError.versionConflict {
            guard let now = try? await copy.items.get(itemID) else {
                return .refused(reason: Words.deleteGone.string)
            }
            return .newer(value: now.properties[name], version: now.version)
        } catch {
            return .refused(reason: Connection.reason(for: error))
        }
    }
}
