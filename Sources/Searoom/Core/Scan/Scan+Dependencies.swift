import Foundation

/// node_modules, virtual environments and build output of idle projects.
extension Scan {
    private static let python = ["requirements.txt", "pyproject.toml", "uv.lock", "Pipfile", "setup.py"]
    /// Files that recreate a folder, by its name.
    private static let manifests = [
        "node_modules": ["package.json"], ".next": ["package.json"], ".nuxt": ["package.json"],
        ".venv": python, "venv": python,
        "target": ["Cargo.toml", "pom.xml"], ".tox": ["tox.ini", "pyproject.toml"],
        ".gradle": ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"],
    ]
    private static let smallestFolder = 5_000_000
    private static let smallestProject = 20_000_000

    /// True if the files that recreate this folder sit next to it.
    static func isRestorable(_ path: String) -> Bool {
        let name = path.fileName
        if [".venv", "venv"].contains(name) && !Files.exists("\(path)/pyvenv.cfg") { return false }
        return manifests[name, default: []].contains { Files.exists("\(path.parentPath)/\($0)") }
    }

    func findDependencies() {
        let repos = Set(tree.repos)
        var byProject: [String: [String]] = [:]
        for path in tree.dependencies
        where isInUserProjects(path) && tree.size(path) >= Self.smallestFolder && Self.isRestorable(path) {
            byProject[project(of: path, repos), default: []].append(path)
        }
        let goneAsAWhole = Set(findings.filter { $0.action?.kind == .worktree }.map(\.path))
        for (project, all) in byProject.sorted(by: { $0.key < $1.key }) where !goneAsAWhole.contains(project) {
            let idle = idleDays(since: usedAt(project))
            guard tree.totalSize(all) >= Self.smallestProject, idle >= config.depsIdleDays, !isBusy(project) else {
                continue
            }
            let isRepo = repos.contains(project)
            let paths = all.filter { !isRepo || GitCheck.git(project, ["ls-files", "--", $0]) == "" }
            if paths.isEmpty { continue }
            findings.append(
                Finding(
                    .deps,
                    .safe,
                    title: t("deps.title", ["name": project.fileName]),
                    why: t("deps.why", ["n": idle]),
                    size: tree.totalSize(paths),
                    path: project,
                    action: Action(kind: .purge, paths: paths, recheck: .deps),
                    facts: [Fact(true, t("ok.ignored_git"))] + Fact.list(paths.map(host.short), limit: 6),
                    idleDays: idle,
                    preselect: true
                )
            )
        }
    }

    /// The repository a folder belongs to, or its parent folder when there is none.
    private func project(of path: String, _ repos: Set<String>) -> String {
        var current = path.parentPath
        while current != home && current.utf8.count > 1 {
            if repos.contains(current) { return current }
            current = current.parentPath
        }
        return path.parentPath
    }
}
