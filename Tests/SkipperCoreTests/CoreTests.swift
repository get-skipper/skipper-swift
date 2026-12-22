import Foundation
import SkipperXCTest
import Crypto
import XCTest
import _CryptoExtras

@testable import SkipperCore

final class FakeAPI: SheetsAPI {
    var tabs: [(title: String, id: Int, rows: [[String]])]
    var appended: [[String]] = []
    var deleted: [Int] = []
    var failing = false
    /// Replaces the rows of the first tab after the next read, like a concurrent job.
    var nextRows: [[String]]?

    init(_ tabs: [(title: String, id: Int, rows: [[String]])]) { self.tabs = tabs }

    func sheets() throws -> [(title: String, id: Int)] {
        if failing { throw SkipperError("boom") }
        return tabs.map { ($0.title, $0.id) }
    }
    func values(sheet: String) throws -> [[String]] {
        guard let index = tabs.firstIndex(where: { $0.title == sheet }) else { throw SkipperError("no sheet") }
        let rows = tabs[index].rows
        if let next = nextRows {
            tabs[index].rows = next
            nextRows = nil
        }
        return rows
    }
    func append(sheet: String, rows: [[String]]) throws { appended += rows }
    func deleteRows(sheetID: Int, rows: [Int]) throws { deleted += rows }
}

let config = SkipperConfig(spreadsheetID: "sid", credentials: .base64(""))

final class CoreTests: SkipperTestCase {
    var directory: URL!
    var environment: Environment = [:]

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        environment = ["SKIPPER_CACHE_FILE": directory.appendingPathComponent("cache.json").path]
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testDisabledUntilCoversTheWholeDay() throws {
        XCTAssertEqual(try parseDisabledUntil(" 2026-04-01 "), ISO8601DateFormatter().date(from: "2026-04-02T00:00:00Z"))
        XCTAssertNil(try parseDisabledUntil("  "))
        for bad in ["2026-4-01", "01/04/2026", "2026-02-30", "2026-04-01T00:00:00", "soon"] {
            XCTAssertThrowsError(try parseDisabledUntil(bad), bad)
        }
    }

    func testTypeParts() {
        XCTAssertEqual(TestID.typeParts("App.Outer.Inner"), ["App", "Outer", "Inner"])
        XCTAssertEqual(TestID.typeParts("App.(unknown context at $1a2).Secret"), ["App", "Secret"])
        XCTAssertEqual(TestID.typeParts("App.Box<Swift.Int>"), ["App", "Box"])
    }

    func testSwiftTestingID() {
        XCTAssertEqual(TestID.swiftTesting("App.Outer/Inner/works(_:)/S.swift:17:30"), "App > Outer > Inner > works")
        XCTAssertEqual(TestID.swiftTesting("App.free()/S.swift:1:2"), "App > free")
    }

    func testMergesReferenceSheetsKeepingTheLatestDate() throws {
        let api = FakeAPI([
            ("main", 1, [[" testId ", "disabledUntil"], ["A > B > one", "2099-01-01"], ["", "2099-01-01"], ["A > B > two", "nope"]]),
            ("ref", 2, [["testId", "disabledUntil"], ["a > b >  TWO", "2099-06-01"], ["A > B > one", "2020-01-01"]]),
        ])
        var merged = config
        merged.referenceSheets = ["ref", "missing"]
        let resolver = SkipperResolver(entries: try fetchAll(api, merged))
        XCTAssertEqual(resolver.entries.count, 2)
        XCTAssertNotNil(resolver.disabledUntil("a > b > one"))
        XCTAssertNotNil(resolver.disabledUntil("A > B > two"))
        XCTAssertNil(resolver.disabledUntil("A > B > other"))
    }

    func testFallsBackToTheCacheThenFailsOpenOrClosed() throws {
        let entries = [TestEntry(testID: "x > y > z", disabledUntil: .distantFuture)]
        let fail = { () throws -> [TestEntry] in throw SkipperError("boom") }
        _ = try SkipperResolver.load(config: config, environment: environment) { entries }

        let cached = try SkipperResolver.load(config: config, environment: environment, fetch: fail)
        XCTAssertNotNil(cached.disabledUntil("x > y > z"))

        var other = config
        other.sheetName = "B"
        XCTAssertNil(try SkipperResolver.load(config: other, environment: environment, fetch: fail).disabledUntil("x > y > z"))

        environment["SKIPPER_FAIL_OPEN"] = "false"
        environment["SKIPPER_CACHE_TTL"] = "0"
        XCTAssertThrowsError(try SkipperResolver.load(config: config, environment: environment, fetch: fail))
    }

