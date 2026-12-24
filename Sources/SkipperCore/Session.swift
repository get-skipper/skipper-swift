import Foundation

/// The state of one test process, shared by the XCTest and Swift Testing
/// integrations: fetch once, record what ran, report and sync at the end.
public final class SkipperSession: @unchecked Sendable {
    public static let shared = SkipperSession(environment: ProcessInfo.processInfo.environment)

    private let environment: Environment
    private let config: SkipperConfig?
    private let makeAPI: (SkipperConfig, _ writable: Bool) throws -> SheetsAPI
    private let lock = NSLock()
    private var resolver: SkipperResolver?
    private var fetched = false
    private var discovered: [String] = []
    private var suppressed: Set<String> = []
    private var reEnabled: Set<String> = []

    public init(
        environment: Environment,
        config: SkipperConfig? = nil,
        api: ((SkipperConfig, Bool) throws -> SheetsAPI)? = nil
    ) {
        self.environment = environment
        self.config = config ?? SkipperConfig(environment: environment)
        makeAPI = api ?? { try HTTPSheetsAPI(config: $0, writable: $1, environment: environment) }
    }

    private var syncing: Bool { environment.value("SKIPPER_MODE") == "sync" }

    /// Records `testID` and returns why it must be skipped, or `nil` to run it.
    /// Throws when the spreadsheet cannot be loaded and `SKIPPER_FAIL_OPEN=false`.
    public func skipReason(_ testID: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let config else { return nil }
        if resolver == nil {
            resolver = try SkipperResolver.load(config: config, environment: environment) {
                let entries = try fetchAll(makeAPI(config, syncing), config)
                fetched = true
                return entries
            }
        }
        discovered.append(testID)
        guard let until = resolver?.disabledUntil(testID) else {
            if (resolver?.entries[TestID.normalize(testID)] ?? nil) != nil { reEnabled.insert(testID) }
            return nil
        }
        suppressed.insert(testID)
        // The stored instant is midnight after the sheet date: show the sheet date.
        let day = ISO8601DateFormatter().string(from: until.addingTimeInterval(-86400)).prefix(10)
        return "[skipper] \(testID) disabled until \(day)"
    }

    /// Syncs (in sync mode) and reports the tests recorded since the last call.
    public func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard let config, let resolver, !discovered.isEmpty else { return }
        // Never sync from a cache or fail-open run: the sheet was not read.
        if syncing && fetched {
            do {
                let allow = environment.value("SKIPPER_SYNC_ALLOW_DELETE")?.lowercased() == "true"
                try SheetsWriter(config: config, allowDelete: allow)
                    .sync(makeAPI(config, true), discovered: discovered)
            } catch {
                alert("sync failed: \(error)")
            }
        }
        do {
            try Report(
                entries: resolver.entries, suppressed: suppressed, reEnabled: reEnabled, source: resolver.source,
                details: resolver.details, staleDays: QuarantinePolicy.days("SKIPPER_STALE_DAYS", environment)
            ).emit(environment: environment)
        } catch {
            alert("could not emit quarantine report: \(error.localizedDescription)")
        }
        discovered = []
    }
}
