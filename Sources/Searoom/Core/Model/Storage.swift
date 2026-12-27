import Foundation

/// Files the app keeps in ~/Library/Application Support/Searoom.
struct Storage: Sendable {
    let folder: String

    init(_ host: Machine) { folder = host.dataFolder }

    func config() -> Config { read("config.json") ?? Config() }

    func save(_ config: Config) {
        var config = config
        config.clamp()
        write(config, "config.json")
    }

    /// A result saved by a version with another format is dropped and the disk is checked again.
    func scan() -> ScanResult? {
        let scan: ScanResult? = read("last_scan.json")
        return scan?.version == ScanResult.format ? scan : nil
    }

    @discardableResult func save(_ scan: ScanResult) -> Bool { write(scan, "last_scan.json") }

    /// The latest checks, oldest first.
    func checks() -> [Check] { read("checks.json") ?? [] }

    func append(_ check: Check) { write(Array((checks() + [check]).suffix(Check.kept)), "checks.json") }

    // MARK: deletion history

    /// Bytes. A longer deletion history loses its older half.
    static let historyLimit = 200_000
    var historyFile: String { "\(folder)/history.jsonl" }

    func appendHistory(_ row: some Encodable) {
        trimHistory()
        guard let data = try? JSONEncoder().encode(row) else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        // Paths of the person's files are nobody else's business.
        let file = open(historyFile, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        guard file >= 0 else { return }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        try? handle.write(contentsOf: data + Data("\n".utf8))
    }

    private func trimHistory() {
        guard let data = FileManager.default.contents(atPath: historyFile), data.count > Self.historyLimit else {
            return
        }
        let half = data.suffix(Self.historyLimit / 2)
        guard let end = half.firstIndex(of: UInt8(ascii: "\n")) else { return }
        do {
            try Data(half[(end + 1)...]).write(to: URL(fileURLWithPath: historyFile), options: .atomic)
            chmod(historyFile, 0o600)
        } catch {
            // The history only stays longer than planned.
        }
    }

    // MARK: files

    private func read<T: Decodable>(_ name: String) -> T? {
        guard let data = FileManager.default.contents(atPath: "\(folder)/\(name)") else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    @discardableResult private func write(_ value: some Encodable, _ name: String) -> Bool {
        do {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: URL(fileURLWithPath: "\(folder)/\(name)"), options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
