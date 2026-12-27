import Foundation
import Testing

@testable import Searoom

@Suite struct ActionTests {
    let box: Sandbox
    var home: String { box.home }

    init() throws { box = try Sandbox() }

    @Test(arguments: [
        "", "Library", "Documents", ".ssh", "../other", "a/../.ssh", ".claude/projects", "library", "Library/", "a//b",
    ])
    func unsafePaths(path: String) throws {
        for folder in ["Library", "Documents", ".ssh", ".claude/projects", "a/b"] {
            try box.write("\(home)/\(folder)/file")
        }
        try box.write(box.root + "/other/file")
        #expect(throws: Actions.Refused.self) { try Actions(box.host).checkPath("\(home)/\(path)") }
    }

    @Test func ordinaryPathIsAccepted() throws {
        try box.write(home + "/Library/Caches/pip/a")
        try Actions(box.host).checkPath(home + "/Library/Caches/pip")
    }

    /// The second lock: even a wrong or forged result must not reach these.
    /// The folders are copies inside the temporary home.
    @Test(arguments: [
        "Library/Keychains/login.keychain-db", "Library/Preferences/com.apple.finder.plist", "Library/Mail/V10",
        "Library/Messages/chat.db",
        "Library/Application Support/Firefox/Profiles", "Library/Application Support/App/IndexedDB",
        "Library/Containers/com.apple.Notes",
        "Library/Mobile Documents/note", "Library/Caches/com.apple.Safari", "Library/Caches/JetBrains/PyCharm2026.3",
        "Library/Caches/JetBrains/PyCharm2026.3/LocalHistory", "Library/Developer/Xcode", "library/Keychains/x",
        ".ssh/id_ed25519", ".aws/credentials",
        ".config/gh", ".zshrc", ".docker/config.json", ".claude/settings.json", ".cargo/bin", "go/bin",
        "Applications/X.app", "code/app", "Documents/thesis",
    ])
    func placeThatIsNotNamedIsRefused(path: String) throws {
        try box.write("\(home)/\(path)/file")
        #expect(throws: Actions.Refused.self) { try Actions(box.host).checkPlace("\(home)/\(path)", .purge) }
        #expect(!DeletionRules.isAllowed(path, .docker))
    }

    @Test(arguments: [
        "Library/Keychains/x", "Library/Preferences/x", "Library/Application Support/x", ".ssh/x", ".config/x",
        "Library/Caches/com.apple.x",
        ".claude/settings.json", "Applications/X.app",
    ])
    func trashAlsoRefuses(path: String) {
        #expect(!DeletionRules.isAllowed(path, .trash) && !DeletionRules.isAllowed(path, .worktree))
    }

    /// Real system paths, so only the check that looks is called here, never the one that deletes.
    @Test(arguments: [
        "/System/Library", "/usr/bin", "/Library/Extensions", "/private/var/db", "/Applications/Safari.app",
        "/opt/homebrew", "/",
    ])
    func systemIsRefused(path: String) {
        for kind in [Action.Kind.purge, .trash, .worktree] {
            #expect(throws: Actions.Refused.self) { try Actions(box.host).checkPlace(path, kind) }
            #expect(throws: Actions.Refused.self) { try Actions(Machine()).checkPlace(path, kind) }
        }
    }

    @Test func partOfAPackageIsRefused() throws {
        let film = home + "/Pictures/Photos Library.photoslibrary/originals/a.mov"
        try box.write(film)
        #expect(throws: Actions.Refused.self) { try Actions(box.host).checkPath(film) }
        #expect(!Files.isInsidePackage(home + "/Pictures/a.mov", home: home))
    }

    @Test func symlinkedParentIsRefused() throws {
        try box.write(box.root + "/outside/keep/file")
        symlink(box.root + "/outside", home + "/link")
        #expect(throws: Actions.Refused.self) { try Actions(box.host).checkPath(home + "/link/keep") }
    }

    @Test func purgeDoesNotFollowLinksAndHandlesReadOnly() throws {
        try box.write(box.root + "/precious/file")
        try box.write(home + "/cache/mod/f")
        symlink(box.root + "/precious", home + "/cache/link")
        chmod(home + "/cache/mod", 0o555)
        #expect(Remover.purge(home + "/cache") == 0)
        #expect(!Files.exists(home + "/cache") && Files.exists(box.root + "/precious/file"))
    }

    @Test func purgeHandlesUnreadableFolder() throws {
        try box.write(home + "/cache/closed/f")
        chmod(home + "/cache/closed", 0)
        #expect(Remover.purge(home + "/cache") == 0 && !Files.exists(home + "/cache"))
    }

    @Test func purgeReportsWhatIsLeft() throws {
        try box.write(home + "/cache/locked")
        try box.write(home + "/cache/plain")
        chflags(home + "/cache/locked", UInt32(UF_IMMUTABLE))
        defer { chflags(home + "/cache/locked", 0) }
        #expect(Remover.purge(home + "/cache") == 1)
        #expect(Files.exists(home + "/cache/locked") && !Files.exists(home + "/cache/plain"))
    }

    private func purging(_ path: String, _ verdict: Verdict = .safe, app: String = "") -> Finding {
        Finding(
            .caches,
            verdict,
            title: "x",
            why: "",
            size: 1,
            path: path,
            action: Action(kind: .purge, paths: [path]),
            quitApp: app
        )
    }

