import SwiftUI

/// Progress and results of deleting, a failed check, the optional access.
struct NoticesView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            if let deleting = model.deleting {
                notice("trash", Theme.link) {
                    Text("Deleting \(deleting.number) of \(deleting.count): \(deleting.title)")
                } buttons: {
                }
            } else if !model.results.isEmpty {
                results
            }
            if !model.error.isEmpty && model.scan != nil {
                notice("exclamationmark.triangle.fill", Theme.care) {
                    Text("The check failed: \(model.error)")
                } buttons: {
                    checkButton("Try again")
                }
            }
            if let scan = model.scan {
                if scan.checked != model.config.parts && !model.isScanning {
                    notice("slider.horizontal.3", Theme.link) {
                        Text("You changed what to check. The lists are still from the last check.")
                    } buttons: {
                        checkButton("Check now")
                    }
                }
                // Without old files nothing in the private folders is looked at.
                if !scan.fullAccess && scan.checked.contains(.files) { access }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 6)
    }

    private func checkButton(_ title: String) -> some View {
        Button(title) { model.startScan(background: false) }.disabled(model.isBusy)
    }

    @ViewBuilder private var access: some View {
        if model.hasAccess {
            notice("checkmark.circle.fill", Theme.safe) {
                Text("Full Disk Access is on. Check again to include Desktop, Documents, Downloads and the Trash.")
            } buttons: {
                checkButton("Check now")
            }
        } else if !model.config.skipAccessNote {
            notice("lock.fill", Theme.soft) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        "Desktop, Documents, Downloads and the Trash are not checked. "
                            + "This needs Full Disk Access and is optional."
                    )
                    Text(
                        "Already on in System Settings? It belongs to an older build. "
                            + "Remove Searoom from that list with the minus button and add it again."
                    )
                    .font(.system(size: 11)).foregroundColor(Theme.soft)
                }
            } buttons: {
                Button("Not now") { model.config.skipAccessNote = true }
                Button("Allow…") { model.openFullDiskAccess() }
            }
        }
    }

    private var results: some View {
        let freed = model.results.reduce(0) { $0 + $1.outcome.freed }
        let trashed = model.results.reduce(0) { $0 + $1.outcome.trashed }
        let parts = [
            freed > 0 ? "Freed \(Format.size(freed))." : nil,
            trashed > 0 ? "\(Format.size(trashed)) is in the Trash. The space is freed when you empty it." : nil,
        ].compactMap(\.self)
        let isClean = model.results.allSatisfy(\.outcome.ok)
        let symbol = isClean ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        return notice(symbol, isClean ? Theme.safe : Theme.care) {
            VStack(alignment: .leading, spacing: 4) {
                Text(parts.isEmpty ? "No space has been freed yet." : parts.joined(separator: " "))
                ForEach(model.results.filter { !$0.outcome.message.isEmpty }) { row in
                    Text("\(row.title): \(row.outcome.message)").foregroundColor(Theme.lost).textSelection(.enabled)
                }
            }
        } buttons: {
            if trashed > 0 { Button("Open Trash") { model.openTrash() } }
            Button("Got it") { model.results = [] }
        }
    }

    private func notice(
        _ symbol: String,
        _ color: Color,
        @ViewBuilder text: () -> some View,
        @ViewBuilder buttons: () -> some View
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundColor(color).accessibilityHidden(true)
            text().fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 8) { buttons() }.buttonStyle(.plainGray).fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.group, in: RoundedRectangle(cornerRadius: 10))
    }
}
