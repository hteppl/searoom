import Foundation

/// Git repositories and worktrees nobody has touched for a while.
extension Scan {
    private static let smallestRepository = 10_000_000
    /// Worktrees are made for one task, so they are offered sooner than repositories.
    private static let worktreeIdleDays = 14
    /// Most of the time goes into waiting for the server.
    private static let parallelChecks = 6

    func checkRepositories() {
        let repos = Set(tree.repos).filter(isInUserProjects).sorted()
        let kinds = Dictionary(uniqueKeysWithValues: repos.map { ($0, GitCheck.kind($0)) })
        let inner = Dictionary(
            uniqueKeysWithValues: repos.map { path in (path, repos.filter { $0 != path && $0.isInside(path) }) }
        )
        let nested = Set(inner.values.joined())

        var idle: [String] = []
        var active: [String] = []
        for path in repos where kinds[path] == .repo && !nested.contains(path) {
            if idleDays(since: usedAt(path)) >= config.repoIdleDays && !isBusy(path) {
                idle.append(path)
            } else {
                active.append(path)
            }
        }
        let worktrees = repos.filter { path in
            kinds[path] == .worktree && idleDays(since: usedAt(path)) >= Self.worktreeIdleDays && !isBusy(path)
        }

        let queue = idle + worktrees
        let reports = inParallel(queue, limit: Self.parallelChecks) { [git] path in
            kinds[path] == .worktree ? git.worktree(path) : git.whole(path, inner: inner[path] ?? [])
        } finished: { [report] done in
            report(ScanProgress(step: 3, stage: t("stage.git"), done: done, of: queue.count))
        }
        findings += reports.filter { tree.size($0.path) >= Self.smallestRepository }.map(finding)
        if !active.isEmpty { findings.append(inUse(active)) }
    }

    private func inUse(_ projects: [String]) -> Finding {
        let names = projects.sorted { tree.size($0) > tree.size($1) }.map(host.short)
        return Finding(
            .projects,
            .keep,
            title: t("active.title", ["n": projects.count]),
            why: t("active.why", ["days": config.repoIdleDays]),
            size: tree.totalSize(projects),
            facts: Fact.list(names)
        )
    }

    private func finding(_ report: GitCheck.Report) -> Finding {
        let idle = idleDays(since: usedAt(report.path))
        let verdict: Verdict = !report.hard.isEmpty ? .keep : !report.soft.isEmpty ? .review : .safe
        let isBlocked = verdict == .keep

        if report.kind == .worktree {
            let isFromAgent = report.path.contains("/.claude/worktrees/")
            let mainRepo = report.mainRepo
            // `git worktree remove` keeps uncommitted work but drops ignored files, so those need a review.
            return Finding(
                isFromAgent ? .agents : .projects,
                verdict,
                title: t("worktree.title", ["name": report.path.fileName]),
                why: isBlocked ? blockedReason(report) : t("worktree.why", ["main": mainRepo.fileName]),
                size: tree.size(report.path),
                path: report.path,
                action: isBlocked ? nil : Action(kind: .worktree, paths: [report.path], main: mainRepo),
                facts: facts(report, idle: idle),
                idleDays: idle
            )
        }
        let why =
            switch verdict {
            case .keep: blockedReason(report)
            case .review: t("repo.soft.why")
            case .safe: t("repo.safe.why", ["remote": report.remote])
            }
        return Finding(
            .projects,
            verdict,
            title: report.path.fileName,
            why: why,
            size: tree.size(report.path),
            path: report.path,
            action: isBlocked ? nil : Action(kind: .trash, paths: [report.path], recheck: .repo),
            facts: facts(report, idle: idle),
            idleDays: idle
        )
    }

    private func facts(_ report: GitCheck.Report, idle: Int) -> [Fact] {
        var facts = [Fact(nil, t("idle.days", ["n": idle]))]
        let trace = agents.trace(report.path)
        if !trace.tools.isEmpty {
            let sessions = trace.sessions > 0 ? ", " + t("agent.sessions", ["n": trace.sessions]) : ""
            let tools = trace.tools.sorted().joined(separator: ", ")
            facts.append(Fact(nil, t("agent.trace", ["tools": tools]) + sessions))
        }

        // Only what the check has really confirmed is called good.
        let codes = report.hardCodes.union(report.softCodes)
        if codes.isDisjoint(with: [.dirty, .hiddenEdits, .gitFailed]) { facts.append(Fact(true, t("ok.committed"))) }
        if report.kind != .worktree {
            if codes.isDisjoint(with: [.unpushed, .needsFetch, .noRemote, .serverUnreachable, .noCommits]) {
                facts.append(Fact(true, t("ok.pushed", ["n": report.branches])))
            }
            if !codes.contains(.stash) { facts.append(Fact(true, t("ok.stash"))) }
        }
        if codes.isDisjoint(with: [.ignored, .gitFailed]) { facts.append(Fact(true, t("ok.outside"))) }
        return facts + (report.hard + report.soft).map { Fact(false, $0.text) }
    }

    private func blockedReason(_ report: GitCheck.Report) -> String {
        if report.hardCodes == [.worktrees] { return t("repo.worktrees.why") }
        let unknown: Set<GitCheck.Code> = [.serverUnreachable, .needsFetch, .gitFailed, .worktrees]
        return t(report.hardCodes.isSubset(of: unknown) ? "repo.unknown.why" : "repo.hard.why")
    }
}
