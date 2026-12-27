import Foundation

/// Runs command line tools.
enum Tool {
    struct Output: Sendable {
        let status: Int32
        let bytes: Data
        let errors: Data

        var text: String { String(decoding: bytes, as: UTF8.self) }
        var errorText: String { String(decoding: errors, as: UTF8.self).trimmed }
    }

    /// launchd starts apps with a bare PATH, so Homebrew and Docker tools have to be added by hand.
    static let path = [
        "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        NSHomeDirectory() + "/.docker/bin", "/Applications/Docker.app/Contents/Resources/bin",
    ]

    static func find(_ name: String) -> String? {
        if name.hasPrefix("/") { return name }
        return path.map { "\($0)/\(name)" }.first { access($0, X_OK) == 0 && !Files.isFolder($0) }
    }

    /// Returns nil if the tool is missing or hangs.
    static func run(
        _ arguments: [String],
        timeout: Double = 60,
        environment: [String: String] = [:],
        input: String = ""
    ) -> Output? {
        guard let tool = find(arguments[0]) else { return nil }
        var variables = ProcessInfo.processInfo.environment
        variables["PATH"] = path.joined(separator: ":")
        variables["LC_ALL"] = "en_US.UTF-8"
        variables.merge(environment) { $1 }
        return ChildProcess(tool, Array(arguments.dropFirst()), variables)?.finish(
            input: Array(input.utf8),
            timeout: timeout
        )
    }
}

private let toolDates: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
    return formatter
}()

/// "2026-05-04 12:30:00 +0000 UTC", the way Docker and mdls write dates.
func parseToolDate(_ text: String) -> Double? {
    toolDates.date(from: text.split(separator: " ").prefix(3).joined(separator: " "))?.timeIntervalSince1970
}
