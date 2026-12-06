import BrowserCore
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// An item's file, for a drag out of a list and for the Share menu.
///
/// The file is copied from the working copy only when something takes the drag, so a list of files costs nothing.
struct ItemFileTransfer: Transferable {
    let itemID: String
    let backend: any ShellBackend

    struct NoFile: Error {}

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { transfer in
            guard let url = try await transfer.backend.fileCopy(of: transfer.itemID) else { throw NoFile() }
            return SentTransferredFile(url, allowAccessingOriginalFile: false)
        }
    }
}
