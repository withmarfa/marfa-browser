import Foundation
import Marfa
import OwnerPages

/// The folders this Mac keeps in step with the Marfa, read from the registry the Marfa command line shares.
///
/// Stopping a folder takes it off this Mac only. Stopping it in the Marfa as well needs a call marfa-swift does not
/// yet make, so the owner pages do not offer it.
struct MarfaFolders: OwnerFolders {
    let folders: Folders

    init(server: Server) {
        folders = Folders(server: server)
    }

    func list() async throws -> [ListedFolder] {
        try await folders.list()
    }

    func remove(_ directory: URL) async throws -> FolderRemoval {
        try await folders.remove(directory)
    }
}
