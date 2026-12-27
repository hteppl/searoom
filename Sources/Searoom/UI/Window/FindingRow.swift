import SwiftUI

/// One finding. Opened, it shows the evidence and the exact files that would go.
struct FindingRow: View {
    @ObservedObject var model: AppModel
    let finding: Finding

    var body: some View {
        let isOpen = model.opened.contains(finding.id)
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            if finding.isDeletable {
                Toggle(
                    isOn: Binding(
                        get: { model.chosen.contains(finding.id) },
                        set: { if $0 { model.chosen.insert(finding.id) } else { model.chosen.remove(finding.id) } }
                    )
                ) {}
                .toggleStyle(TickBox())
                .accessibilityLabel(finding.title)
                .disabled(!model.isSelectable(finding) || model.deleting != nil)
            }
            if [.apps, .caches].contains(finding.section) {
                AppIcon(finding: finding).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 5 }
            }
            VStack(alignment: .leading, spacing: 1) {
                Button {
                    model.toggle(finding)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(finding.title).fontWeight(.medium).multilineTextAlignment(.leading)
                        Chevron(isOpen: isOpen)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isOpen ? "expanded" : "collapsed")
                Text(finding.why)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                if finding.section == .apps && !isOpen {
                    Text(model.short(finding.path))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Theme.soft)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if model.isBlocked(finding) {
                    Label("Quit \(finding.quitApp) first", systemImage: "lock.fill").labelStyle(Remark())
                        .foregroundColor(Theme.care)
                }
                if isOpen { details }
            }
            Text(finding.size > 0 ? Format.size(finding.size) : "").fontWeight(.semibold).monospacedDigit().fixedSize()
        }
        .padding(.vertical, 9)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !finding.path.isEmpty {
                Text(finding.path).font(.system(size: 11, design: .monospaced)).foregroundColor(Theme.soft)
                    .textSelection(.enabled)
            }
            if !finding.facts.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(finding.facts.enumerated()), id: \.offset) { _, fact in
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(fact.good.map { $0 ? "✓" : "✕" } ?? "·").fontWeight(.bold)
                                .foregroundColor(fact.good.map { $0 ? Theme.safe : Theme.lost } ?? Theme.soft)
                                .frame(width: 16, alignment: .leading)
                                .accessibilityLabel(fact.good.map { $0 ? "Good" : "Problem" } ?? "")
                            Text(fact.text)
                                .foregroundColor(fact.good == false ? Theme.lost : Theme.ink)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            if !finding.path.hasSuffix(".app") && !(finding.path.isEmpty && finding.items.isEmpty) { inside }
            HStack(spacing: 8) {
                if !finding.path.isEmpty { Button("Show in Finder") { model.reveal(finding) } }
                if finding.verdict != .keep { Button("Do not suggest again") { model.hide(finding) } }
            }
            .buttonStyle(.plainGray)
        }
        .font(.system(size: 12))
        .padding(.top, 8)
        .padding(.bottom, 3)
    }

    private var inside: some View {
        let contents = model.contents[AppModel.key(finding, nil)]
        return VStack(alignment: .leading, spacing: 3) {
            Text(fate).fontWeight(.semibold)
            BranchView(model: model, finding: finding, contents: contents)
            if let contents, !contents.kept.isEmpty {
                Text("Stays").fontWeight(.semibold).padding(.top, 8)
                ForEach(contents.kept) { EntryView(model: model, finding: finding, row: $0) }
            }
        }
    }

    private var fate: String {
        switch finding.action?.kind {
        case nil: "Contents"
        case .trash: "Will be moved to the Trash"
        case .purge, .docker, .worktree: "Will be deleted"
        }
    }
}

private struct Remark: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 9))
            configuration.title.font(.system(size: 12))
        }
    }
}
