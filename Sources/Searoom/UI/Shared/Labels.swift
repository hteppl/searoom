import SwiftUI

// Names, hints and pictures of the kinds of data.
// The same picture marks a kind in the summary, in the lists and in Settings.

extension Verdict {
    var title: String {
        switch self {
        case .safe: "Safe to delete"
        case .review: "Your call"
        case .keep: "Leave alone"
        }
    }

    var symbol: String {
        switch self {
        case .safe: "checkmark.circle.fill"
        case .review: "questionmark.circle.fill"
        case .keep: "lock.fill"
        }
    }

    var color: Color {
        switch self {
        case .safe: Theme.safe
        case .review: Theme.care
        case .keep: Theme.soft
        }
    }
}

extension DiskGroup {
    var hint: String {
        switch self {
        case .docker: "Images, containers, volumes and build cache"
        case .apps: "Applications folders"
        case .appData: "~/Library without caches"
        case .caches: "~/Library/Caches, ~/.cache, npm and Go downloads"
        case .projects: "Other folders in your home folder"
        case .personal: "Desktop, Documents, Downloads, Movies, Music, Pictures"
        case .tools: "Hidden folders in your home folder, Homebrew and /Library"
        case .system: "The system, its boot, recovery and temporary files, and swap. Never deleted"
        case .rest:
            "Parts switched off in Settings, iCloud Drive, protected system folders, data of other users, "
                + "and without Full Disk Access your private folders"
        }
    }

    var symbol: String {
        switch self {
        case .docker: "shippingbox"
        case .apps: "square.grid.2x2"
        case .appData: "tray.full"
        case .caches: "arrow.triangle.2.circlepath"
        case .projects: "chevron.left.forwardslash.chevron.right"
        case .personal: "person"
        case .tools: "hammer"
        case .system: "laptopcomputer"
        case .rest: "eye.slash"
        }
    }
}

extension Part {
    var title: String {
        switch self {
        case .docker: "Docker"
        case .caches: "Caches"
        case .repos: "Git repositories"
        case .deps: "Dependencies of idle projects"
        case .agents: "Coding agent sessions"
        case .files: "Old files and folders"
        case .apps: "Apps and their data"
        }
    }

    var hint: String {
        switch self {
        case .docker: "Images, containers, volumes and build cache"
        case .caches: "Browsers, package managers, IDEs and logs"
        case .repos: "Idle projects and worktrees. Asks GitHub or your server if everything is there"
        case .deps: "node_modules, virtual environments and build output"
        case .agents: "Old Claude Code transcripts"
        case .files: "Large or long untouched files, installers, the Trash and iPhone backups"
        case .apps: "Apps you have not opened for a long time, and which data takes the most space"
        }
    }

    var symbol: String {
        switch self {
        case .docker: DiskGroup.docker.symbol
        case .caches: DiskGroup.caches.symbol
        case .apps: DiskGroup.apps.symbol
        case .repos: DiskGroup.projects.symbol
        case .deps: "puzzlepiece"
        case .agents: "terminal"
        case .files: "doc"
        }
    }
}

extension Category {
    var title: String {
        switch self {
        case .docker: "Docker"
        case .caches: "Caches"
        case .deps: "Dependencies of idle projects"
        case .projects: "Projects"
        case .agents: "Left by coding agents"
        case .files: "Old files and folders"
        case .apps: "Apps and their data"
        }
    }

    var symbol: String {
        switch self {
        case .docker: Part.docker.symbol
        case .caches: Part.caches.symbol
        case .deps: Part.deps.symbol
        case .projects: Part.repos.symbol
        case .agents: Part.agents.symbol
        case .files: Part.files.symbol
        case .apps: Part.apps.symbol
        }
    }
}
