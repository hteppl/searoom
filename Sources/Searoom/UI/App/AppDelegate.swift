import AppKit
import SwiftUI

func runApp(showWindow: Bool) {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate(showWindow: showWindow)
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// Menu bar item, panel, window and schedule. The panel and the window exist only while they are open.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private let model = AppModel()
    private let showWindow: Bool
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var window: NSWindow?
    private var timer: Timer?
    /// There is no room for the number beside the camera notch.
    private var isCramped = false
    /// Width of the menu bar item with the number.
    private var fullWidth = 0.0

    init(showWindow: Bool) { self.showWindow = showWindow }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
        status.button?.imagePosition = .imageLeading
        status.button?.target = self
        status.button?.action = #selector(togglePanel)
        popover.behavior = .transient
        popover.delegate = self
        model.openWindow = { [weak self] in self?.openWindow() }
        model.spaceChanged = { [weak self] in self?.showSpace($0, isLow: $1) }

        timer = Timer.scheduledTimer(
            timeInterval: 60,
            target: self,
            selector: #selector(tick),
            userInfo: nil,
            repeats: true
        )
        timer?.tolerance = 10
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(tick), name: NSWorkspace.didWakeNotification, object: nil)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
        }
        tick()
        if showWindow { openWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Stopping in the middle of deleting would leave half a folder behind.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.deleting == nil ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) { model.stopScan() }

    @objc private func tick() { model.tick() }

    @objc private func appsChanged() { if window != nil { model.refreshApps() } }

    private func showSpace(_ space: System.Space, isLow: Bool) {
        let symbol = isLow ? "exclamationmark.triangle" : "internaldrive"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Searoom")
        image?.isTemplate = true
        status.button?.image = image
        status.button?.title = model.config.showsFreeSpace && !isCramped ? " " + Format.short(space.free) : ""
        status.button?.toolTip = "\(Format.size(space.free)) free"
        // The item gets its place in the menu bar a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.checkNotch() }
    }

    /// Next to the notch only the icon may fit. The number comes back when other items make room.
    private func checkNotch() {
        guard let button = status.button, let window = button.window, let screen = window.screen else { return }
        if !button.title.isEmpty { fullWidth = window.frame.width }
        let freeFrom = screen.auxiliaryTopRightArea.map { Double($0.minX) }
        let fits = Layout.fitsBesideNotch(width: fullWidth, right: window.frame.maxX, freeFrom: freeFrom)
        guard fits == isCramped else { return }
        isCramped = !fits
        showSpace(model.space, isLow: model.isLow)
    }

    // MARK: panel

    @objc private func togglePanel() {
        guard let button = status.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        model.tick()
        let controller = NSHostingController(rootView: PanelView(model: model))
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Without this the first click inside the panel only activates the app.
        controller.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        releaseMemory()
    }

    // MARK: window

    private func openWindow() {
        popover.performClose(nil)
        model.tick()
        let window = window ?? makeWindow()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Searoom"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let view = NSHostingView(rootView: WindowView(model: model))
        // The smallest size comes from WindowView. With no option here SwiftUI resets it to zero.
        view.sizingOptions = .minSize
        window.contentView = view
        let area =
            (status.button?.window?.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 720)
        if window.setFrameUsingName("window") {
            // The remembered place may be on a monitor that is no longer connected.
            window.setFrame(Layout.fit(window.frame, window.screen?.visibleFrame ?? area), display: false)
        } else {
            window.setFrame(Layout.firstFrame(area), display: false)
        }
        window.setFrameAutosaveName("window")
        return window
    }

    /// People press Command-Q to put the window away, and the icon should survive that.
    @objc private func closeOrQuit() {
        if let window { window.performClose(nil) } else { NSApp.terminate(nil) }
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        DispatchQueue.main.async { [self] in
            window?.contentView = nil
            window = nil
            releaseMemory()
        }
    }

    /// The app spends most of its life as an icon, so what the views used goes back to macOS.
    private func releaseMemory() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
    }

    private func mainMenu() -> NSMenu {
        let bar = NSMenu()
        let app = NSMenu()
        let edit = NSMenu(title: "Edit")
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let close = app.addItem(
            withTitle: "Close and Keep in Menu Bar",
            action: #selector(closeOrQuit),
            keyEquivalent: "q"
        )
        close.target = self
        app.addItem(.separator())
        let quit = app.addItem(
            withTitle: "Quit Searoom Completely",
            action: #selector(NSApplication.terminate),
            keyEquivalent: "q"
        )
        quit.keyEquivalentModifierMask = [.command, .option]
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        for menu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        return bar
    }
}
