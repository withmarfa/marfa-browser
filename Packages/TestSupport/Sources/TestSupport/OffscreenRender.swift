import AppKit
import SwiftUI
import Testing

/// Draws a view off screen, as every render test does: to a picture to look at, or to pixels to read.
///
/// The view is drawn in a borderless window that is never ordered onto the screen, so the system's own controls draw
/// and nothing opens on the Mac. Each render suite draws through here and keeps no copy of these steps.
///
/// A flipped view is drawn in a context declared flipped, with no flip of AppKit's own, and the rows of the picture are
/// turned over after. `NSHostingView` is flipped, and Core Graphics places a shadow's offset in the context's base
/// space, not in its flipped user space, so `cacheDisplay` draws a shadow meant to fall down above its part. Drawn
/// this way, SwiftUI sees the unflipped context, and its shadow falls down in the turned picture, as in the app.
public enum OffscreenRender {
    /// The base interface text size, in points.
    public static let baseTextSize: CGFloat = 13

    /// The interface's text sizes a render suite draws at: the least Settings allows, the base and the most.
    public static let textSizes: [CGFloat] = [11, baseTextSize, 24]

    /// `url` with the text size before its extension, or `url` itself at the base size, as in `Bar-light-24pt.png`.
    public static func url(_ url: URL, at textSize: CGFloat) -> URL {
        guard textSize != baseTextSize else { return url }
        let name = url.deletingPathExtension().lastPathComponent + "-\(Int(textSize))pt"
        return url.deletingLastPathComponent().appending(path: name).appendingPathExtension(url.pathExtension)
    }

    /// The pixels `view` shows, drawn as the app draws it, with shadows below their part.
    ///
    /// A view that is not flipped, such as a window's frame, is drawn as AppKit draws it, so a flipped view inside it,
    /// such as the hosting view, keeps AppKit's own shadow direction.
    @MainActor public static func bitmap(of view: NSView) throws -> NSBitmapImageRep {
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        guard view.isFlipped else {
            view.cacheDisplay(in: view.bounds, to: bitmap)
            return bitmap
        }
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        view.displayIgnoringOpacity(
            view.bounds, in: NSGraphicsContext(cgContext: context.cgContext, flipped: true))
        try turnOver(bitmap)
        return bitmap
    }

    /// `bitmap` as PNG data.
    public static func png(_ bitmap: NSBitmapImageRep) throws -> Data {
        try #require(bitmap.representation(using: .png, properties: [:]))
    }

    /// Draws `view` at its fitting size, or at `size` when given, and writes it to `url`.
    @MainActor public static func write(
        _ view: some View, to url: URL, in colorScheme: ColorScheme, increasedContrast: Bool = false,
        size: NSSize? = nil
    ) throws {
        try OffscreenHost(view, in: colorScheme, increasedContrast: increasedContrast, size: size).write(to: url)
    }

    /// Draws the view `content` makes for each of `textSizes`, and writes each to `url` with its size in the name.
    ///
    /// `content` applies the interface's text size, which this package does not know.
    @MainActor public static func writeAtEachTextSize(
        to url: URL, in colorScheme: ColorScheme, increasedContrast: Bool = false, size: NSSize? = nil,
        content: (CGFloat) -> some View
    ) throws {
        for textSize in textSizes {
            try write(
                content(textSize), to: Self.url(url, at: textSize), in: colorScheme,
                increasedContrast: increasedContrast, size: size)
        }
    }

    /// Turns the rows of `bitmap` over, with no resampling.
    private static func turnOver(_ bitmap: NSBitmapImageRep) throws {
        let data = try #require(bitmap.bitmapData)
        let rowBytes = bitmap.bytesPerRow
        var row = [UInt8](repeating: 0, count: rowBytes)
        for top in 0..<(bitmap.pixelsHigh / 2) {
            let bottom = bitmap.pixelsHigh - 1 - top
            row.withUnsafeMutableBytes {
                $0.copyMemory(from: UnsafeRawBufferPointer(start: data + top * rowBytes, count: rowBytes))
            }
            (data + top * rowBytes).update(from: data + bottom * rowBytes, count: rowBytes)
            (data + bottom * rowBytes).update(from: row, count: rowBytes)
        }
    }
}

/// A SwiftUI view in a window that is never shown, ready to be drawn.
///
/// A test that waits for the view to lay out or load calls `layout()` between its pauses, then `bitmap()` or
/// `write(to:)`.
@MainActor
public final class OffscreenHost {
    public let view: NSHostingView<AnyView>
    private let window: NSWindow

    /// A window holding `view` in `colorScheme`, as the active window, in `en_GB`, at `size` or its fitting size.
    public init(_ view: some View, in colorScheme: ColorScheme, increasedContrast: Bool = false, size: NSSize? = nil) {
        let sized = size.map { AnyView(view.frame(width: $0.width, height: $0.height)) } ?? AnyView(view)
        self.view = NSHostingView(
            rootView: AnyView(
                sized.environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key)
                    .environment(\.locale, Locale(identifier: "en_GB"))))
        self.view.appearance = NSAppearance(
            named: increasedContrast
                ? (colorScheme == .dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua)
                : (colorScheme == .dark ? .darkAqua : .aqua))
        self.view.frame = NSRect(origin: .zero, size: size ?? self.view.fittingSize)
        window = NSWindow(contentRect: self.view.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = self.view
        layout()
    }

    /// Lays the view out.
    public func layout() { view.layoutSubtreeIfNeeded() }

    /// Takes the view's fitting size as its size, for a view that measures its words as it lays out.
    public func refit() {
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        layout()
    }

    /// The pixels the view shows now.
    public func bitmap() throws -> NSBitmapImageRep {
        layout()
        return try OffscreenRender.bitmap(of: view)
    }

    /// Writes what the view shows now to `url`, as a PNG.
    public func write(to url: URL) throws {
        try OffscreenRender.png(bitmap()).write(to: url)
    }
}
