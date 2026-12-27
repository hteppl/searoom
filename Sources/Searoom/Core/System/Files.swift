import Foundation

extension stat {
    /// Allocated blocks, as `du` counts them, so sparse files such as Docker.raw are honest.
    var allocated: Int { Int(st_blocks) * 512 }
    var changed: Double { Double(st_mtimespec.tv_sec) + Double(st_mtimespec.tv_nsec) / 1e9 }
    var isFolder: Bool { st_mode & S_IFMT == S_IFDIR }
    var isFile: Bool { st_mode & S_IFMT == S_IFREG }
}

/// One name in a folder.
struct Entry {
    let path: String
    let name: String
    let isFolder: Bool
}

/// Reading the disk. Nothing here writes or deletes.
enum Files {
    /// Looks like one file in Finder: photo libraries, apps, virtual machines. Taking a part out would break the whole.
    static let packages: Set = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "aplibrary", "imovielibrary", "fcpbundle", "logicx",
        "band", "lrdata", "lrlibrary",
        "sparsebundle", "backupbundle", "vmwarevm", "pvm", "utm", "vbox", "framework", "bundle", "plugin", "xcarchive",
        "rtfd", "pages", "numbers", "key",
    ]

    /// True if a folder above this path, below `home`, is such a package.
    static func isInsidePackage(_ path: String, home: String) -> Bool {
        var parent = path.parentPath
        while parent.isInside(home) && parent != home {
            if let dot = parent.fileName.lastIndex(of: "."), dot != parent.fileName.startIndex {
                if packages.contains(parent.fileName[dot...].dropFirst().lowercased()) { return true }
                if (try? URL(fileURLWithPath: parent).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true {
                    return true
                }
            }
            parent = parent.parentPath
        }
        return false
    }

    /// Lets tests see every folder that gets opened.
    @TaskLocal static var onOpen: (@Sendable (String) -> Void)?

    static func list(_ path: String) -> [Entry] {
        onOpen?(path)
        guard let dir = opendir(path) else { return [] }
        defer { closedir(dir) }
        let base = path.hasSuffix("/") ? path : path + "/"
        var found: [Entry] = []
        while let entry = readdir(dir) {
            if entry.isSelfOrParent { continue }
            let name = String(cString: entry.namePointer)
            let full = base + name
            let type = Int32(entry.pointee.d_type)
            found.append(Entry(path: full, name: name, isFolder: type == DT_UNKNOWN ? isFolder(full) : type == DT_DIR))
        }
        return found
    }

    static func folders(_ path: String) -> [String] { list(path).filter(\.isFolder).map(\.path) }

    /// Information about the entry itself: links are not followed.
    static func info(_ path: String) -> stat? {
        var result = stat()
        return lstat(path, &result) == 0 ? result : nil
    }

    static func isFolder(_ path: String) -> Bool { info(path)?.isFolder ?? false }
    static func isLink(_ path: String) -> Bool { info(path).map { $0.st_mode & S_IFMT == S_IFLNK } ?? false }
    static func exists(_ path: String) -> Bool { access(path, F_OK) == 0 }
    static func size(_ path: String) -> Int { info(path)?.allocated ?? 0 }

    static func real(_ path: String) -> String? {
        guard let result = realpath(path, nil) else { return nil }
        defer { free(result) }
        return String(cString: result)
    }

    /// First bytes of a text file.
    static func head(_ path: String, limit: Int = 65536) -> String {
        guard let file = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? file.close() }
        return String(decoding: (try? file.read(upToCount: limit)) ?? Data(), as: UTF8.self)
    }

    /// All files below a folder, without following links.
    static func filesBelow(_ root: String) -> [String] {
        var found: [String] = []
        var stack = [root]
        while let folder = stack.popLast() {
            for entry in list(folder) {
                if entry.isFolder { stack.append(entry.path) } else { found.append(entry.path) }
            }
        }
        return found
    }
}

extension UnsafeMutablePointer<dirent> {
    private static let nameOffset = MemoryLayout<dirent>.offset(of: \dirent.d_name)!

    /// The name in place: `pointee.d_name` would copy a kilobyte for every file.
    var namePointer: UnsafePointer<CChar> {
        UnsafeRawPointer(self).advanced(by: Self.nameOffset).assumingMemoryBound(to: CChar.self)
    }

    /// "." and "..", which every folder lists.
    var isSelfOrParent: Bool { strcmp(namePointer, ".") == 0 || strcmp(namePointer, "..") == 0 }
}
