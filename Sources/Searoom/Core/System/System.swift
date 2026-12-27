import Foundation
import IOKit.ps

extension TimeInterval {
    static let hour = 3600.0
    static let day = 86_400.0
}

/// Questions to macOS about the disk, the processes and the power supply.
enum System {
    struct Space: Equatable {
        var total = 0
        var free = 0
    }

    /// Volumes that share the disk with the user's data: macOS itself, its boot files, recovery and swap.
    static func otherVolumes() -> Int {
        var info = statfs()
        guard statfs("/System/Volumes/Data", &info) == 0,
            let answer = Tool.run(["/usr/sbin/diskutil", "apfs", "list", "-plist"]), answer.status == 0,
            let list = try? PropertyListSerialization.propertyList(from: answer.bytes, format: nil) as? [String: Any]
        else { return 0 }
        let data = text(of: info.f_mntfromname).fileName
        for container in list["Containers"] as? [[String: Any]] ?? [] {
            let volumes = container["Volumes"] as? [[String: Any]] ?? []
            let others = volumes.filter { $0["DeviceIdentifier"] as? String != data }
            if others.count < volumes.count {
                return others.map { $0["CapacityInUse"] as? Int ?? 0 }.reduce(0, +)
            }
        }
        return 0
    }

    /// Background class: macOS keeps the check on efficiency cores and throttles its disk access.
    static func lowerPriority() { setpriority(PRIO_DARWIN_PROCESS, 0, PRIO_DARWIN_BG) }

    static var isOnBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey
    }

    /// Total and free bytes of the volume that holds user data.
    static func space() -> Space {
        var info = statvfs()
        guard statvfs("/System/Volumes/Data", &info) == 0 || statvfs("/", &info) == 0 else { return Space() }
        return Space(total: Int(info.f_blocks) * Int(info.f_frsize), free: Int(info.f_bavail) * Int(info.f_frsize))
    }

    /// C arrays inside a structure arrive in Swift as long tuples of bytes.
    private static func text<Bytes>(of field: Bytes) -> String {
        withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func processes() -> [pid_t] {
        var ids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 256)
        let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size))
        return Array(ids.prefix(max(0, Int(count))))
    }

    /// Lowercase names of running .app bundles, without the extension.
    static func runningApps() -> Set<String> {
        var names: Set<String> = []
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for id in processes() where proc_pidpath(id, &buffer, UInt32(buffer.count)) > 0 {
            let path = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            if let app = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) {
                names.insert(app.dropLast(4).lowercased())
            }
        }
        return names
    }

    /// Working folders of running processes: a folder with a live process inside is in use.
    static func busyFolders() -> Set<String> {
        var found: Set<String> = []
        for id in processes() {
            var info = proc_vnodepathinfo()
            let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
            guard proc_pidinfo(id, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { continue }
            let folder = text(of: info.pvi_cdir.vip_path)
            if folder.utf8.count > 1 { found.insert(folder) }
        }
        return found
    }

    static func isBusy(_ path: String, _ busy: Set<String>) -> Bool { busy.contains { $0.isInside(path) } }
}
