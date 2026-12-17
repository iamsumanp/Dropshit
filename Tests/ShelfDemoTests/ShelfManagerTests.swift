import Combine
import XCTest
@testable import ShelfDemo

@MainActor
final class ShelfManagerTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfManagerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeManager(in dir: URL) -> (ShelfManager, UUID) {
        let manager = ShelfManager(
            store: ShelfStore(storeURL: dir.appendingPathComponent("store.json"))
        )
        return (manager, manager.shelves[0].id)
    }

    private func makeFile(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(name.utf8).write(to: url)
        return url
    }

    func test_pruneMissingFiles_does_not_publish_when_nothing_is_missing() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        manager.addFile(url: try makeFile("a.txt", in: dir), to: shelfID)

        var changes = 0
        let sub = manager.$shelves.dropFirst().sink { _ in changes += 1 }
        XCTAssertEqual(manager.pruneMissingFiles(), 0)
        sub.cancel()

        XCTAssertEqual(changes, 0, "An idle sweep must not redraw or re-save")
    }

    func test_pruneMissingFiles_removes_missing_file() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        let file = try makeFile("a.txt", in: dir)
        manager.addFile(url: file, to: shelfID)
        try FileManager.default.removeItem(at: file)

        XCTAssertEqual(manager.pruneMissingFiles(), 1)
        XCTAssertTrue(manager.items(of: shelfID).isEmpty)
    }

    func test_text_snippet_survives_temp_file_cleanup() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        let text = "snippet \(UUID().uuidString)"
        let item = try XCTUnwrap(manager.addText(text, to: shelfID))
        let backing = try XCTUnwrap(item.fileURL)
        addTeardownBlock { try? FileManager.default.removeItem(at: backing) }
        try FileManager.default.removeItem(at: backing)

        manager.pruneMissingFiles()

        XCTAssertEqual(manager.items(of: shelfID).first?.textContent, text)
        XCTAssertEqual(try? String(contentsOf: backing, encoding: .utf8), text,
                       "The backing file should be restored so Open still works")
    }

    func test_rename_can_change_only_letter_case() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        let item = try XCTUnwrap(
            manager.addFile(url: try makeFile("photo.txt", in: dir), to: shelfID)
        )
        try manager.renameItem(
            id: item.id, to: dir.appendingPathComponent("Photo.txt"), in: shelfID
        )
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.contains("Photo.txt"))
    }

    func test_rename_refuses_to_replace_another_file() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        let item = try XCTUnwrap(
            manager.addFile(url: try makeFile("a.txt", in: dir), to: shelfID)
        )
        let other = try makeFile("b.txt", in: dir)
        XCTAssertThrowsError(try manager.renameItem(id: item.id, to: other, in: shelfID))
        XCTAssertEqual(try String(contentsOf: other, encoding: .utf8), "b.txt")
    }

    func test_batch_rename_can_reuse_names_within_the_batch() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        // Shelf order 2, 3, 1 renumbered to 1, 2, 3 — a full cycle.
        let plan = try ["File 2", "File 3", "File 1"].enumerated().map { i, name in
            let item = try XCTUnwrap(
                manager.addFile(url: try makeFile(name, in: dir), to: shelfID)
            )
            return (id: item.id, target: dir.appendingPathComponent("File \(i + 1)"))
        }

        let result = manager.renameItems(plan, in: shelfID)

        XCTAssertEqual(result.renamed, 3)
        XCTAssertTrue(result.failures.isEmpty)
        let contents = try (1...3).map {
            try String(contentsOf: dir.appendingPathComponent("File \($0)"), encoding: .utf8)
        }
        XCTAssertEqual(contents, ["File 2", "File 3", "File 1"])
    }

    func test_batch_rename_reports_collision_with_outside_file() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        let item = try XCTUnwrap(
            manager.addFile(url: try makeFile("a", in: dir), to: shelfID)
        )
        let other = try makeFile("b", in: dir)
        let result = manager.renameItems([(item.id, other)], in: shelfID)
        XCTAssertEqual(result.renamed, 0)
        XCTAssertEqual(result.failures.map(\.name), ["a"])
        XCTAssertEqual(try String(contentsOf: other, encoding: .utf8), "b")
    }

    func test_shelf_is_restored_from_disk() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        manager.addFile(url: try makeFile("a.txt", in: dir), to: shelfID)
        manager.saveNow()
        let (reloaded, sameID) = makeManager(in: dir)
        XCTAssertEqual(sameID, shelfID)
        XCTAssertEqual(reloaded.items(of: shelfID).map(\.displayName), ["a.txt"])
    }

    func test_copying_a_snippet_copies_its_text() throws {
        let item = ShelfItem(
            type: .text, fileURL: URL(fileURLWithPath: "/tmp/x.txt"), textContent: "hello"
        )
        XCTAssertEqual(item.pasteboardWriter as? NSString, "hello")
    }

    func test_renamed_snippet_gets_its_file_back_under_the_new_name() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        let text = "snippet \(UUID().uuidString)"
        let item = try XCTUnwrap(manager.addText(text, to: shelfID))
        let renamed = dir.appendingPathComponent("notes.txt")
        try manager.renameItem(id: item.id, to: renamed, in: shelfID)
        try FileManager.default.removeItem(at: renamed)

        manager.pruneMissingFiles()

        XCTAssertEqual(manager.items(of: shelfID).first?.fileURL, renamed)
        XCTAssertEqual(try? String(contentsOf: renamed, encoding: .utf8), text)
    }

    func test_undo_restores_snippet_file_immediately() throws {
        let dir = try makeTempDir()
        let (manager, shelfID) = makeManager(in: dir)
        let text = "snippet \(UUID().uuidString)"
        let item = try XCTUnwrap(manager.addText(text, to: shelfID))
        let backing = try XCTUnwrap(item.fileURL)
        addTeardownBlock { try? FileManager.default.removeItem(at: backing) }
        manager.captureTrashUndo(items: [item], trashedURLs: [:], in: shelfID)
        manager.removeItem(id: item.id, from: shelfID)
        try FileManager.default.removeItem(at: backing)

        manager.performUndo()

        XCTAssertEqual(manager.items(of: shelfID).map(\.id), [item.id])
        XCTAssertEqual(try? String(contentsOf: backing, encoding: .utf8), text)
    }
}
