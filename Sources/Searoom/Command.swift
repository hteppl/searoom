import Foundation

/// What the app does when it is started with an option instead of a window. The window itself uses `--scan`.
enum Command: Equatable {
    case help
    case version
    case scan(ScanOptions)
    case autostart(Bool)
    /// The option exists, and its value makes no sense.
    case mistake

    struct ScanOptions: Equatable {
        var isBackground = false
        var printsReport = false
        var printsProgress = false
    }

    static let usage = """
        Explains what fills your disk.

          --scan            check the disk and exit
          --report          with --scan: print the result
          --background      with --scan: run at the lowest priority
          --autostart on|off  start at login, then exit
          --hidden          start without opening the window
          --version         print the version
        """

    /// nil when the app should open as usual.
    init?(_ arguments: [String]) {
        if arguments.contains("--help") {
            self = .help
        } else if arguments.contains("--version") {
            self = .version
        } else if arguments.contains("--scan") {
            self = .scan(
                ScanOptions(
                    isBackground: arguments.contains("--background"),
                    printsReport: arguments.contains("--report"),
                    printsProgress: arguments.contains("--json-progress")
                )
            )
        } else if let index = arguments.firstIndex(of: "--autostart") {
            switch arguments.dropFirst(index + 1).first {
            case "on": self = .autostart(true)
            case "off": self = .autostart(false)
            default: self = .mistake
            }
        } else {
            return nil
        }
    }

    /// Returns the exit code.
    func run() -> Int32 {
        switch self {
        case .help:
            print(Self.usage)
            return 0
        case .version:
            print(AppInfo.version)
            return 0
        case .scan(let options): return Self.scan(options)
        case .autostart(let isOn): return Autostart.set(isOn) ? 0 : 1
        case .mistake:
            print(Self.usage)
            return 2
        }
    }

    private static func scan(_ options: ScanOptions) -> Int32 {
        if options.isBackground { System.lowerPriority() }
        let start = Date().timeIntervalSince1970
        let host = Machine()
        let storage = Storage(host)
        let config = storage.config()
        // In the background the check takes one thread, so that it never gets in the way of work.
        let scan = Scan(host, config, threads: options.isBackground ? 1 : 4) { progress in
            guard options.printsProgress, let data = try? JSONEncoder().encode(progress) else { return }
            FileHandle.standardOutput.write(data + Data("\n".utf8))
        }
        let result = scan.run()
        guard storage.save(result) else {
            FileHandle.standardError.write(Data("Could not save the result to \(storage.folder)\n".utf8))
            return 1
        }
        storage.append(Check.ofThisProcess(at: start, background: options.isBackground, parts: config.parts))
        if options.printsReport { report(result) }
        return 0
    }

    private static func report(_ result: ScanResult) {
        func gigabytes(_ size: Int) -> String { String(format: "%.1f GB", Double(size) / 1e9) }
        print("Free \(gigabytes(result.free)) of \(gigabytes(result.total)), the check took \(result.took) s")
        print(result.segments.map { "\($0.group.title): \(gigabytes($0.size))" }.joined(separator: "  "))
        for verdict in Verdict.allCases {
            print("\n== \(verdict.rawValue): \(gigabytes(result.sums[verdict.rawValue] ?? 0))")
            for finding in result.findings where finding.verdict == verdict {
                print("\(gigabytes(finding.size))  [\(finding.section.rawValue)] \(finding.title)  \(finding.path)")
                print("    \(finding.why)")
                guard [.projects, .agents].contains(finding.section) else { continue }
                for fact in finding.facts.prefix(8) {
                    print("      \(fact.good.map { $0 ? "+" : "-" } ?? ".") \(fact.text)")
                }
            }
        }
    }
}
