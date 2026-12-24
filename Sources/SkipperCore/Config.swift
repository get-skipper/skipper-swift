import Foundation

public typealias Environment = [String: String]

public struct SkipperError: Error, CustomStringConvertible, Sendable {
    public let description: String
    public init(_ message: String) { description = "[skipper] " + message }
}

public enum Credentials: Sendable {
    case file(String)
    case base64(String)

    func json() throws -> Data {
        switch self {
        case .file(let path):
            guard let data = FileManager.default.contents(atPath: path) else {
                throw SkipperError("cannot read credentials file \(path)")
            }
            return data
        case .base64(let encoded):
            guard let data = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw SkipperError("GOOGLE_CREDS_B64 is not valid base64")
            }
            return data
        }
    }
}

public struct SkipperConfig: Sendable {
    public var spreadsheetID: String
    public var credentials: Credentials
    /// Primary sheet; `nil` means the first sheet of the spreadsheet.
    public var sheetName: String?
    /// Extra read-only sheets merged into the primary (latest date wins).
    public var referenceSheets: [String] = []
    public var testIDColumn = "testId"
    public var disabledUntilColumn = "disabledUntil"
    /// Headers of the optional columns shown in the quarantine report.
    public var ownerColumn = "owner"
    public var issueColumn = "issue"
    public var reasonColumn = "reason"

    public init(spreadsheetID: String, credentials: Credentials, sheetName: String? = nil) {
        self.spreadsheetID = spreadsheetID
        self.credentials = credentials
        self.sheetName = sheetName
    }

    /// `nil` when Skipper is not configured.
    public init?(environment: Environment) {
        guard let id = environment.value("SKIPPER_SPREADSHEET_ID") else { return nil }
        let credentials: Credentials
        if let path = environment.value("SKIPPER_CREDENTIALS_FILE") {
            credentials = .file(path)
        } else if let encoded = environment.value("GOOGLE_CREDS_B64") {
            credentials = .base64(encoded)
        } else if environment.value("SKIPPER_ACCESS_TOKEN") != nil {
            credentials = .base64("") // the token replaces the key, which is never read
        } else {
            return nil
        }
        self.init(spreadsheetID: id, credentials: credentials, sheetName: environment.value("SKIPPER_SHEET_NAME"))
        referenceSheets = (environment.value("SKIPPER_REFERENCE_SHEETS") ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Identifies the data source; the disk cache is only used for a matching key.
    var cacheKey: String {
        ([spreadsheetID, sheetName ?? ""] + referenceSheets).joined(separator: "\u{1F}")
    }
}

extension Environment {
    /// The value, unless missing or blank.
    func value(_ key: String) -> String? {
        guard let v = self[key], !v.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return v
    }
}
