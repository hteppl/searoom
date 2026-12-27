import Foundation

/// Old transcripts, folders, files, installers and apps. Except for apps none of it comes back by itself,
/// so nothing here is ever called safe.
extension Scan {
    private static let smallestGroup = 20_000_000
    private static let smallestFolder = 50_000_000
    private static let smallestApp = 150_000_000
    private static let oldFileDays = 90
    private static let oldInstallerDays = 30

    func findOldSessions() {
        let days = config.repoIdleDays
        let paths = Agents.oldSessions(before: time(daysAgo: days), home: home)
        let size = paths.reduce(0) { $0 + (tree.has($1) ? tree.size($1) : Files.size($1)) }
        if size < Self.smallestGroup { return }
        findings.append(
            Finding(
                .agents,
                .review,
                title: t("sessions.title", ["days": days]),
                why: t("sessions.why"),
                size: size,
                path: "\(home)/.claude/projects",
                action: Action(kind: .trash, paths: paths, what: "claude-sessions")
            )
        )
    }

    /// Folders directly in the home folder, in Desktop, Documents and Downloads, and next to repositories.
    func findOldFolders() {
        let repos = tree.repos.filter(isInUserProjects)
        let top = tree.children(home)
        let workspaces = Set(repos.map(\.parentPath)).intersection(top)
        let folders =
            workspaces.sorted().flatMap(tree.children) + top.filter { !workspaces.contains($0) }
            + ["Desktop", "Documents", "Downloads"].flatMap { tree.children("\(home)/\($0)") }
        let notOffered = DiskGroup.personalFolders + ["go", "Applications"]
        for path in folders {
            guard let relative = host.relative(path), !relative.hasPrefix("."), !relative.hasPrefix("Library"),
                !notOffered.contains(relative), tree.size(path) >= Self.smallestFolder,
                !repos.contains(where: { $0.isInside(path) })
            else { continue }
            let idle = idleDays(since: usedAt(path))
            // No file dates at all means the folder could not be read, not that it is ancient.
            guard tree.newest(path) > 0, idle >= config.folderIdleDays, !isBusy(path) else { continue }
            findings.append(
                Finding(
                    .files,
                    .review,
                    title: path.fileName,
                    why: t("folder.why", ["n": idle]),
                    size: tree.size(path),
                    path: path,
                    action: Action(kind: .trash, paths: [path], recheck: .idle),
                    idleDays: idle
                )
            )
        }
    }

    func findOldFiles() {
        let covered = findings.flatMap { $0.action?.paths ?? [] } + tree.repos.filter(isInUserProjects)
        for file in tree.bigFiles {
            let idle = idleDays(since: file.changed)
            guard idle >= Self.oldFileDays, isInUserProjects(file.path),
                !covered.contains(where: { file.path.isInside($0) })
            else { continue }
            findings.append(
                Finding(
                    .files,
                    .review,
                    title: file.path.fileName,
                    why: t("file.why", ["n": idle]),
                    size: file.size,
                    path: file.path,
                    action: Action(kind: .trash, paths: [file.path]),
                    idleDays: idle
                )
            )
        }
    }

    func findOldInstallers() {
        // Without the access even listing Downloads would make macOS ask for it.
        guard fullAccess else { return }
        let folder = "\(home)/Downloads"
        let listed = Set(findings.flatMap { $0.action?.paths ?? [] })
        let old = Files.list(folder).filter { entry in
            guard [".dmg", ".pkg", ".iso"].contains(where: entry.name.lowercased().hasSuffix),
                !listed.contains(entry.path), let info = Files.info(entry.path)
            else { return false }
            return info.isFile && idleDays(since: info.changed) >= Self.oldInstallerDays
        }
        let size = old.reduce(0) { $0 + Files.size($1.path) }
        if size < Self.smallestGroup { return }
        findings.append(
            Finding(
                .files,
                .review,
                title: t("installer.title"),
                why: t("installer.why"),
                size: size,
                path: folder,
                action: Action(kind: .trash, paths: old.map(\.path), what: "installers"),
                facts: Fact.list(old.map(\.name))
            )
        )
    }

    /// Only shown: Finder empties the Trash and manages backups better.
    func findTrashAndBackups() {
        let places = [
            ("\(home)/.Trash", t("trash.title"), t("trash.why")),
            ("\(home)/Library/Application Support/MobileSync/Backup", t("backup.title"), t("backup.why")),
        ]
        for (path, title, why) in places where tree.size(path) >= Self.smallestGroup {
            findings.append(Finding(.files, .review, title: title, why: why, size: tree.size(path), path: path))
        }
    }

    func findUnusedApps() {
        let apps = tree.children("/Applications").filter { $0.hasSuffix(".app") && tree.size($0) >= Self.smallestApp }
        if apps.isEmpty { return }
        let question = ["/usr/bin/mdls", "-raw", "-nullMarker", "-", "-name", "kMDItemLastUsedDate"]
        guard let answer = Tool.run(question + apps) else { return }
        for (path, date) in zip(apps, answer.text.zeroSeparated(keepsEmpty: true)) {
            guard let opened = parseToolDate(date) else { continue }
            let idle = idleDays(since: opened)
            if idle < config.folderIdleDays { continue }
            findings.append(
                Finding(
                    .apps,
                    .review,
                    title: String(path.fileName.dropLast(4)),
                    why: t("app.why", ["n": idle]),
                    size: tree.size(path),
                    path: path,
                    idleDays: idle
                )
            )
        }
    }
}
