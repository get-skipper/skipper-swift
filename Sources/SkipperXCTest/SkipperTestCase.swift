import Foundation
import SkipperCore
import XCTest

/// Base class for XCTest and XCUITest cases gated by Skipper.
/// Overrides of `setUpWithError` must call `super`.
open class SkipperTestCase: XCTestCase {
    open override func setUpWithError() throws {
        try super.setUpWithError()
        try skipIfDisabled()
    }
}

extension XCTestCase {
    /// Throws `XCTSkip` when the running test is disabled. For classes that cannot
    /// inherit from `SkipperTestCase`.
    public func skipIfDisabled(session: SkipperSession = .shared) throws {
        SkipperObserver.shared.watch(session)
        if let reason = try session.skipReason(skipperTestID) {
            throw XCTSkip(reason)
        }
    }

    /// `Module > Class > method`.
    public var skipperTestID: String {
        TestID.build(TestID.typeParts(String(reflecting: type(of: self))) + [methodName(name)])
    }
}

/// `-[AuthTests testLogin]` on Apple platforms, `AuthTests.testLogin` on Linux.
func methodName(_ name: String) -> String {
    var method = name.split(whereSeparator: { $0 == " " || $0 == "." }).last.map(String.init) ?? name
    if method.hasSuffix("]") { method.removeLast() }
    for suffix in ["AndReturnError:", "WithCompletionHandler:"] where method.hasSuffix(suffix) {
        method.removeLast(suffix.count)
    }
    return method
}

/// Runs report and sync when the test bundle finishes.
final class SkipperObserver: NSObject, XCTestObservation, @unchecked Sendable {
    static let shared = SkipperObserver()
    private var sessions: [SkipperSession] = []

    func watch(_ session: SkipperSession) {
        if sessions.isEmpty { XCTestObservationCenter.shared.addTestObserver(self) }
        if !sessions.contains(where: { $0 === session }) { sessions.append(session) }
    }

    func testBundleDidFinish(_ testBundle: Bundle) {
        sessions.forEach { $0.finish() }
    }
}
