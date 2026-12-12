import Foundation
import Marfa
import OwnerPages

/// The folders this Mac keeps in step with the Marfa, read from the registry the Marfa command line shares.
///
/// Stopping a folder on this Mac takes it off this Mac only, through the registry. Stopping it for every computer is a
/// revoke the copy sends to the Marfa, so the folder stops for all of them and its items and files stay.
struct MarfaFolders: OwnerFolders {
    let folders: Folders
    let copy: WorkingCopy

    init(server: Server, copy: WorkingCopy) {
        folders = Folders(server: server)
        self.copy = copy
    }

    func list() async throws -> [ListedFolder] {
        try await folders.list()
    }

    func remove(_ directory: URL) async throws -> FolderRemoval {
        try await folders.remove(directory)
    }

    func revoke(_ folderID: String) async throws {
        _ = try await copy.revokeFolder(folderID)
    }
}
