import XCTest

@testable import SkipperCore

final class PolicyTests: XCTestCase {
    /// The instant a test disabled through today + `days` runs again.
    private func enabledAt(_ days: Int) -> Date {
        Date(timeIntervalSince1970: Double((QuarantinePolicy.day(Date()) + days + 1) * 86400))
    }

    func testReportKeepsSourceAndColumnsThroughTheDiskCache() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: file) }
        let environment = ["SKIPPER_CACHE_FILE": file]
        let config = SkipperConfig(spreadsheetID: "x", credentials: .base64(""))
        _ = try SkipperResolver.load(config: config, environment: environment) {
            [
                TestEntry(testID: "a", disabledUntil: self.enabledAt(2), owner: "ann"),
                TestEntry(testID: "today", disabledUntil: self.enabledAt(-1)),
                TestEntry(testID: "old", disabledUntil: self.enabledAt(-40)),
            ]
        }
        let cached = try SkipperResolver.load(config: config, environment: environment) {
            throw SkipperError("boom")
        }

        let report = Report(
            entries: cached.entries, suppressed: [], reEnabled: [], source: cached.source,
            details: cached.details, staleDays: 30)

        XCTAssertEqual(report.source, "cache")
        XCTAssertEqual(report.tests.map(\.testId), ["a"])
        XCTAssertEqual(report.tests.first?.owner, "ann")
        XCTAssertEqual(report.expiredToday, ["today"])
        XCTAssertEqual(report.stale, ["old"])
        XCTAssertTrue(report.markdown.contains("⚠️ Skip list source: `cache`"))
    }

    func testMaxQuarantineFailsTheLoadOnlyWhenAsked() throws {
        let config = SkipperConfig(spreadsheetID: "x", credentials: .base64(""))
        var environment = ["SKIPPER_CACHE_TTL": "0", "SKIPPER_MAX_QUARANTINE_DAYS": "10"]
        let fetch = {
            [
                TestEntry(testID: "ok", disabledUntil: self.enabledAt(10)),
                TestEntry(testID: "long", disabledUntil: self.enabledAt(11)),
            ]
        }
        XCTAssertNoThrow(try SkipperResolver.load(config: config, environment: environment, fetch: fetch))

        environment["SKIPPER_MAX_QUARANTINE_FAIL"] = "true"
        XCTAssertThrowsError(try SkipperResolver.load(config: config, environment: environment, fetch: fetch)) {
            XCTAssertTrue("\($0)".hasSuffix(": long"), "\($0)")
        }
    }
}
