import Foundation

/// Known caches: where they live, who owns them, how they come back.
struct Caches {
    /// Everything the rules below look at, relative to the home folder.
    static let places = DiskGroup.cacheFolders + ["Library/Application Support"] + known.map(\.path)
    private static let smallest = 20_000_000
    private static let smallestUnknown = 100_000_000
    private static let smallestOfApp = 50_000_000
    private static let largeAppData = 700_000_000
    private static let largeMachine = 1_000_000_000
    private static let oldLogDays = 14.0

    static func isUpdater(_ name: String) -> Bool { name.hasSuffix("-updater") || name.hasSuffix(".ShipIt") }

    let home: String
    let tree: Tree
    let now: Double
    private var found: [Finding] = []
    private var covered: [String] = []

    init(home: String, tree: Tree, now: Double) {
        self.home = home
        self.tree = tree
        self.now = now
    }

    static func scan(home: String, tree: Tree, now: Double) -> [Finding] {
        var caches = Caches(home: home, tree: tree, now: now)
        for item in known where tree.has("\(home)/\(item.path)") {
            caches.add(
                t("cache.app", ["name": item.name]),
                t(item.back),
                ["\(home)/\(item.path)"],
                item.verdict,
                app: item.app
            )
        }
        caches.jetBrainsCaches()
        caches.chromiumCaches()
        caches.otherCaches()
        caches.oldLogs()
        return caches.found
    }

    private mutating func add(
        _ title: String,
        _ why: String,
        _ paths: [String],
        _ verdict: Verdict = .safe,
        app: String = "",
        in folder: String? = nil,
        minimum: Int = smallest
    ) {
        covered += paths
        let size = tree.totalSize(paths)
        if size < minimum { return }
        found.append(
            Finding(
                .caches,
                verdict,
                title: title,
                why: why,
                size: size,
                path: folder ?? paths[0],
                action: Action(kind: .purge, paths: paths),
                quitApp: app,
                preselect: verdict == .safe
            )
        )
    }

    private mutating func jetBrainsCaches() {
        var versions: [Substring: [(version: [Int], path: String)]] = [:]
        for path in tree.children("\(home)/Library/Caches/JetBrains") {
            guard let match = path.fileName.wholeMatch(of: #/([A-Za-z]+)(\d+)\.(\d+)/#),
                let major = Int(match.2), let minor = Int(match.3)
            else { continue }
            versions[match.1, default: []].append(([major, minor], path))
        }
        for (product, items) in versions {
            let newest = items.max { $0.version.lexicographicallyPrecedes($1.version) }?.path
            for item in items {
                let paths = Self.jetBrains.map { "\(item.path)/\($0)" }.filter(tree.has)
                if paths.isEmpty { continue }
                let title = t(item.path == newest ? "cache.app" : "cache.old_ide", ["name": item.path.fileName])
                let app = Self.jetBrainsApps[String(product)] ?? String(product)
                add(title, t("back.index"), paths, app: app, in: item.path)
            }
        }
    }

    private mutating func chromiumCaches() {
        let support = "\(home)/Library/Application Support"
        for folder in tree.children(support) + tree.children("\(support)/Google") {
            let paths = Self.chromium.map { "\(folder)/\($0)" }.filter(tree.has)
            if paths.isEmpty { continue }
            let app = Self.appNames[folder.fileName] ?? folder.fileName
            add(
                t("cache.app", ["name": app]),
                t("back.app"),
                paths,
                app: app,
                in: folder,
                minimum: Self.smallestOfApp
            )
        }
    }

    private mutating func otherCaches() {
        for path in tree.children("\(home)/Library/Caches") + tree.children("\(home)/.cache") {
            let name = path.fileName
            if name.hasPrefix("com.apple.") { continue }
            if Self.isUpdater(name) {
                add(t("cache.app", ["name": name]), t("back.updater"), [path])
            } else if tree.size(path) >= Self.smallestUnknown, !covered.contains(where: { $0.isInside(path) }) {
                found.append(
                    Finding(
                        .caches,
                        .review,
                        title: t("cache.unknown", ["name": name]),
                        why: t("back.unknown"),
                        size: tree.size(path),
                        path: path,
                        action: Action(kind: .trash, paths: [path])
                    )
                )
            }
        }
    }

    private mutating func oldLogs() {
        let root = "\(home)/Library/Logs"
        var old: [String] = []
        var size = 0
        for path in Files.filesBelow(root) {
            guard let info = Files.info(path), info.changed < now - Self.oldLogDays * .day else { continue }
            old.append(path)
            size += info.allocated
        }
        if size < Self.smallest { return }
        found.append(
            Finding(
                .caches,
                .safe,
                title: t("cache.logs"),
                why: t("back.logs"),
                size: size,
                path: root,
                action: Action(kind: .purge, paths: old),
                preselect: true
            )
        )
    }

    /// Large data that must stay. Shown so that nobody deletes it by hand while hunting for space.
    static func appData(home: String, tree: Tree) -> [Finding] {
        func item(_ name: String, _ why: String, _ size: Int, _ path: String) -> Finding {
            Finding(.apps, .keep, title: t("appdata.title", ["name": name]), why: why, size: size, path: path)
        }
        let support = "\(home)/Library/Application Support"
        let machine = "\(support)/Claude/vm_bundles"
        var found: [Finding] = []
        if tree.size(machine) > largeMachine {
            found.append(item("Claude Desktop VM", t("appdata.claude_vm"), tree.size(machine), machine))
        }
        for path in tree.children(support) where path.fileName != "MobileSync" {
            // Caches and the virtual machine are listed on their own.
            let listed = chromium.map { "\(path)/\($0)" } + (machine.isInside(path) ? [machine] : [])
            let size = tree.size(path) - tree.totalSize(listed)
            if size < largeAppData { continue }
            found.append(item(appNames[path.fileName] ?? path.fileName, t("appdata.why"), size, path))
        }
        return found
    }
}
