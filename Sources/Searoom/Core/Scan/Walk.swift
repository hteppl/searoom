import Foundation

/// Reads one folder tree with a few threads that share a list of folders still to read.
///
/// `lock` guards everything that can change. A thread collects what it finds in its own `Findings`,
/// so the lock is taken only to get a folder and to hand over the folders inside it.
final class Walk: @unchecked Sendable {
    /// The same on every name of a file with several hard links.
    struct Link: Hashable {
        let device: dev_t
        let node: ino_t
    }

    struct LinkedFile {
        let folder: Int
        let name: String
        let size: Int
        let changed: Double
    }

    struct Findings {
        var folders: [(index: Int, folder: Tree.Folder)] = []
        var repos: [String] = []
        var dependencies: [String] = []
        var bigFiles: [Tree.BigFile] = []
        var linked: [(link: Link, file: LinkedFile)] = []
    }

    private struct Visit {
        let index: Int
        let path: String
        let isInDependencies: Bool
    }

    /// Every folder and the number of the one around it, by number.
    private(set) var paths: [String]
    private(set) var parents: [Int?] = [nil]
    private(set) var findings: [Findings] = []

    private let device: dev_t
    private let skip: Set<String>
    private let countedBefore: Int
    private let progress: (@Sendable (Int) -> Void)?
    private let onOpen = Files.onOpen

    private let lock = NSCondition()
    private var waiting: [Visit]
    /// Folders being read right now. They can still add new ones to `waiting`.
    private var active = 0
    private var done = 0

    init(root: String, device: dev_t, skip: Set<String>, countedBefore: Int, progress: (@Sendable (Int) -> Void)?) {
        self.device = device
        self.skip = skip
        self.countedBefore = countedBefore
        self.progress = progress
        paths = [root]
        waiting = [Visit(index: 0, path: root, isInDependencies: false)]
    }

    func fullPath(_ file: LinkedFile) -> String { paths[file.folder] + "/" + file.name }

    func run(threads: Int) {
        DispatchQueue.concurrentPerform(iterations: threads) { _ in
            var found = Findings()
            while let visit = next() {
                finish(read(visit, &found), of: visit)
            }
            lock.withLock { findings.append(found) }
        }
    }

    /// Waits while other threads may still find folders. nil means the whole tree has been read.
    private func next() -> Visit? {
        lock.withLock {
            while waiting.isEmpty && active > 0 { lock.wait() }
            guard let visit = waiting.popLast() else { return nil }
            active += 1
            return visit
        }
    }

    private func finish(_ inside: [(path: String, isDependency: Bool)], of visit: Visit) {
        lock.withLock {
            for folder in inside {
                waiting.append(
                    Visit(
                        index: paths.count,
                        path: folder.path,
                        isInDependencies: visit.isInDependencies || folder.isDependency
                    )
                )
                paths.append(folder.path)
                parents.append(visit.index)
            }
            active -= 1
            done += 1
            if let progress, (countedBefore + done).isMultiple(of: 2000) { progress(countedBefore + done) }
            if active == 0 || !inside.isEmpty { lock.broadcast() }
        }
    }

    /// Adds up the files of one folder and returns the folders in it.
    private func read(_ visit: Visit, _ found: inout Findings) -> [(path: String, isDependency: Bool)] {
        let path = visit.path
        var folder = Tree.Folder()
        var inside: [(path: String, isDependency: Bool)] = []
        defer { found.folders.append((visit.index, folder)) }

        onOpen?(path)
        guard let dir = opendir(path) else { return [] }
        defer { closedir(dir) }
        let descriptor = dirfd(dir)
        while let entry = readdir(dir) {
            if entry.isSelfOrParent { continue }
            let name = entry.namePointer
            var info = stat()
            guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            let isGit = strcmp(name, ".git") == 0

            if info.isFolder {
                if info.st_dev != device { continue }
                if isGit && !visit.isInDependencies { found.repos.append(path) }
                let name = String(cString: name)
                let full = path + "/" + name
                let isDependency = Tree.dependencyFolders.contains(name)
                if isDependency && !visit.isInDependencies { found.dependencies.append(full) }
                if !skip.contains(full) { inside.append((full, isDependency)) }
                continue
            }

            // Worktrees and submodules have a file with this name.
            if isGit && info.isFile && !visit.isInDependencies { found.repos.append(path) }
            if info.changed > folder.newest && strcmp(name, ".DS_Store") != 0 { folder.newest = info.changed }
            if info.st_nlink > 1 {
                let file = LinkedFile(
                    folder: visit.index,
                    name: String(cString: name),
                    size: info.allocated,
                    changed: info.changed
                )
                found.linked.append((Link(device: info.st_dev, node: info.st_ino), file))
                continue
            }
            folder.size += info.allocated
            if info.allocated >= Tree.bigFileSize {
                let full = path + "/" + String(cString: name)
                found.bigFiles.append(.init(path: full, size: info.allocated, changed: info.changed))
            }
        }
        return inside
    }
}
