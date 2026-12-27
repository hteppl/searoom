import Foundation

/// Paths are handled byte by byte: Swift compares characters, and a combining letter after a slash
/// would merge with it, so `hasPrefix` can miss a folder that contains the file.
extension String {
    private static let slash = UInt8(ascii: "/")

    /// Last component of a path.
    var fileName: String {
        guard let index = utf8.lastIndex(of: Self.slash) else { return self }
        return String(self[utf8.index(after: index)...])
    }

    var parentPath: String {
        guard let index = utf8.lastIndex(of: Self.slash) else { return "" }
        return index == startIndex ? "/" : String(self[..<index])
    }

    /// How many folders deep a path is.
    var pathDepth: Int { utf8.count { $0 == Self.slash } }

    /// True for the folder itself and for everything below it.
    func isInside(_ folder: String) -> Bool {
        let base = folder.utf8.last == Self.slash ? folder.utf8.dropLast() : folder.utf8[...]
        guard utf8.starts(with: base) else { return false }
        let rest = utf8.dropFirst(base.count)
        return rest.isEmpty || rest.first == Self.slash
    }

    /// Absolute, without "..", "." or empty components.
    var isNormalPath: Bool {
        let parts = utf8.split(separator: Self.slash, omittingEmptySubsequences: false).map { String(Substring($0)) }
        return parts.count > 1 && parts[0].isEmpty && !parts.dropFirst().contains { ["", ".", ".."].contains($0) }
    }

    /// Everything after `count` bytes.
    func dropping(_ count: Int) -> String { String(Substring(utf8.dropFirst(count))) }

    /// Split on line feeds only; "\r\n" is one Character in Swift, so a plain split would miss it.
    var lines: [String] {
        utf8.split(separator: UInt8(ascii: "\n")).map { line in
            String(Substring(line.last == UInt8(ascii: "\r") ? line.dropLast() : line))
        }
    }

    /// Parts of the output of a tool that separates them with a zero byte.
    func zeroSeparated(keepsEmpty: Bool = false) -> [String] {
        utf8.split(separator: 0, omittingEmptySubsequences: !keepsEmpty).map { String(Substring($0)) }
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
