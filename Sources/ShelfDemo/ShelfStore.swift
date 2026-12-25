import AppKit
import Foundation

private struct PersistedShelfItem: Codable {
    let id: UUID
    let type: String          // "file" | "image" | "text"
    let bookmark: Data?
    let text: String?
    let createdAt: Date
}

private struct PersistedShelf: Codable {
    let id: UUID
    let createdAt: Date
    let items: [PersistedShelfItem]
    // Added in v3 — optional so v2 payloads decode cleanly.
    let name: String?
    let pinned: Bool?
    let accent: ShelfAccent?
}

private struct PersistedStore: Codable {
    let version: Int
    let shelves: [PersistedShelf]
    let currentShelfID: UUID?
}

struct ShelfStoreContents {
    let shelves: [Shelf]
    let currentShelfID: UUID?
    /// False when the store was missing or unreadable, or when an item that may
    /// own a saved file could not be found, so not every file in use is known.
    var isComplete = false
}

final class ShelfStore {
    static let defaultURL: URL = {
        let fm = FileManager.default
        let base = (try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("ShelfDemo", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("shelf.json")
    }()

    private let storeURL: URL
    /// Pasted and dropped content that has no file of its own is saved here.
    /// The temp dir won't do: macOS purges it, and the items go with it.
    let filesDirectory: URL

    private let trash: (URL) throws -> Void
    /// Items that could not be found but may own a saved file, by shelf. They
    /// are written back on every save, so their files stay safe until they are
    /// found again or the shelf is closed.
    private var unresolvedItems: [UUID: [PersistedShelfItem]] = [:]
    /// True when an unreadable store could not be set aside. Nothing is saved
    /// until a later launch manages it, since saving would overwrite the store.
    private var recoveryFailed = false

    init(
        storeURL: URL = ShelfStore.defaultURL,
        trash: @escaping (URL) throws -> Void = {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        }
    ) {
        self.storeURL = storeURL
        self.trash = trash
        self.filesDirectory = storeURL.deletingLastPathComponent()
            .appendingPathComponent("Files", isDirectory: true)
    }

    // MARK: - Files

    /// Saves image data under `name`, reusing the file if it is already there.
    func saveImage(_ png: Data, named name: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
        let url = filesDirectory.appendingPathComponent(name)
        if !fm.fileExists(atPath: url.path) {
            try png.write(to: url, options: .atomic)
        }
        return url
    }

    /// A new folder for one drop of promised files. Their names come from the
    /// source app, so sharing a folder could overwrite an earlier item's file.
    func makeDropDirectory() throws -> URL {
        let url = filesDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Moves saved files that no shelf uses any more to the Trash. Meant for
    /// launch, when there is no undo or drag left that could still need them.
    func removeUnusedFiles(keeping shelves: [Shelf]) {
        let fm = FileManager.default
        let used = shelves.flatMap(\.items).compactMap(\.fileURL).map(Self.comparablePaths)
        let entries = (try? fm.contentsOfDirectory(
            at: filesDirectory, includingPropertiesForKeys: nil
        )) ?? []
        for entry in entries {
            let paths = Self.comparablePaths(entry)
            guard !used.contains(where: { Self.overlap($0, paths) }) else { continue }
            // rmdir only removes empty folders, which aren't worth a place in the Trash.
            if rmdir(entry.path) != 0 { moveToTrash(entry) }
        }
    }

    /// Saved files may be the only copy, so they are never deleted outright. A
    /// file that can't be moved to the Trash stays where it is.
    func moveToTrash(_ url: URL) {
        do {
            try trash(url)
        } catch {
            NSLog("Shelf: failed to move an unused file to the Trash: \(error)")
        }
    }

    /// The paths for telling whether two URLs lead to the same place: where the
    /// file is, and where it leads if there are links. Case is ignored, as macOS
    /// volumes usually do. Where case does matter, the worst outcome is keeping
    /// a file that wasn't needed.
    static func comparablePaths(_ url: URL) -> [String] {
        [url, url.resolvingSymlinksInPath()].map { $0.standardizedFileURL.path.lowercased() }
    }

    static func overlap(_ a: [String], _ b: [String]) -> Bool {
        a.contains { path in b.contains { overlaps(path, $0) } }
    }

    /// Whether any of these shelves has an item that could not be found but may
    /// own a saved file.
    func hasUnresolvedItems(in shelves: [Shelf]) -> Bool {
        shelves.contains { unresolvedItems[$0.id] != nil }
    }

    /// True when both paths are the same or one is a folder containing the
    /// other, so removing either would affect both.
    static func overlaps(_ a: String, _ b: String) -> Bool {
        a == b || contains(a, b) || contains(b, a)
    }

    static func contains(_ folder: String, _ path: String) -> Bool {
        path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    /// Moves an unreadable store and the saved files into a folder of their
    /// own. Left in place, the store would be overwritten by the next save, and
    /// the launch after that would treat the files as unused.
    private func setAsideForRecovery() {
        let fm = FileManager.default
        // A folder that can't be listed may still hold files, so it counts too.
        let hasSavedFiles = (try? fm.contentsOfDirectory(atPath: filesDirectory.path))
            .map { !$0.isEmpty } ?? fm.fileExists(atPath: filesDirectory.path)
        var leftovers = hasSavedFiles ? [filesDirectory] : []
        if fm.fileExists(atPath: storeURL.path) { leftovers.append(storeURL) }
        guard !leftovers.isEmpty else { return }

        let recovered = storeURL.deletingLastPathComponent()
            .appendingPathComponent("Recovered-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: recovered, withIntermediateDirectories: true)
            for url in leftovers {
                try fm.moveItem(at: url, to: recovered.appendingPathComponent(url.lastPathComponent))
            }
            NSLog("Shelf: the saved shelves could not be read; kept them in \(recovered.path)")
        } catch {
            recoveryFailed = true
            NSLog("Shelf: failed to set aside the unreadable store, so nothing will be saved: \(error)")
        }
    }

    // MARK: - Save

    func save(shelves: [Shelf], currentShelfID: UUID?) {
        guard !recoveryFailed else { return }
        let records = shelves.map { shelf in
            PersistedShelf(
                id: shelf.id,
                createdAt: shelf.createdAt,
                items: shelf.items.map(persist) + (unresolvedItems[shelf.id] ?? []),
                name: shelf.name,
                pinned: shelf.pinned ? true : nil,
                accent: shelf.accent
            )
        }
        let payload = PersistedStore(
            version: 3,
            shelves: records,
            currentShelfID: currentShelfID
        )
        do {
            let data = try JSONEncoder().encode(payload)
            try data.write(to: storeURL, options: .atomic)
        } catch {
            NSLog("Shelf: save failed — \(error)")
        }
    }

    private func persist(_ item: ShelfItem) -> PersistedShelfItem {
        let bookmark: Data? = {
            // Text snippets are backed by a temp `.txt` that's regenerated
            // from the snippet content on load — persisting a bookmark to
            // that path would resolve to a missing file (temp dir is wiped
            // between sessions) and the item would silently drop on load.
            if item.type == .text { return nil }
            guard let url = item.fileURL else { return nil }
            return try? url.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }()
        return PersistedShelfItem(
            id: item.id,
            type: typeKey(item.type),
            bookmark: bookmark,
            text: item.textContent,
            createdAt: item.createdAt
        )
    }

    // MARK: - Load

    /// Whether a bookmark that no longer resolves led into, or to a folder
    /// around, the files folder. When its path can't be read, assume it did.
    private func mayOwnSavedFile(_ bookmark: Data) -> Bool {
        guard let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path
        else { return true }
        return Self.overlap(
            Self.comparablePaths(URL(fileURLWithPath: path)), Self.comparablePaths(filesDirectory)
        )
    }

    func load() -> ShelfStoreContents {
        unresolvedItems = [:]
        recoveryFailed = false
        guard let data = try? Data(contentsOf: storeURL),
              let payload = try? JSONDecoder().decode(PersistedStore.self, from: data)
        else {
            setAsideForRecovery()
            return ShelfStoreContents(shelves: [], currentShelfID: nil)
        }

        var resolvedShelves: [Shelf] = []
        var anyStale = false
        let fm = FileManager.default

        for shelfRecord in payload.shelves {
            var items: [ShelfItem] = []
            for record in shelfRecord.items {
                if let bookmark = record.bookmark {
                    var stale = false
                    var isDir: ObjCBool = false
                    if let url = try? URL(
                        resolvingBookmarkData: bookmark,
                        options: [],
                        relativeTo: nil,
                        bookmarkDataIsStale: &stale
                    ), fm.fileExists(atPath: url.path, isDirectory: &isDir) {
                        let type: ShelfItem.ItemType = (record.type == "image") ? .image : .file
                        let icon = NSWorkspace.shared.icon(forFile: url.path)
                        let pixelSize = (type == .image)
                            ? ShelfItem.readImagePixelSize(url: url) : nil
                        let isPDF = url.pathExtension.lowercased() == "pdf"
                        let pageCount = isPDF ? ShelfItem.readPDFPageCount(url: url) : nil
                        items.append(ShelfItem(
                            id: record.id,
                            type: type,
                            fileURL: url,
                            textContent: nil,
                            thumbnail: icon,
                            createdAt: record.createdAt,
                            pixelSize: pixelSize,
                            pageCount: pageCount,
                            isDirectory: isDir.boolValue
                        ))
                        if stale { anyStale = true }
                    } else if mayOwnSavedFile(bookmark) {
                        unresolvedItems[shelfRecord.id, default: []].append(record)
                    }
                } else if let text = record.text {
                    // Re-stage a temp .txt so the loaded snippet has a backing
                    // fileURL — needed for Open / Reveal-in-Finder to work
                    // (the temp dir is wiped between sessions).
                    let url = ShelfItem.writeTextToTemp(text)
                    items.append(ShelfItem(
                        id: record.id,
                        type: .text,
                        fileURL: url,
                        textContent: text,
                        thumbnail: nil,
                        createdAt: record.createdAt
                    ))
                } else {
                    unresolvedItems[shelfRecord.id, default: []].append(record)
                }
            }
            resolvedShelves.append(Shelf(
                id: shelfRecord.id,
                items: items,
                createdAt: shelfRecord.createdAt,
                name: shelfRecord.name,
                pinned: shelfRecord.pinned ?? false,
                accent: shelfRecord.accent
            ))
        }

        let contents = ShelfStoreContents(
            shelves: resolvedShelves,
            currentShelfID: payload.currentShelfID,
            isComplete: unresolvedItems.isEmpty
        )

        if anyStale {
            save(shelves: resolvedShelves, currentShelfID: contents.currentShelfID)
        }

        return contents
    }

    private func typeKey(_ type: ShelfItem.ItemType) -> String {
        switch type {
        case .file: return "file"
        case .image: return "image"
        case .text: return "text"
        }
    }
}
