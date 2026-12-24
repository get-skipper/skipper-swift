import Foundation

/// Adds discovered tests to the primary sheet. With `SKIPPER_SYNC_ALLOW_DELETE=true`
/// it also deletes rows of the same `Module > Suite` that were not discovered.
/// Existing rows are never modified.
public struct SheetsWriter {
    let config: SkipperConfig
    let allowDelete: Bool

    public init(config: SkipperConfig, allowDelete: Bool) {
        self.config = config
        self.allowDelete = allowDelete
    }

    private struct Plan {
        var sheet: Sheet
        var rows: [[String]]
        var deletions: [Int]
    }

    public func sync(_ api: SheetsAPI, discovered: [String]) throws {
        let first = try plan(api, discovered, announce: true)
        if first.rows.isEmpty && first.deletions.isEmpty { return }
        // Another job may have changed the sheet: recompute from a fresh read before writing.
        let fresh = try plan(api, discovered, announce: false)
        if !fresh.deletions.isEmpty {
            // Bottom-up, so earlier indexes stay valid.
            try api.deleteRows(sheetID: fresh.sheet.id, rows: fresh.deletions.sorted(by: >))
        }
        if !fresh.rows.isEmpty {
            try api.append(sheet: fresh.sheet.name, rows: fresh.rows)
        }
    }

    private static func suite(_ normalized: String) -> String? {
        let parts = normalized.components(separatedBy: " > ")
        return parts.count < 3 ? nil : parts.dropLast().joined(separator: " > ")
    }

    private func plan(_ api: SheetsAPI, _ discovered: [String], announce: Bool) throws -> Plan {
        let (sheet, sheets) = try fetchPrimary(api, config)
        guard let idColumn = sheet.header.firstIndex(of: config.testIDColumn) else {
            throw SkipperError("column \"\(config.testIDColumn)\" not found in sheet \"\(sheet.name)\"")
        }
        let found = Set(discovered.map(TestID.normalize))
        let suites = Set(found.compactMap(Self.suite))
        // An id listed in a reference sheet is not appended.
        let listed = sheet.entries + fetchReferences(api, config, sheets)
        var known = Set(listed.map { TestID.normalize($0.testID) })

        var rows: [[String]] = []
        for id in discovered where known.insert(TestID.normalize(id)).inserted {
            var row = [String](repeating: "", count: sheet.header.count)
            row[idColumn] = id
            rows.append(row)
        }

        var deletions = sheet.entries.compactMap { entry -> Int? in
            let id = TestID.normalize(entry.testID)
            guard let suite = Self.suite(id), suites.contains(suite), !found.contains(id) else { return nil }
            return entry.row
        }
        if !deletions.isEmpty && !allowDelete {
            if announce {
                alert("\(deletions.count) orphaned row(s) found but not deleted. Set SKIPPER_SYNC_ALLOW_DELETE=true to prune them.")
            }
            deletions = []
        }
        return Plan(sheet: sheet, rows: rows, deletions: deletions)
    }
}
