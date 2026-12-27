import SwiftUI

/// How full the disk is and with what, and the buttons for a check and Settings.
struct HeaderView: View {
    @ObservedObject var model: AppModel
    let isNarrow: Bool
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 22) {
                Ring(space: model.space, freeable: model.freeable, size: 112)
                VStack(alignment: .leading, spacing: 0) {
                    FreeSpace(space: model.space, isLow: model.isLow).padding(.bottom, 8)
                    RingLegend(space: model.space, freeable: model.scan == nil ? nil : model.freeable)
                    if model.isScanning { Bar(share: model.progress?.share ?? 0).padding(.top, 10) }
                    if !status.isEmpty {
                        Text(status).font(.system(size: 11)).foregroundColor(Theme.soft).padding(.top, 5)
                    }
                    HStack(spacing: 8) {
                        Button(model.isScanning ? "Checking…" : "Check now") { model.startScan(background: false) }
                            .buttonStyle(.plainGray).disabled(model.isBusy)
                        Button("Settings", action: openSettings).buttonStyle(.plainGray).keyboardShortcut(",")
                    }
                    .padding(.top, 10)
                }
                .frame(maxWidth: 270)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !isNarrow { usage.frame(width: 280) }
            }
            if isNarrow { columns }
        }
        .padding(EdgeInsets(top: 18, leading: 24, bottom: 16, trailing: 24))
    }

    private var status: String {
        if model.isScanning { return model.progressText }
        return model.scan == nil ? "First disk check" : ""
    }

    /// Bars and percentages are shares of the whole disk.
    private var usage: some View { list(model.usage, bar: 44) }

    /// In a narrow window two short columns leave more room for the list below.
    private var columns: some View {
        let parts = model.usage
        let half = (parts.count + 1) / 2
        return HStack(alignment: .top, spacing: 24) {
            list(Array(parts.prefix(half)), bar: 28)
            list(Array(parts.dropFirst(half)), bar: 28)
        }
    }

    private func list(_ parts: [ScanResult.Segment], bar: CGFloat) -> some View {
        VStack(spacing: 4) {
            ForEach(parts) { part in
                HStack(spacing: 8) {
                    Badge(symbol: part.group.symbol, size: 17)
                    Text(part.group.title).lineLimit(1)
                    Spacer(minLength: 0)
                    Bar(share: Double(part.size) / Double(max(model.space.total, 1))).frame(width: bar)
                    Text(Format.share(part.size, of: model.space.total))
                        .foregroundColor(Theme.soft).frame(width: 30, alignment: .trailing)
                    Text(Format.size(part.size)).fontWeight(.semibold).frame(width: 54, alignment: .trailing)
                }
                .monospacedDigit()
                .contentShape(Rectangle())
                .help(part.group.hint)
                .accessibilityElement(children: .combine)
            }
        }
        .font(.system(size: 12))
    }
}
