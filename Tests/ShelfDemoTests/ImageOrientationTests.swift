import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ShelfDemo

enum TestImages {
    /// A 40x20 JPEG. Orientation 6 is how iPhones store portrait photos:
    /// landscape pixels plus a "rotate me" tag, so it displays as 20x40.
    @discardableResult
    static func writeJPEG(
        to url: URL, orientation: Int = 1, extra: [CFString: Any] = [:]
    ) throws -> URL {
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ))
        var props = extra
        props[kCGImagePropertyOrientation] = orientation
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    static func properties(of url: URL) throws -> [CFString: Any] {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        )
    }
}

final class ImageOrientationTests: XCTestCase {
    private var dir: URL!
    private var portrait: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImageOrientationTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        portrait = try TestImages.writeJPEG(
            to: dir.appendingPathComponent("portrait.jpg"),
            orientation: 6,
            extra: [kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 10.0, kCGImagePropertyGPSLatitudeRef: "N",
            ]]
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func assertUpright(_ url: URL?, line: UInt = #line) throws {
        let props = try TestImages.properties(of: XCTUnwrap(url, line: line))
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 20, line: line)
        XCTAssertEqual(props[kCGImagePropertyPixelHeight] as? Int, 40, line: line)
        XCTAssertEqual(props[kCGImagePropertyOrientation] as? Int ?? 1, 1, line: line)
    }

    func test_convert_keeps_photo_upright() throws {
        try assertUpright(ImageConverter.convert(source: portrait, target: .png))
    }

    func test_compress_keeps_photo_upright() throws {
        try assertUpright(ImageActions.compress(url: portrait, quality: 0.5))
    }

    func test_removeMetadata_keeps_photo_upright_and_drops_gps() throws {
        XCTAssertNotNil(try TestImages.properties(of: portrait)[kCGImagePropertyGPSDictionary])
        let output = ImageActions.removeMetadata(url: portrait)
        try assertUpright(output)
        XCTAssertNil(
            try TestImages.properties(of: XCTUnwrap(output))[kCGImagePropertyGPSDictionary]
        )
    }

    func test_card_size_uses_displayed_orientation() {
        XCTAssertEqual(
            ShelfItem.readImagePixelSize(url: portrait), CGSize(width: 20, height: 40)
        )
    }
}
