import Foundation
import CryptoKit

/// Keeps the last good reply to each GET on disk, so the iOS app can show
/// the lists and articles it has already loaded when there is no network.
///
/// Replies are stored as the backend sent them and decoded the usual way
/// when read back, so a saved copy can't drift from the models. The files
/// live in Caches: the system may clear them, and nothing here is the only
/// copy of anything.
nonisolated struct OfflineResponseCache: Sendable {
    /// Replies older than this are dropped by `prune()`.
    static let maxAge: TimeInterval = 14 * 24 * 60 * 60

    let directory: URL

    /// The app's cache, under Caches/OfflineResponses.
    static let shared: OfflineResponseCache = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return OfflineResponseCache(directory: caches.appendingPathComponent("OfflineResponses", isDirectory: true))
    }()

    /// Paths that are never saved: health says nothing offline, search and
    /// chat are per question, and a saved digest would pass for today's.
    static func isCacheable(path: String) -> Bool {
        let skipped = ["/status", "/search", "/digest", "/admin"]
        if skipped.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return false }
        return !path.hasSuffix("/chat")
    }

    private func file(for url: URL) -> URL {
        // Path and query name the reply; the host doesn't matter.
        var key = url.path
        if let query = url.query { key += "?" + query }
        let digest = SHA256.hash(data: Data(key.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name + ".json")
    }

    func store(_ data: Data, for url: URL) {
        guard Self.isCacheable(path: url.path) else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: file(for: url), options: .atomic)
        } catch {
            // A reply that can't be saved only means no offline copy.
        }
    }

    func data(for url: URL) -> Data? {
        guard Self.isCacheable(path: url.path) else { return nil }
        return try? Data(contentsOf: file(for: url))
    }

    /// Whether a reply saved within `age` is on disk.
    func hasData(for url: URL, newerThan age: TimeInterval, now: Date = Date()) -> Bool {
        guard Self.isCacheable(path: url.path) else { return false }
        let values = try? file(for: url).resourceValues(forKeys: [.contentModificationDateKey])
        guard let modified = values?.contentModificationDate else { return false }
        return now.timeIntervalSince(modified) <= age
    }

    /// Removes replies older than `maxAge`.
    func prune(now: Date = Date()) {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: directory,
                                                           includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, now.timeIntervalSince(modified) > Self.maxAge {
                try? manager.removeItem(at: file)
            }
        }
    }

    /// Removes everything, at sign-out.
    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
