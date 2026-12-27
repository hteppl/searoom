import Foundation

/// What one check cost this Mac. Measured on every computer by itself, so that its owner can choose how often to check.
struct Check: Codable, Equatable, Sendable {
    var at: Double
    var took: Double
    /// Processor seconds of the check itself and of the tools it started, such as git.
    var cpu: Double
    var read: Int
    var written: Int
    var background: Bool
    /// nil in records from before parts could be switched off.
    var parts: [Part]?

    var checked: Set<Part> { parts.map(Set.init) ?? Part.everything }

    /// Older ones are dropped, so the file stays at about 2 KB.
    static let kept = 10

    /// Everything this process has used since it started. A check always runs in a process of its own.
    static func ofThisProcess(at start: Double, background: Bool, parts: Set<Part>) -> Check {
        var disk = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &disk) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return Check(
            at: start,
            took: Date().timeIntervalSince1970 - start,
            cpu: processorTime(RUSAGE_SELF) + processorTime(RUSAGE_CHILDREN),
            read: Int(disk.ri_diskio_bytesread),
            written: Int(max(disk.ri_logical_writes, disk.ri_diskio_byteswritten)),
            background: background,
            parts: Part.allCases.filter(parts.contains)
        )
    }

    private static func processorTime(_ who: Int32) -> Double {
        var usage = rusage()
        getrusage(who, &usage)
        return [usage.ru_utime, usage.ru_stime].reduce(0) { $0 + Double($1.tv_sec) + Double($1.tv_usec) / 1e6 }
    }
}
