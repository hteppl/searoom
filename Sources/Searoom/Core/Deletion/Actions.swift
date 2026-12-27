import Foundation

/// Runs the action of a finding. Everything is checked again right before that, because a check can be a day old.
struct Actions: Sendable {
    struct Refused: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    struct Outcome: Codable, Sendable {
        var ok = true
        var freed = 0
        var trashed = 0
        var message = ""
    }

    let host: Machine
    var imageID: @Sendable (String) -> String = Actions.currentImageID
    var isDockerLocal: @Sendable () -> Bool = Docker.isLocal
    var runDocker: @Sendable ([String]) -> Tool.Output? = { Tool.run(["docker"] + $0, timeout: 1800) }

    init(_ host: Machine) { self.host = host }

    func perform(_ finding: Finding) -> Outcome {
        // With administrator rights a mistake could reach macOS itself, so the app never deletes with them.
        guard let action = finding.action, finding.verdict != .keep, geteuid() != 0 else {
            return Outcome(ok: false, message: t("err.unsafe"))
        }
        let paths = (action.paths ?? []).filter { Files.info($0) != nil }
        if action.kind != .docker && paths.isEmpty { return Outcome(message: t("err.gone")) }

        let before = System.space().free
        var outcome = Outcome()
        do {
            if !finding.quitApp.isEmpty && host.runningApps().contains(finding.quitApp.lowercased()) {
                throw Refused(reason: t("err.running", ["app": finding.quitApp]))
            }
            if action.kind != .docker {
                let config = Storage(host).config()
                for path in paths {
                    try checkPlace(path, action.kind)
                    if config.protects(path) { throw Refused(reason: t("err.excluded")) }
                }
                try checkForChanges(finding, action, paths, config)
            }
            switch action.kind {
            case .docker: try docker(action.commands ?? [], ids: action.ids ?? [:])
            case .worktree: try removeWorktree(paths[0], main: action.main ?? "", finding.verdict)
            case .trash:
                for path in paths { try host.moveToTrash(path) }
                outcome.trashed = finding.size
            case .purge:
                let failed = paths.reduce(0) { $0 + Remover.purge($1) }
                if failed > 0 { outcome.message = t("err.partial", ["n": failed]) }
            }
            // Moving to the Trash frees nothing yet.
            if action.kind != .trash { outcome.freed = max(0, System.space().free - before) }
        } catch {
            outcome.ok = false
            outcome.message = error.localizedDescription
        }
        log(finding, action, outcome)
        return outcome
    }

    // MARK: checks before deleting

    /// Only real paths strictly inside the home folder; a symlink on the way could lead anywhere.
    func checkPath(_ path: String) throws {
        guard path.isNormalPath, let relative = host.relative(path), !DeletionRules.isProtected(relative),
            let real = Files.real(path), let home = Files.real(host.home), real == "\(home)/\(relative)",
            Files.info(path)?.st_dev == Files.info(home)?.st_dev, !Files.isInsidePackage(path, home: host.home)
        else { throw Refused(reason: t("err.unsafe")) }
    }

    /// Only looks and never deletes, so it can be tried on any path.
    func checkPlace(_ path: String, _ kind: Action.Kind) throws {
        try checkPath(path)
        guard let relative = host.relative(path), DeletionRules.isAllowed(relative, kind) else {
            throw Refused(reason: t("err.unsafe"))
        }
    }

