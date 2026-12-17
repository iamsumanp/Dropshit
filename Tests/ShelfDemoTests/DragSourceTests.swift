import AppKit
import XCTest
@testable import ShelfDemo

@MainActor
final class DragSourceTests: XCTestCase {
    private func drop(_ source: URL, onto target: URL) -> Error? {
        let view = DragInitiatorView()
        let promise = NSFilePromiseProvider(fileType: "public.data", delegate: view)
        promise.userInfo = source
        var result: Error?
        view.filePromiseProvider(promise, writePromiseTo: target) { result = $0 }
        return result
    }

    func test_dropping_a_file_on_itself_keeps_it() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("drag-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("keep".utf8).write(to: url)
        XCTAssertNil(drop(url, onto: url))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "keep")
    }

    func test_dropping_a_deleted_file_reports_an_error() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gone-\(UUID().uuidString)")
        XCTAssertNotNil(drop(url, onto: url))
    }
}
