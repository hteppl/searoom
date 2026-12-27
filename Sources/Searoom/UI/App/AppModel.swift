import AppKit

/// Everything the panel and the window show, and the work behind their buttons.
@MainActor final class AppModel: ObservableObject {
    struct Deleting: Equatable {
        var number: Int
        var count: Int
        var title: String
    }

    struct Deleted: Identifiable {
        let id = UUID()
        let title: String
        let outcome: Actions.Outcome
    }

    @Published private(set) var scan: ScanResult?
    @Published private(set) var isScanning = false
    @Published private(set) var progress: ScanProgress?
    @Published private(set) var error = ""
    @Published private(set) var checks: [Check] = []
    @Published private(set) var space = System.space()
    @Published private(set) var runningApps: Set<String> = []
    @Published private(set) var deleting: Deleting?
    @Published var results: [Deleted] = []
    @Published var config: Config {
        didSet {
            if config == oldValue { return }
            storage.save(config)
            spaceChanged(space, isLow)
        }
    }
    /// Asked from macOS now, unlike the answer stored with the last check.
    @Published private(set) var hasAccess = false
    @Published private(set) var autostart = Autostart.isEnabled

    @Published var verdict = Verdict.safe
    @Published var chosen: Set<String> = []
    /// Opened items, and folders inside them as "id|path".
    @Published var opened: Set<String> = []
    @Published var expanded: Set<String> = []
    @Published private(set) var contents: [String: Contents] = [:]

    /// Set by the app: opens the window, and shows free space in the menu bar.
    var openWindow: () -> Void = {}
    var spaceChanged: (System.Space, Bool) -> Void = { _, _ in }

    private let host = Machine()
    private let storage: Storage
    private let scanProcess = ScanProcess()
    private var lastAttempt = Date.distantPast
    /// After a failed check wait an hour instead of retrying every minute.
    private static let retryAfter = TimeInterval.hour

    init() {
        storage = Storage(host)
        config = storage.config()
        checks = storage.checks()
        show(storage.scan())
    }

    // MARK: what is on the screen

    var visible: [Finding] {
        scan?.findings.filter { !config.hidden.contains($0.id) && !config.protects($0) } ?? []
    }
    var hiddenCount: Int { scan?.findings.count { config.hidden.contains($0.id) } ?? 0 }
    /// Parts that were switched off during the last check.
    var skipped: [Part] {
        guard let scan else { return [] }
        return Part.allCases.filter { !scan.checked.contains($0) }
    }
    var freeable: Int { visible.total(.safe) }
    var usage: [ScanResult.Segment] { scan?.usage(of: space) ?? [] }
    var picked: [Finding] { visible.filter { chosen.contains($0.id) } }
    var isLow: Bool { Double(space.free) < Double(config.lowSpaceGB) * 1e9 }
    var isBusy: Bool { isScanning || deleting != nil }

    func isBlocked(_ finding: Finding) -> Bool {
        finding.action != nil && !finding.quitApp.isEmpty && runningApps.contains(finding.quitApp.lowercased())
    }

    func isSelectable(_ finding: Finding) -> Bool { finding.isDeletable && !isBlocked(finding) }

    /// Paths the way people write them: "~/Library".
    func short(_ path: String) -> String { host.short(path) }

    func isInHome(_ path: String) -> Bool { host.relative(path) != nil }

    var progressText: String {
        guard let progress else { return "Checking…" }
        let done = Format.number(progress.done)
        let step = "Step \(progress.step) of \(ScanProgress.steps): \(progress.stage)"
        if progress.done == 0 { return step }
        return step + (progress.step == 1 ? ", \(done) folders" : ", \(done) of \(Format.number(progress.of))")
    }

    private func show(_ result: ScanResult?) {
        scan = result
        contents = [:]
        opened = []
        runningApps = System.runningApps()
        chosen = Set(visible.filter { $0.preselect && isSelectable($0) }.map(\.id))
    }

    /// Once a minute, after a wake-up and when something opens.
    func tick() {
        let now = System.space()
        if now != space { space = now }
        spaceChanged(space, isLow)
        refreshApps()
        let access = host.hasFullDiskAccess
        if access != hasAccess { hasAccess = access }
        if isCheckDue { startScan(background: scan != nil) }
    }

