import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private let store = SnapshotStore()

    private let home = FileManager.default.homeDirectoryForCurrentUser.path

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let image = NSImage(systemSymbolName: "apple.terminal", accessibilityDescription: "Ghostty Manager") {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "👻"
            }
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        maybeRestoreAfterReboot()
        snapshotNow()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.snapshotNow()
        }
    }

    // MARK: - Snapshot / restore

    /// Snapshot current Ghostty state. When Ghostty isn't running the previous
    /// snapshot is kept — an orderly shutdown quits Ghostty before this app,
    /// and overwriting with "no windows" would lose the state we restore from.
    func snapshotNow() {
        guard GhosttyBridge.isRunning else { return }
        let claudeDirs = ProcessInspector.claudeDirs()
        let windows = GhosttyBridge.enumerateWindows().map { w in
            WindowSnap(id: w.id, tabs: w.tabs.map { t in
                TabSnap(dir: t.dir, claude: claudeDirs.contains(t.dir), title: t.title)
            })
        }
        guard !windows.isEmpty else { return }
        store.save(Snapshot(bootTime: currentBootTime(), takenAt: Date(), windows: windows))
    }

    /// On the first launch after a reboot, reopen every window from the last
    /// snapshot; tabs where claude was running get `claude -c` typed in.
    private func maybeRestoreAfterReboot() {
        guard let snapshot = store.load(),
              snapshot.bootTime != currentBootTime(),
              !snapshot.windows.isEmpty else { return }
        restore(snapshot)
    }

    private func restore(_ snapshot: Snapshot) {
        let wasRunning = GhosttyBridge.isRunning
        if !wasRunning {
            GhosttyBridge.launch()
            // Wait for the app to accept Apple Events.
            for _ in 0..<30 {
                if GhosttyBridge.isRunning { break }
                Thread.sleep(forTimeInterval: 0.5)
            }
            Thread.sleep(forTimeInterval: 1.5)
        }
        // Windows that already exist (e.g. Ghostty's auto-created initial
        // window when we just launched it) get closed after restore so the
        // result matches the snapshot exactly.
        let preexisting = wasRunning ? [] : GhosttyBridge.enumerateWindows().map(\.id)

        for window in snapshot.windows {
            GhosttyBridge.createWindow(tabs: window.tabs.map { tab in
                (dir: tab.dir, input: tab.claude ? "claude -c" : nil)
            })
        }
        for id in preexisting {
            GhosttyBridge.closeWindow(id: id)
        }
        snapshotNow()
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let claudeDirs = ProcessInspector.claudeDirs()
        let windows = GhosttyBridge.enumerateWindows()

        if windows.isEmpty {
            menu.addItem(withTitle: GhosttyBridge.isRunning ? "No Ghostty windows" : "Ghostty not running",
                         action: nil, keyEquivalent: "")
        } else {
            let header = NSMenuItem(title: "Ghostty Windows — \(windows.count)", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)

            let sorted = windows.sorted {
                ($0.tabs.first?.dir ?? "") < ($1.tabs.first?.dir ?? "")
            }
            for window in sorted {
                menu.addItem(item(for: window, claudeDirs: claudeDirs))
            }
        }

        menu.addItem(.separator())

        let arrange = NSMenuItem(title: "Arrange", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.addItem(makeItem("Tile Grid", #selector(tileWindows), key: "t"))
        sub.addItem(makeItem("Cascade", #selector(cascadeWindows), key: ""))
        arrange.submenu = sub
        menu.addItem(arrange)

        menu.addItem(.separator())
        menu.addItem(makeItem("Snapshot Now", #selector(snapshotAction), key: "s"))
        menu.addItem(makeItem("Restore Last Snapshot", #selector(restoreAction), key: "r"))

        menu.addItem(.separator())
        let login = makeItem("Launch at Login", #selector(toggleLoginItem), key: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(makeItem("Quit Ghostty Manager", #selector(NSApplication.terminate(_:)), key: "q"))
    }

    private func makeItem(_ title: String, _ action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func abbreviate(_ path: String) -> String {
        path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func truncate(_ s: String, _ max: Int) -> String {
        s.count > max ? String(s.prefix(max - 1)) + "…" : s
    }

    /// Claude animates the terminal title with a leading spinner glyph (braille
    /// frames U+2800–U+28FF and ✳ U+2733). Strip it so it doesn't collide with
    /// our own claude badge and so labels don't jitter frame-to-frame.
    private func cleanTitle(_ s: String) -> String {
        var scalars = Substring(s).unicodeScalars
        while let first = scalars.first,
              (0x2800...0x28FF).contains(first.value) || first.value == 0x2733
                || CharacterSet.whitespaces.contains(first) {
            scalars = scalars.dropFirst()
        }
        return String(scalars)
    }

    private func item(for window: GWindow, claudeDirs: Set<String>) -> NSMenuItem {
        let first = window.tabs.first
        let dir = first.map { abbreviate($0.dir) } ?? "?"
        let claude = window.tabs.contains { claudeDirs.contains($0.dir) }
        var title = (claude ? "✳ " : "") + dir
        // Same project can be open in several windows — append the terminal
        // title (claude's current task) so entries stay distinguishable.
        if let winTitle = first.map({ cleanTitle($0.title) }),
           !winTitle.isEmpty, winTitle != dir {
            title += " — " + truncate(winTitle, 44)
        }
        if window.tabs.count > 1 { title += "  (\(window.tabs.count) tabs)" }

        let item = NSMenuItem(title: title, action: #selector(focusWindow(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = ["window": window.id]

        if window.tabs.count > 1 {
            let sub = NSMenu()
            for tab in window.tabs {
                let prefix = claudeDirs.contains(tab.dir) ? "✳ " : ""
                let tabItem = NSMenuItem(title: prefix + abbreviate(tab.dir),
                                         action: #selector(focusWindow(_:)), keyEquivalent: "")
                tabItem.target = self
                tabItem.representedObject = ["window": window.id, "tab": tab.id]
                sub.addItem(tabItem)
            }
            item.submenu = sub
        }
        return item
    }

    // MARK: - Actions

    @objc private func focusWindow(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String: String],
              let windowID = info["window"] else { return }
        GhosttyBridge.focus(windowID: windowID, tabID: info["tab"])
    }

    @objc private func tileWindows() {
        guard Arranger.ensurePermission() else { return }
        Arranger.tile()
    }

    @objc private func cascadeWindows() {
        guard Arranger.ensurePermission() else { return }
        Arranger.cascade()
    }

    @objc private func snapshotAction() {
        snapshotNow()
    }

    @objc private func restoreAction() {
        guard let snapshot = store.load(), !snapshot.windows.isEmpty else { return }
        restore(snapshot)
    }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSLog("Login item toggle failed: %@", error.localizedDescription)
        }
    }
}
