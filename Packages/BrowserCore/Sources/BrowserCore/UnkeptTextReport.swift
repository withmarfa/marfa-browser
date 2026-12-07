import Foundation

/// Text that could not be kept as the view that held it went, for the person to read at once.
///
/// The item editor makes one when its window closes, and ``UnsavedText/letGo(_:item:text:)`` makes one for any other text
/// field whose view went, so every package tells the person through the same report.
public struct UnkeptTextReport: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// The item's title, or Untitled, or `nil` for a field that belongs to no item.
    public var item: String?
    /// Each field that could not keep its text, with the reason and where the text is now.
    public var failures: [FlushReport.Failure]
    /// The files that hold the text, for Show in Finder.
    public var files: [URL]
    /// The text a field held in no file, for the person to copy, or `nil`.
    public var text: String?
    /// The fields still registered that the report stands for, which go once the person reads it.
    ///
    /// Empty for the editor's reports, whose fields have gone: the report then registers its own place until it is read.
    public var fields: [UnsavedText.Registration]

    public init(
        id: UUID = UUID(), item: String?, failures: [FlushReport.Failure], files: [URL], text: String? = nil,
        fields: [UnsavedText.Registration] = []
    ) {
        self.id = id
        self.item = item
        self.failures = failures
        self.files = files
        self.text = text
        self.fields = fields
    }
}
