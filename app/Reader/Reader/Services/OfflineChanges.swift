import Foundation

/// A read or saved state the user set while offline, waiting to reach the
/// backend. A field is nil when that state wasn't changed.
nonisolated struct OfflineChange: Codable, Equatable, Sendable {
    var isRead: Bool?
    var isBookmarked: Bool?

    var isEmpty: Bool { isRead == nil && isBookmarked == nil }
}

/// Keeps the waiting changes on disk, by article id, so they survive the
/// app being closed before the network comes back.
///
/// This is the only copy of those changes until they are sent, so the file
/// lives in Application Support, which the system doesn't clear, and not in
/// Caches with the saved replies.
nonisolated struct OfflineChangeStore: Sendable {
    let file: URL

    static let shared: OfflineChangeStore = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return OfflineChangeStore(file: support.appendingPathComponent("OfflineChanges.json"))
    }()

    func load() -> [Int: OfflineChange] {
        guard let data = try? Data(contentsOf: file),
              let changes = try? JSONDecoder().decode([Int: OfflineChange].self, from: data) else { return [:] }
        return changes
    }

    func save(_ changes: [Int: OfflineChange]) {
        if changes.isEmpty {
            try? FileManager.default.removeItem(at: file)
            return
        }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(changes).write(to: file, options: .atomic)
        } catch {
            // The changes stay in memory and are written on the next one.
        }
    }
}

extension Dictionary where Key == Int, Value == OfflineChange {
    /// Records a state for these articles. The latest state for a field
    /// replaces an earlier one, so a queue never holds two for one article.
    mutating func record(articleIds: [Int], isRead: Bool? = nil, isBookmarked: Bool? = nil) {
        for id in articleIds {
            var change = self[id] ?? OfflineChange()
            if let isRead { change.isRead = isRead }
            if let isBookmarked { change.isBookmarked = isBookmarked }
            self[id] = change
        }
    }

    /// Forgets a waiting state, once the backend has a newer one.
    mutating func forget(articleIds: [Int], read: Bool = false, bookmark: Bool = false) {
        for id in articleIds {
            guard var change = self[id] else { continue }
            if read { change.isRead = nil }
            if bookmark { change.isBookmarked = nil }
            self[id] = change.isEmpty ? nil : change
        }
    }

    /// What is left of `sent` after a sync that returned `remaining`,
    /// keeping anything the user changed while the sync ran.
    func merging(sent: [Int: OfflineChange], remaining: [Int: OfflineChange]) -> [Int: OfflineChange] {
        var merged = self
        for (id, change) in sent where merged[id] == change {
            merged[id] = remaining[id]
        }
        return merged
    }
}
