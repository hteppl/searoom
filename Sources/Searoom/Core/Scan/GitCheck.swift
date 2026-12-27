import Foundation

/// Decides whether deleting a local git repository would lose anything.
///
/// Nothing here writes to the repository. "Pushed" is checked against the server itself with
/// `git ls-remote`, because local refs/remotes can be months out of date or point to a deleted repository.
struct GitCheck: Sendable {
    enum Kind: Sendable { case repo, worktree, submodule }

    /// The raw value is a part of a text key, "bad.<code>".
    enum Code: String, CaseIterable, Sendable {
        case gitFailed = "git_failed"
        case dirty
        case hiddenEdits = "hidden_edits"
        case ignored, stash, unpushed
        case needsFetch = "needs_fetch"
        case noRemote = "no_remote"
        case noCommits = "no_commits"
        case serverUnreachable = "server_unreachable"
        case nested, worktrees, lfs, detached, locked
    }

    struct Problem: Sendable {
        let code: Code
        var count = 0
        var names: [String] = []
        var commits = 0
        var detail = ""

        var text: String {
            let extra = count - names.count
            let list = names.joined(separator: ", ") + (extra > 0 && !names.isEmpty ? ", +\(extra)" : "")
            return t(
                "bad.\(code.rawValue)",
                ["n": count, "commits": commits, "remote": detail, "path": detail, "names": list]
            )
        }
    }

    struct Report: Sendable {
        let path: String
        var kind = Kind.repo
        var mainRepo = ""
        var remote = ""
        var branches = 0
        /// Hard problems mean work would be lost, soft ones need a look.
        var hard: [Problem] = []
        var soft: [Problem] = []

        var isClean: Bool { hard.isEmpty && soft.isEmpty }
        var hardCodes: Set<Code> { Set(hard.map(\.code)) }
        var softCodes: Set<Code> { Set(soft.map(\.code)) }

        /// The first reason not to delete something that was offered with this verdict.
        func objection(for verdict: Verdict) -> Problem? { hard.first ?? (verdict == .safe ? soft.first : nil) }
    }

    static let regenerable: Set<String> = Tree.noiseFolders.union(Tree.dependencyFolders).union([
        "dist", "build", "out", "coverage", "htmlcov", ".coverage", ".idea", ".vscode", ".DS_Store",
        ".eslintcache", ".vite", ".svelte-kit", ".astro", ".terraform", ".hypothesis", ".serena", "bin", "obj",
        "test-results", "playwright-report", ".pio",
    ])
    /// Untracked files are judged more strictly than ignored ones: an untracked build/ may be real source.
    static let untrackedNoise: Set = [".DS_Store", ".venv", "node_modules", "__pycache__", ".idea"]
    static let harmless = [".claude/settings.local.json", ".claude/worktrees/"]
    static let regenerableSuffixes = [
        ".pyc", ".pyo", ".log", ".tsbuildinfo", ".egg-info", ".o", ".class", ".swp", "coverage.out",
    ]
    static let environment = [
        "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0", "GIT_ASKPASS": "/usr/bin/true",
        "SSH_ASKPASS": "/usr/bin/true",
        "GIT_SSH_COMMAND": "ssh -oBatchMode=yes -oConnectTimeout=8",
    ]
    /// A repository's own config can name programs to run; these overrides keep a plain look from starting them.
    static let safeOptions = [
        "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "protocol.ext.allow=never",
    ]

    /// Host of a network remote; empty for a path on this same disk, which is no backup.
    var remoteHost: @Sendable (String) -> String = GitCheck.networkHost

    // MARK: git

    /// Output of a git command, or nil if it failed.
    static func git(_ path: String, _ arguments: [String], timeout: Double = 60, input: String = "") -> String? {
        let command = ["git"] + safeOptions + ["-C", path] + arguments
        let result = Tool.run(command, timeout: timeout, environment: environment, input: input)
        return result?.status == 0 ? result?.text : nil
    }

    static func kind(_ path: String) -> Kind {
        let dotGit = path + "/.git"
        if Files.isFolder(dotGit) || !Files.exists(dotGit) { return .repo }
        return Files.head(dotGit, limit: 4096).contains("/worktrees/") ? .worktree : .submodule
    }

