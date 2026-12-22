#if compiler(>=6.3)
import SkipperCore
import SkipperTesting
import Testing

private struct Fake: SheetsAPI {
    static let prefix = "SkipperTestingTests > TraitTests > "
    func sheets() throws -> [(title: String, id: Int)] { [("main", 1)] }
    func values(sheet: String) throws -> [[String]] {
        [["testId", "disabledUntil"]]
            + ["disabled", "disabledParameterized", "Nested > disabled"].map { [Fake.prefix + $0, "2099-01-01"] }
    }
    func append(sheet: String, rows: [[String]]) throws {}
    func deleteRows(sheetID: Int, rows: [Int]) throws {}
}

private let session = SkipperSession(
    environment: ["SKIPPER_CACHE_TTL": "0"],
    config: SkipperConfig(spreadsheetID: "fake", credentials: .base64(""))
) { _, _ in Fake() }

/// The disabled tests must be reported as cancelled; running them fails the suite.
@Suite(.skipper, .skipper(session: session)) struct TraitTests {
    @Test func enabled() {}
    @Test("A display name does not change the ID") func disabled() { Issue.record("must not run") }
    @Test(arguments: [1, 2]) func disabledParameterized(_ n: Int) { Issue.record("must not run") }

    @Suite struct Nested {
        @Test func disabled() { Issue.record("must not run") }
    }
}
#endif
