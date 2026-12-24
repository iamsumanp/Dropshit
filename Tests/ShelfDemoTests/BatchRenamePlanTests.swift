import XCTest
@testable import ShelfDemo

final class BatchRenamePlanTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BatchRenamePlanTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: dir)
    }

    private func files(_ names: String...) throws -> [(id: UUID, url: URL)] {
        try names.map { name in
            let url = dir.appendingPathComponent(name)
            try Data(name.utf8).write(to: url)
            return (UUID(), url)
        }
    }

    private func names(
        _ files: [(id: UUID, url: URL)], _ pattern: String, caseSensitive: Bool = false
    ) -> [String] {
        BatchRenamePlan.make(for: files, pattern: pattern, isCaseSensitive: { _ in caseSensitive })
            .map(\.target.lastPathComponent)
    }

    func testNamesThatDifferOnlyInCaseCollideOnACaseInsensitiveVolume() throws {
        XCTAssertEqual(names(try files("x.jpg", "y.JPG"), "Photo"), ["Photo.jpg", "Photo 2.JPG"])
    }

    func testNamesThatDifferOnlyInCaseAreKeptOnACaseSensitiveVolume() throws {
        XCTAssertEqual(
            names(try files("x.jpg", "y.JPG"), "Photo", caseSensitive: true),
            ["Photo.jpg", "Photo.JPG"]
        )
    }

    func testAFileGivesUpANameAnEarlierFileTook() throws {
        XCTAssertEqual(names(try files("x.jpg", "Photo.jpg"), "Photo"), ["Photo.jpg", "Photo 2.jpg"])
    }

    func testAFileKeepsItsOwnNameAndCanChangeItsCase() throws {
        XCTAssertEqual(names(try files("Photo.jpg"), "Photo"), [])
        XCTAssertEqual(names(try files("photo.png"), "Photo"), ["Photo.png"])
    }

    func testAFileOutsideTheBatchKeepsItsName() throws {
        _ = try files("Photo.jpg")
        XCTAssertEqual(names(try files("x.jpg"), "Photo"), ["Photo 2.jpg"])
    }

    func testNumbersFollowTheOrderOfTheFiles() throws {
        XCTAssertEqual(names(try files("2.jpg", "1.jpg"), "#"), ["1.jpg", "2.jpg"])
    }

    /// End to end on this Mac's own volume: every file is renamed and none is lost.
    @MainActor
    func testEveryFileIsRenamed() throws {
        let store = dir.appendingPathExtension("json")
        defer { try? FileManager.default.removeItem(at: store) }
        let manager = ShelfManager(store: ShelfStore(storeURL: store))
        let shelfID = manager.shelves[0].id
        for file in try files("x.jpg", "y.JPG", "Photo.JPG") {
            manager.addFile(url: file.url, to: shelfID)
        }
        let batch = manager.items(of: shelfID).map { (id: $0.id, url: $0.fileURL!) }

        let result = manager.renameItems(
            BatchRenamePlan.make(for: batch, pattern: "Photo"), in: shelfID
        )

        XCTAssertEqual(result.failures.count, 0)
        let contents = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .map { try String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8) }
        XCTAssertEqual(Set(contents), ["x.jpg", "y.JPG", "Photo.JPG"])
    }
}
