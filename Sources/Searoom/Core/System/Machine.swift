import Foundation

/// What the rules need to know about this Mac. Tests replace the parts that would reach outside a temporary folder.
struct Machine: Sendable {
    var home = NSHomeDirectory()
    var dataFolder =
        ProcessInfo.processInfo.environment["SEAROOM_DATA_DIR"]
        ?? NSHomeDirectory() + "/Library/Application Support/Searoom"
    var systemFolders = ["/Applications", "/Library", "/opt", "/usr/local", "/Users/Shared", "/private"]
    var busyFolders: @Sendable () -> Set<String> = System.busyFolders
    var runningApps: @Sendable () -> Set<String> = System.runningApps
    var remoteHost: @Sendable (String) -> String = GitCheck.networkHost
    var systemVolumes: @Sendable () -> Int = System.otherVolumes
    /// nil when Docker is not installed.
    var docker: @Sendable () -> [Finding]? = Docker.scan
    var moveToTrash: @Sendable (String) throws -> Void = Actions.moveToTrash

    func short(_ path: String) -> String {
        path.isInside(home) ? "~" + path.dropping(home.utf8.count) : path
    }

    /// Path relative to the home folder; nil for the home folder itself and everything outside it.
    func relative(_ path: String) -> String? {
        path.isInside(home) && path != home ? path.dropping(home.utf8.count + 1) : nil
    }

    var hasFullDiskAccess: Bool {
        let file = open("\(home)/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY | O_CLOEXEC)
        if file >= 0 { close(file) }
        return file >= 0
    }

    /// Everything to stay out of while the app has no Full Disk Access.
    var privateFolders: [String] {
        let library = "\(home)/Library"
        var found = Machine.promptingFolders.map { "\(home)/\($0)" }
        found += Files.list(library).filter { !Machine.openLibrary.contains($0.name) }.map(\.path)
        for base in ["\(library)/Application Support", "\(library)/Caches"] {
            let apple = Files.list(base).filter { entry in
                Machine.appleData.contains { entry.name.hasPrefix($0) }
            }
            found += apple.map(\.path)
        }
        return found
    }

    /// Without Full Disk Access every one of these makes macOS show its own permission dialog.
    static let promptingFolders = [
        "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures",
        "Library/Containers", "Library/Group Containers",
    ]
    /// The only parts of ~/Library worth measuring that never ask. Others belong to Photos, Music, Mail and so on:
    /// opening one makes macOS show a dialog, and the check stands still until someone answers it.
    static let openLibrary: Set = [
        "Application Support", "Caches", "Logs", "Developer", "pnpm", "Android", "Fonts", "LaunchAgents",
    ]
    static let appleData = [
        "com.apple.", "AddressBook", "CallHistory", "MobileSync", "FaceTime", "Knowledge", "CloudDocs",
    ]
    /// Listing iCloud and other cloud folders can start downloading files that are only online.
    static let cloudFolders = ["Library/Mobile Documents", "Library/CloudStorage"]
}
