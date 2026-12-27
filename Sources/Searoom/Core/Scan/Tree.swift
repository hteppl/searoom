import Foundation

/// The result of one pass over the disk: size and last change of every folder, git repositories, large files.
struct Tree {
    struct Folder {
        var size = 0
        var newest = 0.0
    }

    struct BigFile {
        let path: String
        let size: Int
        let changed: Double
    }

    /// Changes inside these folders say nothing about whether a person still works on the project.
    static let noiseFolders: Set<String> = [
        ".git", "node_modules", ".venv", "venv", "__pycache__", ".next", ".nuxt", ".turbo", "target",
        ".gradle", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".tox", ".parcel-cache", ".cache",
    ]
    static let dependencyFolders: Set<String> = [
        "node_modules", ".venv", "venv", "target", ".next", ".nuxt", ".gradle", ".tox",
    ]
    static let bigFileSize = 300_000_000

    var folders: [String: Folder] = [:]
    var repos: [String] = []
    var dependencies: [String] = []
    var bigFiles: [BigFile] = []

    func has(_ path: String) -> Bool { folders[path] != nil }
    func size(_ path: String) -> Int { folders[path]?.size ?? 0 }
    func newest(_ path: String) -> Double { folders[path]?.newest ?? 0 }
    func totalSize(_ paths: some Sequence<String>) -> Int { paths.reduce(0) { $0 + size($1) } }

    func children(_ path: String) -> [String] {
        // Skipped on purpose: even listing it could ask for permission.
        guard has(path) else { return [] }
        return Files.folders(path).filter(has)
    }

    /// Measures `roots` with everything below them. Links are not followed and other disks are not entered.
    ///
    /// - Parameters:
    ///   - skip: Folders to stay out of. A root is measured even if it is one of them.
    ///   - threads: Reading a folder is mostly waiting for the disk, so a few threads finish several times sooner.
    ///   - progress: Called with the number of folders read so far.
    static func measure(
        _ roots: [String],
        skip: Set<String> = [],
        threads: Int = 4,
        progress: (@Sendable (Int) -> Void)? = nil
    ) -> Tree {
        var tree = Tree()
        var seenLinks: Set<Walk.Link> = []
        var count = 0
        for root in roots {
            guard let device = Files.info(root)?.st_dev else { continue }
            let walk = Walk(root: root, device: device, skip: skip, countedBefore: count, progress: progress)
            walk.run(threads: threads)
            count += walk.paths.count
            tree.add(walk, &seenLinks)
        }
        // Threads finish in any order, and the result must not depend on it.
        tree.repos.sort()
        tree.dependencies.sort()
        tree.bigFiles.sort { $0.path < $1.path }
        return tree
    }

    private mutating func add(_ walk: Walk, _ seenLinks: inout Set<Walk.Link>) {
        var totals = [Folder](repeating: Folder(), count: walk.paths.count)
        // A file with several names takes its space once. It counts for the first folder in alphabetical order.
        var owners: [Walk.Link: Walk.LinkedFile] = [:]
        for found in walk.findings {
            for (index, folder) in found.folders { totals[index] = folder }
            repos += found.repos
            dependencies += found.dependencies
            bigFiles += found.bigFiles
            for (link, file) in found.linked where !seenLinks.contains(link) {
                let isFirst = owners[link].map { walk.fullPath(file) < walk.fullPath($0) } ?? true
                if isFirst { owners[link] = file }
            }
        }
        for (link, file) in owners {
            seenLinks.insert(link)
            totals[file.folder].size += file.size
            if file.size >= Self.bigFileSize {
                bigFiles.append(BigFile(path: walk.fullPath(file), size: file.size, changed: file.changed))
            }
        }

        folders.reserveCapacity(folders.count + totals.count)
        // A folder always gets its number before the folders inside it, so from the end every sum is complete.
        for index in totals.indices.reversed() {
            let path = walk.paths[index]
            if let parent = walk.parents[index] {
                totals[parent].size += totals[index].size
                if !Self.noiseFolders.contains(path.fileName) {
                    totals[parent].newest = max(totals[parent].newest, totals[index].newest)
                }
            }
            folders[path] = totals[index]
        }
    }
}
