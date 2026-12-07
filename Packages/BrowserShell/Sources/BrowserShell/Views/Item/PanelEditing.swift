import BrowserCore

/// What the panel needs to change an item's properties and tags.
struct PanelEditing {
    let properties: any ItemPropertyEditing
    /// Where typing waits to be saved, so a quit or a close keeps it.
    let unsaved: UnsavedText
    /// The tags in use.
    let loadTags: @MainActor () async -> [TagUse]
    /// Adds a tag to an item or takes it off.
    ///
    /// It answers `nil` when that worked, or why it did not.
    let setTag: @MainActor (_ itemID: String, _ tag: String, _ on: Bool) async -> String?

    /// Edits through `backend`; `tagsChanged` runs after a tag was added or taken off.
    init(backend: any ShellBackend, unsaved: UnsavedText, tagsChanged: (@MainActor () async -> Void)? = nil) {
        properties = backend
        self.unsaved = unsaved
        loadTags = { await backend.tags() }
        setTag = { itemID, tag, on in
            let result = await backend.apply(on ? .addTag(tag) : .removeTag(tag), to: [itemID])
            if result.failures.isEmpty { await tagsChanged?() }
            return result.failures.first?.reason
        }
    }
}
