import SwiftUI

/// Keep the window ready for the shortcut. Only release the SwiftUI hierarchy in response
/// to memory pressure, and only while it is completely offscreen.
@MainActor
final class LauncherContent {
    private let window: NSWindow
    private let session: Session
    private let pointer: GridPointer
    private let updates: UpdateChecker
    private var cleanup: Task<Void, Never>?
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
    private(set) var installed = false

    init(window: NSWindow, session: Session, pointer: GridPointer, updates: UpdateChecker) {
        self.window = window
        self.session = session
        self.pointer = pointer
        self.updates = updates
        pressure.setEventHandler { [weak self] in self?.handleMemoryPressure() }
        pressure.activate()
    }

    deinit {
        pressure.cancel()
        cleanup?.cancel()
    }

    func prepare() {
        cleanup?.cancel()
        cleanup = nil
        guard !installed else { return }
        let view = NSHostingView(rootView: LauncherView(session: session, sessionPointer: pointer, updates: updates))
        view.wantsLayer = true
        view.safeAreaRegions = []
        view.sizingOptions = []
        window.contentView = view
        installed = true
    }

    // Keep the window fully opaque and interactive from the first frame.
    // A replacement animation always starts from the same readable opacity.
    private let appearanceKey = "Apsio.appearance"

    func animateAppearance() {
        guard let layer = window.contentView?.layer else { return }
        let duration = session.preferences.motion.duration(
            .window, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
        guard duration > 0 else {
            layer.removeAnimation(forKey: appearanceKey)
            return
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.84
        fade.toValue = 1.0
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: appearanceKey)
    }

    func scheduleTrim(after delay: Duration = .seconds(15)) {
        window.contentView?.layer?.removeAnimation(forKey: appearanceKey)
        cleanup?.cancel()
        guard installed else { return }
        cleanup = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, !self.window.isVisible else { return }
            // Images referenced by the visible page stay in the SwiftUI tree.
            Icons.clear()
            FolderImages.clear()
        }
    }

    func handleMemoryPressure() {
        Icons.clear()
        FolderImages.clear()
        session.discardSearchCache()
        guard installed, !window.isVisible, !window.isMiniaturized, !window.styleMask.contains(.fullScreen),
              window.attachedSheet == nil, !session.modal, !pointer.tracking else { return }
        cleanup?.cancel()
        cleanup = nil
        installed = false
        window.contentView = nil
        pointer.frames = [:]
        pointer.scrollAreas = [:]
    }
}
