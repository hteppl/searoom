import Foundation

/// Deletes a folder or a file for good.
///
/// Works from open folders and never follows a link, so nothing outside can be reached
/// even if a folder is swapped midway.
enum Remover {
    /// Returns how many entries could not be removed.
    static func purge(_ path: String) -> Int {
        let parent = open(path.parentPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard parent >= 0 else { return 1 }
        defer { close(parent) }
        guard let device = Files.info(path)?.st_dev else { return 0 }
        return remove(path.fileName, in: parent, device: device, canUnlock: false)
    }

    private static func remove(_ name: String, in parent: Int32, device: dev_t, canUnlock: Bool = true) -> Int {
        var info = stat()
        guard fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return errno == ENOENT ? 0 : 1 }
        // Another disk mounted inside is not a part of this folder.
        if info.st_dev != device { return 1 }

        guard info.isFolder else { return unlink(name, in: parent, flags: 0, canUnlock: canUnlock) ? 0 : 1 }
        guard let folder = openFolder(name, in: parent) else { return 1 }
        let failed = names(in: folder).reduce(0) { $0 + remove($1, in: folder, device: device) }
        close(folder)
        if failed > 0 { return failed }
        return unlink(name, in: parent, flags: AT_REMOVEDIR, canUnlock: canUnlock) ? 0 : 1
    }

    /// Go keeps its module cache read-only, so the parent has to become writable first.
    private static func unlink(_ name: String, in parent: Int32, flags: Int32, canUnlock: Bool) -> Bool {
        if unlinkat(parent, name, flags) == 0 || errno == ENOENT { return true }
        return errno == EACCES && canUnlock && fchmod(parent, 0o700) == 0 && unlinkat(parent, name, flags) == 0
    }

    private static func openFolder(_ name: String, in parent: Int32) -> Int32? {
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var folder = openat(parent, name, flags)
        if folder < 0 && errno == EACCES && fchmodat(parent, name, 0o700, AT_SYMLINK_NOFOLLOW) == 0 {
            folder = openat(parent, name, flags)
        }
        return folder >= 0 ? folder : nil
    }

    /// The whole list first: deleting while reading a folder can skip entries.
    private static func names(in folder: Int32) -> [String] {
        let copy = dup(folder)
        guard let dir = fdopendir(copy) else {
            close(copy)
            return []
        }
        defer { closedir(dir) }
        var names: [String] = []
        while let entry = readdir(dir) {
            if !entry.isSelfOrParent { names.append(String(cString: entry.namePointer)) }
        }
        return names
    }
}
