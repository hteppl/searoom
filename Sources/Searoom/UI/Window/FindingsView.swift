import SwiftUI

/// The current tab: findings by category, the largest first.
struct FindingsView: View {
    @ObservedObject var model: AppModel
    private static let shown = 6

    var body: some View {
        let findings = model.visible.filter { $0.verdict == model.verdict }
        let groups = Dictionary(grouping: findings, by: \.section).sorted { $0.value.totalSize > $1.value.totalSize }
        VStack(alignment: .leading, spacing: 20) {
            if findings.isEmpty { nothing }
            ForEach(groups, id: \.key) { group($0.key, $0.value) }
            if !model.skipped.isEmpty {
                Text(
                    "Not checked: \(model.skipped.map(\.title).joined(separator: ", ")). "
                        + "You can switch it on in Settings."
                )
                .foregroundColor(Theme.soft).padding(.horizontal, 14).fixedSize(horizontal: false, vertical: true)
            }
            if model.hiddenCount > 0 {
                HStack(spacing: 5) {
                    Text("Hidden items: \(model.hiddenCount).").foregroundColor(Theme.soft)
                    Button("Bring back") { model.config.hidden = [] }.buttonStyle(.textLink)
                }
                .padding(.leading, 14)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
    }

    private var nothing: EmptyMessage {
        switch model.verdict {
        case .safe:
            EmptyMessage(title: "Nothing here", text: "This check found nothing large that comes back by itself.")
        case .review:
            EmptyMessage(title: "Nothing to decide", text: "This check found nothing old or without a copy.")
        case .keep:
            EmptyMessage(title: "The list is empty", text: "This check found no large working data.")
        }
    }

    private func group(_ category: Category, _ findings: [Finding]) -> some View {
        let key = "\(model.verdict.rawValue)/\(category.rawValue)"
        let free = findings.filter(model.isSelectable).map(\.id)
        let allChosen = model.chosen.isSuperset(of: free)
        // A button for a single hidden row would take as much space as the row.
        let isLong = findings.count > Self.shown + 1
        let isExpanded = model.expanded.contains(key)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Badge(symbol: category.symbol)
                Text(category.title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                Text(Format.size(findings.totalSize)).monospacedDigit().foregroundColor(Theme.soft)
                Spacer()
                if free.count > 1 {
                    Button(allChosen ? "Clear selection" : "Select all") {
                        if allChosen { model.chosen.subtract(free) } else { model.chosen.formUnion(free) }
                    }
                    .buttonStyle(.textLink)
                }
            }
            .padding(.horizontal, 14)
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(isLong && !isExpanded ? Array(findings.prefix(Self.shown)) : findings) { finding in
                    if finding.id != findings.first?.id { Separator() }
                    FindingRow(model: model, finding: finding)
                }
                if isLong {
                    Separator()
                    Button(isExpanded ? "Show fewer" : "Show \(findings.count - Self.shown) more") {
                        if model.expanded.remove(key) == nil { model.expanded.insert(key) }
                    }
                    .buttonStyle(.textLink)
                    .padding(.vertical, 9)
                }
            }
            .padding(.horizontal, 14)
            .background(Theme.group, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
