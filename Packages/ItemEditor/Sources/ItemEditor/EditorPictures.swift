import BrowserCore
import Foundation
import UniformTypeIdentifiers
import WebKit

/// What the editor takes as a picture for the text, and the words it says about one.
enum EditorPictures {
    /// The scheme the page shows the item's pictures from (`marfa-picture://picture/<reference>`).
    static let scheme = "marfa-picture"

    /// Why files pasted into the text stay out of it, as the page says.
    enum LeftOut: String, Sendable {
        case notAPicture
        /// Too large for the page to hand the app: a dropped file has no such limit.
        case tooLarge
        case codeBlock
        case source

        var words: String {
            switch self {
            case .notAPicture: EditorPictures.notAPicture
            case .tooLarge:
                String(
                    localized: "This picture is too large to paste. To add it, drag its file into the text.",
                    bundle: .module)
            case .codeBlock:
                String(localized: "Pictures can’t go in a code block, which holds only text.", bundle: .module)
            case .source:
                String(
                    localized: "Pictures can’t be pasted while the text shows its Markdown source.", bundle: .module)
            }
        }
    }

    /// The picture type of the file at `url`, or `nil` when it is not a picture: a folder, another kind of file, or a
    /// picture type with no MIME type the page could show it by.
    static func mimeType(of url: URL) -> String? {
        guard url.isFileURL, let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType,
            type.conforms(to: .image), let mimeType = type.preferredMIMEType, mimeType.hasPrefix("image/")
        else { return nil }
        return mimeType
    }

    /// The name a pasted picture's file takes: the name the paste gave, as one path component, or "Picture" with the
    /// type's extension.
    static func fileName(_ name: String, mimeType: String) -> String {
        let named = name.replacing("/", with: "-").replacing(":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fileExtension = UTType(mimeType: mimeType)?.preferredFilenameExtension
        guard !named.isEmpty, named != ".", named != ".." else {
            let picture = String(localized: "Picture", bundle: .module)
            return fileExtension.map { "\(picture).\($0)" } ?? picture
        }
        guard let fileExtension, (named as NSString).pathExtension.isEmpty else { return named }
        return "\(named).\(fileExtension)"
    }

    /// The Markdown that shows each picture, for the person to copy when the editor could not put it in the text.
    static func markdown(of pictures: [PlacedPicture]) -> String {
        pictures.map { picture in
            let alt = picture.alt.replacing("\\", with: "\\\\").replacing("[", with: "\\[").replacing("]", with: "\\]")
            return "![\(alt)](\(picture.reference))"
        }
        .joined(separator: "\n\n")
    }

    static var notAPicture: String {
        String(localized: "That isn’t a picture, so it can’t go in the text.", bundle: .module)
    }

    static var notTaken: String {
        String(localized: "Pictures can’t be added to this item.", bundle: .module)
    }

    /// Why a picture can't go in the text now, since the text would not be saved to the item, or `nil` when it can.
    @MainActor static func refusal(for session: EditorSession) -> String? {
        switch session.phase {
        case .ready:
            guard session.holdsBodyForACopy else { return nil }
            return String(
                localized:
                    "The Marfa saved your earlier text as a copy, so pictures can’t go in this text. Open the copy, or show the item’s text, to add them.",
                bundle: .module)
        case .inBin:
            return String(
                localized: "This item is in the Bin, so pictures can’t be added to it until it’s restored.",
                bundle: .module)
        case .gone:
            return String(localized: "This item was deleted, so pictures can’t be added to it.", bundle: .module)
        case .opening, .notHereYet, .unavailable:
            return String(localized: "This item isn’t open yet, so pictures can’t be added to it.", bundle: .module)
        }
    }

    static func notPlaced(_ count: Int) -> String {
        count == 1
            ? String(
                localized: "The picture is in the item’s attachments, but the editor couldn’t put it in the text.",
                bundle: .module)
            : String(
                localized: "The pictures are in the item’s attachments, but the editor couldn’t put them in the text.",
                bundle: .module)
    }

    static func closedFirst(_ count: Int) -> String {
        count == 1
            ? String(
                localized: "The picture is in the item’s attachments, but the item closed before it went in the text.",
                bundle: .module)
            : String(
                localized:
                    "The pictures are in the item’s attachments, but the item closed before they went in the text.",
                bundle: .module)
    }
}

/// A picture to put in the text, by the reference it was attached under.
struct PlacedPicture: Hashable, Sendable {
    var reference: String
    var alt: String

    var page: [String: String] { ["reference": reference, "alt": alt] }

    /// The pictures in a list the page sent, or `nil` when one of them is not a picture the page names.
    static func list(_ value: Any?) -> [PlacedPicture]? {
        guard let entries = value as? [[String: Any]] else { return nil }
        let pictures = entries.compactMap { entry -> PlacedPicture? in
            guard let reference = entry["reference"] as? String, let alt = entry["alt"] as? String else { return nil }
            return PlacedPicture(reference: reference, alt: alt)
        }
        return pictures.count == entries.count ? pictures : nil
    }
}

/// Serves the page the item's pictures from the working copy, and nothing else.
///
/// It only reads: a request names a picture by the reference the text holds, and gets the picture's bytes, or fails.
@MainActor
final class PictureSchemeHandler: NSObject, WKURLSchemeHandler {
    private let picture: @MainActor (String) async -> PictureBytes?
    /// The requests WebKit has not stopped, which alone may be answered.
    private var running: Set<ObjectIdentifier> = []

    /// - Parameter picture: The picture an embed of a reference names, or `nil` when it names none.
    init(picture: @escaping @MainActor (String) async -> PictureBytes?) {
        self.picture = picture
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let task = ObjectIdentifier(urlSchemeTask)
        guard let url = urlSchemeTask.request.url, let reference = Self.reference(in: url) else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        running.insert(task)
        Task {
            let bytes = await picture(reference)
            guard running.remove(task) != nil else { return }
            guard let bytes,
                let response = HTTPURLResponse(
                    url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": bytes.mimeType, "Content-Length": String(bytes.data.count)])
            else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(bytes.data)
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        running.remove(ObjectIdentifier(urlSchemeTask))
    }

    /// The reference a picture's address names: `marfa-picture://picture/` and the reference as one encoded path
    /// component.
    static func reference(in url: URL) -> String? {
        guard url.scheme == EditorPictures.scheme, url.host() == "picture",
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        let path = components.percentEncodedPath
        guard path.hasPrefix("/"), let reference = path.dropFirst().removingPercentEncoding, !reference.isEmpty
        else { return nil }
        return reference
    }
}
