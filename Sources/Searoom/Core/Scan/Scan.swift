import Foundation
import os

/// Puts every check together into one result the interface can show.
///
/// This file measures the disk and runs the parts in order. Each part has a file of its own:
/// `Scan+Repositories`, `Scan+Dependencies`, `Scan+OldItems`, and `Caches` and `Docker`, which need nothing from here.
final class Scan {
    let host: Machine
    let config: Config
    let git: GitCheck
    let fullAccess: Bool
    let report: @Sendable (ScanProgress) -> Void
    private let threads: Int
    private let now = Date().timeIntervalSince1970

    private(set) var tree = Tree()
    private var busy: Set<String> = []
    private(set) lazy var agents = Agents(home: home)
    private var lastUsed: [String: Double] = [:]
    var findings: [Finding] = []

    var home: String { host.home }

    init(
        _ host: Machine,
        _ config: Config,
        threads: Int = 4,
        report: @escaping @Sendable (ScanProgress) -> Void = { _ in }
    ) {
        self.host = host
        self.config = config
        self.threads = threads
        self.report = report
        git = GitCheck(remoteHost: host.remoteHost)
        fullAccess = host.hasFullDiskAccess
    }

    func run() -> ScanResult {
        let parts = config.parts
        measure(parts)
        if !parts.isDisjoint(with: [.repos, .deps, .files]) { busy = host.busyFolders() }

        if parts.contains(.docker) {
            report(ScanProgress(step: 2, stage: t("stage.docker")))
            findings += host.docker() ?? []
        }
        if parts.contains(.caches) { findings += Caches.scan(home: home, tree: tree, now: now) }
        if parts.contains(.repos) { checkRepositories() }
        // After the repositories: dependencies of a worktree that goes as a whole are not offered twice.
        if parts.contains(.deps) { findDependencies() }

        report(ScanProgress(step: 4, stage: t("stage.rest")))
        if parts.contains(.agents) { findOldSessions() }
        if parts.contains(.files) {
            findOldFolders()
            // After everything else: a file inside something already listed is not listed again.
            findOldFiles()
            findOldInstallers()
            findTrashAndBackups()
        }
        if parts.contains(.apps) {
            findings += Caches.appData(home: home, tree: tree)
            findUnusedApps()
        }
        return result(parts)
    }

    private func measure(_ parts: Set<Part>) {
        var closed = Set(Machine.cloudFolders.map { "\(home)/\($0)" } + config.excluded)
        if !fullAccess { closed.formUnion(host.privateFolders) }
        let places = Part.places(parts, host: host, closed: closed)
        // The total is known only from a previous check of the same parts,
        // so the first one shows a count without a share.
        let last = Storage(host).scan().flatMap { $0.checked == parts ? $0.folders : nil } ?? 0
        tree = Tree.measure(places.roots, skip: places.skip, threads: threads) { [report] count in
            report(ScanProgress(step: 1, stage: t("stage.walk"), done: count, of: last))
        }
    }

    private func result(_ parts: Set<Part>) -> ScanResult {
        let space = System.space()
        let sorted = findings.filter { !config.protects($0) }.sorted { $0.size > $1.size }
        return ScanResult(
            at: now,
            took: Int(Date().timeIntervalSince1970 - now),
            total: space.total,
            free: space.free,
            fullAccess: fullAccess,
            folders: tree.folders.count,
            segments: segments(),
            findings: sorted,
            sums: ScanResult.sums(sorted),
            parts: Part.allCases.filter(parts.contains)
        )
    }

    /// Everything that was measured, split into a few groups.
    private func segments() -> [ScanResult.Segment] {
        func sum(_ names: [String]) -> Int { tree.totalSize(names.map { "\(home)/\($0)" }) }
        let dockerPaths = Docker.diskPaths(home: home)
        let docker = tree.totalSize(dockerPaths)
        let caches = DiskGroup.cacheFolders

        var tools = tree.totalSize(["/Library", "/opt", "/usr/local", "/Users/Shared"])
        var projects = 0
        for path in tree.children(home) {
            let name = path.fileName
            if name.hasPrefix(".") {
                if !caches.contains(name) && !dockerPaths.contains(path) { tools += tree.size(path) }
            } else if !(DiskGroup.personalFolders + ["Library", "Applications"]).contains(name) {
                projects += tree.size(path) - (name == "go" ? sum(["go/pkg"]) : 0)
            }
        }
        let inLibrary = tree.totalSize(dockerPaths.filter { $0.isInside("\(home)/Library") }) + sum(["Library/Caches"])

        let sizes: [DiskGroup: Int] = [
            .docker: docker > 0 ? docker : Docker.diskImageSize(home: home),
            .apps: tree.size("/Applications") + sum(["Applications"]),
            .appData: sum(["Library"]) - inLibrary,
            .caches: sum(caches),
            .projects: projects,
            .personal: sum(DiskGroup.personalFolders),
            .tools: tools,
            .system: tree.size("/private") + host.systemVolumes(),
        ]
        let whole = Part.groups(config.parts)
        return sizes.filter { $0.value > 0 && whole.contains($0.key) }
            .map { ScanResult.Segment(group: $0.key, size: $0.value) }
            .sorted { $0.size > $1.size }
    }

    // MARK: questions the parts ask

    func idleDays(since time: Double) -> Int { max(0, Int((now - time) / .day)) }

    func time(daysAgo days: Int) -> Double { now - Double(days) * .day }

    /// A program is working in this folder right now.
    func isBusy(_ path: String) -> Bool { System.isBusy(path, busy) }

    /// The latest sign of a person or an agent: a changed file, a checkout or commit, a session.
    func usedAt(_ path: String) -> Double {
        if let known = lastUsed[path] { return known }
        let time = max(tree.newest(path), GitCheck.headMoved(path), agents.trace(path).last)
        lastUsed[path] = time
        return time
    }

    /// Leaves out clones that tools keep for themselves: ~/.cache, ~/Library, ~/go/pkg and so on.
    func isInUserProjects(_ path: String) -> Bool {
        guard let relative = host.relative(path) else { return false }
        return !relative.hasPrefix(".") && !relative.hasPrefix("Library/") && !relative.hasPrefix("go/pkg/")
            && !Files.isInsidePackage(path, home: home)
    }
}

/// Runs `work` for every item on a few threads and keeps the order of the results.
func inParallel<Item: Sendable, Result: Sendable>(
    _ items: [Item],
    limit: Int,
    _ work: @escaping @Sendable (Item) -> Result,
    finished: @escaping @Sendable (Int) -> Void
) -> [Result] {
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = limit
    let results = OSAllocatedUnfairLock(initialState: [Int: Result]())
    for (index, item) in items.enumerated() {
        queue.addOperation {
            let result = work(item)
            results.withLock {
                $0[index] = result
                finished($0.count)
            }
        }
    }
    queue.waitUntilAllOperationsAreFinished()
    return results.withLock { done in items.indices.compactMap { done[$0] } }
}
