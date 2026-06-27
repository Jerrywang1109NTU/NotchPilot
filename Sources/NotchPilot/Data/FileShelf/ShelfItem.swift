import Foundation

struct ShelfItem: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let storedPath: String      // absolute path inside Application Support
    let addedAt: Date
    let size: Int64
    let isDirectory: Bool

    var url: URL { URL(fileURLWithPath: storedPath) }
}
