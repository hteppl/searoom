// Placeholder icon: the ring from the app, used space in blue, free space open.
// Usage: swift packaging/icon.swift build/Searoom.icns
import AppKit

func color(_ value: Int) -> NSColor {
    NSColor(
        srgbRed: Double(value >> 16) / 255,
        green: Double(value >> 8 & 255) / 255,
        blue: Double(value & 255) / 255,
        alpha: 1
    )
}

func draw(_ pixels: Int, _ path: String) throws {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let k = Double(pixels) / 1024
    color(0xffffff).set()
    NSBezierPath(
        roundedRect: NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k),
        xRadius: 185 * k,
        yRadius: 185 * k
    ).fill()
    for (start, end, stroke) in [(0.0, 360.0, 0xe5e5ea), (90, -170, 0x007aff)] {
        color(stroke).set()
        let arc = NSBezierPath()
        arc.appendArc(
            withCenter: NSPoint(x: 512 * k, y: 512 * k),
            radius: 230 * k,
            startAngle: start,
            endAngle: end,
            clockwise: end < start
        )
        arc.lineWidth = 84 * k
        arc.stroke()
    }
    try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let target = URL(fileURLWithPath: CommandLine.arguments[1])
let iconset = target.deletingPathExtension().appendingPathExtension("iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size, "\(iconset.path)/icon_\(size)x\(size).png")
    try draw(size * 2, "\(iconset.path)/icon_\(size)x\(size)@2x.png")
}
let tool = try Process.run(
    URL(fileURLWithPath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", iconset.path, "-o", target.path]
)
tool.waitUntilExit()
exit(tool.terminationStatus)