    static func networkHost(_ url: String) -> String {
        if let match = url.prefixMatch(of: #/(?:https?|ssh|git)://(?:[^@/]*@)?([^/:]+)/#) { return String(match.1) }
        if let match = url.prefixMatch(of: #/(?:[^@/\s]+@)?([^/:\s]+):(?!//)/#) { return String(match.1) }
        return ""
    }

    static func githubSlug(_ url: String) -> String {
        url.firstMatch(of: #/github\.com[:/]+([^/]+/[^/]+?)(?:\.git)?/?$/#).map { String($0.1) } ?? ""
    }

    /// Remote without a scheme or credentials that may be embedded in the URL.
    static func displayRemote(_ url: String) -> String {
        let slug = githubSlug(url)
        if !slug.isEmpty { return "github.com/\(slug)" }
        return url.replacing(#///[^@/]*@/#, with: "//").replacing(#/^[a-z+]+:///#, with: "")
    }

    // MARK: files

    static func isRegenerable(_ path: String) -> Bool {
        path.split(separator: "/").contains { part in
            regenerable.contains(String(part)) || regenerableSuffixes.contains { part.hasSuffix($0) }
        }
    }

    private func checkFiles(_ report: inout Report, checked: Set<String>) {
        let path = report.path
        let question = ["status", "--porcelain=v1", "-z", "--ignored=matching", "--untracked-files=normal"]
        guard let status = Self.git(path, question) else {
            report.hard.append(Problem(code: .gitFailed))
            return
        }
        var changed: [String] = []
        var ignored: [String] = []
        var entries = status.zeroSeparated().makeIterator()
        while let entry = entries.next() {
            let code = entry.prefix(2)
            let name = entry.dropping(3)
            // A rename is followed by the old name.
            if code.first == "R" || code.first == "C" { _ = entries.next() }
            let full = path + "/" + (name.hasSuffix("/") ? String(name.dropLast()) : name)
            if checked.contains(full) { continue }
            if code == "??" && Self.untrackedNoise.contains(full.fileName) { continue }
            if code != "!!" {
                changed.append(name)
            } else if !Self.harmless.contains(where: name.hasPrefix) && !Self.isRegenerable(name)
                && !Self.holdsOnly(full, checked)
            {
                ignored.append(name)
            }
        }
        if !changed.isEmpty {
            report.hard.append(Problem(code: .dirty, count: changed.count, names: Array(changed.prefix(5))))
        }
        if !ignored.isEmpty {
            report.soft.append(Problem(code: .ignored, count: ignored.count, names: Array(ignored.prefix(8))))
        }
        // Files marked assume-unchanged (a lowercase letter) or skip-worktree (S) hide local edits from `git status`.
        let hidden = (Self.git(path, ["ls-files", "-v"]) ?? "").lines.filter { line in
            line.first.map { $0.isLowercase || $0 == "S" } ?? false
        }
        if !hidden.isEmpty && Self.git(path, ["config", "--get", "core.sparseCheckout"])?.trimmed != "true" {
            let names = hidden.prefix(5).map { $0.dropping(2) }
            report.hard.append(Problem(code: .hiddenEdits, count: hidden.count, names: names))
        }
    }

    /// True if an ignored folder contains nothing but repositories or worktrees already checked.
    static func holdsOnly(_ folder: String, _ checked: Set<String>) -> Bool {
        guard checked.contains(where: { $0.isInside(folder) && $0 != folder }) else { return false }
        return Files.list(folder).allSatisfy { entry in
            entry.name == ".DS_Store" || checked.contains(entry.path)
                || (entry.isFolder && holdsOnly(entry.path, checked))
        }
    }

    // MARK: commits

    private static func serverRefs(_ path: String, _ remote: String) -> [String: String]? {
        guard let output = git(path, ["ls-remote", "--quiet", remote], timeout: 30) else { return nil }
        let refs = output.lines.compactMap { line -> (ref: String, sha: String)? in
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            return parts.count == 2 ? (parts[1], parts[0]) : nil
        }
        return Dictionary(refs, uniquingKeysWith: { $1 })
    }

    /// Asks GitHub whether `branch` on the server already contains `sha`.
    private static func isOnGitHub(_ slug: String, _ sha: String, _ branch: String) -> Bool {
        let result = Tool.run(
            ["gh", "api", "repos/\(slug)/compare/\(sha)...\(branch)", "--jq", ".status"],
            timeout: 20
        )
        return result?.status == 0 && ["ahead", "identical"].contains(result?.text.trimmed)
    }

    /// A branch, a tag or a detached HEAD, and the commit it points to.
    private struct Tip {
        static let branches = "refs/heads/"
        static let tags = "refs/tags/"

        let ref: String
        let sha: String

        var isBranch: Bool { ref.hasPrefix(Self.branches) }
        var isTag: Bool { ref.hasPrefix(Self.tags) }
        var name: String {
            isBranch ? ref.dropping(Self.branches.count) : isTag ? ref.dropping(Self.tags.count) : ref
        }
    }

    private struct Remote {
        let name: String
        let url: String
    }

    /// Remotes on another computer, each one once.
    private func networkRemotes(_ path: String) -> [Remote] {
        var remotes: [Remote] = []
        for line in (Self.git(path, ["remote", "-v"]) ?? "").lines {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2, !remotes.contains(where: { $0.name == parts[0] }) else { continue }
            // "https://host/repo (fetch)"
            let end = parts[1].range(of: " (", options: .backwards)?.lowerBound ?? parts[1].endIndex
            let url = String(parts[1][..<end])
            if !remoteHost(url).isEmpty { remotes.append(Remote(name: parts[0], url: url)) }
        }
        return remotes
    }

    /// Everything local that keeps commits alive.
    private static func tips(_ path: String) -> [Tip] {
        let format = "--format=%(objectname) %(refname)"
        var tips = (git(path, ["for-each-ref", format, Tip.branches, Tip.tags]) ?? "").lines.compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            return parts.count == 2 ? Tip(ref: parts[1], sha: parts[0]) : nil
        }
        let head = (git(path, ["rev-parse", "--verify", "--quiet", "HEAD"]) ?? "").trimmed
        if !head.isEmpty && !tips.contains(where: { $0.sha == head }) { tips.append(Tip(ref: "HEAD", sha: head)) }
        return tips
    }

    /// Commits of a tip that the server does not have. nil if git could not count them.
    private static func missingCommits(_ path: String, _ tip: Tip, except known: [String]) -> Int? {
        let input = ([tip.sha] + known.map { "^\($0)" }).joined(separator: "\n") + "\n"
        guard let answer = git(path, ["rev-list", "--count", "--stdin"], input: input),
            let count = Int(answer.trimmed)
        else { return nil }
        // A tag pointing at a tree or blob has no commits to count, so only its presence proves anything.
        if count == 0 && tip.isTag && git(path, ["cat-file", "-t", "\(tip.sha)^{}"])?.trimmed != "commit" {
            return nil
        }
        return count
    }

    private func checkCommits(_ report: inout Report) {
        let path = report.path
        let remotes = networkRemotes(path)
        guard let main = remotes.first(where: { $0.name == "origin" }) ?? remotes.first else {
            report.hard.append(Problem(code: .noRemote))
            return
        }
        report.remote = Self.displayRemote(main.url)

        var server: [String: [String: String]] = [:]
        for remote in remotes { server[remote.name] = Self.serverRefs(path, remote.name) }
        if server.isEmpty {
            report.hard.append(Problem(code: .serverUnreachable, detail: report.remote))
            return
        }

        let tips = Self.tips(path)
        report.branches = tips.filter(\.isBranch).count
        if tips.isEmpty {
            report.hard.append(Problem(code: .noCommits))
            return
        }

        // Only commits that are here too can be compared.
        let onServer = Set(server.values.flatMap(\.values))
        let question = onServer.joined(separator: "\n") + "\n"
        let known = (Self.git(path, ["cat-file", "--batch-check"], input: question) ?? "").lines
            .filter { !$0.hasSuffix("missing") }.compactMap { $0.split(separator: " ").first.map(String.init) }

        var lost: [(name: String, commits: Int)] = []
        var behind: [String] = []
        for tip in tips where !onServer.contains(tip.sha) {
            let missing = Self.missingCommits(path, tip, except: known)
            if missing == 0 { continue }
            let isOnServer = tip.isBranch && server[main.name]?[tip.ref] != nil
            let tracking = "refs/remotes/\(main.name)/\(tip.name)"
            if isOnServer && Self.git(path, ["merge-base", "--is-ancestor", tip.sha, tracking]) != nil {
                // Pushed once, and the server has moved on since. Only GitHub can say if the commit is still in there.
                let slug = Self.githubSlug(main.url)
                if slug.isEmpty || !Self.isOnGitHub(slug, tip.sha, tip.name) { behind.append(tip.name) }
            } else {
                lost.append((tip.name, missing ?? 0))
            }
        }
        if !lost.isEmpty {
            let commits = lost.reduce(0) { $0 + $1.commits }
            let names = lost.prefix(5).map(\.name)
            report.hard.append(Problem(code: .unpushed, count: lost.count, names: names, commits: commits))
        }
        if !behind.isEmpty {
            report.hard.append(Problem(code: .needsFetch, count: behind.count, names: Array(behind.prefix(5))))
        }
    }

    // MARK: whole checks

    /// Full check of a main repository or a submodule.
    func repository(_ path: String, nested: [Report] = []) -> Report {
        var report = Report(path: path, kind: Self.kind(path))
        let stash = (Self.git(path, ["stash", "list"]) ?? "").lines
        if !stash.isEmpty { report.hard.append(Problem(code: .stash, count: stash.count)) }
        checkFiles(&report, checked: Set(nested.filter(\.isClean).map(\.path)))
        for other in nested where !other.isClean && other.kind != .worktree {
            report.hard.append(Problem(code: .nested, detail: other.path.dropping(path.utf8.count + 1)))
        }
        if report.kind == .repo {
            let linked = Self.linkedWorktrees(path).filter(Files.isFolder)
            if !linked.isEmpty { report.hard.append(Problem(code: .worktrees, count: linked.count)) }
            if Files.head(path + "/.gitattributes").contains("filter=lfs") {
                let pending = Self.git(path, ["lfs", "push", "--dry-run", "--all", "origin"], timeout: 30)
                if pending?.trimmed.isEmpty != true { report.hard.append(Problem(code: .lfs)) }
            }
        }
        checkCommits(&report)
        return report
    }

    /// A worktree shares commits with its main repository, so only its own files can be lost.
    func worktree(_ path: String) -> Report {
        var report = Report(path: path, kind: .worktree)
        let common = (Self.git(path, ["rev-parse", "--path-format=absolute", "--git-common-dir"]) ?? "").trimmed
        if common.isEmpty {
            report.hard.append(Problem(code: .gitFailed))
            return report
        }
        report.mainRepo = common.parentPath
        checkFiles(&report, checked: [])
        if Self.git(path, ["symbolic-ref", "--quiet", "HEAD"]) == nil {
            let head = (Self.git(path, ["rev-parse", "HEAD"]) ?? "").trimmed
            let holder = Self.git(path, ["for-each-ref", "--count=1", "--contains", head]) ?? ""
            if holder.trimmed.isEmpty { report.hard.append(Problem(code: .detached)) }
        }
        let first = "worktree \(Files.real(path) ?? path)\n"
        let list = Self.git(report.mainRepo, ["worktree", "list", "--porcelain"]) ?? ""
        let blocks = list.components(separatedBy: "\n\n")
        if blocks.contains(where: { $0.hasPrefix(first) && $0.contains("\nlocked") }) {
            report.hard.append(Problem(code: .locked))
        }
        return report
    }

    /// Repository together with everything nested in it.
    func whole(_ path: String, inner: [String]) -> Report {
        repository(path, nested: inner.map { Self.kind($0) == .worktree ? worktree($0) : repository($0) })
    }

    static func linkedWorktrees(_ path: String) -> [String] {
        // The first one is the main repository itself.
        (git(path, ["worktree", "list", "--porcelain"]) ?? "").lines
            .filter { $0.hasPrefix("worktree ") }.dropFirst().map { $0.dropping("worktree ".count) }
    }

    /// When HEAD last changed: checkout, commit, pull. Background fetches do not touch it.
    static func headMoved(_ path: String) -> Double { Files.info(path + "/.git/logs/HEAD")?.changed ?? 0 }
}
