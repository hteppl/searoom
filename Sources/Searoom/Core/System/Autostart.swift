import Foundation

/// Start at login through a LaunchAgent. It takes effect at the next login.
enum Autostart {
    private static let plist = NSHomeDirectory() + "/Library/LaunchAgents/\(AppInfo.bundleID).plist"

    /// nil when started from source, or straight from the DMG, which disappears on eject.
    private static var app: String? {
        let path = Bundle.main.bundlePath
        return path.hasSuffix(".app") && !path.hasPrefix("/Volumes/") ? path : nil
    }

    static var isEnabled: Bool { Files.exists(plist) }
    static var isAvailable: Bool { isEnabled || app != nil }

    @discardableResult static func set(_ on: Bool) -> Bool {
        guard on else { return !isEnabled || (try? FileManager.default.removeItem(atPath: plist)) != nil }
        guard let app else { return false }
        // `open` makes macOS attribute permissions to the app itself, as on a normal launch.
        let agent: [String: Any] = [
            "Label": AppInfo.bundleID, "ProgramArguments": ["/usr/bin/open", "-g", app, "--args", "--hidden"],
            "RunAtLoad": true, "ProcessType": "Background",
        ]
        do {
            try FileManager.default.createDirectory(atPath: plist.parentPath, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0)
            try data.write(to: URL(fileURLWithPath: plist))
            return true
        } catch {
            return false
        }
    }
}
