import Combine
import XCTest
@testable import ShelfDemo

@MainActor
final class ConversionServiceTests: XCTestCase {
    func test_cancelled_image_conversion_is_not_delivered() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConversionServiceTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = try TestImages.writeJPEG(to: dir.appendingPathComponent("a.jpg"))

        let service = ConversionService()
        var delivered: [URL] = []
        let finished = expectation(description: "task finished")
        let subs = [
            service.completed.sink { delivered.append($0.0); finished.fulfill() },
            service.failed.sink { error in
                XCTAssertEqual(error, .cancelled)
                finished.fulfill()
            },
        ]
        let id = UUID()
        service.enqueue(sourceItemID: id, shelfID: UUID(), source: source, target: .png)
        service.cancel(itemID: id)
        await fulfillment(of: [finished], timeout: 5)
        subs.forEach { $0.cancel() }

        XCTAssertTrue(delivered.isEmpty)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.png").path),
            "A cancelled conversion should not leave its output behind"
        )
    }
}
