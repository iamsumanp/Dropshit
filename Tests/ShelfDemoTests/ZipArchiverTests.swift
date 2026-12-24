import XCTest
@testable import ShelfDemo

final class ZipArchiverTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipArchiverTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeFile(_ path: String) throws -> URL {
        let url = dir.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(path.utf8).write(to: url)
        return url
    }

    private func entries(in archive: URL) throws -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        process.arguments = ["-1", archive.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).sorted()
    }

    func test_names_starting_with_dash_and_duplicates() throws {
        let sources = [
            try makeFile("-T.txt"), try makeFile("one/a.txt"), try makeFile("two/a.txt"),
        ]
        let output = dir.appendingPathComponent("out.zip")
        try ZipArchiver.archive(sources, to: output)
        XCTAssertEqual(try entries(in: output), ["-T.txt", "a (1).txt", "a.txt"])
    }

    /// zip's per-file log used to fill an undrained pipe and hang forever.
    func test_many_files_do_not_hang() throws {
        let folder = dir.appendingPathComponent("many")
        let padding = String(repeating: "x", count: 100)
        for i in 0..<1000 { _ = try makeFile("many/\(padding)-\(i)") }
        let output = dir.appendingPathComponent("out.zip")
        try ZipArchiver.archive([folder], to: output)
        XCTAssertEqual(try entries(in: output).count, 1001)
    }

    func test_archive_can_replace_one_of_its_sources() throws {
        let first = dir.appendingPathComponent("out.zip")
        try ZipArchiver.archive([try makeFile("a.txt")], to: first)
        try ZipArchiver.archive([first, try makeFile("b.txt")], to: first)
        XCTAssertEqual(try entries(in: first), ["b.txt", "out.zip"])
    }

    /// A relative link stops resolving once it is staged somewhere else.
    func test_relative_symlinks_with_the_same_name() throws {
        var links: [URL] = []
        for folder in ["one", "two"] {
            _ = try makeFile("\(folder)/real.txt")
            let link = dir.appendingPathComponent("\(folder)/link.txt")
            try FileManager.default.createSymbolicLink(
                atPath: link.path, withDestinationPath: "real.txt"
            )
            links.append(link)
        }
        let output = dir.appendingPathComponent("out.zip")
        try ZipArchiver.archive(links, to: output)
        XCTAssertEqual(try entries(in: output), ["link (1).txt", "link.txt"])
    }
}
