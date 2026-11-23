import AppKit
import XCTest
@testable import Leaf

final class ThumbnailImageCacheTests: XCTestCase {
    @MainActor
    func testLargeArtworkDecodesOnlyThumbnailPixels() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let source = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1600, pixelsHigh: 800,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(source.representation(using: .png, properties: [:])).write(to: url)
        let image = try XCTUnwrap(ThumbnailImageCache.image(at: url))
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(cg.width, 192)
        XCTAssertEqual(cg.height, 96)
        XCTAssertLessThanOrEqual(cg.bytesPerRow * cg.height, 192 * 96 * 8)
        XCTAssertNil(ThumbnailImageCache.image(at: url, maxPixels: 0))
    }

    @MainActor
    func testMissingImageRemainsMissing() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        XCTAssertNil(ThumbnailImageCache.image(at: missing))
    }
}
