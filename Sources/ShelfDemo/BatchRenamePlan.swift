import Foundation

/// Picks the new name of every file in a batch rename, before anything is renamed.
enum BatchRenamePlan {
    /// Files that already have their new name are left out. Two files never get
    /// the same name, by the case rules of the volume they are on.
    static func make(
        for files: [(id: UUID, url: URL)],
        pattern: String,
        isCaseSensitive: (URL) -> Bool = volumeIsCaseSensitive
    ) -> [(id: UUID, target: URL)] {
        // "Photo.jpg" and "Photo.JPG" are one file on a case-insensitive volume.
        var caseSensitive: [URL: Bool] = [:]
        func key(_ url: URL) -> String {
            let dir = url.deletingLastPathComponent()
            let sensitive = caseSensitive[dir] ?? isCaseSensitive(dir)
            caseSensitive[dir] = sensitive
            let path = url.standardizedFileURL.path
            return sensitive ? path : path.folding(options: .caseInsensitive, locale: nil)
        }

        // Files we're about to rename away — don't treat them as collisions.
        let sources = Set(files.map { key($0.url) })
        var planned: Set<String> = []
        var plan: [(id: UUID, target: URL)] = []

        for (i, file) in files.enumerated() {
            let ext = file.url.pathExtension
            let dir = file.url.deletingLastPathComponent()
            // Only insert a number when the pattern asks for it.
            let baseName = pattern.replacingOccurrences(of: "#", with: "\(i + 1)")

            func named(_ name: String) -> URL {
                let url = dir.appendingPathComponent(name)
                return ext.isEmpty ? url : url.appendingPathExtension(ext)
            }
            func isTaken(_ url: URL) -> Bool {
                let key = key(url)
                return planned.contains(key)
                    || (!sources.contains(key) && FileManager.default.fileExists(atPath: url.path))
            }

            // Disambiguate only when the intended name really collides.
            var target = named(baseName)
            var n = 2
            while isTaken(target) {
                target = named("\(baseName) \(n)")
                n += 1
            }

            planned.insert(key(target))
            if target.standardizedFileURL.path != file.url.standardizedFileURL.path {
                plan.append((file.id, target))
            }
        }
        return plan
    }

    static func volumeIsCaseSensitive(_ directory: URL) -> Bool {
        let values = try? directory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        return values?.volumeSupportsCaseSensitiveNames ?? false
    }
}
