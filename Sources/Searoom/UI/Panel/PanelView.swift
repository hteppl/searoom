import SwiftUI

/// Panel under the menu bar icon.
struct PanelView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let best = model.visible.filter { $0.verdict == .safe && $0.isDeletable }.prefix(5)
        VStack(spacing: 0) {
            HStack {
                Text("Searoom").fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.textLink).disabled(model.deleting != nil)
            }
            Freshness(model: model, isCompact: true).padding(.top, 10)
            FreeSpace(space: model.space, isLow: model.isLow)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)
            HStack(spacing: 16) {
                Ring(space: model.space, freeable: model.freeable, size: 92)
                RingLegend(space: model.space, freeable: model.scan == nil ? nil : model.freeable, spacing: 7)
            }
            .padding(EdgeInsets(top: 12, leading: 4, bottom: 14, trailing: 4))
            if model.scan != nil {
                list("What takes space", model.usage.prefix(5).map { ($0.group.title, $0.size, $0.group.symbol) })
            }
            if !best.isEmpty {
                list("Safe to delete", best.map { ($0.title, $0.size, nil) })
            }
            Button(model.freeable > 0 ? "Choose what to delete" : "Open window") { model.openWindow() }
                .buttonStyle(PlainButton(primary: true, wide: true)).padding(.top, 12).padding(.bottom, 10)
            if model.isScanning { Bar(share: model.progress?.share ?? 0).padding(.bottom, 10) }
            HStack {
                Text(status)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if !model.isBusy { Button("Check") { model.startScan(background: false) }.buttonStyle(.textLink) }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
        .frame(width: 300)
        .font(.system(size: 13))
        .foregroundColor(Theme.ink)
        .background(Theme.paper)
    }

    private var status: String {
        if model.deleting != nil { return "Deleting…" }
        if model.isScanning { return model.progressText }
        if !model.error.isEmpty { return "The check failed" }
        return model.nextCheck
    }

    private func list(_ title: String, _ rows: [(name: String, size: Int, symbol: String?)]) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Separator()
                Text(title)
                    .font(.system(size: 11))
                    .foregroundColor(Theme.soft)
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)
                Separator()
            }
            ForEach(rows, id: \.name) { row in
                HStack(spacing: 8) {
                    if let symbol = row.symbol {
                        Badge(symbol: symbol, size: 17)
                    } else {
                        Image(systemName: Verdict.safe.symbol).font(.system(size: 11)).foregroundColor(Theme.safe)
                            .frame(width: 17).accessibilityHidden(true)
                    }
                    Text(row.name).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(Format.size(row.size)).fontWeight(.semibold).monospacedDigit().fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 10)
    }
}