    private func sheet() -> FakeAPI {
        FakeAPI([("main", 42, [
            ["notes", "testId", "disabledUntil"],
            ["", "M > S > kept", "2099-01-01"],
            ["", "", ""],
            ["", "M > S > gone", ""],
            ["", "malformed", ""],
            ["", "M > Other > untouched", ""],
        ])])
    }

    func testSyncAppendsAndOnlyPrunesWhenAllowed() throws {
        let api = sheet()
        try SheetsWriter(config: config, allowDelete: false)
            .sync(api, discovered: ["M > S > Kept", "M > S > new", "M > S > NEW"])
        XCTAssertEqual(api.appended, [["", "M > S > new", ""]])
        XCTAssertEqual(api.deleted, [])

        let pruning = sheet()
        try SheetsWriter(config: config, allowDelete: true).sync(pruning, discovered: ["M > S > kept"])
        XCTAssertEqual(pruning.deleted, [3])
    }

    func testSyncDeletesByTheRowIndexOfTheFreshRead() throws {
        let api = FakeAPI([("main", 1, [["testId"], ["M > S > gone"]])])
        api.nextRows = [["testId"], ["M > S > kept"], ["M > S > gone"]]
        try SheetsWriter(config: config, allowDelete: true).sync(api, discovered: ["M > S > kept"])
        XCTAssertEqual(api.deleted, [2])
        XCTAssertEqual(api.appended, [])
    }

    func testSessionSkipsReportsAndSyncs() throws {
        let api = FakeAPI([("main", 1, [["testId", "disabledUntil"], ["M > S > off", "2099-04-01"]])])
        environment["SKIPPER_MODE"] = "sync"
        environment["GITHUB_STEP_SUMMARY"] = directory.appendingPathComponent("summary.md").path
        let session = SkipperSession(environment: environment, config: config) { _, _ in api }

        XCTAssertEqual(try session.skipReason("M > S > off"), "[skipper] M > S > off disabled until 2099-04-01")
        XCTAssertNil(try session.skipReason("M > S > on"))
        session.finish()

        XCTAssertEqual(api.appended, [["M > S > on", ""]])
        let summary = try String(contentsOfFile: environment["GITHUB_STEP_SUMMARY"]!, encoding: .utf8)
        XCTAssertTrue(summary.contains("- `M > S > off`"))
    }

    func testSessionNeverSyncsWithoutHavingReadTheSheet() throws {
        let api = FakeAPI([("main", 1, [["testId"]])])
        api.failing = true
        environment["SKIPPER_MODE"] = "sync"
        environment["GITHUB_STEP_SUMMARY"] = directory.appendingPathComponent("summary.md").path
        let session = SkipperSession(environment: environment, config: config) { _, _ in api }
        XCTAssertNil(try session.skipReason("M > S > t"))
        api.failing = false
        session.finish()
        XCTAssertEqual(api.appended, [])
    }

    func testUnconfiguredRunsEverything() throws {
        XCTAssertNil(try SkipperSession(environment: [:]).skipReason("M > S > t"))
    }

    func testAssertionIsASignedJWT() throws {
        let key = try _RSA.Signing.PrivateKey(keySize: .bits2048)
        let jwt = try HTTPSheetsAPI.assertion(
            email: "a@b", keyID: "k", privateKey: key.pemRepresentation, scope: "s", audience: "u",
            now: Date(timeIntervalSince1970: 0))
        let parts = jwt.split(separator: ".").map(String.init)
        XCTAssertEqual(parts.count, 3)
        var signature = parts[2].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        signature += String(repeating: "=", count: (4 - signature.count % 4) % 4)
        XCTAssertTrue(
            key.publicKey.isValidSignature(
                .init(rawRepresentation: Data(base64Encoded: signature)!),
                for: SHA256.hash(data: Data((parts[0] + "." + parts[1]).utf8)),
                padding: .insecurePKCS1v1_5))
    }
}
