import Foundation

/// A picture attached to an item, and how the item's body names it.
public struct AttachedPicture: Hashable, Sendable {
    /// The picture item's ID.
    public var id: String
    /// What an embed in the item's body writes to name the picture.
    public var reference: String

    public init(id: String, reference: String) {
        self.id = id
        self.reference = reference
    }
}

/// A picture's bytes, read from the working copy.
public struct PictureBytes: Hashable, Sendable {
    public var data: Data
    public var mimeType: String

    public init(data: Data, mimeType: String) {
        self.data = data
        self.mimeType = mimeType
    }
}

/// Why a picture could not be attached, said for the person.
public struct PictureRefusal: Error, Hashable, Sendable {
    public var reason: String

    public init(reason: String) {
        self.reason = reason
    }
}

/// A document whose item takes pictures.
///
/// Each picture is a file item of its own, attached to the item.
public protocol PictureAttaching: ItemDocument {
    /// Makes a picture item of `file`'s bytes and attaches it to the document's item, both queued in the copy, so it
    /// works offline.
    ///
    /// The bytes are copied, so `file` can go once this returns. Throws ``PictureRefusal`` when the copy refuses.
    func attachPicture(_ file: URL, mimeType: String) async throws -> AttachedPicture

    /// The picture that an embed of `reference` in the item's body names, or `nil` when it names no picture the copy
    /// can read.
    func picture(at reference: String) async -> PictureBytes?
}
