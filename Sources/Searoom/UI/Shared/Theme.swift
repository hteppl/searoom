import AppKit
import SwiftUI

/// White, one blue, San Francisco. Solid blue is space in use, light blue is what can be freed.
/// Green is safe, amber asks for attention, red appears only next to a loss.
enum Theme {
    static let paper = color(0xffffff, 0x1e1e1f)
    static let group = color(0xf5f5f7, 0x2a2a2c)
    static let ink = color(0x1d1d1f, 0xf5f5f7)
    static let soft = color(0x65656a, 0xa8a8ad)
    static let line = color(0xe3e3e6, 0x3a3a3d)
    static let track = color(0xe5e5ea, 0x3f3f43)
    static let blue = color(0x007aff, 0x0a84ff)
    static let light = color(0xa6d0ff, 0x2b5788)
    static let link = color(0x0062cc, 0x64adff)
    static let button = color(0x0068d9, 0x0a6fdb)
    static let lost = color(0xc4291c, 0xff8a80)
    static let safe = color(0x1b7a37, 0x5fd07e)
    static let care = color(0x945200, 0xffb74d)
    static let tint = color(0xe3f0ff, 0x233a55)
    static let careTint = color(0xfff1da, 0x3f3220)

    private static func color(_ light: Int, _ dark: Int) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                func part(_ shift: Int) -> Double { Double(value >> shift & 0xff) / 255 }
                return NSColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
            }
        )
    }
}
