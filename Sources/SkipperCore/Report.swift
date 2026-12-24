import Foundation

/// Quarantine-debt summary emitted at the end of a run.
public struct Report: Codable, Sendable {
    public var currentlySuppressed: Int
    public var suppressedThisRun: [String]
    public var expiringThisWeek: Int
    public var reEnabledThisRun: [String]
    public var quarantineDaysDebt: Int
    /// Where the skip list came from: `api`, `cache` or `fail-open`.
    public var source: String?
    /// Suppressed tests with their optional columns.
    public var tests: [SuppressedTest]
    /// Tests that run again from today.
    public var expiredToday: [String]
    /// Tests expired more than `staleDays` days ago.
    public var stale: [String]

    public struct SuppressedTest: Codable, Sendable {
        public var testId: String
        /// Last disabled day, `YYYY-MM-DD`.
        public var disabledUntil: String
        public var owner: String?
        public var issue: String?
        public var reason: String?
    }

    public init(
        entries: [String: Date?], suppressed: Set<String>, reEnabled: Set<String>, now: Date = Date(),
        source: String? = nil, details: [String: TestDetails] = [:], staleDays: Int? = nil
    ) {
        self.source = source
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withFullDate]
        tests = entries.compactMap { id, until -> SuppressedTest? in
            guard let until, until > now else { return nil }
            let columns = details[id]
            return SuppressedTest(
                testId: id, disabledUntil: format.string(from: until.addingTimeInterval(-86400)),
                owner: columns?.owner, issue: columns?.issue, reason: columns?.reason)
        }.sorted { $0.testId < $1.testId }
        // Days since a test was enabled again, 0 on the first day.
        let ages = entries.compactMap { id, until -> (id: String, age: Int)? in
            guard let until, until <= now else { return nil }
            return (id, QuarantinePolicy.day(now) - QuarantinePolicy.day(until))
        }
        expiredToday = ages.filter { $0.age == 0 }.map(\.id).sorted()
        stale = ages.filter { staleDays != nil && $0.age > staleDays! }.map(\.id).sorted()

        let active = entries.values.compactMap { $0 }.filter { $0 > now }
        currentlySuppressed = active.count
        suppressedThisRun = suppressed.sorted()
        expiringThisWeek = active.filter { $0.timeIntervalSince(now) <= 7 * 86400 }.count
        reEnabledThisRun = reEnabled.sorted()
        quarantineDaysDebt = active.reduce(0) { $0 + Int($1.timeIntervalSince(now) / 86400) }
    }

    public var markdown: String {
        var text = """
            ## Skipper Quarantine Report

            | Metric | Value |
            |--------|-------|
            | Currently suppressed | \(currentlySuppressed) |
            | Suppressed this run | \(suppressedThisRun.count) |
            | Expiring this week | \(expiringThisWeek) |
            | Re-enabled this run | \(reEnabledThisRun.count) |
            | Quarantine-days debt | \(quarantineDaysDebt) |


            """
        if let source {
            text += "\(source == "api" ? "" : "⚠️ ")Skip list source: `\(source)`\n\n"
        }
        let described = tests.compactMap { test -> String? in
            let extra = [test.owner, test.reason, test.issue].compactMap { $0 }
            if extra.isEmpty { return nil }
            return "- `\(test.testId)` until \(test.disabledUntil) · \(extra.joined(separator: " · "))\n"
        }
        if !described.isEmpty {
            text += "### Quarantined\n\n" + described.joined() + "\n"
        }
        for (title, ids) in [("Stale", stale), ("Suppressed this run", suppressedThisRun), ("Re-enabled this run", reEnabledThisRun)]
        where !ids.isEmpty {
            text += "### \(title)\n\n" + ids.map { "- `\($0)`\n" }.joined() + "\n"
        }
        return text
    }

    /// Appends to `$GITHUB_STEP_SUMMARY` (else prints) and writes `skipper-report.json`.
    func emit(environment: Environment) throws {
        if let path = environment.value("GITHUB_STEP_SUMMARY") {
            if !FileManager.default.fileExists(atPath: path) {
                FileManager.default.createFile(atPath: path, contents: nil)
            }
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(markdown.utf8))
        } else {
            print(markdown)
        }
        try JSONEncoder().encode(self).write(to: URL(fileURLWithPath: defaultPath("skipper-report.json")))
    }
}
