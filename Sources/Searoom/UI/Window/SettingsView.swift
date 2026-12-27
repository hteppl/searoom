import SwiftUI

struct SettingsView: View {
    enum Tab: String, CaseIterable {
        case parts = "What to check"
        case schedule = "Schedule"
        case rules = "Rules"
        case general = "General"

        /// These change what the next check finds. The rest works at once.
        var isAboutChecks: Bool { self == .parts || self == .rules }
    }

    @ObservedObject var model: AppModel
    var maxHeight = CGFloat.infinity
    @State var tab = Tab.parts
    /// Why the last chosen folder was not added.
    @State private var refused: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings").font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Segments(items: Tab.allCases, current: tab) {
                tab = $0
            } label: {
                Text($0.rawValue)
            }
            ScrollView {
                VStack(spacing: 0) {
                    switch tab {
                    case .parts: parts
                    case .schedule: schedule
                    case .rules: rules
                    case .general: general
                    }
                }
                .padding(.horizontal, 14)
                .background(Theme.group, in: RoundedRectangle(cornerRadius: 10))
            }
            .id(tab)
            HStack(spacing: 8) {
                Text(tab.isAboutChecks ? "Applies at the next check" : "Version \(AppInfo.version)")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.soft)
                Spacer()
                if tab.isAboutChecks {
                    Button("Check now") {
                        dismiss()
                        model.startScan(background: false)
                    }
                    .buttonStyle(.plainGray).disabled(model.isBusy)
                }
                Button("Done") { dismiss() }.buttonStyle(.primary).keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        // One height for all tabs, so the buttons stay where they are.
        .frame(width: 520, height: min(548, maxHeight))
        .font(.system(size: 13))
        .foregroundColor(Theme.ink)
        .background(Theme.paper)
    }

    // MARK: what to check

    private var parts: some View {
        let chosen = model.config.parts
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(Self.summary(chosen))
                    .font(.system(size: 11)).foregroundColor(Theme.soft)
                Spacer(minLength: 0)
                Segments(items: [Part.light, Part.everything], current: chosen) {
                    model.config.parts = $0
                } label: {
                    Text($0 == Part.light ? "Light" : "Full")
                }
                .frame(width: 160)
            }
            .padding(.vertical, 10)
            ForEach(Part.allCases, id: \.self) { part in
                Separator()
                Toggle(isOn: Binding(get: { chosen.contains(part) }, set: { set(part, $0) })) {
                    HStack(spacing: 9) {
                        Badge(symbol: part.symbol)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(part.title)
                            Text(part.hint).font(.system(size: 11)).foregroundColor(Theme.soft).lineLimit(1)
                                .minimumScaleFactor(0.9)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .toggleStyle(TickBox(alignment: .center))
                .disabled(chosen == [part])
                .help(chosen == [part] ? "At least one part has to stay on" : "")
                .padding(.vertical, 6)
            }
        }
    }

    private static func summary(_ parts: Set<Part>) -> String {
        switch parts {
        case Part.light: "Fast. Only things that come back by themselves"
        case Part.everything: "Everything Searoom can check"
        default: "Your own choice"
        }
    }

    private func set(_ part: Part, _ isOn: Bool) {
        if isOn { model.config.parts.insert(part) } else { model.config.parts.remove(part) }
    }

    // MARK: schedule

    private var schedule: some View {
        VStack(spacing: 0) {
            field("Automatic check", "Catches up after sleep") {
                HStack(spacing: 6) {
                    Picker("Automatic check", selection: $model.config.scanEvery) {
                        ForEach(Schedule.choices, id: \.self) { Text(Self.name($0)).tag($0) }
                    }
                    if model.config.scanEvery >= Schedule.day {
                        Picker("Time", selection: $model.config.scanHour) {
                            ForEach(0..<24) { Text(String(format: "at %02d:00", $0)).tag($0) }
                        }
                    }
                }
                .labelsHidden().fixedSize()
            }
            Separator()
            toggle(
                "Check on battery power",
                "When off, a check waits until the Mac is charging",
                $model.config.checksOnBattery
            )
            Separator()
            CheckCost(checks: model.checks, every: model.config.scanEvery, parts: model.config.parts).padding(.top, 12)
        }
    }

    private static func name(_ hours: Int) -> String {
        switch hours {
        case Schedule.never: "Only when I ask"
        case Schedule.day: "Every day"
        case Schedule.week: "Every week"
        default: "Every \(hours) hours"
        }
    }

    // MARK: rules

    private var rules: some View {
        VStack(spacing: 0) {
            days("A project is idle after", "Newer repositories are never offered", $model.config.repoIdleDays)
            Separator()
            days("Offer its dependencies after", "node_modules and the like", $model.config.depsIdleDays)
            Separator()
            days(
                "A folder or an app is old after",
                "Without changes, or without being opened",
                $model.config.folderIdleDays
            )
            Separator()
            field("Never touch these folders", refused ?? Self.excludedHint) {
                Button("Add folder…", action: addFolder).buttonStyle(.plainGray).fixedSize()
            }
            if !model.config.excluded.isEmpty { excluded }
        }
    }

    private static let excludedHint = "Not checked, not offered and not deleted, also as part of a larger folder"

    private var excluded: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(model.config.excluded, id: \.self) { path in
                    HStack(spacing: 7) {
                        Image(systemName: "folder.fill").foregroundColor(Theme.link).accessibilityHidden(true)
                        Text(model.short(path)).lineLimit(1).truncationMode(.middle).help(path)
                        Spacer(minLength: 0)
                        Button("Remove") { model.config.excluded.removeAll { $0 == path } }
                            .buttonStyle(.textLink).accessibilityLabel("Remove \(path.fileName)")
                    }
                }
            }
            .padding(10)
        }
        .font(.system(size: 12))
        .frame(height: min(CGFloat(model.config.excluded.count) * 20 + 18, 130))
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7))
        .padding(.bottom, 12)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Never touch"
        guard panel.runModal() == .OK else { return }
        let folders = panel.urls.compactMap { Files.real($0.path) }
        let good = folders.filter(model.isInHome)
        refused =
            good.count < folders.count
            ? "Choose a folder inside your home folder. Searoom deletes nothing outside it" : nil
        model.config.excluded = Set(model.config.excluded).union(good).sorted()
    }

    // MARK: general

    private var general: some View {
        VStack(spacing: 0) {
            let hint = Autostart.isAvailable ? "" : "Available when the app is in the Applications folder"
            field("Start at login", hint) {
                Toggle("Start at login", isOn: Binding(get: { model.autostart }, set: { model.setAutostart($0) }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.blue).disabled(!Autostart.isAvailable)
            }
            Separator()
            toggle("Show free space in the menu bar", "When off, only the icon stays", $model.config.showsFreeSpace)
            Separator()
            field("Warn when less is free than", "The icon in the menu bar changes") {
                NumberField(value: $model.config.lowSpaceGB, range: Config.lowSpaceRange, unit: "GB")
            }
        }
    }

    // MARK: rows

    private func days(_ title: String, _ hint: String, _ value: Binding<Int>) -> some View {
        field(title, hint) { NumberField(value: value, range: Config.idleRange, unit: "days") }
    }

    private func toggle(_ title: String, _ hint: String, _ value: Binding<Bool>) -> some View {
        field(title, hint) { Toggle(title, isOn: value).toggleStyle(.switch).labelsHidden().tint(Theme.blue) }
    }

    private func field(_ title: String, _ hint: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if !hint.isEmpty {
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundColor(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            control()
        }
        .padding(.vertical, 10)
    }
}
