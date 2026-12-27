import Foundation
import Testing

@testable import Searoom

@Suite struct GitCheckTests {
    let box: Sandbox
    let repo: String

    init() throws {
        box = try Sandbox()
        repo = try box.pushed()
    }

    private func check(_ nested: [GitCheck.Report] = []) -> GitCheck.Report { box.git.repository(repo, nested: nested) }

    @Test func fullyPushedRepoIsClean() throws {
        try box.write(repo + "/.DS_Store")
        try box.write(repo + "/node_modules/a.js")
        #expect(check().isClean)
    }

    @Test func checkDoesNotWriteToTheRepo() {
        func state() -> [String: Double] {
            Dictionary(uniqueKeysWithValues: Files.filesBelow(repo).map { ($0, Files.info($0)!.changed) })
        }
        let before = state()
        _ = check()
        #expect(state() == before)
    }

    @Test func uncommittedAndUntracked() throws {
        try box.write(repo + "/new.py")
        #expect(check().hardCodes == [.dirty])
    }

    @Test func untrackedBuildFolderIsNotNoise() throws {
        try box.write(repo + "/build/real_source.py")
        #expect(check().hardCodes.contains(.dirty))
    }

    @Test func envFileIsReported() throws {
        try box.write(repo + "/.env", "KEY=1")
        let report = check()
        #expect(report.hard.isEmpty && report.softCodes == [.ignored])
        #expect(report.soft[0].names == [".env"])
    }

    @Test func stash() throws {
        try box.write(repo + "/main.py", "print(2)\n")
        try box.sh(repo, "stash")
        #expect(check().hardCodes.contains(.stash))
    }

    @Test func localBranchAndTag() throws {
        try box.sh(repo, "checkout", "-b", "idea")
        try box.sh(repo, "commit", "--allow-empty", "-m", "idea")
        try box.sh(repo, "tag", "-a", "v1", "-m", "v1")
        try box.sh(repo, "checkout", "main")
        let report = check()
        #expect(report.hardCodes == [.unpushed])
        #expect(Set(report.hard[0].names) == ["idea", "v1"])
    }

    @Test func detachedHeadCommit() throws {
        try box.sh(repo, "checkout", "--detach")
        try box.sh(repo, "commit", "--allow-empty", "-m", "lost")
        #expect(check().hard.first?.names == ["HEAD"])
    }

    /// origin/main still exists locally, but the server no longer has the branch.
    @Test func staleTrackingRefIsNotTrusted() throws {
        try box.sh(box.server, "update-ref", "-d", "refs/heads/main")
        #expect(check().hardCodes == [.unpushed])
    }

    @Test func deletedServer() {
        #expect(Remover.purge(box.server) == 0)
        #expect(check().hardCodes == [.serverUnreachable])
    }

    /// After a squash merge the branch is gone, but GitHub keeps its commits under refs/pull.
    @Test func branchKeptOnlyByAMergedPullRequest() throws {
        try box.sh(repo, "checkout", "-b", "feature")
        try box.sh(repo, "commit", "--allow-empty", "-m", "feature")
        try box.sh(repo, "push", "origin", "feature:refs/pull/7/head")
        #expect(check().isClean)
    }

    @Test func serverMovedAhead() throws {
        let other = box.root + "/other"
        try box.sh(box.root, "clone", box.server, other)
        try box.sh(other, "commit", "--allow-empty", "-m", "newer")
        try box.sh(other, "push")
        #expect(check().hardCodes == [.needsFetch])
    }

    @Test func noRemote() throws {
        let solo = box.home + "/solo"
        try box.write(solo + "/a")
        try box.sh(solo, "init")
        try box.commit(solo, "x")
        #expect(box.git.repository(solo).hardCodes.contains(.noRemote))
    }

    @Test func hiddenEdit() throws {
        try box.sh(repo, "update-index", "--assume-unchanged", "main.py")
        try box.write(repo + "/main.py", "secret\n")
        #expect(check().hardCodes.contains(.hiddenEdits))
    }

    @Test func nestedRepoWithProblemsBlocksParent() throws {
        let inner = repo + "/node_modules/inner"
        try box.write(inner + "/a")
        try box.sh(inner, "init")
        try box.commit(inner, "x")
        #expect(check([box.git.repository(inner)]).hardCodes.contains(.nested))
    }

    @Test func worktree() throws {
        let tree = box.home + "/code/wt"
        try box.sh(repo, "worktree", "add", "-b", "side", tree)
        #expect(GitCheck.kind(tree) == .worktree)
        #expect(box.git.worktree(tree).isClean)
        #expect(check().hardCodes.contains(.worktrees))
        try box.sh(repo, "worktree", "lock", tree)
        #expect(box.git.worktree(tree).hardCodes == [.locked])
        try box.sh(repo, "worktree", "unlock", tree)
        try box.sh(tree, "checkout", "--detach")
        try box.sh(tree, "commit", "--allow-empty", "-m", "loose")
        #expect(box.git.worktree(tree).hardCodes == [.detached])
    }

    /// A rename lists two names, and neither may be mistaken for the next entry.
    @Test func renamedFile() throws {
        try box.sh(repo, "mv", "main.py", "новое имя.py")
        #expect(check().hard.first?.names == ["новое имя.py"])
    }
}

@Suite struct RemoteTests {
    @Test(arguments: [
        ("https://user:token@github.com/a/b.git", "github.com"), ("git@github.com:a/b.git", "github.com"),
        ("ssh://git@host.test:22/a/b", "host.test"), ("/Volumes/usb/repo.git", ""), ("../sibling", ""),
        ("file:///srv/repo.git", ""),
    ])
    func onlyNetworkRemotesCount(url: String, host: String) { #expect(GitCheck.networkHost(url) == host) }

    @Test func tokenNeverReachesTheScreen() {
        #expect(GitCheck.displayRemote("https://user:token@github.com/a/b.git") == "github.com/a/b")
        #expect(GitCheck.displayRemote("https://user:token@git.test/a/b.git") == "git.test/a/b.git")
    }
}
