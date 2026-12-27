/// A group of the disk summary. The raw value is stored with every result.
enum DiskGroup: String, Codable, CaseIterable, Sendable {
    case docker, apps
    case appData = "appdata"
    case caches, projects, personal, tools, system
    /// What could not be measured.
    case rest

    static let measured = Set(allCases).subtracting([.rest])
    static let personalFolders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public"]
    static let cacheFolders = ["Library/Caches", ".cache", ".npm", "go/pkg"]

    var title: String {
        switch self {
        case .docker: "Docker"
        case .apps: "Apps"
        case .appData: "App data"
        case .caches: "Caches"
        case .projects: "Projects"
        case .personal: "Personal files"
        case .tools: "Developer tools"
        case .system: "macOS"
        case .rest: "Not checked"
        }
    }

    /// The group a path is counted in. Docker is known by its section and not by a path.
    static func containing(_ path: String, home: String) -> DiskGroup {
        func isIn(_ names: [String]) -> Bool { names.contains { path.isInside("\(home)/\($0)") } }
        if isIn(cacheFolders) { return .caches }
        if isIn(["Applications"]) || path.isInside("/Applications") { return .apps }
        if isIn(["Library"]) { return .appData }
        if isIn(personalFolders) { return .personal }
        return path.hasPrefix(home + "/.") || !path.isInside(home) ? .tools : .projects
    }
}
