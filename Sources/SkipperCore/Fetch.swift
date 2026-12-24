import Foundation

public struct TestEntry: Sendable, Equatable {
    public var testID: String
    /// Instant the test is re-enabled (midnight UTC after the sheet date); `nil` means enabled.
    public var disabledUntil: Date?
    /// 0-based row index in the sheet (0 is the header).
    public var row: Int
    /// Optional spreadsheet columns that describe a quarantine.
    public var owner: String?
    public var issue: String?
    public var reason: String?

    public init(
        testID: String, disabledUntil: Date?, row: Int = 0, owner: String? = nil, issue: String? = nil,
        reason: String? = nil
    ) {
        self.owner = owner
        self.issue = issue
        self.reason = reason
        self.testID = testID
        self.disabledUntil = disabledUntil
        self.row = row
    }
}

struct Sheet {
    var name: String
    var id: Int
    var header: [String]
    var entries: [TestEntry]
}

/// Only strict `YYYY-MM-DD`. Returns midnight UTC of the *following* day, so the
/// test stays disabled for the whole calendar day; empty means no date.
public func parseDisabledUntil(_ raw: String) throws -> Date? {
    let text = raw.trimmingCharacters(in: .whitespaces)
    if text.isEmpty { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let parts = text.split(separator: "-", omittingEmptySubsequences: false)
    if parts.map(\.count) == [4, 2, 2], text.allSatisfy({ "0123456789-".contains($0) }),
        let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
    {
        let components = DateComponents(year: year, month: month, day: day)
        // Calendar rolls 2026-02-30 over to March: accept only dates that round-trip.
        if let date = calendar.date(from: components),
            calendar.dateComponents([.year, .month, .day], from: date) == components
        {
            return calendar.date(byAdding: .day, value: 1, to: date)
        }
    }
    throw SkipperError("invalid disabledUntil \"\(text)\". Use YYYY-MM-DD.")
}

func fetchSheet(_ api: SheetsAPI, _ config: SkipperConfig, name: String, id: Int) throws -> Sheet {
    let rows = try api.values(sheet: name)
    guard let first = rows.first else { return Sheet(name: name, id: id, header: [], entries: []) }
    let header = first.map { $0.trimmingCharacters(in: .whitespaces) }
    guard let idColumn = header.firstIndex(of: config.testIDColumn) else {
        throw SkipperError("column \"\(config.testIDColumn)\" not found in sheet \"\(name)\"")
    }
    let untilColumn = header.firstIndex(of: config.disabledUntilColumn)

    let ownerColumn = header.firstIndex(of: config.ownerColumn)
    let issueColumn = header.firstIndex(of: config.issueColumn)
    let reasonColumn = header.firstIndex(of: config.reasonColumn)

    var entries: [TestEntry] = []
    for (index, row) in rows.enumerated().dropFirst() {
        let testID = idColumn < row.count ? row[idColumn].trimmingCharacters(in: .whitespaces) : ""
        if testID.isEmpty { continue }
        var until: Date?
        if let untilColumn, untilColumn < row.count {
            // A malformed cell must not poison the whole load: keep the row as enabled.
            do {
                until = try parseDisabledUntil(row[untilColumn])
            } catch {
                alert("sheet \"\(name)\" row \(index + 1): \(error) The test \"\(testID)\" is not quarantined.")
            }
        }
        let cell = { (column: Int?) -> String? in
            guard let column, column < row.count else { return nil }
            let value = row[column].trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
        entries.append(
            TestEntry(
                testID: testID, disabledUntil: until, row: index, owner: cell(ownerColumn),
                issue: cell(issueColumn), reason: cell(reasonColumn)))
    }
    return Sheet(name: name, id: id, header: header, entries: entries)
}

func fetchPrimary(_ api: SheetsAPI, _ config: SkipperConfig) throws -> (Sheet, [(title: String, id: Int)]) {
    let sheets = try api.sheets()
    let name = config.sheetName ?? sheets.first?.title ?? ""
    let id = sheets.first { $0.title == name }?.id ?? 0
    return (try fetchSheet(api, config, name: name, id: id), sheets)
}

/// The primary sheet merged with every reference sheet. A failing reference sheet
/// is skipped with a warning; a failing primary is an error.
public func fetchAll(_ api: SheetsAPI, _ config: SkipperConfig) throws -> [TestEntry] {
    let (primary, sheets) = try fetchPrimary(api, config)
    return primary.entries + fetchReferences(api, config, sheets)
}

func fetchReferences(_ api: SheetsAPI, _ config: SkipperConfig, _ sheets: [(title: String, id: Int)]) -> [TestEntry] {
    var entries: [TestEntry] = []
    for name in config.referenceSheets {
        do {
            let id = sheets.first { $0.title == name }?.id ?? 0
            entries += try fetchSheet(api, config, name: name, id: id).entries
        } catch {
            alert("cannot fetch reference sheet \"\(name)\": \(error)")
        }
    }
    return entries
}