    private var isCheckDue: Bool {
        Schedule.isDue(now: Date(), last: scan?.at, every: config.scanEvery, at: config.scanHour)
            && Date().timeIntervalSince(lastAttempt) > Self.retryAfter
            && (config.checksOnBattery || scan == nil || !System.isOnBattery)
    }

    func refreshApps() {
        let apps = System.runningApps()
        if apps != runningApps { runningApps = apps }
        let allowed = Set(visible.filter(isSelectable).map(\.id))
        if !chosen.isSubset(of: allowed) { chosen.formIntersection(allowed) }
    }

    var nextCheck: String {
        guard let next = Schedule.next(after: scan?.at, every: config.scanEvery, at: config.scanHour, now: Date())
        else { return "Automatic checks are off" }
        if next <= Date() && !config.checksOnBattery && System.isOnBattery { return "Next check when charging" }
        return next <= Date() ? "Next check soon" : "Next check \(Format.moment(next.timeIntervalSince1970))"
    }

    // MARK: items

    func toggle(_ finding: Finding) {
        if opened.remove(finding.id) == nil {
            opened.insert(finding.id)
            load(finding, nil)
        }
    }

    func toggle(_ finding: Finding, _ row: Contents.Row) {
        let key = Self.key(finding, row.path)
        if opened.remove(key) == nil {
            opened.insert(key)
            load(finding, row.path)
        }
    }

    /// Names an opened item, or a folder inside it.
    static func key(_ finding: Finding, _ path: String?) -> String { "\(finding.id)|\(path ?? "")" }

    private func load(_ finding: Finding, _ path: String?) {
        let key = Self.key(finding, path)
        let stamp = scan?.at
        if contents[key] != nil { return }
        Task {
            let answer = await inBackground { Contents.read(finding, path) }
            // A new check may have replaced the list in the meantime.
            if scan?.at == stamp { contents[key] = answer }
        }
    }

    func reveal(_ finding: Finding, _ path: String? = nil) {
        let target = path ?? finding.path
        guard Contents.isAllowed(finding, target) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: target)])
    }

    func hide(_ finding: Finding) {
        config.hidden = Set(config.hidden).union([finding.id]).sorted()
        chosen.remove(finding.id)
    }

    func setAutostart(_ on: Bool) {
        Autostart.set(on)
        autostart = Autostart.isEnabled
    }

    func openFullDiskAccess() {
        let page = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
        if let url = URL(string: page) { NSWorkspace.shared.open(url) }
    }

    func openTrash() { NSWorkspace.shared.open(URL(fileURLWithPath: "\(host.home)/.Trash")) }

    // MARK: check

    func startScan(background: Bool) {
        guard !isBusy else { return }
        error = ""
        progress = nil
        lastAttempt = Date()
        isScanning = true
        Task {
            do {
                try await scanProcess.run(background: background) { progress = $0 }
                guard let result = storage.scan() else { throw ScanProcess.Failure(text: "The result is missing") }
                show(result)
            } catch {
                self.error = error.localizedDescription
            }
            isScanning = false
            progress = nil
            checks = storage.checks()
            tick()
        }
    }

    func stopScan() { scanProcess.stop() }

    // MARK: delete

    func delete(_ findings: [Finding]) {
        // Children first: a folder inside another chosen one must not vanish before its own turn.
        let queue = findings.filter(\.isDeletable).sorted { $0.path.pathDepth > $1.path.pathDepth }
        guard !isBusy, !queue.isEmpty else { return }
        results = []
        // Set before the task starts, so that nothing else can begin in between.
        deleting = Deleting(number: 1, count: queue.count, title: queue[0].title)
        let actions = Actions(host)
        Task {
            for (index, finding) in queue.enumerated() {
                deleting = Deleting(number: index + 1, count: queue.count, title: finding.title)
                finished(finding, await inBackground { actions.perform(finding) })
            }
            deleting = nil
            tick()
        }
    }

    private func finished(_ finding: Finding, _ outcome: Actions.Outcome) {
        results.append(Deleted(title: finding.title, outcome: outcome))
        guard outcome.ok else { return }
        chosen.remove(finding.id)
        scan?.remove(finding.id, home: host.home)
        space = System.space()
        if let scan { storage.save(scan) }
    }
}
