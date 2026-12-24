import Foundation

/// Creates a ZIP from files that may live in different folders. Blocking —
/// call it off the main thread.
enum ZipArchiver {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static func archive(_ sources: [URL], to destination: URL) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory
            .appendingPathComponent("Shelf-zip-\(UUID().uuidString)")
        let contents = work.appendingPathComponent("contents")
        let output = work.appendingPathComponent("archive.zip")
        defer { try? fm.removeItem(at: work) }

        do {
            try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        } catch {
            throw Failure(errorDescription: String(
                format: L("alert.zip.staging-failed"), error.localizedDescription
            ))
        }

        // Stage by hard link, falling back to a copy across volumes. Zipping
        // "." from there needs no file names on the command line, so a name
        // starting with "-" can't be mistaken for a zip option.
        for source in sources {
            let staged = UniqueDestination.url(
                preferred: contents.appendingPathComponent(source.lastPathComponent)
            )
            // Stage what a symlink points to: a relative link would be broken
            // in the staging folder and make zip fail.
            let target = source.resolvingSymlinksInPath()
            do {
                do {
                    try fm.linkItem(at: target, to: staged)
                } catch {
                    try? fm.removeItem(at: staged)
                    try fm.copyItem(at: target, to: staged)
                }
            } catch {
                throw Failure(errorDescription: String(
                    format: L("alert.zip.stage-failed"),
                    source.lastPathComponent, error.localizedDescription
                ))
            }
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = contents
        process.arguments = ["-q", "-r", output.path, "."]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw Failure(errorDescription: String(
                format: L("alert.zip.launch-failed"), error.localizedDescription
            ))
        }
        // Drain before waiting: zip blocks forever once the pipe fills up.
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let detail = String(decoding: errorData, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(errorDescription: detail.isEmpty
                ? String(format: L("alert.zip.exit-status"), Int(process.terminationStatus))
                : detail)
        }

        // Bring the new archive next to the destination first: from another
        // volume that is a copy, which can fail. Renaming then replaces an
        // existing archive in one step, so it is never lost.
        let ready = destination.deletingLastPathComponent()
            .appendingPathComponent(".Shelf-\(UUID().uuidString).zip")
        defer { try? fm.removeItem(at: ready) }
        try fm.moveItem(at: output, to: ready)
        guard rename(ready.path, destination.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
}