    @Test func runningAppBlocks() throws {
        let cache = home + "/Library/Caches/Google/Chrome"
        try box.write(cache + "/a")
        box.host.runningApps = { ["google chrome"] }
        #expect(!box.perform(purging(cache, app: "Google Chrome")).ok && Files.exists(cache))
    }

    @Test func itemsToKeepAreNeverDeleted() throws {
        try box.write(home + "/Library/Caches/pip/a")
        #expect(
            !box.perform(purging(home + "/Library/Caches/pip", .keep)).ok
                && Files.exists(home + "/Library/Caches/pip/a")
        )
    }

    @Test func deletionIsRecorded() throws {
        try box.write(home + "/Library/Caches/pip/a")
        #expect(box.perform(purging(home + "/Library/Caches/pip")).ok)
        #expect(Files.head(box.root + "/data/history.jsonl").contains("\"ok\":true"))
    }

    @Test func totalDoesNotCountNestedPathsTwice() {
        func item(_ path: String, _ size: Int, _ paths: [String]? = nil) -> Finding {
            Finding(
                .projects,
                .safe,
                title: "",
                why: "",
                size: size,
                path: path,
                action: Action(kind: .trash, paths: paths ?? [path])
            )
        }
        let items = [
            item("/h/app", 100), item("/h/app/node_modules", 60), item("/h/apple", 5), item("/h/app", 70, ["a", "b"]),
        ]
        #expect(items.total(.safe) == 105)
    }

    @Test func retaggedImageIsNotDeleted() throws {
        let calls = Recorder<[String]>()
        var actions = Actions(box.host)
        actions.imageID = { $0 == "mine:latest" ? "new" : "old" }
        actions.isDockerLocal = { true }
        actions.runDocker = {
            calls.add($0)
            return Tool.Output(status: 0, bytes: Data(), errors: Data())
        }
        try actions.docker(
            [["image", "rm", "mine:latest"], ["image", "rm", "other:1"]],
            ids: ["mine:latest": "old", "other:1": "old"]
        )
        #expect(calls.all == [["image", "rm", "other:1"]])
    }
}

@Suite struct DockerTests {
    @Test(arguments: [
        ["system", "prune", "--all"], ["volume", "prune"], ["image", "rm", "-f"], ["image", "rm", "-f", "x"],
        ["container", "rm", ""], ["run", "rm", "x"],
    ])
    func otherCommandsAreRefused(command: [String]) { #expect(!Docker.isAllowed(command)) }

    /// `runDocker` is replaced, so nothing can reach the real Docker.
    @Test func serverIsNeverTouched() throws {
        var actions = Actions(try Sandbox().host)
        actions.isDockerLocal = { false }
        actions.runDocker = {
            Issue.record("ran \($0)")
            return nil
        }
        #expect(throws: Actions.Refused.self) { try actions.docker([["image", "rm", "x:1"]], ids: [:]) }
    }

    @Test func rules() throws {
        func image(_ id: String, _ name: String, _ tag: String, containers: String = "0") -> [String: Any] {
            [
                "ID": id, "Repository": name, "Tag": tag, "Containers": containers,
                "CreatedAt": "2020-01-01 00:00:00 +0000 UTC", "UniqueSize": "100MB",
            ]
        }
        let data: [String: Any] = [
            "Images": [
                image("p", "postgres", "17"), image("b", "mine", "latest"), image("u", "unknown", "1"),
                image("r", "running", "1", containers: "1"),
            ],
            "Containers": [], "BuildCache": [],
            "Volumes": [
                [
                    "Name": String(repeating: "a", count: 64), "Links": "0", "Size": "50MB",
                    "Labels": "com.docker.volume.anonymous=",
                ],
                ["Name": "db", "Links": "0", "Size": "1.5GB", "Labels": ""],
                ["Name": "live", "Links": "1", "Size": "9GB", "Labels": ""],
            ],
        ]
        let found = Docker.build(data) { _ in ["p": ["Pull"], "b": ["Build"]] }
        func named(_ title: String) throws -> Finding { try #require(found.first { $0.title == title }) }
        #expect(try named("Downloaded images with no containers").action?.commands == [["image", "rm", "postgres:17"]])
        let built = try named("Images built on this Mac")
        #expect(built.verdict == .review && built.action?.commands?.contains(["image", "rm", "unknown:1"]) == true)
        let volumes = try named("Named volumes with no containers")
        #expect(volumes.verdict == .keep && volumes.action == nil && volumes.size == 1_500_000_000)
        let commands = found.flatMap { $0.action?.commands ?? [] }.joined()
        #expect(!commands.contains { $0.contains("live") || $0.contains("running") || $0 == "db" })
    }
}

@Suite struct ToolTests {
    @Test func outputAndStatus() throws {
        let result = try #require(
            Tool.run(["/bin/sh", "-c", "cat; echo problem >&2; exit 3"], input: String(repeating: "a", count: 300_000))
        )
        #expect(result.status == 3 && result.text.count == 300_000 && result.errorText == "problem")
    }

    @Test func hungToolIsStopped() {
        let start = Date()
        #expect(Tool.run(["/bin/sh", "-c", "sleep 20"], timeout: 0.3) == nil)
        #expect(Date().timeIntervalSince(start) < 3)
    }

    /// ssh may leave a shared connection open; waiting for it would hang the check.
    @Test func helperLeftRunningDoesNotBlock() {
        let start = Date()
        #expect(Tool.run(["/bin/sh", "-c", "sleep 5 & echo done"])?.text == "done\n")
        #expect(Date().timeIntervalSince(start) < 3)
    }
}
