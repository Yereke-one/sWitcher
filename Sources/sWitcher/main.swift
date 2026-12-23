import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // delegate хранится слабой ссылкой, поэтому держим его до выхода.
    withExtendedLifetime(delegate) { app.run() }
}
