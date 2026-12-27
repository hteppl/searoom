import CryptoKit
import Foundation

/// How sure the app is that an item can go.
enum Verdict: String, Codable, CaseIterable, Sendable { case safe, review, keep }

/// The heading an item is listed under.
enum Category: String, Codable, Sendable { case docker, caches, deps, projects, agents, files, apps }

/// A line of evidence: good, bad or neutral. Stored as [true | false | null, text].
struct Fact: Codable, Equatable, Sendable {
    var good: Bool?
    var text: String

    init(_ good: Bool?, _ text: String) {
        self.good = good
        self.text = text
    }

    init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        good = try values.decodeNil() ? nil : values.decode(Bool.self)
        text = try values.decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.unkeyedContainer()
        if let good { try values.encode(good) } else { try values.encodeNil() }
        try values.encode(text)
    }

    /// Neutral lines, one for each name. The rest is only counted.
    static func list(_ names: [String], limit: Int = 12) -> [Fact] {
        let more = names.count > limit ? [Fact(nil, "+\(names.count - limit)")] : []
        return names.prefix(limit).map { Fact(nil, $0) } + more
    }
}

/// Things without a path, such as Docker images.
struct Item: Codable, Equatable, Sendable {
    var name: String
    var size: Int
    var changed = 0.0
    var note = ""
}

/// What deleting an item does. Which fields are used depends on `kind`.
struct Action: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Deletes `paths` for good.
        case purge
        /// Moves `paths` to the Trash.
        case trash
        /// Runs Docker `commands`.
        case docker
        /// Lets git remove the worktree in `paths` from the repository `main`.
        case worktree
    }

    /// What has to be true again right before deleting.
    enum Recheck: String, Codable, Sendable { case repo, deps, idle }

    var kind: Kind
    var paths: [String]?
    var recheck: Recheck?
    /// Names an item that has no path of its own, see `Finding.id`.
    var what: String?
    /// The repository a worktree belongs to.
    var main: String?
    var commands: [[String]]?
    /// Image ids by reference, to notice a tag that moved after the check.
    var ids: [String: String]?
}

/// One line of the result: what was found, whether it can go, and what exactly deleting it does.
struct Finding: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var section: Category
    var verdict: Verdict
    var title: String
    var why: String
    var size: Int
    var path: String
    /// nil means the app only shows it.
    var action: Action?
    var facts: [Fact]
    var idleDays: Int?
    /// This app has to be closed before deleting.
    var quitApp: String
    /// Chosen from the start. Only for things that come back by themselves.
    var preselect: Bool
    var items: [Item]

    enum CodingKeys: String, CodingKey {
        case id, section, verdict, title, why, size, path, action, facts, preselect, items
        case idleDays = "idle_days"
        case quitApp = "quit_app"
    }

    init(
        _ section: Category,
        _ verdict: Verdict,
        title: String,
        why: String,
        size: Int,
        path: String = "",
        action: Action? = nil,
        facts: [Fact] = [],
        idleDays: Int? = nil,
        quitApp: String = "",
        preselect: Bool = false,
        items: [Item] = []
    ) {
        self.section = section
        self.verdict = verdict
        self.title = title
        self.why = why
        self.size = size
        self.path = path
        self.action = action
        self.facts = facts
        self.idleDays = idleDays
        self.quitApp = quitApp
        self.preselect = preselect
        self.items = items
        // The id survives rescans, so "do not suggest" keeps working after the text or size changes.
        let key = "\(section.rawValue)|\(path.isEmpty ? action?.what ?? title : path)"
        id = Insecure.SHA1.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    var isDeletable: Bool { action != nil && verdict != .keep }

    /// What the action would remove, or the item itself when there is no action.
    var targets: [String] {
        if let paths = action?.paths, !paths.isEmpty { return paths }
        return path.isEmpty ? [] : [path]
    }
}

extension Collection<Finding> {
    /// Total size without counting a folder twice when its parent is in the list too.
    var totalSize: Int {
        var places: [(path: String, depth: Int, size: Int)] = []
        var total = 0
        for finding in self {
            let targets = finding.action?.paths ?? []
            if targets.count == 1 {
                places.append((targets[0], targets[0].pathDepth * 2, finding.size))
            } else if !targets.isEmpty && !finding.path.isEmpty {
                // Only a part of its folder goes, so it sits one step below the folder itself.
                places.append((finding.path + "/\0", finding.path.pathDepth * 2 + 1, finding.size))
            } else {
                total += finding.size
            }
        }
        var counted: Set<String> = []
        for place in places.sorted(by: { $0.depth < $1.depth }) where !hasParent(of: place.path, in: counted) {
            counted.insert(place.path)
            total += place.size
        }
        return total
    }

    private func hasParent(of path: String, in counted: Set<String>) -> Bool {
        var parent = path.parentPath
        while parent.utf8.count > 1 {
            if counted.contains(parent) { return true }
            parent = parent.parentPath
        }
        return false
    }

    /// Sizes for the summary: what can be deleted here, or everything for the "leave alone" list.
    func total(_ verdict: Verdict) -> Int {
        filter { $0.verdict == verdict && (verdict == .keep || $0.action != nil) }.totalSize
    }
}
