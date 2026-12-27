import SwiftUI

/// When the data was collected. The lists are a snapshot, and an old one must not look like the present.
struct Freshness: View {
    @ObservedObject var model: AppModel
    var isCompact = false

    private static let staleAfter = 6 * TimeInterval.hour

    /// Named only when it was not a full check.
    private var kind: [String] {
        guard let parts = model.scan?.checked, parts != Part.everything, !isCompact else { return [] }
        return [Part.name(parts)]
    }

    var body: some View {
        // Ages by itself while the window stays open.
        TimelineView(.periodic(from: .now, by: 30)) { time in
            if let scan = model.scan {
                let isStale = time.date.timeIntervalSince1970 - scan.at >= Self.staleAfter
                line(scan.at, now: time.date, isStale: isStale)
                    .font(.system(size: 12))
                    .padding(.horizontal, isCompact ? 8 : 24)
                    .frame(maxWidth: .infinity, minHeight: isCompact ? 26 : 34)
                    .background(
                        isStale ? Theme.careTint : Theme.group,
                        in: RoundedRectangle(cornerRadius: isCompact ? 6 : 0)
                    )
            }
        }
    }

    private func line(_ at: Double, now: Date, isStale: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: isStale ? "clock.badge.exclamationmark.fill" : "clock.fill").accessibilityHidden(true)
            (Text("Checked \(Format.moment(at, now: now))").fontWeight(.semibold)
                + Text(([Format.age(at, now: now)] + kind).map { " · \($0)" }.joined()))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if !isCompact {
                if model.isScanning {
                    Text("Updating. The lists are from the last check").foregroundColor(Theme.soft)
                } else if isStale {
                    Text("Sizes may have changed")
                    Button("Check now") { model.startScan(background: false) }
                        .buttonStyle(.plainGray)
                        .disabled(model.isBusy)
                } else {
                    Text(model.nextCheck).foregroundColor(Theme.soft)
                }
            }
        }
        .foregroundColor(isStale ? Theme.care : Theme.ink)
        .help("Free space is always current. Everything else is from this check.")
        .accessibilityElement(children: .contain)
    }
}
