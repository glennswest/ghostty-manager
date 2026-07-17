import AppKit
import ApplicationServices

/// Moves/resizes Ghostty windows via the Accessibility API (the same mechanism
/// window managers like Rectangle use). Requires the Accessibility permission.
enum Arranger {
    static func ensurePermission() -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    private static func ghosttyWindows() -> [AXUIElement] {
        guard let pid = ProcessInspector.ghosttyPid() else { return [] }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return [] }
        return windows
    }

    private static func setFrame(_ window: AXUIElement, _ frame: CGRect) {
        var origin = frame.origin
        var size = frame.size
        if let posValue = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posValue)
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
    }

    /// The screen's usable area in the top-left-origin coordinate space that
    /// the Accessibility API uses.
    private static func usableArea() -> CGRect {
        guard let screen = NSScreen.main, let primary = NSScreen.screens.first else {
            return CGRect(x: 0, y: 0, width: 1440, height: 900)
        }
        let visible = screen.visibleFrame
        let topLeftY = primary.frame.height - visible.maxY
        return CGRect(x: visible.minX, y: topLeftY, width: visible.width, height: visible.height)
    }

    static func tile() {
        let windows = ghosttyWindows()
        guard !windows.isEmpty else { return }
        let area = usableArea()
        let cols = Int(ceil(sqrt(Double(windows.count))))
        let rows = Int(ceil(Double(windows.count) / Double(cols)))
        let cellW = area.width / CGFloat(cols)
        let cellH = area.height / CGFloat(rows)

        for (i, window) in windows.enumerated() {
            let col = i % cols
            let row = i / cols
            let frame = CGRect(
                x: area.minX + CGFloat(col) * cellW,
                y: area.minY + CGFloat(row) * cellH,
                width: cellW,
                height: cellH
            )
            setFrame(window, frame)
        }
    }

    static func cascade() {
        let windows = ghosttyWindows()
        guard !windows.isEmpty else { return }
        let area = usableArea()
        let step: CGFloat = 32
        let size = CGSize(width: min(area.width * 0.62, 1100), height: min(area.height * 0.7, 750))

        for (i, window) in windows.enumerated() {
            let offset = CGFloat(i) * step
            let x = area.minX + offset.truncatingRemainder(dividingBy: max(area.width - size.width, step))
            let y = area.minY + offset.truncatingRemainder(dividingBy: max(area.height - size.height, step))
            setFrame(window, CGRect(origin: CGPoint(x: x, y: y), size: size))
        }
    }
}
