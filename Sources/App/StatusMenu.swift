import AppKit

/// Apsio has one menu extra. Keep its accessibility tree alive independently of
/// the physical NSStatusItem, which can be offscreen or absent altogether.
@MainActor
final class StatusMenuBar: NSAccessibilityElement {
    @MainActor private final class Extra: NSAccessibilityElement {
        weak var owner: StatusMenuBar?

        override func accessibilityFrame() -> NSRect { owner?.accessibilityFrame() ?? .zero }

        override func accessibilityPerformPress() -> Bool {
            guard let owner, !owner.presenting else { return false }
            owner.toggle()
            return true
        }

        override func accessibilityPerformShowMenu() -> Bool {
            owner?.requestMenu() ?? false
        }
    }

    private let extra = Extra()
    private let toggle: () -> Void
    private weak var statusItem: NSStatusItem?
    private var presenting = false
    let menu = NSMenu(title: "Apsio")
    private let showItem: NSMenuItem
    private let settingsItem: NSMenuItem
    private let quitItem: NSMenuItem

    init(target: AnyObject, show: Selector, settings: Selector, toggle: @escaping () -> Void) {
        self.toggle = toggle
        showItem = NSMenuItem(title: "", action: show, keyEquivalent: "")
        settingsItem = NSMenuItem(title: "", action: settings, keyEquivalent: ",")
        quitItem = NSMenuItem(title: "", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        super.init()
        showItem.target = target
        settingsItem.target = target
        quitItem.target = NSApp
        menu.items = [showItem, settingsItem, .separator(), quitItem]

        setAccessibilityElement(true)
        setAccessibilityRole(.menuBar)
        setAccessibilityParent(NSApp)
        setAccessibilityChildren([extra])
        extra.owner = self
        extra.setAccessibilityElement(true)
        extra.setAccessibilityParent(self)
        extra.setAccessibilityRole(.menuBarItem)
        extra.setAccessibilitySubrole(.init(rawValue: "AXMenuExtra"))
        extra.setAccessibilityIdentifier("local.projectresume.launcher.statusItem")
        extra.setAccessibilityTitle("")
        extra.setAccessibilityLabel("Apsio")
        extra.setAccessibilityHelp("Apsio")
        extra.setAccessibilityEnabled(true)
        extra.setAccessibilityChildren([menu])
        menu.setAccessibilityParent(extra)
    }

    func localize(_ strings: Strings) {
        showItem.title = strings.text(.showLauncher)
        settingsItem.title = strings.text(.settingsMenu)
        quitItem.title = strings.text(.quit)
    }

    func connect(to item: NSStatusItem?) {
        statusItem = item
        item?.button?.target = self
        item?.button?.action = #selector(menuClick)
        item?.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        NSApp.setAccessibilityExtrasMenuBar(self)
    }

    override func accessibilityFrame() -> NSRect {
        guard let statusItem, statusItem.isVisible else { return .zero }
        return statusItem.button?.accessibilityFrame() ?? .zero
    }

    static func opensMenu(for event: NSEvent?) -> Bool {
        event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
    }

    @objc private func menuClick() {
        guard !presenting else { return }
        guard Self.opensMenu(for: NSApp.currentEvent) else { toggle(); return }
        guard let statusItem, let button = statusItem.button else { return }
        // Keep native status-item highlighting and positioning for a physical click.
        presenting = true
        defer {
            statusItem.menu = nil
            menu.setAccessibilityParent(extra)
            presenting = false
        }
        statusItem.menu = menu
        button.performClick(nil)
    }

    private func requestMenu() -> Bool {
        guard !presenting else { return true }
        guard NSApp.modalWindow == nil else { return false }
        let anchor = NSEvent.mouseLocation
        presenting = true
        // AppKit runs a nested tracking loop. Reply to AX before entering it.
        // Screen coordinates work even when the real button is outside all displays.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer { self.presenting = false }
            guard NSApp.modalWindow == nil else { return }
            self.menu.popUp(positioning: nil, at: anchor, in: nil)
        }
        return true
    }
}
