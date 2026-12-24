import Foundation

/// Decides whether a test runs. Tests not in the spreadsheet always run.
public struct SkipperResolver: Sendable {
    /// Normalized test ID → re-enable instant (`nil`: listed, no date).
    public private(set) var entries: [String: Date?]
    /// Normalized test ID → the optional columns of its row.
    public private(set) var details: [String: TestDetails] = [:]
    /// `api`, `cache` or `fail-open`; `nil` when built from entries directly.
    public private(set) var source: String?

    public init(entries: [TestEntry]) {
        // On duplicates the latest date wins, and a date beats no date.
        var merged: [String: Date?] = [:]
        for entry in entries {
            let key = TestID.normalize(entry.testID)
            let current = merged[key] ?? nil
            let latest = [current, entry.disabledUntil].compactMap { $0 }.max()
            // The optional columns follow the row that supplies the date.
            if merged[key] == nil || latest != current {
                details[key] = TestDetails(owner: entry.owner, issue: entry.issue, reason: entry.reason)
            }
            merged[key] = .some(latest)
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
        var details: [String: TestDetails]?
    }

    /// Fetches with `fetch`; on failure falls back to the disk cache, then to
    /// running every test unless `SKIPPER_FAIL_OPEN=false`.
    public static func load(config: SkipperConfig, environment: Environment, fetch: () throws -> [TestEntry]) throws
        -> SkipperResolver
    {
        let resolver = try fetchOrFallBack(config: config, environment: environment, fetch: fetch)
        // After the fallbacks: a policy failure must not turn into one of them.
        try QuarantinePolicy.checkMaxQuarantine(resolver.entries, environment)
        return resolver
    }

    private static func fetchOrFallBack(
        config: SkipperConfig, environment: Environment, fetch: () throws -> [TestEntry]
    ) throws -> SkipperResolver {
        let path = environment.value("SKIPPER_CACHE_FILE") ?? defaultPath(".skipper-cache.json")
        let ttl = environment.value("SKIPPER_CACHE_TTL").flatMap { Int($0) } ?? 300
        do {
            var resolver = SkipperResolver(entries: try fetch())
            resolver.source = "api"
            if ttl > 0 {
                let cache = DiskCache(
                    key: config.cacheKey, savedAt: Date(), entries: resolver.entries, details: resolver.details)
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
                resolver.details = cache.details ?? [:]
                resolver.source = "cache"
                return resolver
            }
            if environment.value("SKIPPER_FAIL_OPEN")?.lowercased() == "false" { throw error }
            alert("spreadsheet could not be loaded (\(error)) and no valid cache — running all tests (fail-open)")
            var resolver = SkipperResolver(entries: [])
            resolver.source = "fail-open"
            return resolver
        }
    }
}

public struct TestDetails: Codable, Sendable, Equatable {
    public var owner: String?
    public var issue: String?
    public var reason: String?
}

/// `name` in the working directory, or in the temporary one when that is not
/// writable (the working directory of a test process in the iOS simulator is `/`).
func defaultPath(_ name: String) -> String {
    let manager = FileManager.default
    if manager.isWritableFile(atPath: manager.currentDirectoryPath) { return name }
    return manager.temporaryDirectory.appendingPathComponent(name).path
}
