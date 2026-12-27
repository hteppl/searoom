import Foundation

/// Parts of a check that can be switched off in Settings.
enum Part: String, Codable, CaseIterable, Sendable {
    case docker, caches, repos, deps, agents, files, apps

    static let everything = Set(allCases)
    /// Only things that come back by themselves. Does not open projects or ask any server.
    static let light: Set<Part> = [.docker, .caches]

    static func name(_ parts: Set<Part>) -> String {
        switch parts {
        case everything: t("check.full")
        case light: t("check.light")
        default: t("check.custom")
        }
    }

    /// Groups of the disk summary that are measured as a whole. A half of one would look like the real size.
    static func groups(_ parts: Set<Part>) -> Set<DiskGroup> {
        if parts == everything { return DiskGroup.measured }
        var groups: Set<DiskGroup> = [.docker, .system]
        if parts.contains(.caches) { groups.insert(.caches) }
        if parts.contains(.apps) { groups.formUnion([.apps, .appData]) }
        if !parts.isDisjoint(with: [.repos, .deps, .files]) { groups.formUnion([.projects, .personal]) }
        return groups
    }

    /// Folders to measure for `parts`, and folders to stay out of. A full check measures the whole disk.
    static func places(
        _ parts: Set<Part>,
        host: Machine,
        closed: Set<String>
    ) -> (roots: [String], skip: Set<String>) {
        if parts == everything {
            let roots = [host.home] + host.systemFolders
            return (roots.filter { root in !closed.contains { root.isInside($0) } }, closed)
        }
        let wanted = wantedPlaces(parts, host: host)
        let roots = wanted.roots.filter { isReachable($0, host: host, closed: closed) }
        return (withoutOverlaps(roots, skip: wanted.skip), closed.union(wanted.skip))
    }

    private static func wantedPlaces(_ parts: Set<Part>, host: Machine) -> (roots: Set<String>, skip: Set<String>) {
        let home = host.home
        let library = "\(home)/Library"
        // /private is cheap to measure, and without it macOS would look smaller than after a full check.
        var roots = Set(host.systemFolders.filter { $0 == "/private" })
        var skip: Set<String> = []
        if !parts.isDisjoint(with: [.repos, .deps, .files]) {
            roots.insert(home)
            // Projects and personal files are never looked for in these.
            skip = Set(Files.folders(home).filter { $0.fileName.hasPrefix(".") })
            if !parts.contains(.apps) { skip.insert(library) }
            if !parts.contains(.caches) { skip.insert("\(home)/go/pkg") }
        }
        if parts.contains(.apps) {
            roots.formUnion([library, "\(home)/Applications"])
            roots.formUnion(host.systemFolders.filter { $0 == "/Applications" })
        }
        if parts.contains(.caches) { roots.formUnion(Caches.places.map { "\(home)/\($0)" }) }
        if parts.contains(.docker) { roots.formUnion(Docker.diskPaths(home: home)) }
        if parts.contains(.files) {
            roots.formUnion(["\(home)/.Trash", "\(library)/Application Support/MobileSync/Backup"])
        }
        return (roots, skip)
    }

    /// A full check never follows links or leaves the disk, so a partial one must not either.
    private static func isReachable(_ root: String, host: Machine, closed: Set<String>) -> Bool {
        if closed.contains(where: { root.isInside($0) }) { return false }
        guard let relative = host.relative(root) else { return true }
        return Files.real(root) == "\(Files.real(host.home) ?? host.home)/\(relative)"
            && Files.info(root)?.st_dev == Files.info(host.home)?.st_dev
    }

    /// A folder measured twice would lose its hard links the second time. One inside a skipped folder is not measured
    /// with the folder around it, so it stays.
    private static func withoutOverlaps(_ roots: Set<String>, skip: Set<String>) -> [String] {
        roots.filter { root in
            !roots.contains { outer in
                outer != root && root.isInside(outer)
                    && !skip.contains { $0 != outer && root.isInside($0) && $0.isInside(outer) }
            }
        }.sorted()
    }
}
