import Foundation

/// One line of `--json-progress`: which of the steps runs and how far it is.
struct ScanProgress: Codable, Equatable, Sendable {
    static let steps = 4

    var step: Int
    var stage: String
    var done = 0
    var of = 0

    /// Share of the check that is done: every step counts the same, the current one by its own progress.
    var share: Double {
        let current = of > 0 ? min(Double(done) / Double(of), 1) : 0
        return (Double(step - 1) + current) / Double(Self.steps)
    }
}

/// Everything one check has found, as it is saved and shown.
struct ScanResult: Codable, Sendable {
    /// Grows when an older version could not read the file any more.
    static let format = 2

    struct Segment: Codable, Equatable, Identifiable, Sendable {
        var group: DiskGroup
        var size: Int
        var id: DiskGroup { group }

        enum CodingKeys: String, CodingKey {
            case size
            case group = "key"
        }
    }

    var version = format
    var at: Double
    var took: Int
    var total: Int
    var free: Int
    var fullAccess: Bool
    var folders: Int
    var segments: [Segment]
    var findings: [Finding]
    var sums: [String: Int]
    /// nil in results saved before parts could be switched off.
    var parts: [Part]?

    var checked: Set<Part> { parts.map(Set.init) ?? Part.everything }

    enum CodingKeys: String, CodingKey {
        case version, at, took, total, free, folders, segments, findings, sums, parts
        case fullAccess = "full_access"
    }

    /// Takes a deleted item out of the list and out of the disk summary, so it is right before the next check.
    mutating func remove(_ id: String, home: String) {
        guard let gone = findings.first(where: { $0.id == id }) else { return }
        let path = gone.path.isEmpty ? gone.targets.first ?? "" : gone.path
        let group = gone.section == .docker ? .docker : DiskGroup.containing(path, home: home)
        if let index = segments.firstIndex(where: { $0.group == group }) {
            segments[index].size = max(0, segments[index].size - gone.size)
        }
        findings.removeAll { $0.id == id }
        sums = Self.sums(findings)
    }

    /// Measured groups, then everything that could not be measured. Together with free space they make the whole disk.
    func usage(of space: System.Space) -> [Segment] {
        let smallest = 50_000_000
        var parts = segments.filter { $0.size >= smallest }.sorted { $0.size > $1.size }
        let rest = space.total - space.free - parts.reduce(0) { $0 + $1.size }
        if rest >= smallest { parts.append(Segment(group: .rest, size: rest)) }
        return parts
    }

    static func sums(_ findings: [Finding]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: Verdict.allCases.map { ($0.rawValue, findings.total($0)) })
    }
}
