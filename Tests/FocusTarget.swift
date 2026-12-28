import AppKit

// An isolated activation target for the launcher's focus tests. It has no
// documents or persistent settings and exits even if the test is interrupted.
@main
struct FocusTarget {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let panel = NSWindow(contentRect: .init(x: -2000, y: -2000, width: 40, height: 40),
                             styleMask: [.titled], backing: .buffered, defer: false)
        panel.isRestorable = false
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        DispatchQueue.main.async {
            panel.makeKeyAndOrderFront(nil)
            app.activate(ignoringOtherApps: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { app.terminate(nil) }
        app.run()
    }
}
