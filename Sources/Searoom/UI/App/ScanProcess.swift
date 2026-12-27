import Foundation

/// Runs a check as a separate process: its memory goes back to macOS afterwards, and it can have a lower priority.
@MainActor final class ScanProcess {
    struct Failure: LocalizedError {
        let text: String
        var errorDescription: String? { text }
    }

    private static let shortestUpdate = 0.5
    private var process: Process?

    /// Returns when the check has saved its result.
    func run(background: Bool, progress: (ScanProgress) -> Void) async throws {
        guard let program = Bundle.main.executableURL else { throw Failure(text: "The app was moved. Open it again.") }
        let child = Process()
        let output = Pipe()
        let errors = Pipe()
        child.executableURL = program
        child.arguments = ["--scan", "--json-progress"] + (background ? ["--background"] : [])
        child.standardOutput = output
        child.standardError = errors
        try child.run()
        process = child
        defer { process = nil }

        async let problem = inBackground {
            String(decoding: (try? errors.fileHandleForReading.readToEnd()) ?? Data(), as: UTF8.self)
        }
        var shown = Date.distantPast
        for try await line in output.fileHandleForReading.bytes.lines
        where Date().timeIntervalSince(shown) > Self.shortestUpdate {
            guard let step = try? JSONDecoder().decode(ScanProgress.self, from: Data(line.utf8)) else { continue }
            shown = Date()
            progress(step)
        }
        let text = await problem
        await inBackground { child.waitUntilExit() }
        if child.terminationStatus != 0 {
            throw Failure(text: text.isEmpty ? "Exit code \(child.terminationStatus)" : String(text.suffix(600)))
        }
    }

    func stop() { process?.terminate() }
}

/// Runs slow work that blocks its thread, such as reading the disk, away from the main thread.
/// Swift's own concurrency has few threads and expects none of them to be blocked.
func inBackground<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
    }
}
