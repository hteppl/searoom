import Foundation

enum AppInfo {
    static let bundleID = "io.github.searoom"
    static let version = "0.2.0"
}

/// Settings of the person, saved as config.json.
struct Config: Codable, Equatable, Sendable {
    /// Hours, one of `Schedule.choices`.
    var scanEvery = Schedule.day
    var scanHour = 12
    var repoIdleDays = 60
    var depsIdleDays = 30
    var folderIdleDays = 180
    var lowSpaceGB = 15
    var skipAccessNote = false
    /// Ids of findings the person does not want to see.
    var hidden: [String] = []
    /// Switched off parts and not the chosen ones, so a part added in a later version starts switched on.
    var skipped: [Part] = []
    /// Folders the person never wants to see here or lose.
    var excluded: [String] = []
    var checksOnBattery = true
    var showsFreeSpace = true

    var parts: Set<Part> {
        get { Part.everything.subtracting(skipped) }
        set { skipped = Part.allCases.filter { !newValue.contains($0) } }
    }

    enum CodingKeys: String, CodingKey {
        case scanEvery = "scan_every_hours"
        case scanHour = "scan_hour"
        case repoIdleDays = "repo_idle_days"
        case depsIdleDays = "deps_idle_days"
        case folderIdleDays = "folder_idle_days"
        case lowSpaceGB = "low_space_gb"
        case skipAccessNote = "skip_access_note"
        case hidden
        case skipped = "skip_parts"
        case excluded = "excluded_folders"
        case checksOnBattery = "checks_on_battery"
        case showsFreeSpace = "shows_free_space"
    }

    static let idleRange = 7...3650
    static let lowSpaceRange = 1...1000

    init() {}

    /// A damaged field falls back to its default and does not take the others with it.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ standard: T) -> T {
            (try? values.decode(T.self, forKey: key)) ?? standard
        }
        scanEvery = read(.scanEvery, scanEvery)
        scanHour = read(.scanHour, scanHour)
        repoIdleDays = read(.repoIdleDays, repoIdleDays)
        depsIdleDays = read(.depsIdleDays, depsIdleDays)
        folderIdleDays = read(.folderIdleDays, folderIdleDays)
        lowSpaceGB = read(.lowSpaceGB, lowSpaceGB)
        skipAccessNote = read(.skipAccessNote, skipAccessNote)
        hidden = read(.hidden, hidden)
        skipped = read(.skipped, [String]()).compactMap(Part.init)
        excluded = read(.excluded, excluded)
        checksOnBattery = read(.checksOnBattery, checksOnBattery)
        showsFreeSpace = read(.showsFreeSpace, showsFreeSpace)
        clamp()
    }

    /// Brings every value into its allowed range: the file can be edited by hand.
    mutating func clamp() {
        if !Schedule.choices.contains(scanEvery) { scanEvery = Schedule.day }
        scanHour = scanHour.clamped(to: 0...23)
        repoIdleDays = repoIdleDays.clamped(to: Self.idleRange)
        depsIdleDays = depsIdleDays.clamped(to: Self.idleRange)
        folderIdleDays = folderIdleDays.clamped(to: Self.idleRange)
        lowSpaceGB = lowSpaceGB.clamped(to: Self.lowSpaceRange)
        excluded = excluded.filter { $0.hasPrefix("/") && $0 != "/" && $0.isNormalPath }
        if parts.isEmpty { skipped = [] }
    }

    /// True for an excluded folder, for everything in it, and for every folder around it:
    /// deleting that one would delete it too.
    func protects(_ path: String) -> Bool {
        // The disk ignores case, so the comparison does too.
        let path = path.lowercased()
        return excluded.map { $0.lowercased() }.contains { path.isInside($0) || $0.isInside(path) }
    }

    func protects(_ finding: Finding) -> Bool {
        if excluded.isEmpty { return false }
        if let paths = finding.action?.paths { return paths.contains(where: protects) }
        // Without paths it is only shown, so a folder around an excluded one may stay in the list.
        let path = finding.path.lowercased()
        return !path.isEmpty && excluded.contains { path.isInside($0.lowercased()) }
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
