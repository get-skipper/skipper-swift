import SkipperCore
import SkipperXCTest
import XCTest

private struct Fake: SheetsAPI {
    func sheets() throws -> [(title: String, id: Int)] { [("main", 1)] }
    func values(sheet: String) throws -> [[String]] {
        [["testId", "disabledUntil"], ["SkipperXCTestTests > XCTestTests > testDisabled", "2099-01-01"]]
    }
    func append(sheet: String, rows: [[String]]) throws {}
    func deleteRows(sheetID: Int, rows: [Int]) throws {}
}

private let session = SkipperSession(
    environment: ["SKIPPER_CACHE_TTL": "0"],
    config: SkipperConfig(spreadsheetID: "fake", credentials: .base64(""))
) { _, _ in Fake() }

final class XCTestTests: XCTestCase {
    override func setUpWithError() throws {
        try skipIfDisabled(session: session)
    }

    /// Must be reported as skipped.
    func testDisabled() {
        XCTFail("a disabled test must not run")
    }

    func testEnabled() {
        XCTAssertEqual(skipperTestID, "SkipperXCTestTests > XCTestTests > testEnabled")
    }

    func testAsyncThrowingName() async throws {
        XCTAssertEqual(skipperTestID, "SkipperXCTestTests > XCTestTests > testAsyncThrowingName")
    }
}
