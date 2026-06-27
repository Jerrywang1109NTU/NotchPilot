import Foundation
import AppKit

/// Temporary drag-drop tray. Dropped files are copied into Application Support so they survive
/// even if the original is moved; the index is persisted. No auto-TTL — items stay until cleared.
@MainActor
final class FileShelfStore: ObservableObject {

    @Published private(set) var items: [ShelfItem] = []

    private let dir: URL
    private let indexURL: URL

    init() {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        dir = base.appendingPathComponent("NotchPilot/Shelf", isDirectory: true)
        indexURL = dir.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([ShelfItem].self, from: data) else { return }
        // Drop entries whose backing file vanished.
        items = decoded.filter { FileManager.default.fileExists(atPath: $0.storedPath) }
        if items.count != decoded.count { save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: indexURL) }
    }

    func add(urls: [URL]) {
        for src in urls {
            let id = UUID()
            let itemDir = dir.appendingPathComponent(id.uuidString, isDirectory: true)
            let dest = itemDir.appendingPathComponent(src.lastPathComponent)
            do {
                try FileManager.default.createDirectory(at: itemDir, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: src, to: dest)
            } catch { continue }
            let rv = try? dest.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .totalFileAllocatedSizeKey])
            let item = ShelfItem(id: id,
                                 name: src.lastPathComponent,
                                 storedPath: dest.path,
                                 addedAt: Date(),
                                 size: Int64(rv?.fileSize ?? rv?.totalFileAllocatedSize ?? 0),
                                 isDirectory: rv?.isDirectory ?? false)
            items.insert(item, at: 0)
        }
        save()
    }

    func remove(_ item: ShelfItem) {
        let itemDir = URL(fileURLWithPath: item.storedPath).deletingLastPathComponent()
        try? FileManager.default.removeItem(at: itemDir)
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        for item in items {
            let itemDir = URL(fileURLWithPath: item.storedPath).deletingLastPathComponent()
            try? FileManager.default.removeItem(at: itemDir)
        }
        items = []
        save()
    }

    func open(_ item: ShelfItem) { NSWorkspace.shared.open(item.url) }
    func reveal(_ item: ShelfItem) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
}
