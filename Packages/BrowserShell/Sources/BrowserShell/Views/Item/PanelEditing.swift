import BrowserCore

/// What the panel needs to change an item's properties and tags.
struct PanelEditing {
    /// The property being changed and the changes set aside, which the window keeps.
    let properties: PropertyEditModel
    /// The app's text fields that write Marfa data, which the tag picker's field joins while it holds a new tag.
    let unsaved: UnsavedText
    /// The tags in use.
    let loadTags: @MainActor () async -> [TagUse]
    /// Adds a tag to an item or takes it off.
    ///
    /// It answers `nil` when that worked, or why it did not.
    let setTag: @MainActor (_ itemID: String, _ tag: String, _ on: Bool) async -> String?

    /// Edits tags through `backend` and properties through `properties`; `tagsChanged` runs after a tag was added or
    /// taken off.
    init(
        backend: any ShellBackend, properties: PropertyEditModel, unsaved: UnsavedText,
        tagsChanged: (@MainActor () async -> Void)? = nil
    ) {
        self.properties = properties
        self.unsaved = unsaved
        loadTags = { (try? await backend.tags()) ?? [] }
        setTag = { itemID, tag, on in
            let result = await backend.apply(on ? .addTag(tag) : .removeTag(tag), to: [itemID])
            if result.failures.isEmpty { await tagsChanged?() }
            return result.failures.first?.reason
        }
    }
}
