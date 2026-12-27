import CoreGraphics

/// Window size for any screen. `visible` is the screen area without the menu bar and Dock.
enum Layout {
    static let minSize = CGSize(width: 600, height: 540)
    private static let margin = 20.0

    /// Half the width and 70% of the height of the free area, within limits, centered.
    static func firstFrame(_ visible: CGRect) -> CGRect {
        let width = min(max(visible.width * 0.5, 720), 900, visible.width - 2 * margin).rounded()
        let height = min(max(visible.height * 0.7, 540), 820, visible.height - 2 * margin).rounded()
        let x = visible.minX + (visible.width - width) / 2
        // A little above the middle, where macOS itself places new windows.
        let y = visible.minY + (visible.height - height) * 0.6
        return CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height)
    }

    /// The same window, resized and moved only as much as needed to be usable and fully on the screen.
    static func fit(_ frame: CGRect, _ visible: CGRect) -> CGRect {
        let width = min(max(frame.width, minSize.width), visible.width)
        let height = min(max(frame.height, minSize.height), visible.height)
        return CGRect(
            x: frame.minX.clamped(to: visible.minX...(visible.maxX - width)),
            y: frame.minY.clamped(to: visible.minY...(visible.maxY - height)),
            width: width,
            height: height
        )
    }

    /// macOS hides a menu bar item completely when it does not fit beside the camera notch.
    /// `right` is the item's right edge, `freeFrom` the left edge of the bar beside the notch, nil without a notch.
    static func fitsBesideNotch(width: Double, right: Double, freeFrom: Double?) -> Bool {
        freeFrom.map { right - width >= $0 } ?? true
    }
}
