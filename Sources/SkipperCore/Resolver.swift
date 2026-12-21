import Foundation

/// Decides whether a test runs. Tests not in the spreadsheet always run.
public struct SkipperResolver: Sendable {
    /// Normalized test ID → re-enable instant (`nil`: listed, no date).
    public private(set) var entries: [String: Date?]

    public init(entries: [TestEntry]) {
        // On duplicates the latest date wins, and a date beats no date.
        var merged: [String: Date?] = [:]
        for entry in entries {
            let key = TestID.normalize(entry.testID)
            let current = merged[key] ?? nil
            merged[key] = .some([current, entry.disabledUntil].compactMap { $0 }.max())
        }
        self.entries = merged
    }

    /// The instant the test is re-enabled, only while it is disabled.
    public func disabledUntil(_ testID: String, now: Date = Date()) -> Date? {
        guard let until = entries[TestID.normalize(testID)] ?? nil, until > now else { return nil }
        return until
    }

    private struct DiskCache: Codable {
        var key: String
        var savedAt: Date
        var entries: [String: Date?]
    }

    /// Fetches with `fetch`; on failure falls back to the disk cache, then to
    /// running every test unless `SKIPPER_FAIL_OPEN=false`.
    public static func load(config: SkipperConfig, environment: Environment, fetch: () throws -> [TestEntry]) throws
        -> SkipperResolver
    {
        let path = environment.value("SKIPPER_CACHE_FILE") ?? defaultPath(".skipper-cache.json")
        let ttl = environment.value("SKIPPER_CACHE_TTL").flatMap { Int($0) } ?? 300
        do {
            let resolver = SkipperResolver(entries: try fetch())
            if ttl > 0 {
                let cache = DiskCache(key: config.cacheKey, savedAt: Date(), entries: resolver.entries)
                do {
                    try JSONEncoder().encode(cache).write(to: URL(fileURLWithPath: path))
                } catch {
                    alert("could not write cache file \(path): \(error.localizedDescription)")
                }
            }
            return resolver
        } catch {
            if ttl > 0, let data = FileManager.default.contents(atPath: path),
                let cache = try? JSONDecoder().decode(DiskCache.self, from: data),
                cache.key == config.cacheKey, Date().timeIntervalSince(cache.savedAt) <= Double(ttl)
            {
                alert("spreadsheet could not be loaded (\(error)), using on-disk cache \(path)")
                var resolver = SkipperResolver(entries: [])
                resolver.entries = cache.entries
                return resolver
            }
            if environment.value("SKIPPER_FAIL_OPEN")?.lowercased() == "false" { throw error }
            alert("spreadsheet could not be loaded (\(error)) and no valid cache — running all tests (fail-open)")
            return SkipperResolver(entries: [])
        }
    }
}

/// `name` in the working directory, or in the temporary one when that is not
/// writable (the working directory of a test process in the iOS simulator is `/`).
func defaultPath(_ name: String) -> String {
    let manager = FileManager.default
    if manager.isWritableFile(atPath: manager.currentDirectoryPath) { return name }
    return manager.temporaryDirectory.appendingPathComponent(name).path
}