    /// Repeats the part of the check that made this item deletable.
    private func checkForChanges(_ finding: Finding, _ action: Action, _ paths: [String], _ config: Config) throws {
        guard let recheck = action.recheck else { return }
        let busy = host.busyFolders()
        // Dependencies are in use when anything works in their project.
        let inUse = recheck == .deps ? [finding.path] : paths
        if inUse.contains(where: { System.isBusy($0, busy) }) { throw Refused(reason: t("err.busy")) }

        switch recheck {
        case .deps:
            for path in paths where !Scan.isRestorable(path) || isTracked(path) { throw Self.changed(path.fileName) }
        case .repo:
            let inner = Tree.measure([paths[0]]).repos.filter { $0 != paths[0] }
            let report = GitCheck(remoteHost: host.remoteHost).whole(paths[0], inner: inner)
            if let problem = report.objection(for: finding.verdict) { throw Self.changed(problem.text) }
            try checkIdle(paths[0], days: config.repoIdleDays)
        case .idle:
            try checkIdle(paths[0], days: config.folderIdleDays)
        }
    }

    private func checkIdle(_ path: String, days: Int) throws {
        let idle = Int((Date().timeIntervalSince1970 - Tree.measure([path]).newest(path)) / .day)
        if idle < days { throw Self.changed(t("idle.days", ["n": idle])) }
    }

    /// If git cannot answer inside a repository, the folder counts as tracked.
    private func isTracked(_ path: String) -> Bool {
        if let listed = GitCheck.git(path.parentPath, ["ls-files", "--", path]) { return !listed.isEmpty }
        var parent = path.parentPath
        while parent.isInside(host.home) && parent != host.home {
            if Files.info("\(parent)/.git") != nil { return true }
            parent = parent.parentPath
        }
        return false
    }

    private static func changed(_ what: String) -> Refused { Refused(reason: t("err.changed", ["what": what])) }

    // MARK: ways to delete

    @Sendable static func moveToTrash(_ path: String) throws {
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
        } catch {
            throw Refused(reason: t("err.failed", ["what": error.localizedDescription]))
        }
    }

    private func removeWorktree(_ path: String, main: String, _ verdict: Verdict) throws {
        if let problem = GitCheck(remoteHost: host.remoteHost).worktree(path).objection(for: verdict) {
            throw Self.changed(problem.text)
        }
        let command = ["git"] + GitCheck.safeOptions + ["-C", main, "worktree", "remove", path]
        let result = Tool.run(command, timeout: 300)
        if result?.status != 0 {
            throw Refused(reason: t("err.failed", ["what": (result?.errorText ?? path).prefix(200)]))
        }
    }

    func docker(_ commands: [[String]], ids: [String: String]) throws {
        guard commands.allSatisfy(Docker.isAllowed) else { throw Refused(reason: t("err.unsafe")) }
        guard isDockerLocal() else { throw Refused(reason: t("docker.remote")) }
        var errors: [String] = []
        for command in commands {
            // A tag can point to a newer image than the one shown to the person, so it is resolved again.
            if let name = command.last, let expected = ids[name], imageID(name) != expected {
                errors.append(t("err.changed", ["what": name]))
                continue
            }
            let result = runDocker(command)
            if result?.status != 0 { errors.append(String((result?.errorText ?? "timeout").prefix(200))) }
        }
        // One image that is suddenly in use does not make the rest a failure.
        if let first = errors.first, errors.count == commands.count {
            throw Refused(reason: t("err.docker", ["what": first]))
        }
    }

    @Sendable private static func currentImageID(_ reference: String) -> String {
        let result = Tool.run(["docker", "image", "inspect", "--format", "{{.Id}}", reference])
        guard let result, result.status == 0 else { return "" }
        return result.text.trimmed
    }

    private func log(_ finding: Finding, _ action: Action, _ outcome: Outcome) {
        struct Row: Encodable {
            let at = Date().timeIntervalSince1970
            let title: String
            let path: String
            let kind: Action.Kind
            let size: Int
            let ok: Bool
            let freed: Int
            let trashed: Int
            let message: String
        }
        Storage(host).appendHistory(
            Row(
                title: finding.title,
                path: finding.path,
                kind: action.kind,
                size: finding.size,
                ok: outcome.ok,
                freed: outcome.freed,
                trashed: outcome.trashed,
                message: outcome.message
            )
        )
    }
}
