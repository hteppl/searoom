import Foundation

/// Where coding agents have worked: session logs and the files they leave in projects.
struct Agents {
    struct Trace {
        var sessions = 0
        var last = 0.0
        var tools: Set<String> = []

        mutating func merge(_ other: Trace) {
            sessions += other.sessions
            last = max(last, other.last)
            tools.formUnion(other.tools)
        }
    }

    static let markers = [
        ".claude": "Claude Code", "CLAUDE.md": "Claude Code", ".codex": "Codex", "AGENTS.md": "AGENTS.md",
        ".cursor": "Cursor", ".cursorrules": "Cursor", "GEMINI.md": "Gemini CLI", ".aider.chat.history.md": "Aider",
    ]

    /// Sessions per working folder.
    private(set) var traces: [String: Trace] = [:]

    init(home: String) {
        for folder in Files.folders("\(home)/.claude/projects") {
            let logs = Self.logs(in: folder).sorted { $0.changed > $1.changed }
            guard let newest = logs.first else { continue }
            let folder = logs.prefix(3).lazy.compactMap { Self.workingFolder($0.path) }.first
            add(folder, "Claude Code", sessions: logs.count, last: newest.changed)
        }
        for path in Files.filesBelow("\(home)/.codex/sessions") where path.hasSuffix(".jsonl") {
            let folder = Self.workingFolder(path, maxLines: 5)
            add(folder, "Codex", sessions: 1, last: Files.info(path)?.changed ?? 0)
        }
    }

    private mutating func add(_ folder: String?, _ tool: String, sessions: Int, last: Double) {
        guard let folder else { return }
        traces[folder, default: Trace()].merge(Trace(sessions: sessions, last: last, tools: [tool]))
    }

    /// Everything agents have left in a folder and below it.
    func trace(_ path: String) -> Trace {
        var total = Trace()
        for (folder, trace) in traces where folder.isInside(path) {
            total.merge(trace)
        }
        for (marker, tool) in Self.markers where Files.info("\(path)/\(marker)") != nil { total.tools.insert(tool) }
        return total
    }

    /// Claude Code transcripts last written before `date`, with their side folders. Memory is left alone.
    static func oldSessions(before date: Double, home: String) -> [String] {
        Files.folders("\(home)/.claude/projects").flatMap { folder in
            logs(in: folder).filter { $0.changed < date }.flatMap { log in
                let side = String(log.path.dropLast(".jsonl".count))
                return Files.isFolder(side) ? [log.path, side] : [log.path]
            }
        }
    }

    private static func logs(in folder: String) -> [(path: String, changed: Double)] {
        Files.list(folder).filter { $0.name.hasSuffix(".jsonl") }.compactMap { entry in
            Files.info(entry.path).map { (entry.path, $0.changed) }
        }
    }

    /// The working folder recorded in the first lines of a session log.
    private static func workingFolder(_ path: String, maxLines: Int = 60) -> String? {
        guard let file = fopen(path, "re") else { return nil }
        defer { fclose(file) }
        var line: UnsafeMutablePointer<CChar>?
        var capacity = 0
        defer { free(line) }
        for _ in 0..<maxLines {
            let count = getline(&line, &capacity, file)
            guard count > 0, let line else { break }
            // Lines can be megabytes long, and most of them have nothing to parse for.
            guard strnstr(line, "\"cwd\"", count) != nil,
                let row = try? JSONSerialization.jsonObject(with: Data(bytes: line, count: count)) as? [String: Any]
            else { continue }
            let payload = row["payload"] as? [String: Any]
            if let folder = row["cwd"] as? String ?? payload?["cwd"] as? String, !folder.isEmpty { return folder }
        }
        return nil
    }
}
