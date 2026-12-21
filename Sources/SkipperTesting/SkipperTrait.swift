// Cancelling a running test needs Swift 6.3 (Xcode 26.4). Older toolchains cannot
// report a skip from a trait, so the trait does not exist there.
#if compiler(>=6.3)
import Foundation
import SkipperCore
import Testing

/// Skips tests disabled in the Skipper spreadsheet.
///
///     @Suite(.skipper) struct AuthTests { @Test func login() {} }
public struct SkipperTrait: TestTrait, SuiteTrait, TestScoping {
    let session: SkipperSession

    public var isRecursive: Bool { true }

    public func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        if testCase != nil {
            ExitHook.watch(session)
            if let reason = try session.skipReason(TestID.swiftTesting(String(describing: test.id))) {
                try Test.cancel(Comment(rawValue: reason))
            }
        }
        try await function()
    }
}

extension Trait where Self == SkipperTrait {
    public static var skipper: Self { SkipperTrait(session: .shared) }

    public static func skipper(session: SkipperSession) -> Self { SkipperTrait(session: session) }
}

/// Swift Testing has no end-of-run hook: report and sync when the process exits.
private enum ExitHook {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var sessions: [SkipperSession] = []

    static func watch(_ session: SkipperSession) {
        lock.lock()
        defer { lock.unlock() }
        if sessions.isEmpty {
            atexit { ExitHook.finish() }
        }
        if !sessions.contains(where: { $0 === session }) { sessions.append(session) }
    }

    static func finish() {
        sessions.forEach { $0.finish() }
    }
}
#endif
