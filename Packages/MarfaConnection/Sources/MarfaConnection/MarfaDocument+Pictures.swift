import BrowserCore
import Foundation
import Marfa
import Synchronization

/// The pictures one document attached, by the name an embed gives, so its page shows each at once, before its body is
/// saved with the embed.
final class AttachedPictures: Sendable {
    private let ids = Mutex<[String: String]>([:])

    func note(_ id: String, as reference: String) {
        ids.withLock { $0[MarfaDocument.name(at: reference)] = id }
    }

    func id(for reference: String) -> String? {
        ids.withLock { $0[MarfaDocument.name(at: reference)] }
    }
}

extension MarfaDocument: PictureAttaching {
    /// Attaches the picture as Add Files adds a file, with the `attached-to` edge in the same local transaction.
    ///
    /// The copy queues the upload, the picture item and the edge, each waiting on the one before, and gives the picture
    /// a title no other attachment of the item has. An embed names a file by its title, and Marfa reads an item's
    /// attachments first (`device/embed-attached-first`), so the reference is that title as a Markdown path.
    func attachPicture(_ file: URL, mimeType: String) async throws -> AttachedPicture {
        let id = id
        let copy = copy
        do {
            let attached = try await keeper.write { copy in
                try await copy.items.attach(to: id, file: file, Attachment(mimeType: mimeType))
            }
            guard let picture = attached.item.itemId, let title = try await copy.items.get(picture)?.title else {
                throw PictureRefusal(reason: Words.pictureMissing.string)
            }
            let reference = Self.reference(naming: title)
            pictures.note(picture, as: reference)
            return AttachedPicture(id: picture, reference: reference)
        } catch let refusal as PictureRefusal {
            throw refusal
        } catch {
            throw PictureRefusal(reason: Connection.reason(for: error))
        }
    }

    func picture(at reference: String) async -> PictureBytes? {
        guard let picture = await pictureID(at: reference),
            let item = try? await copy.items.get(picture),
            let hash = item.properties[MarfaShellBackend.fileField]?.string,
            let mimeType = item.properties["mime_type"]?.string, mimeType.hasPrefix("image/")
        else { return nil }
        guard let data = try? await copy.blobs.withFile(hash, { try Data(contentsOf: $0) }) else { return nil }
        return PictureBytes(data: data, mimeType: mimeType)
    }

    /// The file item `reference` names: one this document attached, or one an embed in the saved body resolves to.
    private func pictureID(at reference: String) async -> String? {
        if let id = pictures.id(for: reference) { return id }
        let name = Self.name(at: reference)
        guard let embeds = try? await copy.withLinks({ try await $0.items.links(in: id) }).embeds else { return nil }
        for embed in embeds where embed.name == name || embed.name == reference {
            if case .item(let id) = embed.target { return id }
        }
        return nil
    }

    /// A Markdown path that Marfa reads back as `title`: every byte but an unreserved one is percent-encoded, so a
    /// space, `#`, `?`, a bracket or a backslash in the title cannot end or change the path.
    static func reference(naming title: String) -> String {
        title.addingPercentEncoding(withAllowedCharacters: unreserved) ?? title
    }

    /// The name an embed's path gives, read as Marfa reads it (`device/embed-path-markdown-escape`): cut at `?` or
    /// `#`, then percent-decoded.
    static func name(at reference: String) -> String {
        let path = reference.prefix { $0 != "?" && $0 != "#" }
        return String(path).removingPercentEncoding ?? String(path)
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}
