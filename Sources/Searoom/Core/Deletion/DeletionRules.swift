import Foundation

/// The second lock, independent of what a check has found: a place that is not named here cannot be deleted.
/// macOS, its settings, passwords, mail and app data are not here. Paths are relative to the home folder.
enum DeletionRules {
    /// Never a target themselves, whatever a rule says.
    static let protected: Set = [
        "", "Library", "Library/Application Support", "Library/Caches", "Library/Containers", "Library/Developer",
        "Library/Group Containers", "Library/Keychains", "Library/Logs", "Library/Preferences", "Applications",
        "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", ".ssh", ".gnupg", ".config", ".claude",
        ".claude/projects", ".cache", ".Trash", "go",
    ]

    static func isProtected(_ path: String) -> Bool {
        // The disk ignores case, so the comparison does too.
        protected.contains { $0.caseInsensitiveCompare(path) == .orderedSame }
    }

    static func isAllowed(_ path: String, _ kind: Action.Kind) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first?.lowercased(), let name = parts.last else { return false }
        // The person's own folders, not those of macOS, apps and tools.
        let isOwn =
            !first.hasPrefix(".") && !["library", "applications"].contains(first)
            && !path.lowercased().hasPrefix("go/pkg")
        let isCache =
            !name.hasPrefix("com.apple.")
            && (parts.count == 3 && path.hasPrefix("Library/Caches/") || parts.count == 2 && first == ".cache")

        switch kind {
        case .docker: return false
        case .worktree: return isOwn
        case .trash:
            let isTranscript = parts.count == 4 && path.hasPrefix(".claude/projects/")
            return isOwn || isCache || isTranscript
        case .purge:
            if isOwn { return Tree.dependencyFolders.contains(name) }
            return Caches.known.contains { $0.path == path } || path.hasPrefix("Library/Logs/")
                || isPartOfAppCache(path, parts) || isCache && Caches.isUpdater(name)
        }
    }

    /// Single folders inside the data of JetBrains IDEs and Chromium-based apps. Their neighbors must stay.
    private static func isPartOfAppCache(_ path: String, _ parts: [String]) -> Bool {
        guard let name = parts.last else { return false }
        if path.hasPrefix("Library/Caches/JetBrains/") { return parts.count == 5 && Caches.jetBrains.contains(name) }
        guard path.hasPrefix("Library/Application Support/"), Caches.chromium.contains(name) else { return false }
        return parts.count == 4 || parts.count == 5 && parts[2] == "Google"
    }
}
