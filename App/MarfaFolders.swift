import Foundation
import Marfa
import OwnerPages

/// The folders this Mac keeps in step with the Marfa, read from the registry the Marfa command line shares.
///
/// Stopping a folder takes it off this Mac, through the registry, and asks the Marfa to drop this copy's status report.
struct MarfaFolders: OwnerFolders {
    let folders: Folders

    init(server: Server) {
        folders = Folders(server: server)
    }

    func list() async throws -> [ListedFolder] {
        try await folders.list()
    }

    func remove(_ directory: URL) async throws -> StoppedFolder {
        StoppedFolder(try await folders.remove(directory))
    }
}
