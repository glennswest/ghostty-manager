import AppKit
import Foundation

struct GTab {
    let id: String
    let dir: String
    let title: String
}

struct GWindow {
    let id: String
    var tabs: [GTab]
}

/// Bridge to Ghostty's AppleScript dictionary (Ghostty 1.3+). Apple Events are
/// the only IPC Ghostty exposes for window control on macOS; they are sent
/// in-process via NSAppleScript, never by shelling out.
enum GhosttyBridge {
    static let bundleID = "com.mitchellh.ghostty"
    private static let sep = "\u{1F}" // ASCII unit separator; won't appear in paths/titles

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    static func launch() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    @discardableResult
    private static func run(_ source: String) -> String? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            NSLog("GhosttyBridge AppleScript error: %@", error)
            return nil
        }
        return result.stringValue
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Enumerate open windows -> tabs -> focused terminal (id, cwd, title).
    /// Never launches Ghostty; returns [] when it isn't running.
    static func enumerateWindows() -> [GWindow] {
        guard isRunning else { return [] }
        let source = """
        set us to character id 31
        set out to ""
        tell application "Ghostty"
            repeat with w in windows
                set out to out & "W" & us & (id of w) & linefeed
                repeat with t in tabs of w
                    set term to focused terminal of t
                    set out to out & "T" & us & (id of t) & us & (working directory of term) & us & (name of term) & linefeed
                end repeat
            end repeat
        end tell
        return out
        """
        guard let raw = run(source) else { return [] }

        var windows: [GWindow] = []
        for line in raw.split(separator: "\n", omittingEmptySubsequences: true) {
            let fields = line.split(separator: Character(sep), omittingEmptySubsequences: false).map(String.init)
            switch fields.first {
            case "W" where fields.count >= 2:
                windows.append(GWindow(id: fields[1], tabs: []))
            case "T" where fields.count >= 4 && !windows.isEmpty:
                windows[windows.count - 1].tabs.append(GTab(id: fields[1], dir: fields[2], title: fields[3]))
            default:
                break
            }
        }
        return windows
    }

    /// Create one window whose tabs open in the given directories. `input`,
    /// when set, is typed into that tab's shell after launch (e.g. "claude -c").
    /// Returns the new window's id.
    @discardableResult
    static func createWindow(tabs: [(dir: String, input: String?)]) -> String? {
        guard let first = tabs.first else { return nil }

        func cfgLines(_ tab: (dir: String, input: String?), varName: String) -> String {
            var lines = """
                set \(varName) to new surface configuration
                set initial working directory of \(varName) to "\(esc(tab.dir))"
            """
            if let input = tab.input {
                lines += "\n    set initial input of \(varName) to \"\(esc(input))\" & linefeed"
            }
            return lines
        }

        var body = cfgLines(first, varName: "cfg0")
        body += "\n    set w to new window with configuration cfg0"
        for (i, tab) in tabs.dropFirst().enumerated() {
            let v = "cfg\(i + 1)"
            body += "\n" + cfgLines(tab, varName: v)
            body += "\n    new tab in w with configuration \(v)"
        }
        body += "\n    return id of w"

        let source = "tell application \"Ghostty\"\n\(body)\nend tell"
        return run(source)
    }

    static func focus(windowID: String, tabID: String? = nil) {
        var body = ""
        if let tabID {
            body += "select tab (tab id \"\(esc(tabID))\")\n"
        }
        body += "activate window (window id \"\(esc(windowID))\")"
        run("tell application \"Ghostty\"\n\(body)\nend tell")
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?
            .activate(options: [])
    }

    static func closeWindow(id: String) {
        run("tell application \"Ghostty\"\nclose window (window id \"\(esc(id))\")\nend tell")
    }
}
