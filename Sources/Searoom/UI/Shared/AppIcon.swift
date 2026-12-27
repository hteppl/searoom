import AppKit
import SwiftUI

/// Icons of installed apps, so it is clear whose data an item is.
@MainActor enum AppIcons {
    private static var found: [String: NSImage?] = [:]
    /// Lowercased name without ".app" and the path.
    private static let installed: [String: String] = {
        let folders = [
            "/System/Applications", "/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications",
        ]
        let apps = folders.flatMap { Files.list($0) }.filter { $0.name.hasSuffix(".app") }
        return Dictionary(apps.map { ($0.name.dropLast(4).lowercased(), $0.path) }, uniquingKeysWith: { $1 })
    }()
    /// Data folders named after the company or differently from the app.
    private static let aliases = [
        "google": "google chrome", "code": "visual studio code", "bravesoftware": "brave browser",
    ]

    static func icon(for finding: Finding) -> NSImage? {
        if finding.path.hasSuffix(".app") { return image("path:" + finding.path, finding.path) }
        let folder = finding.path.contains("/Claude/vm_bundles") ? "Claude" : finding.path.fileName
        for name in [finding.quitApp, folder] where !name.isEmpty {
            if let icon = image(name, path(of: name)) { return icon }
        }
        return nil
    }

    private static func image(_ key: String, _ path: @autoclosure () -> String?) -> NSImage? {
        if let known = found[key] { return known }
        var icon: NSImage?
        if let path = path(), Files.exists(path) {
            icon = NSWorkspace.shared.icon(forFile: path)
            icon?.size = NSSize(width: 20, height: 20)
        }
        found[key] = .some(icon)
        return icon
    }

    static func path(of name: String) -> String? {
        let key = name.lowercased()
        if let path = installed[aliases[key] ?? key] { return path }
        // "com.follow.clash", "com.app.ShipIt" and other folders named after a bundle identifier.
        if key.filter({ $0 == "." }).count >= 2 {
            let id = Caches.isUpdater(name) ? String(name.dropLast(7)) : name
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.path
        }
        // "Telegram Desktop" for Telegram. A guess counts only when a single app fits.
        let close = installed.filter { key.hasPrefix($0.key + " ") || $0.key.hasPrefix(key + " ") }
        return close.count == 1 ? close.first?.value : nil
    }
}

struct AppIcon: View {
    let finding: Finding

    var body: some View {
        Group {
            if let icon = AppIcons.icon(for: finding) {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: 20, height: 20)
            } else {
                Badge(symbol: finding.section == .apps ? "app.dashed" : "shippingbox.and.arrow.backward")
            }
        }
        .accessibilityHidden(true)
    }
}
