import Foundation

/// Shows what is inside a finding: exactly what an action would remove and what stays next to it.
struct Contents {
    struct Row: Identifiable {
        var name: String
        var path = ""
        var isFolder = false
        var size: Int
        var changed: Double
        var note = ""
        /// Something inside is deleted and the rest stays.
        var partly = false
        var id: String { path.isEmpty ? name : path }
    }

    static let limit = 200
    var deleted: [Row] = []
    var kept: [Row] = []
    var more = 0

    /// Entries of one folder, or of the finding itself when no path is given.
    static func read(_ finding: Finding, _ path: String? = nil) -> Contents {
        if let path {
            guard isAllowed(finding, path), !Files.isLink(path) else { return Contents() }
            return cut(rows(Files.list(path).map(\.path)))
        }
        if !finding.items.isEmpty {
            return cut(finding.items.map { Row(name: $0.name, size: $0.size, changed: $0.changed, note: $0.note) })
        }
        let paths = finding.targets.filter { Files.info($0) != nil }
        var result = cut(rows(paths))
        if finding.action != nil && !paths.contains(finding.path) && Files.isFolder(finding.path) {
            let going = Set(paths)
            let staying = Files.list(finding.path).map(\.path).filter { !going.contains($0) }
            result.kept = rows(staying).prefix(limit).map { row in
                // node_modules can sit deeper than the first level, so its parent stays only in part.
                var row = row
                row.partly = paths.contains { $0.isInside(row.path) }
                return row
            }
        }
        return result
    }

    /// Only folders that belong to the finding may be opened or shown in Finder.
    static func isAllowed(_ finding: Finding, _ path: String) -> Bool {
        path.isNormalPath && (finding.targets + [finding.path]).contains { !$0.isEmpty && path.isInside($0) }
    }

    private static func rows(_ paths: [String]) -> [Row] {
        paths.compactMap { path in
            guard let info = Files.info(path) else { return nil }
            var row = Row(
                name: path.fileName,
                path: path,
                isFolder: info.isFolder,
                size: info.allocated,
                changed: info.changed
            )
            if info.isFolder {
                let tree = Tree.measure([path])
                row.size = tree.size(path)
                if tree.newest(path) > 0 { row.changed = tree.newest(path) }
            }
            return row
        }.sorted { $0.size > $1.size }
    }

    private static func cut(_ rows: [Row]) -> Contents {
        Contents(deleted: Array(rows.prefix(limit)), more: max(0, rows.count - limit))
    }
}
