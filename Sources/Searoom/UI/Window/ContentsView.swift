import SwiftUI

/// Points down when the row is open.
struct Chevron: View {
    let isOpen: Bool
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundColor(Theme.soft)
            .rotationEffect(.degrees(isOpen ? 90 : 0)).accessibilityHidden(true)
    }
}

/// Files and folders of one level.
struct BranchView: View {
    @ObservedObject var model: AppModel
    let finding: Finding
    let contents: Contents?

    var body: some View {
        if let contents {
            if contents.deleted.isEmpty { Text("Empty or no access").foregroundColor(Theme.soft) }
            ForEach(contents.deleted) { EntryView(model: model, finding: finding, row: $0) }
            if contents.more > 0 { Text("+\(contents.more) more").foregroundColor(Theme.soft) }
        } else {
            Text("Reading the folder…").foregroundColor(Theme.soft)
        }
    }
}

/// One file or folder. An opened folder shows its own level below.
struct EntryView: View {
    @ObservedObject var model: AppModel
    let finding: Finding
    let row: Contents.Row

    var body: some View {
        let key = AppModel.key(finding, row.path)
        let isOpen = row.isFolder && model.opened.contains(key)
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    if row.isFolder {
                        Button {
                            model.toggle(finding, row)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(row.name).multilineTextAlignment(.leading)
                                Chevron(isOpen: isOpen)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(isOpen ? "expanded" : "collapsed")
                    } else {
                        Text(row.name)
                    }
                    let note = row.partly ? "except the folders above" : row.note
                    if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundColor(Theme.soft) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(Format.day(row.changed))
                    .font(.system(size: 11))
                    .foregroundColor(Theme.soft)
                    .frame(width: 84, alignment: .leading)
                Text(Format.size(row.size)).monospacedDigit().frame(width: 58, alignment: .trailing)
                if row.path.isEmpty {
                    Color.clear.frame(width: 34, height: 1)
                } else {
                    Button("Show") { model.reveal(finding, row.path) }.buttonStyle(.textLink).frame(width: 34)
                        .accessibilityLabel("Show in Finder: \(row.name)")
                }
            }
            if isOpen {
                // The view contains itself, so its type has to be erased here.
                AnyView(
                    VStack(alignment: .leading, spacing: 3) {
                        BranchView(model: model, finding: finding, contents: model.contents[key])
                    }.padding(.leading, 14)
                )
            }
        }
    }
}
