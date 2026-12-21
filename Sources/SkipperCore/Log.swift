import Foundation

/// Warning that is always printed: use it for events that change which tests run.
func alert(_ message: String) {
    FileHandle.standardError.write(Data("[skipper] WARN: \(message)\n".utf8))
}

/// Debug log, only when `SKIPPER_DEBUG` is set.
func debug(_ message: @autoclosure () -> String) {
    if ProcessInfo.processInfo.environment.value("SKIPPER_DEBUG") != nil {
        FileHandle.standardError.write(Data("[skipper] \(message())\n".utf8))
    }
}
