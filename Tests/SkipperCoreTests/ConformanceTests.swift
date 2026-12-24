import Foundation
import XCTest

@testable import SkipperCore

/// Runs `conformance/cases.json`, shared by every Skipper port (master copy: get-skipper/skipper).
final class ConformanceTests: XCTestCase {
    private struct Cases: Decodable {
        struct Normalize: Decodable { var input, expected: String }
        struct Day: Decodable {
            var cell: String
            var expected: String?
        }
        struct Merge: Decodable {
            var name: String
            var primary: [[String]]
            var references: [[[String]]]
            var expected: [String: String?]
        }
        struct Fallback: Decodable {
            var name, cache, fetch, source: String
            var failOpen: Bool
            var enabled: Bool?
        }
        struct Sync: Decodable {
            var name: String
            var primary, reference, discovered, appended: [String]
            var allowDelete: Bool
            var deletedRows: [Int]
        }
        var normalize: [Normalize]
        var dates: [Day]
        var merge: [Merge]
        var fallback: [Fallback]
        var sync: [Sync]
    }

    private func cases() throws -> Cases {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("conformance/cases.json"))
        return try JSONDecoder().decode(Cases.self, from: data)
    }

    private func config(_ sheet: String = "primary", _ references: [String] = []) -> SkipperConfig {
        var config = SkipperConfig(spreadsheetID: "sheet-id", credentials: .base64(""), sheetName: sheet)
        config.referenceSheets = references
        return config
    }

    private func api(_ tabs: [(String, [[String]])]) -> FakeAPI {
        FakeAPI(tabs.enumerated().map { ($1.0, $0, [["testId", "disabledUntil"]] + $1.1) })
    }

    private func iso(_ date: Date?) -> String? {
        date.map { ISO8601DateFormatter().string(from: $0) }
    }

    func testNormalize() throws {
        for c in try cases().normalize {
            XCTAssertEqual(TestID.normalize(c.input), c.expected)
        }
    }

    func testDates() throws {
        for c in try cases().dates {
            let entries = try fetchAll(api([("primary", [["a > t", c.cell]])]), config())
            XCTAssertEqual(iso(entries[0].disabledUntil), c.expected, c.cell)
        }
    }

    func testMerge() throws {
        for c in try cases().merge {
            let references = c.references.enumerated().map { ("ref\($0)", $1) }
            let merged = SkipperResolver(
                entries: try fetchAll(
                    api([("primary", c.primary)] + references), config("primary", references.map(\.0))))
            XCTAssertEqual(merged.entries.mapValues { iso($0) }, c.expected, c.name)
        }
    }

    func testFallback() throws {
        let path = NSTemporaryDirectory() + "skipper-conformance-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let ok = { try fetchAll(self.api([("primary", [["a > t", "2999-01-01"]])]), self.config()) }
        let down = { () throws -> [TestEntry] in throw SkipperError("API down") }

        for c in try cases().fallback {
            try? FileManager.default.removeItem(atPath: path)
            let environment = [
                "SKIPPER_CACHE_FILE": path, "SKIPPER_CACHE_TTL": "300", "SKIPPER_FAIL_OPEN": String(c.failOpen),
            ]
            if c.cache != "none" {
                let key = config(c.cache == "other-config" ? "other" : "primary")
                _ = try SkipperResolver.load(config: key, environment: environment, fetch: ok)
                if c.cache == "expired" {
                    let data = try Data(contentsOf: URL(fileURLWithPath: path))
                    var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                    saved["savedAt"] = 0
                    try JSONSerialization.data(withJSONObject: saved).write(to: URL(fileURLWithPath: path))
                }
            }
            let load = {
                try SkipperResolver.load(
                    config: self.config(), environment: environment, fetch: c.fetch == "ok" ? ok : down)
            }
            if c.source == "error" {
                XCTAssertThrowsError(try load(), c.name)
                continue
            }
            let resolver = try load()
            XCTAssertEqual(resolver.source, c.source, c.name)
            XCTAssertEqual(resolver.disabledUntil("a > t") == nil, c.enabled, c.name)
        }
    }

    func testSync() throws {
        // Swift ids are `Module > Suite > test`: prefix a module to the two-part fixture ids.
        let module = { (id: String) in id.isEmpty ? id : "m > " + id }
        for c in try cases().sync {
            let rows = { (ids: [String]) in ids.map { [module($0), ""] } }
            let api = api([("primary", rows(c.primary)), ("reference", rows(c.reference))])
            try SheetsWriter(config: config("primary", ["reference"]), allowDelete: c.allowDelete)
                .sync(api, discovered: c.discovered.map(module))
            XCTAssertEqual(api.deleted, c.deletedRows, c.name)
            XCTAssertEqual(api.appended.map { $0[0] }, c.appended.map(module), c.name)
        }
    }
}
