import BrowserCore
import Foundation
import Observation

/// What the panel and the bar read about the open item beyond its row: its tags, properties, links and headings.
///
/// It keeps the last answer while it reads again, so the panel does not blink when the item changes under it.
@MainActor
@Observable
final class ItemDetailModel {
    private(set) var detail: ItemDetail?
    @ObservationIgnored private var request: (itemID: String, properties: [String])?

    /// Reads the detail of one item.
    ///
    /// A different item first drops what the last one showed.
    func load(_ itemID: String, properties: [String], from reader: any ItemReading) async {
        if request?.itemID != itemID { detail = nil }
        request = (itemID, properties)
        let read = try? await reader.detail(of: itemID, properties: properties)
        if !Task.isCancelled, request?.itemID == itemID { detail = read }
    }

    /// Reads the same item again, after a change the page made.
    func reload(from reader: any ItemReading) async {
        guard let request else { return }
        await load(request.itemID, properties: request.properties, from: reader)
    }
}

/// The cues of the transcript of a recording, where the recording has one.
@MainActor
@Observable
final class TranscriptModel {
    private(set) var cues: [TranscriptCue] = []

    /// Finds the transcript of `recordingID` and reads its cues; none where the recording has no transcript or the
    /// transcript cannot be read.
    func load(_ recordingID: String, reader: any ItemReading, files: any ItemFileAccess) async {
        cues = []
        guard let transcript = try? await reader.transcriptItem(of: recordingID),
            let url = try? await files.fileCopy(of: transcript)
        else { return }
        defer { ItemFileLoad.remove(url) }
        let read = await Self.cues(in: url)
        if !Task.isCancelled { cues = read }
    }

    @concurrent private static func cues(in url: URL) async -> [TranscriptCue] {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= WebVTT.mostBytes, let data = try? Data(contentsOf: url) else { return [] }
        return WebVTT.cues(in: String(decoding: data, as: UTF8.self))
    }
}

/// The messages of the open conversation, a page at a time.
@MainActor
@Observable
final class ConversationModel {
    enum State: Equatable {
        case loading
        case ready
        case failed
    }

    /// How many messages one read asks for.
    static let pageSize = 100

    private(set) var messages: [ConversationMessage] = []
    private(set) var state: State = .loading
    private(set) var hasMore = false
    private(set) var isLoadingMore = false
    @ObservationIgnored private var cursor: String?
    @ObservationIgnored private var itemID: String?

    /// Reads the first page of a conversation's messages.
    ///
    /// The messages already shown stay until the new page replaces them.
    func load(_ itemID: String, from reader: any ItemReading) async {
        if self.itemID != itemID {
            self.itemID = itemID
            messages = []
            state = .loading
        }
        do {
            let page = try await reader.messages(of: itemID, after: nil, limit: Self.pageSize)
            guard !Task.isCancelled, self.itemID == itemID else { return }
            messages = page.messages
            cursor = page.next
            hasMore = page.next != nil
            state = .ready
        } catch {
            if !Task.isCancelled, self.itemID == itemID, messages.isEmpty { state = .failed }
        }
    }

    /// Reads the page after the last one shown.
    func more(from reader: any ItemReading) async {
        guard let itemID, let after = cursor, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await reader.messages(of: itemID, after: after, limit: Self.pageSize)
            guard !Task.isCancelled, self.itemID == itemID else { return }
            messages += page.messages
            cursor = page.next
            hasMore = page.next != nil
        } catch {
            // The button stays, so the person can try again.
        }
    }
}
