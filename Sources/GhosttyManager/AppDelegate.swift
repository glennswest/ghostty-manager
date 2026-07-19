import AppKit
import ApplicationServices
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

        // Workspaces — hierarchical sets of correlated projects.
        let config = Workspaces.load()
        let openDirs = Set(windows.flatMap { $0.tabs.map(\.dir) })
        let ws = NSMenuItem(title: "Workspaces", action: nil, keyEquivalent: "")
        let wsMenu = NSMenu()
        if config.groups.isEmpty {
            let empty = NSMenuItem(title: "No workspaces defined", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            wsMenu.addItem(empty)
        } else {
            for group in config.groups {
                wsMenu.addItem(groupItem(group, config: config, openDirs: openDirs))
            }
        }
        wsMenu.addItem(.separator())
        wsMenu.addItem(makeItem("Reload Workspaces", #selector(reloadWorkspaces), key: ""))
        wsMenu.addItem(makeItem("Edit workspaces.json…", #selector(editWorkspaces), key: ""))
        ws.submenu = wsMenu
        menu.addItem(ws)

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

        // Parent click focuses the window (the common action). The action
        // submenu (Focus / Restart / Close, plus per-tab focus) is reached by
        // hovering the ▸ — AppKit shows it on hover/right-arrow.
        let item = NSMenuItem(title: title, action: #selector(focusWindow(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = ["window": window.id]
        item.submenu = actionSubmenu(for: window, claudeDirs: claudeDirs)
        return item
    }

    /// Per-window actions. Kept identical for single- and multi-tab windows so
    /// every entry has a consistent Focus / Restart / Close menu.
    private func actionSubmenu(for window: GWindow, claudeDirs: Set<String>) -> NSMenu {
        let sub = NSMenu()
        sub.autoenablesItems = false

        let focus = NSMenuItem(title: "Focus", action: #selector(focusWindow(_:)), keyEquivalent: "")
        focus.target = self
        focus.representedObject = ["window": window.id]
        sub.addItem(focus)

        let hasClaude = window.tabs.contains { claudeDirs.contains($0.dir) }
        let restart = NSMenuItem(title: hasClaude ? "Restart (resume claude)" : "Restart",
                                 action: #selector(restartWindow(_:)), keyEquivalent: "")
        restart.target = self
        restart.representedObject = ["window": window.id]
        sub.addItem(restart)

        if window.tabs.count > 1 {
            sub.addItem(.separator())
            let header = NSMenuItem(title: "Tabs", action: nil, keyEquivalent: "")
            header.isEnabled = false
            sub.addItem(header)
            for tab in window.tabs {
                let prefix = claudeDirs.contains(tab.dir) ? "✳ " : ""
                let tabItem = NSMenuItem(title: prefix + abbreviate(tab.dir),
                                         action: #selector(focusWindow(_:)), keyEquivalent: "")
                tabItem.target = self
                tabItem.representedObject = ["window": window.id, "tab": tab.id]
                sub.addItem(tabItem)
            }
        }

        sub.addItem(.separator())
        let close = NSMenuItem(title: "Close Window", action: #selector(closeWindowAction(_:)), keyEquivalent: "")
        close.target = self
        close.representedObject = ["window": window.id]
        sub.addItem(close)
        return sub
    }

    // MARK: - Workspaces menu

    /// Menu entry for a workspace group: a submenu with "Open All", each direct
    /// project (opens/focuses that one), and nested subgroups. A ● marks a
    /// project that already has an open window.
    private func groupItem(_ group: WorkspaceGroup, config: WorkspaceConfig, openDirs: Set<String>) -> NSMenuItem {
        let total = group.allProjects().count
        let item = NSMenuItem(title: "\(group.name)  (\(total))", action: nil, keyEquivalent: "")
        let m = NSMenu()

        let openAll = NSMenuItem(title: "Open All (\(total))", action: #selector(openGroupAction(_:)), keyEquivalent: "")
        openAll.target = self
        openAll.representedObject = group.name
        m.addItem(openAll)

        if !group.projects.isEmpty {
            m.addItem(.separator())
            for p in group.projects {
                let mark = openDirs.contains(p.path) ? "● " : "○ "
                let pi = NSMenuItem(title: mark + p.name, action: #selector(openProjectAction(_:)), keyEquivalent: "")
                pi.target = self
                pi.representedObject = p.path
                m.addItem(pi)
            }
        }
        for sub in group.subgroups {
            m.addItem(.separator())
            m.addItem(groupItem(sub, config: config, openDirs: openDirs))
        }

        item.submenu = m
        return item
    }

    private func findGroup(named name: String, in groups: [WorkspaceGroup]) -> WorkspaceGroup? {
        for g in groups {
            if g.name == name { return g }
            if let found = findGroup(named: name, in: g.subgroups) { return found }
        }
        return nil
    }

    @objc private func openGroupAction(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        let config = Workspaces.load()
        guard let group = findGroup(named: name, in: config.groups) else { return }

        let claudeMode = group.claude ?? config.defaultClaude
        let tiled = (group.tiled ?? config.defaultTiled)

        // Skip projects that already have a window; only open the missing ones.
        let openDirs = Set(GhosttyBridge.enumerateWindows().flatMap { $0.tabs.map(\.dir) })
        let toOpen = group.allProjects().filter { p in
            !openDirs.contains(p.path) && FileManager.default.fileExists(atPath: p.path)
        }
        guard !toOpen.isEmpty else { return }

        let canTile = tiled && Arranger.isTrusted()
        let before = canTile ? Arranger.axWindows() : []

        for p in toOpen {
            let mode = p.claude ?? claudeMode
            GhosttyBridge.createWindow(tabs: [(dir: p.path, input: mode.input)])
        }

        if canTile {
            Thread.sleep(forTimeInterval: 0.15 * Double(toOpen.count) + 0.5)
            let after = Arranger.axWindows()
            let fresh = after.filter { candidate in !before.contains { CFEqual($0, candidate) } }
            Arranger.tile(fresh)
        }
        snapshotNow()
    }

    @objc private func openProjectAction(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        // If a window for this directory is already open, focus it instead of
        // opening a duplicate.
        if let existing = GhosttyBridge.enumerateWindows().first(where: { $0.tabs.contains { $0.dir == path } }) {
            GhosttyBridge.focus(windowID: existing.id)
            return
        }
        guard FileManager.default.fileExists(atPath: path) else { return }
        let mode = Workspaces.load().defaultClaude
        GhosttyBridge.createWindow(tabs: [(dir: path, input: mode.input)])
        snapshotNow()
    }

    @objc private func reloadWorkspaces() {
        _ = Workspaces.load()   // menu rebuilds from disk on next open
    }

    @objc private func editWorkspaces() {
        NSWorkspace.shared.open(Workspaces.fileURL)
    }

    // MARK: - Actions

    @objc private func focusWindow(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String: String],
              let windowID = info["window"] else { return }
        GhosttyBridge.focus(windowID: windowID, tabID: info["tab"])
    }

    @objc private func closeWindowAction(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String: String],
              let windowID = info["window"] else { return }
        GhosttyBridge.closeWindow(id: windowID)
        snapshotNow()
    }

    /// Close a window and immediately recreate it: same directories, same
    /// on-screen frame, and `claude -c` typed into any tab that had a claude
    /// session running. The new window is created before the old one is closed
    /// so the desktop never flashes empty.
    @objc private func restartWindow(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String: String],
              let windowID = info["window"],
              let window = GhosttyBridge.enumerateWindows().first(where: { $0.id == windowID })
        else { return }

        let claudeDirs = ProcessInspector.claudeDirs()
        let tabs = window.tabs.map { tab in
            (dir: tab.dir, input: claudeDirs.contains(tab.dir) ? "claude -c" : nil)
        }

        // Capture the old window's exact frame (needs Accessibility; skip
        // silently if not granted — the restart still works, just cascaded).
        var oldFrame: CGRect?
        var before: [AXUIElement] = []
        if Arranger.isTrusted() {
            GhosttyBridge.focus(windowID: windowID)
            Thread.sleep(forTimeInterval: 0.25)
            oldFrame = Arranger.focusedWindowFrame()
            before = Arranger.axWindows()
        }

        GhosttyBridge.createWindow(tabs: tabs)

        if let oldFrame, Arranger.isTrusted() {
            // Give the new window a moment to appear, then match its frame to
            // the old one by finding the AX window that wasn't there before.
            Thread.sleep(forTimeInterval: 0.6)
            let after = Arranger.axWindows()
            if let newWindow = after.first(where: { candidate in
                !before.contains { CFEqual($0, candidate) }
            }) {
                Arranger.setFrame(newWindow, oldFrame)
            }
        }

        GhosttyBridge.closeWindow(id: windowID)
        snapshotNow()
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
