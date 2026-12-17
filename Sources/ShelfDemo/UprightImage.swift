import CoreGraphics
import ImageIO

/// Decodes images the way they are meant to be seen. Cameras store portrait
/// photos as landscape pixels plus an EXIF orientation tag, and
/// `CGImageSourceCreateImageAtIndex` ignores that tag, so anything re-encoded
/// from its result comes out sideways.
enum UprightImage {
    static func load(from source: CGImageSource) -> CGImage? {
        guard orientation(of: source) != 1, let size = displaySize(of: source) else {
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        // A full-size "thumbnail" is ImageIO's way to apply the transform.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Pixel dimensions after applying the orientation tag (no pixel decode).
    static func displaySize(of source: CGImageSource) -> CGSize? {
        guard let props = properties(of: source),
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0
        else { return nil }
        // EXIF orientations 5–8 are the quarter-turn ones.
        return orientation(of: source) >= 5
            ? CGSize(width: h, height: w)
            : CGSize(width: w, height: h)
    }

    private static func orientation(of source: CGImageSource) -> Int {
        properties(of: source)?[kCGImagePropertyOrientation] as? Int ?? 1
    }

    private static func properties(of source: CGImageSource) -> [CFString: Any]? {
        CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    }
}
