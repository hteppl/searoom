import Foundation
import Testing

@testable import Searoom

let old = Date().timeIntervalSince1970 - 400 * 86400

/// Every test gets its own home folder, so nothing can touch the real one.
final class Sandbox {
    let root: String
    let home: String
    var host: Machine

    init() throws {
        let base = Files.real(NSTemporaryDirectory())! + "/searoom-" + UUID().uuidString
        (root, home) = (base, base + "/home")
        host = Machine()
        host.home = home
        host.dataFolder = base + "/data"
        host.systemFolders = []
        host.busyFolders = { [] }
        host.runningApps = { [] }
        host.docker = { nil }
        host.systemVolumes = { 0 }
        // Servers in tests are folders on disk, which the app normally refuses to call a server.
        host.remoteHost = { _ in "server.test" }
        host.moveToTrash = { Issue.record("moved to the Trash: \($0)") }
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    deinit { _ = Remover.purge(root) }

    var git: GitCheck { GitCheck(remoteHost: host.remoteHost) }
    var server: String { root + "/server.git" }

    func write(_ path: String, _ text: String = "x") throws {
        try FileManager.default.createDirectory(atPath: path.parentPath, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
    }

    func fill(_ path: String, _ megabytes: Int) throws {
        try write(path, "")
        let file = FileHandle(forWritingAtPath: path)!
        let block = Data((0..<1_000_000).map { _ in UInt8.random(in: 0...255) })
        for _ in 0..<megabytes { try file.write(contentsOf: block) }
        try file.close()
    }

    func age(_ path: String) {
        let times = [timeval(tv_sec: Int(old), tv_usec: 0), timeval(tv_sec: Int(old), tv_usec: 0)]
        for file in Files.filesBelow(path) { lutimes(file, times) }
    }

    @discardableResult func sh(_ folder: String, _ arguments: String...) throws -> String {
        let options = ["user.name=t", "user.email=t@t.test", "init.defaultBranch=main", "commit.gpgsign=false"].flatMap
        { ["-c", $0] }
        let result = try #require(Tool.run(["git", "-C", folder] + options + arguments))
        #expect(result.status == 0, "git \(arguments): \(result.errorText)")
        return result.text
    }

    /// A repository whose only commit is on the server.
    func pushed() throws -> String {
        let repo = home + "/code/app"
        try FileManager.default.createDirectory(atPath: server, withIntermediateDirectories: true)
        try sh(server, "init", "--bare")
        try write(repo + "/main.py", "print(1)\n")
        try write(repo + "/.gitignore", ".env\nnode_modules/\n.venv/\n")
        try sh(repo, "init")
        try commit(repo, "first")
        try sh(repo, "remote", "add", "origin", server)
        try sh(repo, "push", "-u", "origin", "main")
        return repo
    }

    func commit(_ repo: String, _ message: String) throws {
        try sh(repo, "add", ".")
        try sh(repo, "commit", "-m", message)
    }

    /// An idle repository that is large enough to be offered.
    func idleRepo() throws -> String {
        let repo = try pushed()
        try fill(repo + "/big.bin", 12)
        try commit(repo, "big")
        try sh(repo, "push")
        age(repo)
        return repo
    }

    func worktree() throws -> (repo: String, tree: String) {
        let repo = try pushed()
        let tree = home + "/code/wt"
        try sh(repo, "worktree", "add", "-b", "side", tree)
        try fill(tree + "/data.bin", 12)
        try commit(tree, "side work")
        return (repo, tree)
    }

    func scan(_ parts: Set<Part> = Part.everything, excluded: [String] = []) -> ScanResult {
        var config = Config()
        (config.parts, config.excluded) = (parts, excluded)
        return Scan(host, config).run()
    }

    /// Runs `work` and returns every folder it has opened.
    func openedFolders<Value>(_ work: () throws -> Value) rethrows -> (value: Value, folders: Set<String>) {
        let opened = Recorder<String>()
        let value = try Files.$onOpen.withValue(opened.add, operation: work)
        return (value, Set(opened.all))
    }

    func perform(_ finding: Finding) -> Actions.Outcome { Actions(host).perform(finding) }
}

extension ScanResult {
    subscript(_ title: String) -> Finding? { findings.first { $0.title == title } }
}

/// Collects what closures were called with, from any thread.
final class Recorder<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Value] = []

    var all: [Value] { lock.withLock { values } }
    func add(_ value: Value) { lock.withLock { values.append(value) } }
}
