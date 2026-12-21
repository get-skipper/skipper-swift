import Foundation

/// Quarantine-debt summary emitted at the end of a run.
public struct Report: Codable, Sendable {
    public var currentlySuppressed: Int
    public var suppressedThisRun: [String]
    public var expiringThisWeek: Int
    public var reEnabledThisRun: [String]
    public var quarantineDaysDebt: Int

    public init(entries: [String: Date?], suppressed: Set<String>, reEnabled: Set<String>, now: Date = Date()) {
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
        for (title, ids) in [("Suppressed this run", suppressedThisRun), ("Re-enabled this run", reEnabledThisRun)]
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
