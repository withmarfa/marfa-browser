import AppKit
import ImageIO
import UniformTypeIdentifiers

/// A picture read from a file and already decoded.
struct DecodedPicture {
    let url: URL
    let image: NSImage
    /// The picture's size at a zoom of 100%, in points: its pixels at the file's own resolution.
    let naturalSize: CGSize
    /// The longest side of the file's own pixels.
    let fullSide: Int
    /// The longest side of the decoded pixels, which is `fullSide` when the whole picture was decoded.
    let decodedSide: Int
    /// Whether the picture is drawn from vector shapes, which stay sharp at any size and need no larger decode.
    var isVector = false
}

/// Decodes a picture away from the main actor, at the size it is drawn at.
enum PictureReading {
    /// What a fitted picture's size is rounded up to, so a window being resized does not decode again at each step.
    static let step = 256

    /// How many steps of ``step`` pixels the longest side of `size`, in points, takes at `scale`, at least one.
    static func steps(in size: CGSize, scale: CGFloat) -> Int {
        max(Int((max(size.width, size.height) * scale / CGFloat(step)).rounded(.up)), 1)
    }

    /// The longest side to decode a picture at, or `nil` for all of it.
    ///
    /// - Parameters:
    ///   - viewport: The room the picture has, in points.
    ///   - scale: The screen's pixels to a point.
    ///   - zoom: The zoom chosen, or `nil` to fit the picture to the room.
    ///   - picture: The picture decoded so far, whose size a zoom is of.
    static func longestSide(
        viewport: CGSize, scale: CGFloat, zoom: Double?, picture: DecodedPicture?
    ) -> Int? {
        if picture?.isVector == true { return nil }
        var wanted = steps(in: viewport, scale: scale) * step
        if let zoom, let picture {
            let longest = max(picture.naturalSize.width, picture.naturalSize.height)
            wanted = steps(in: CGSize(width: longest * zoom, height: 0), scale: scale) * step
        }
        if let picture, wanted >= picture.fullSide { return nil }
        return wanted
    }

    /// The picture in `url`, decoded with its longest side no more than `longestSide` pixels, or all of it for `nil`.
    ///
    /// The result is `nil` when the file is not a picture the system can read, or when the task is cancelled. An SVG,
    /// which ImageIO reads no image from, is kept as a vector image.
    @concurrent static func read(_ url: URL, longestSide: Int?) async -> DecodedPicture? {
        guard !Task.isCancelled else { return nil }
        return readPixels(url, longestSide: longestSide) ?? readVector(url)
    }

    private static func readVector(_ url: URL) -> DecodedPicture? {
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .svg) == true,
            let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0
        else { return nil }
        let full = Int(max(image.size.width, image.size.height).rounded(.up))
        return DecodedPicture(
            url: url, image: image, naturalSize: image.size, fullSide: full, decodedSide: full, isVector: true)
    }

    private static func readPixels(_ url: URL, longestSide: Int?) -> DecodedPicture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        let turned = (5...8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1)
        let pixels = turned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        let full = Int(max(pixels.width, pixels.height))
        let side = min(longestSide ?? full, full)
        guard
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: side,
                ] as CFDictionary)
        else { return nil }
        let dpi = properties[kCGImagePropertyDPIWidth] as? Double ?? 0
        let points = dpi > 0 ? 72 / dpi : 1
        return DecodedPicture(
            url: url, image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)),
            naturalSize: CGSize(width: pixels.width * points, height: pixels.height * points), fullSide: full,
            decodedSide: max(image.width, image.height))
    }
}
