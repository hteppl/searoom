import SwiftUI

/// The same picture marks a kind of data in the disk summary and in the lists.
struct Badge: View {
    let symbol: String
    var size: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27).fill(Theme.tint)
            .overlay {
                Image(systemName: symbol).font(.system(size: size * 0.5, weight: .semibold)).foregroundColor(Theme.link)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Explains the colors of the ring.
struct RingLegend: View {
    let space: System.Space
    /// nil before the first check.
    let freeable: Int?
    var spacing = 3.0

    var body: some View {
        VStack(spacing: spacing) {
            RingPart(name: "Stays in use", size: space.total - space.free - (freeable ?? 0), color: Theme.blue)
            if let freeable {
                RingPart(name: "Can be freed", size: freeable, color: Theme.light, accent: Theme.link)
            }
            RingPart(name: "Free", size: space.free, color: Theme.track)
        }
    }
}

private struct RingPart: View {
    let name: String
    let size: Int
    let color: Color
    var accent = Theme.ink

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(name).foregroundColor(Theme.soft)
            Spacer(minLength: 4)
            Text(Format.size(size)).fontWeight(.semibold).monospacedDigit().foregroundColor(accent)
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// How much is left on the disk, the first thing to read.
struct FreeSpace: View {
    let space: System.Space
    let isLow: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: isLow ? "exclamationmark.triangle.fill" : "internaldrive.fill")
                .font(.system(size: 15)).foregroundColor(isLow ? Theme.care : Theme.link).accessibilityHidden(true)
            (Text("\(Format.size(space.free)) free")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(isLow ? Theme.care : Theme.ink)
                + Text(" of \(Format.size(space.total))").font(.system(size: 14)).foregroundColor(Theme.soft))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A thin line filled from the left.
struct Bar: View {
    let share: Double

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule().fill(Theme.blue).frame(width: area.size.width * min(max(share, 0), 1))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// One circle for the whole disk: what stays, what can be freed, what is free already.
struct Ring: View {
    let space: System.Space
    let freeable: Int
    let size: CGFloat
    private var width: CGFloat { size * 0.09 }

    var body: some View {
        let total = Double(max(space.total, 1))
        let used = Double(space.total - space.free) / total
        let spare = min(Double(freeable) / total, used)
        ZStack {
            Circle().stroke(Theme.track, lineWidth: width)
            arc(from: 0, to: used - spare, Theme.blue)
            arc(from: used - spare, to: used, Theme.light)
            VStack(spacing: 0) {
                // 98.7% must not read as a full disk.
                Text("\(Int(used * 100))%").font(.system(size: size * 0.2, weight: .semibold)).monospacedDigit()
                Text("full").font(.system(size: 11)).foregroundColor(Theme.soft)
            }
        }
        .padding(width / 2)
        .frame(width: size, height: size)
        .accessibilityElement(children: .combine)
    }

    /// Shares of the circle, clockwise from the top.
    private func arc(from start: Double, to end: Double, _ color: Color) -> some View {
        Circle().trim(from: start, to: end).stroke(color, lineWidth: width).rotationEffect(.degrees(-90))
    }
}
