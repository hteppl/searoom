import SwiftUI

/// The main window: when the data was collected, the summary, the three lists and the button to delete.
struct WindowView: View {
    @ObservedObject var model: AppModel
    @State private var showsSettings = false
    /// The list the person is asked about. A new check must not change it while the question is open.
    @State private var question: Question?
    @State private var headerIsHidden = false

    struct Question: Identifiable {
        let id = UUID()
        let findings: [Finding]
    }

    var body: some View {
        GeometryReader { area in
            VStack(spacing: 0) {
                Freshness(model: model)
                ScrollViewReader { scroller in
                    ScrollView {
                        // Header and list scroll together, so a small window still has room for the list.
                        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                            VStack(spacing: 0) {
                                HeaderView(model: model, isNarrow: area.size.width < 680) { showsSettings = true }
                                NoticesView(model: model)
                            }
                            .background(
                                GeometryReader { header in
                                    Color.clear.onChange(of: header.frame(in: .named("page")).maxY < 0) {
                                        headerIsHidden = $0
                                    }
                                }
                            )
                            if model.scan == nil {
                                firstCheck
                            } else {
                                Section {
                                    FindingsView(model: model)
                                } header: {
                                    tabs
                                }
                                .id("list")
                            }
                        }
                        .padding(.bottom, 24)
                    }
                    .coordinateSpace(name: "page")
                    // A list that touches the title bar shows through it while scrolling.
                    .padding(.top, 1)
                    // A new tab starts from its first item, while the header stays scrolled away if it was.
                    .onChange(of: model.verdict) { _ in if headerIsHidden { scroller.scrollTo("list", anchor: .top) } }
                }
                if model.scan != nil { footer }
            }
            // Dialogs stay within the window, so their buttons cannot end up below the screen.
            .sheet(isPresented: $showsSettings) { SettingsView(model: model, maxHeight: area.size.height - 16) }
            .sheet(item: $question) { question in
                ConfirmView(findings: question.findings, short: model.short, maxHeight: area.size.height - 16) {
                    model.delete($0)
                }
            }
        }
        .frame(minWidth: Layout.minSize.width, minHeight: Layout.minSize.height - 32)
        .font(.system(size: 13))
        .foregroundColor(Theme.ink)
        .background(Theme.paper)
    }

    private var firstCheck: some View {
        Group {
            if model.error.isEmpty {
                EmptyMessage(
                    title: "Checking…",
                    text: "Measuring what fills the disk. It can take a couple of minutes, you can close the window."
                )
            } else {
                VStack(spacing: 14) {
                    EmptyMessage(title: "The check failed", text: model.error)
                    Button("Try again") { model.startScan(background: false) }.buttonStyle(.plainGray)
                }
            }
        }
    }

    private var tabs: some View {
        Segments(items: Verdict.allCases, current: model.verdict, spacing: 5, hasShortcuts: true) {
            model.verdict = $0
        } label: { verdict in
            HStack(spacing: 7) {
                Image(systemName: verdict.symbol).font(.system(size: 11)).foregroundColor(verdict.color)
                    .accessibilityHidden(true)
                Text(verdict.title)
                Text(Format.size(model.visible.filter { $0.verdict == verdict }.totalSize))
                    .font(.system(size: 12)).fontWeight(.regular).monospacedDigit()
                    .foregroundColor(verdict == model.verdict ? Theme.soft : Theme.ink)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        // Covers rows that scroll past the pinned tabs.
        .background(Theme.paper)
    }

    private var footer: some View {
        let picked = model.picked
        return HStack(spacing: 8) {
            if model.verdict == .keep {
                Image(systemName: "lock.fill").foregroundColor(Theme.soft).accessibilityHidden(true)
                Text("For reference only. Searoom never deletes anything from this list.")
            } else {
                Text(picked.isEmpty ? "Nothing selected" : "Selected: \(Format.size(picked.totalSize))")
                    .monospacedDigit()
            }
            Spacer()
            if model.verdict != .keep {
                Button("Delete selected…") { question = Question(findings: picked) }
                    .buttonStyle(.primary).disabled(picked.isEmpty || model.isBusy)
            }
        }
        .frame(minHeight: 28)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Separator() }
    }
}
