import AppKit
import ServiceManagement

// Headless maintenance flags (used by install scripts): register/unregister
// the app as a login item without starting the UI.
if CommandLine.arguments.contains("--register-login") {
    do {
        try SMAppService.mainApp.register()
        print("login item registered")
        exit(0)
    } catch {
        print("login item registration failed: \(error.localizedDescription)")
        exit(1)
    }
}
if CommandLine.arguments.contains("--unregister-login") {
    try? SMAppService.mainApp.unregister()
    print("login item unregistered")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
