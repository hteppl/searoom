import SwiftUI

/// Lists everything that is about to go. What cannot be put back and may be the only copy needs one more tick.
struct ConfirmView: View {
    let findings: [Finding]
    /// Shortens a path for the list.
    let short: (String) -> String
    var maxHeight = CGFloat.infinity
    let delete: ([Finding]) -> Void
    /// The most that everything around the list takes.
    private static let restHeight = 262.0
    @State private var isSure = false
    @State private var listHeight = 0.0
    @Environment(\.dismiss) private var dismiss

    private var trash: [Finding] { findings.filter { $0.action?.kind == .trash } }
    private var forever: [Finding] { findings.filter { $0.action?.kind != .trash } }
    private var risky: [Finding] { forever.filter { $0.verdict == .review } }

    private func names(_ findings: [Finding]) -> String {
        let more = findings.count - 4
        return findings.prefix(4).map(\.title).joined(separator: ", ") + (more > 0 ? " and \(more) more" : "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Delete \(Format.size(findings.totalSize))?").font(.system(size: 15, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Only what is listed here is deleted. Everything is checked once more right before that.")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    group("Deleted right away, for good", "xmark.bin", Theme.lost, forever)
                    group("Moved to the Trash, you can put it back", "arrow.uturn.backward", Theme.safe, trash)
                }
                .background(GeometryReader { area in Color.clear.onAppear { listHeight = area.size.height } })
            }
            .frame(height: min(max(listHeight, 40), 320, max(maxHeight - Self.restHeight, 80)))
            if !risky.isEmpty {
                Toggle(isOn: $isSure) {
                    Text("I looked inside and do not need these: \(names(risky))")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(TickBox())
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.group, in: RoundedRectangle(cornerRadius: 10))
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.plainGray).keyboardShortcut(.cancelAction)
                Button("Delete") {
                    dismiss()
                    delete(findings)
                }
                .buttonStyle(.primary).disabled(!risky.isEmpty && !isSure)
            }
        }
        .padding(20)
        .frame(width: 520)
        .font(.system(size: 13))
        .foregroundColor(Theme.ink)
        .background(Theme.paper)
    }

    @ViewBuilder private func group(_ title: String, _ symbol: String, _ color: Color, _ findings: [Finding])
        -> some View
    {
        if !findings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).foregroundColor(color).accessibilityHidden(true)
                    Text(title).foregroundColor(Theme.soft)
                }
                .font(.system(size: 12))
                ForEach(findings) { finding in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(finding.title)
                            targets(of: finding)
                        }
                        Spacer(minLength: 0)
                        Text(Format.size(finding.size)).fontWeight(.semibold).monospacedDigit().fixedSize()
                    }
                }
            }
        }
    }

    private func targets(of finding: Finding) -> some View {
        let isDocker = finding.action?.kind == .docker
        let names = isDocker ? finding.items.map(\.name) : finding.targets.map(short)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(names.prefix(8).enumerated()), id: \.offset) { _, name in
                Text(name).lineLimit(isDocker ? 1 : nil)
            }
            if names.count > 8 { Text("and \(names.count - 8) more, listed in the item") }
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundColor(Theme.soft)
    }
}
