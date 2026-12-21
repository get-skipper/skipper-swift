import Crypto
import Foundation
import _CryptoExtras

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The four Google Sheets v4 calls Skipper needs; tests provide an in-memory fake.
public protocol SheetsAPI {
    /// Sheet titles and ids, in spreadsheet order.
    func sheets() throws -> [(title: String, id: Int)]
    func values(sheet: String) throws -> [[String]]
    func append(sheet: String, rows: [[String]]) throws
    /// Deletes rows by 0-based index, in the order given.
    func deleteRows(sheetID: Int, rows: [Int]) throws
}

/// Sheets API over HTTPS with a service-account JWT (or `SKIPPER_ACCESS_TOKEN`).
/// Blocking: XCTest set-up and teardown hooks are synchronous.
public final class HTTPSheetsAPI: SheetsAPI {
    private struct Account: Decodable {
        var client_email: String
        var private_key: String
        var private_key_id: String?
        var token_uri: String?
    }

    private let base: String
    private let scope: String
    private let account: Account?
    private var token: String?

    public init(config: SkipperConfig, writable: Bool, environment: Environment) throws {
        base = "https://sheets.googleapis.com/v4/spreadsheets/" + Self.encode(config.spreadsheetID)
        scope = "https://www.googleapis.com/auth/spreadsheets" + (writable ? "" : ".readonly")
        token = environment.value("SKIPPER_ACCESS_TOKEN")
        account = token == nil ? try JSONDecoder().decode(Account.self, from: config.credentials.json()) : nil
    }

    public func sheets() throws -> [(title: String, id: Int)] {
        let json = try call("GET", base)
        return (json["sheets"] as? [[String: Any]] ?? []).compactMap { sheet in
            guard let properties = sheet["properties"] as? [String: Any],
                let title = properties["title"] as? String
            else { return nil }
            return (title, properties["sheetId"] as? Int ?? 0)
        }
    }

    public func values(sheet: String) throws -> [[String]] {
        let json = try call("GET", "\(base)/values/\(Self.encode(sheet))")
        return (json["values"] as? [[Any]] ?? []).map { row in row.map { "\($0)" } }
    }

    public func append(sheet: String, rows: [[String]]) throws {
        try call("POST", "\(base)/values/\(Self.encode(sheet)):append?valueInputOption=RAW", body: ["values": rows])
    }

    public func deleteRows(sheetID: Int, rows: [Int]) throws {
        let requests = rows.map { row in
            ["deleteDimension": ["range": ["sheetId": sheetID, "dimension": "ROWS", "startIndex": row, "endIndex": row + 1]]]
        }
        try call("POST", "\(base):batchUpdate", body: ["requests": requests])
    }

    static func encode(_ segment: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        return segment.addingPercentEncoding(withAllowedCharacters: unreserved) ?? segment
    }

    private func accessToken() throws -> String {
        if let token { return token }
        guard let account else { throw SkipperError("no credentials") }
        let uri = account.token_uri ?? "https://oauth2.googleapis.com/token"
        let assertion = try Self.assertion(
            email: account.client_email, keyID: account.private_key_id, privateKey: account.private_key,
            scope: scope, audience: uri, now: Date())
        var request = try request("POST", uri)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(
            "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=\(assertion)".utf8)
        guard let fresh = try send(request)["access_token"] as? String else {
            throw SkipperError("token response without access_token")
        }
        token = fresh
        return fresh
    }

    static func assertion(email: String, keyID: String?, privateKey: String, scope: String, audience: String, now: Date)
        throws -> String
    {
        var header = ["alg": "RS256", "typ": "JWT"]
        header["kid"] = keyID
        let issued = Int(now.timeIntervalSince1970)
        let claims: [String: Any] = ["iss": email, "scope": scope, "aud": audience, "iat": issued, "exp": issued + 3600]
        let unsigned = try [header as [String: Any], claims]
            .map { base64URL(try JSONSerialization.data(withJSONObject: $0, options: .sortedKeys)) }
            .joined(separator: ".")
        let key = try _RSA.Signing.PrivateKey(pemRepresentation: privateKey)
        let signature = try key.signature(for: SHA256.hash(data: Data(unsigned.utf8)), padding: .insecurePKCS1v1_5)
        return unsigned + "." + base64URL(signature.rawRepresentation)
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func request(_ method: String, _ url: String) throws -> URLRequest {
        guard let parsed = URL(string: url) else { throw SkipperError("invalid URL \(url)") }
        var request = URLRequest(url: parsed, timeoutInterval: 30)
        request.httpMethod = method
        return request
    }

    @discardableResult
    private func call(_ method: String, _ url: String, body: [String: Any]? = nil) throws -> [String: Any] {
        var request = try request(method, url)
        request.setValue("Bearer \(try accessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return try send(request)
    }

    private func send(_ request: URLRequest) throws -> [String: Any] {
        final class Box: @unchecked Sendable {
            var result: Result<(Data, Int), Error> = .failure(SkipperError("no response"))
        }
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error {
                box.result = .failure(error)
            } else {
                box.result = .success((data ?? Data(), (response as? HTTPURLResponse)?.statusCode ?? 0))
            }
            done.signal()
        }.resume()
        done.wait()
        let (data, status) = try box.result.get()
        guard (200..<300).contains(status) else {
            throw SkipperError("HTTP \(status) from \(request.url?.host ?? "?")")
        }
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}
