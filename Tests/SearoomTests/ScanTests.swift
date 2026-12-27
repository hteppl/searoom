import Foundation
import Testing

@testable import Searoom

/// One at a time: these tests write tens of megabytes each, and the app is for disks that are nearly full.
@Suite(.serialized) final class ScanTests {
    let box: Sandbox
    var home: String { box.home }

    init() throws { box = try Sandbox() }

    @Test func idlePushedRepoCanGoToTrash() throws {
        let repo = try box.idleRepo()
        let found = try #require(box.scan()["app"])
        #expect(found.verdict == .safe && found.action?.kind == .trash && !found.preselect)
        let moved = Recorder<String>()
        box.host.moveToTrash = { moved.add($0) }
        #expect(box.perform(found).ok)
        #expect(moved.all == [repo])
    }

    @Test func repoChangedAfterTheCheckIsNotDeleted() throws {
        let repo = try box.idleRepo()
        let found = try #require(box.scan()["app"])
        try box.write(repo + "/note.txt", "new work")
        let outcome = box.perform(found)
        #expect(!outcome.ok && outcome.message.contains("note.txt"))
    }

    @Test func recentlyUsedRepoIsNotOffered() throws {
        let repo = try box.pushed()
        try box.fill(repo + "/node_modules/x.bin", 30)
        try box.write(repo + "/package.json", "{}")
        #expect(box.scan()["app"] == nil)
    }

    @Test func dependenciesOfIdleProject() throws {
        let repo = try box.pushed()
        try box.write(repo + "/package.json", "{}")
        try box.fill(repo + "/node_modules/x.bin", 30)
        try box.fill(repo + "/.venv/lib.bin", 30)  // no pyvenv.cfg: not a real environment
        box.age(repo)
        let found = try #require(box.scan().findings.first { $0.section == .deps })
        #expect(found.action?.paths == [repo + "/node_modules"])
        #expect(box.perform(found).ok)
        #expect(!Files.exists(repo + "/node_modules"))
        #expect(Files.exists(repo + "/.venv/lib.bin") && Files.exists(repo + "/main.py"))
    }

    @Test func worktreeRemovalKeepsTheBranch() throws {
        let (repo, tree) = try box.worktree()
        box.age(tree)
        let found = try #require(box.scan()["Worktree wt"])
        #expect(found.verdict == .safe)
        #expect(box.perform(found).ok)
        #expect(!Files.exists(tree))
        #expect(try box.sh(repo, "log", "side", "--format=%s").contains("side work"))
    }

    @Test func worktreeWithFilesOutsideGitNeedsReview() throws {
        let (_, tree) = try box.worktree()
        try box.write(tree + "/.env", "KEY=1")
        box.age(tree)
        let found = try #require(box.scan()["Worktree wt"])
        #expect(found.verdict == .review)
        try box.write(tree + "/new.py", "uncommitted")
        #expect(!box.perform(found).ok && Files.exists(tree))
    }

    @Test func folderWithoutGitNeedsReview() throws {
        try box.fill(home + "/old-stuff/a.bin", 60)
        box.age(home + "/old-stuff")
        #expect(box.scan()["old-stuff"]?.verdict == .review)
    }

    @Test func jetBrainsLocalHistorySurvives() throws {
        let base = home + "/Library/Caches/JetBrains"
        for version in ["PyCharm2025.3", "PyCharm2026.3"] {
            try box.fill("\(base)/\(version)/caches/a.bin", 30)
            try box.fill("\(base)/\(version)/LocalHistory/changes.storageData", 1)
        }
        let found = try #require(box.scan()["Cache of an old version: PyCharm2025.3"])
        #expect(box.perform(found).ok)
        #expect(!Files.exists(base + "/PyCharm2025.3/caches"))
        #expect(Files.exists(base + "/PyCharm2025.3/LocalHistory/changes.storageData"))
    }

    @Test func contentsShowWhatGoesAndWhatStays() throws {
        let base = home + "/Library/Caches/JetBrains/PyCharm2026.3"
        try box.fill(base + "/caches/sub/a.bin", 30)
        try box.fill(base + "/LocalHistory/changes.storageData", 1)
        let found = try #require(box.scan()["PyCharm2026.3 cache"])
        let top = Contents.read(found)
        #expect(top.deleted.map(\.name) == ["caches"] && top.kept.map(\.name) == ["LocalHistory"])
        let inner = Contents.read(found, base + "/caches")
        #expect(
            inner.deleted.map(\.name) == ["sub"] && inner.deleted[0].isFolder && inner.deleted[0].size >= 30_000_000
        )
    }

    @Test func contentsNeverLeaveTheFinding() throws {
        let base = home + "/Library/Caches/pip"
        try box.fill(base + "/a.bin", 30)
        try box.write(home + "/private/diary")
        let found = try #require(box.scan()["pip cache"])
        for path in [home + "/private", base + "/../../../private", home] {
            #expect(Contents.read(found, path).deleted.isEmpty)
        }
    }

    /// Opening one of these makes macOS ask for access to Photos, Music and so on, and blocks the check.
    @Test func checkWithoutFullAccessOpensNoPrivateFolder() throws {
        let folders = [
            "Desktop", "Downloads", "Pictures", "Library/Photos", "Library/com.apple.iTunesCloud", "Library/Mail",
            "Library/Containers", "Library/Application Support/AddressBook", "Library/Caches/com.apple.Music",
        ]
        for name in folders { try box.fill("\(home)/\(name)/x/a.bin", 1) }
        try box.fill(home + "/Library/Caches/pip/a.bin", 30)
        let (result, opened) = box.openedFolders { box.scan() }
        #expect(!result.fullAccess && result["pip cache"] != nil)
        #expect(opened.contains(home + "/Library/Caches/pip"))
        #expect(opened.filter { path in folders.contains { path.isInside("\(home)/\($0)") } } == [])
    }

    @Test func partsOfPackagesAreNotOffered() throws {
        for path in ["Films/My.imovielibrary/Media", "Tool.app/Contents/node_modules"] {
            try box.fill("\(home)/\(path)/x.bin", 30)
        }
        try box.write(home + "/Tool.app/Contents/package.json", "{}")
        try box.fill(home + "/old/app/node_modules/x.bin", 30)
        try box.write(home + "/old/app/package.json", "{}")
        box.age(home)
        let paths = box.scan().findings.flatMap { $0.action?.kind == .purge ? $0.action?.paths ?? [] : [] }
        #expect(paths == [home + "/old/app/node_modules"])
    }
}
