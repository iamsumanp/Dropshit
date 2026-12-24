import Foundation

/// Finder-style "(1), (2), ..." suffix resolver. Stateless; only reads
/// the filesystem to test for existence.
enum UniqueDestination {
    static func url(preferred: URL, fileManager: FileManager = .default) -> URL {
        guard isTaken(preferred, fileManager) else { return preferred }
        let dir = preferred.deletingLastPathComponent()
        let ext = preferred.pathExtension
        let stem = preferred.deletingPathExtension().lastPathComponent
        var i = 1
        while true {
            let withSuffix = "\(stem) (\(i))"
            var candidate = dir.appendingPathComponent(withSuffix)
            if !ext.isEmpty { candidate.appendPathExtension(ext) }
            if !isTaken(candidate, fileManager) { return candidate }
            i += 1
        }
    }

    /// `fileExists` follows symlinks, so it misses a broken one that still
    /// occupies the name. `attributesOfItem` looks at the link itself.
    private static func isTaken(_ url: URL, _ fileManager: FileManager) -> Bool {
        (try? fileManager.attributesOfItem(atPath: url.path)) != nil
    }
}
