import AppKit
import SwiftUI
import Carbon.HIToolbox
import ApplicationServices

@main
struct Apsio {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class LauncherWindow: NSWindow {
    var session: Session!

    let pointer = GridPointer()
    private var pageScroll = PageScroll()
    private var typedSearchRequest: Int?
    private var optionTask: Task<Void, Never>?

    func endLayoutEditing() {
        optionTask?.cancel()
        optionTask = nil
        if session?.optionHeld == true { session.optionHeld = false }
    }

    private func optionChanged(_ flags: NSEvent.ModifierFlags) {
        endLayoutEditing()
        guard flags.intersection([.command, .option, .control, .shift]) == .option,
              session.preferences.optionEditing, !session.readOnly, !session.modal,
              !session.searching, !pointer.tracking else { return }
        // Ignore quick modifier taps and the start of ⌥← / ⌥→.
        optionTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            guard let self, self.isVisible, !self.session.modal, !self.session.readOnly,
                  self.session.preferences.optionEditing else { return }
            self.session.optionHeld = true
        }
    }

    @discardableResult
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        // Wait for the outer NSTextField call. AppKit selects the entire value
        // after installing its field editor. Keep that behavior for ⌘F.
        guard accepted, responder is NSTextField, let request = typedSearchRequest else { return accepted }
        typedSearchRequest = nil
        guard request == session.focusRequest, !session.modal, !session.query.isEmpty,
              let field = firstResponder as? NSTextView, !field.hasMarkedText(),
              field.string == session.query else { return accepted }
        let end = field.string.utf16.count
        if field.selectedRange() == NSRange(location: 0, length: end) {
            field.setSelectedRange(NSRange(location: end, length: 0))
        }
        return accepted
    }

    private func routesToGrid(_ field: NSTextView?, right: Bool) -> Bool {
        guard let field, !session.query.isEmpty else { return true }
        guard session.searching, let first = session.items.first else { return false }
        let caret = field.selectedRange()
        guard caret.length == 0, caret.location == field.string.utf16.count else { return false }
        // Search already selects the first match. Left from there edits the query.
        return right || session.selection != first
    }

    private func isSearchEditingArrow(_ code: Int) -> Bool {
        pointer.editingSearch && (code == kVK_LeftArrow || code == kVK_RightArrow) && firstResponder is NSTextView
    }

    override func miniaturize(_ sender: Any?) {
        if session.preferences.desktop.icons == .dockAndMenu { super.miniaturize(sender) }
        else { session.hide() }
    }

    private func consumeShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, !event.isARepeat, let session,
              attachedSheet == nil, NSApp.modalWindow == nil else { return false }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let code = Int(event.keyCode)
        if session.showingSettings && session.recording {
            session.recording = false
            if code == kVK_Escape { return true }
            session.chooseKey(KeyBinding(event: event))
            return true
        }
        if session.boardDraft != nil, mods == .command, code == kVK_Return {
            session.saveBoardEditor()
            return true
        }
        guard !session.modal, !isSearchEditingArrow(code) else { return false }
        // Logitech and other mouse utilities can send the browser shortcuts
        // instead of the two physical side buttons. Keep text editing native.
        if mods == .command, !pointer.tracking,
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            switch code {
            case kVK_ANSI_LeftBracket, kVK_LeftArrow: return session.navigateFolder(forward: false)
            case kVK_ANSI_RightBracket, kVK_RightArrow: return session.navigateFolder(forward: true)
            default: break
            }
        }
        if mods == .command && code == kVK_ANSI_5 && session.preferences.showBoards {
            session.go(Session.boards)
            return true
        }
        if mods == .command && code == kVK_Return, let selected = session.selection {
            session.locate(selected)
            return true
        }
        if code == kVK_ANSI_Z && (mods == .command || mods == [.command, .shift]),
           !(firstResponder is NSTextView) {
            session.history(redo: mods.contains(.shift))
            return true
        }
        return false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if consumeShortcut(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.window === self, NSApp.modalWindow == nil, attachedSheet == nil
        else { return super.sendEvent(event) }
        if event.type == .flagsChanged { optionChanged(event.modifierFlags) }
        if optionTask != nil && (event.type == .keyDown ||
           (event.type == .leftMouseDown && !event.modifierFlags.contains(.option))) {
            endLayoutEditing()
        }
        if consumeShortcut(event) { return }
        // AppKit numbers the middle button 2, then Back and Forward 3 and 4.
        // Handle the down event only, scoped to this window.
        if event.type == .otherMouseDown, !pointer.tracking,
           event.buttonNumber == 3 || event.buttonNumber == 4,
           session.navigateFolder(forward: event.buttonNumber == 4) { return }
        if session.showingSettings {
            if event.type == .keyDown && Int(event.keyCode) == kVK_Escape {
                if !event.isARepeat {
                    if let parent = session.settingsParent { session.pane = parent }
                    else { session.toggleSettings() }
                }
                return
            }
            return super.sendEvent(event)
        }
        if let draft = session.boardDraft {
            if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true {
                let key = Int(event.keyCode)
                if key == kVK_Escape {
                    if !event.isARepeat { session.cancelBoardEditor() }
                    return
                }
                if draft.action != .note && (key == kVK_Return || key == kVK_ANSI_KeypadEnter) {
                    if !event.isARepeat { session.saveBoardEditor() }
                    return
                }
            }
            return super.sendEvent(event)
        }
        if event.type == .leftMouseDown || event.type == .leftMouseDragged || event.type == .leftMouseUp {
            if event.type == .leftMouseDown { typedSearchRequest = nil }
            if pointer.track(event, in: session, height: contentView?.bounds.height ?? Theme.height) { return }
        }
        if pointer.tracking && event.type == .keyDown {
            if Int(event.keyCode) == kVK_Escape { pointer.cancel(session) }
            return
        }
        if event.type == .scrollWheel && pointer.tracking { return }
        if event.type == .scrollWheel, session.editing == nil {
            let point = event.locationInWindow
            let location = CGPoint(x: point.x, y: (contentView?.bounds.height ?? Theme.height) - point.y)
            let area = (session.atHome || session.onBoard) ? session.surfacePage.flatMap { pointer.scrollAreas[$0.id] } : nil
            switch pageScroll.route(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                                    precise: event.hasPreciseScrollingDeltas, phase: event.phase,
                                    momentum: event.momentumPhase, time: event.timestamp,
                                    location: location, area: area) {
            case .content: return super.sendEvent(event)
            case .ignore: return
            case .turn(let step):
                session.showPage((session.onBoard ? session.boardNumber : session.page) + step)
            }
            return
        }
        guard event.type == .keyDown else { return super.sendEvent(event) }
        let key = Int(event.keyCode)
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let field = firstResponder as? NSTextView
        if field?.hasMarkedText() == true || isSearchEditingArrow(key) { return super.sendEvent(event) }
        if key == kVK_Escape && modifiers.isEmpty {
            if !event.isARepeat {
                pointer.editingSearch = false
                if session.preferences.windowMode == .appsOnly && field != nil && session.query.isEmpty && !session.modal {
                    makeFirstResponder(nil)
                    return
                }
                // End editing before clearing the model. Otherwise a fast Esc can
                // leave uncommitted text in AppKit until the next keystroke.
                if field != nil, !session.modal, !session.query.isEmpty, session.marked.isEmpty {
                    makeFirstResponder(nil)
                }
                session.back()
            }
            return
        }
        if session.editing != nil {
            if key == kVK_Return || key == kVK_ANSI_KeypadEnter {
                if !event.isARepeat { session.submit() }
                return
            }
            return super.sendEvent(event)
        }
        if modifiers == .option && [kVK_LeftArrow, kVK_RightArrow].contains(key) && session.canArrange && session.selection != nil {
            session.shift(key == kVK_LeftArrow ? -1 : 1)
            return
        }
        if modifiers.isEmpty {
            switch key {
            case kVK_UpArrow, kVK_DownArrow:
                if pointer.editingSearch, let field, !session.items.isEmpty {
                    pointer.editingSearch = false
                    field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
                }
                session.navigate(key == kVK_UpArrow ? -session.columns : session.columns)
                return
            case kVK_LeftArrow, kVK_RightArrow:
                if routesToGrid(field, right: key == kVK_RightArrow) {
                    session.navigate(key == kVK_LeftArrow ? -1 : 1)
                    return
                }
            case kVK_PageDown: session.showPage((session.onBoard ? session.boardNumber : session.page) + 1); return
            case kVK_PageUp: session.showPage((session.onBoard ? session.boardNumber : session.page) - 1); return
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if !event.isARepeat { session.activate(session.selection) }
                return
            default: break
            }
        }
        if field == nil, modifiers.subtracting(.shift).isEmpty,
           let text = event.characters, text.rangeOfCharacter(from: .alphanumerics) != nil {
            pointer.editingSearch = false
            session.query += text
            session.focusRequest += 1
            typedSearchRequest = session.focusRequest
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSWindowDelegate {
    private(set) var window: LauncherWindow!
    private(set) var content: LauncherContent!
    private(set) var session: Session!
    private(set) var statusItem: NSStatusItem?
    var hasMenuIcon: Bool { statusItem != nil }
    private lazy var statusMenu = StatusMenuBar(
        target: self, show: #selector(show), settings: #selector(statusSettings)
    ) { [weak self] in self?.toggleLauncher() }
    private let shortcut = Shortcut()
    let trackpad = TrackpadMonitor()
    private var gestureCommitted = false
    private var revealingWithPinch = false
    private var pendingReopen: ContinuousClock.Instant?
    private var requestedFocus = false
    private var restoreFullscreen = false
    private var pendingProfile: URL?
    private let enabledKey = "useGlobalShortcut"
    #if WINDOW_TESTS
    private let defaults = WindowTests.defaults
    private let appsGesture = WindowTests.appsGesture
    private(set) lazy var updates = WindowTests.makeUpdateChecker()
    #else
    private let defaults = UserDefaults.standard
    private lazy var appsGesture = AppsGesture.system(defaults: defaults)
    private(set) lazy var updates = UpdateChecker(defaults: defaults)
    #endif

    func application(_ application: NSApplication, open urls: [URL]) {
        #if WINDOW_TESTS
        if urls.allSatisfy(\.isFileURL) {
            WindowTests.deliveredFiles.append(contentsOf: urls)
            return
        }
        #endif
        // Only previously enabled, local profile links may change selection.
        guard urls.count == 1, let url = urls.first, LayoutProfile.token(url) != nil else { return }
        guard let session else { pendingProfile = url; return }
        session.activateProfileLink(url)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A hardware key can still point at an earlier copy after installation.
        // Let the owner handle a normal reopen before touching the shared layout.
        guard let owner = runningCopy(), let target = owner.bundleURL else { startLauncher(); return }
        if let pendingProfile {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.addsToRecentItems = false
            NSWorkspace.shared.open([pendingProfile], withApplicationAt: target, configuration: config) { _, _ in
                Task { @MainActor in NSApp.terminate(nil) }
            }
            return
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        options.createsNewApplicationInstance = false
        options.addsToRecentItems = false
        options.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: target, configuration: options) { [weak self] app, _ in
            Task { @MainActor in
                if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    NSApp.terminate(nil)
                } else {
                    self?.startLauncher()
                }
            }
        }
    }

    private func runningCopy() -> NSRunningApplication? {
        #if WINDOW_TESTS
        guard CommandLine.arguments.contains("--relay-check") else { return nil }
        #endif
        let current = NSRunningApplication.current
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first { other in
            guard other.processIdentifier != current.processIdentifier, other.isFinishedLaunching, !other.isTerminated,
                  let url = other.bundleURL, Bundle(url: url)?.bundleIdentifier == id else { return false }
            if let a = other.launchDate, let b = current.launchDate, a != b { return a < b }
            return other.processIdentifier < current.processIdentifier
        }
    }

    private func startLauncher() {
        #if WINDOW_TESTS
        if CommandLine.arguments.contains("--relay-check") || CommandLine.arguments.contains("--no-new-fixture") { exit(2) }
        let store = WindowTests.store
        let cache = CatalogCache(directory: store.directory.appendingPathComponent("Cache"))
        let discover: @Sendable () -> [Installed] = { WindowTests.catalog }
        #else
        let store = Store.standard
        let cache = CatalogCache.standard
        let discover: @Sendable () -> [Installed] = { Catalog.scan() }
        #endif
        // Check for a usable preview only after routing duplicate instances.
        // A missing or invalid cache takes the ordinary full scan path.
        let scan = Task.detached(priority: .userInitiated) {
            let library = try? ProfileLibrary.read(from: store)
            let selected = ProfileLibrary.destination(library?.selected ?? LayoutProfile.primary, root: store)
            return (cache.start(in: selected, scan: discover), library)
        }
        let preferences = Preferences(from: defaults)
        let window = LauncherWindow(contentRect: NSRect(x: 0, y: 0, width: Theme.width, height: Theme.height),
                                    styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView, .resizable],
                                    backing: .buffered, defer: false)
        window.minSize = NSSize(width: Theme.width, height: Theme.height)
        window.collectionBehavior = [.fullScreenPrimary]
        window.isOpaque = false
        window.title = "Apsio"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.animationBehavior = .none
        Task { @MainActor in
            let (start, library) = await scan.value
            #if WINDOW_TESTS
            let open: Session.Opener = WindowTests.open
            #else
            let open: Session.Opener = SystemActions.open
            #endif
            session = Session(store: store, catalog: start.apps, preferences: preferences,
                              cache: cache, previewLayout: start.previewLayout, library: library, open: open)
            session.rescan = discover
            finishLauncher(window: window, preferences: preferences)
        }
    }

    private func finishLauncher(window: LauncherWindow, preferences: Preferences) {
        #if !WINDOW_TESTS
        session.runningBundles = {
            Set(NSWorkspace.shared.runningApplications.compactMap { $0.isTerminated ? nil : $0.bundleIdentifier })
        }
        #endif

        self.window = window
        window.session = session
        window.delegate = self
        applyIconMode(preferences.desktop.icons)
        session.defersProfileChange = { [weak window] in
            window?.attachedSheet != nil || window?.pointer.tracking == true
        }
        session.hide = { [weak self] in
            self?.window.endLayoutEditing()
            self?.session.rememberDismissal()
            self?.session.dismissCalendar.send()
            self?.window.orderOut(nil)
            self?.content.scheduleTrim()
        }
        session.restoreAfterLaunchFailure = { [weak self] in self?.presentWindow() }
        setAppearance(preferences.theme)
        session.preferencesChanged = { [weak self] previous, next in
            guard let self else { return }
            next.save(to: self.defaults)
            if previous.automaticUpdateChecks != next.automaticUpdateChecks {
                self.updates.setAutomatic(next.automaticUpdateChecks)
            }
            if previous.trackpadEnabled != next.trackpadEnabled {
                if next.trackpadEnabled { self.appsGesture.userEnabled() }
                self.trackpad.setEnabled(next.trackpadEnabled)
            }
            if previous.theme != next.theme { self.setAppearance(next.theme) }
            if previous.language != next.language || previous.desktop.hotkey != next.desktop.hotkey ||
               previous.showBoards != next.showBoards { self.setupMenus() }
            if previous.desktop.icons != next.desktop.icons { self.applyIconMode(next.desktop.icons) }
        }
        session.changeShortcut = { [weak self] desired in self?.setShortcut(desired) }
        session.requestLogin = { [weak session] desired in
            if let session { SystemActions.login(desired, session: session) }
        }
        session.requestFullscreen = { [weak self] desired in
            guard let self, self.window.styleMask.contains(.fullScreen) != desired else { return }
            self.window.toggleFullScreen(nil)
        }
        session.backupAction = { [weak self] importing in
            guard let self else { return }
            SystemActions.backup(importing: importing, session: self.session, window: self.window)
        }
        #if !WINDOW_TESTS
        session.openDocuments = { urls, item, done in SystemActions.launch(urls, using: item, completion: done) }
        session.quickAccess = { AXIsProcessTrusted() }
        session.runAction = { action, app, done in SystemActions.run(action, in: app, completion: done) }
        session.openWebsite = { NSWorkspace.shared.open($0) }
        session.openFolder = { NSWorkspace.shared.open($0) }
        #endif
        content = LauncherContent(window: window, session: session, pointer: window.pointer, updates: updates)
        if appsGesture.pendingRestore { session.appsGestureStatus = appsGesture.release() }
        session.checkAppsGesture = { [weak self] in self?.refreshAppsGesture() }
        trackpad.statusChanged = { [weak self] status in
            guard let self else { return }
            self.session.trackpadStatus = status
            self.session.trackpadFeedback = nil
            self.session.appsGestureStatus = status == .ready ? self.appsGesture.acquire() : self.appsGesture.release()
        }
        #if !WINDOW_TESTS
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(trackpadSettingsChanged), name: AppsGesture.change, object: nil
        )
        #endif
        trackpad.received = { [weak self] signal in self?.handleTrackpad(signal) }
        session.retryTrackpad = { [weak self] in self?.trackpad.restart() }
        content.prepare()
        window.setContentSize(NSSize(width: Theme.width, height: Theme.height))
        window.center()
        setupMenus()
        #if !WINDOW_TESTS
        session.applyShortcut = { [weak self] key, activate in
            guard let self else { return .shortcutUnavailable }
            return self.shortcut.apply(key, activate: activate)
        }
        shortcut.onPress = { [weak self] in
            guard let self else { return }
            if self.session.recording {
                self.session.recording = false
                self.session.keyIssue = nil
            } else { self.toggleLauncher() }
        }
        #endif
        // A background relaunch must not take keyboard focus from another app.
        restoreFullscreen = preferences.fullscreen
        if let pendingProfile {
            session.activateProfileLink(pendingProfile)
            self.pendingProfile = nil
        } else if !CommandLine.arguments.contains("--start-hidden") { show() }
        trackpad.setEnabled(preferences.trackpadEnabled)
        updates.setAutomatic(preferences.automaticUpdateChecks)
        #if !WINDOW_TESTS
        if defaults.bool(forKey: enabledKey) { setShortcut(true) }
        #endif
        #if WINDOW_TESTS
        Task { @MainActor in await WindowTests.run(self) }
        #endif
    }

    func windowDidEnterFullScreen(_ notification: Notification) { session.preferences.fullscreen = true }
    func windowDidExitFullScreen(_ notification: Notification) { session.preferences.fullscreen = false }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { session.preferences.fullscreen = false }
    func windowDidFailToExitFullScreen(_ window: NSWindow) { session.preferences.fullscreen = true }
    func windowWillClose(_ notification: Notification) {
        window.endLayoutEditing()
        session.rememberDismissal()
        session.dismissCalendar.send()
        window.pointer.cancel(session)
        if session.showingSettings { session.toggleSettings() }
        content.scheduleTrim()
    }

    func windowWillMiniaturize(_ notification: Notification) { session.dismissCalendar.send() }
    func windowDidEndSheet(_ notification: Notification) {
        // A file picker may hand off directly to a restore confirmation sheet.
        // Apply the link only once both operations have finished.
        if session?.deferredProfileLink != nil {
            Task { @MainActor [weak self] in self?.session.applyDeferredProfile() }
        }
    }
    func applicationDidHide(_ notification: Notification) {
        session?.rememberDismissal()
        session?.dismissCalendar.send()
        content?.scheduleTrim()
    }
    func applicationWillUnhide(_ notification: Notification) { content?.prepare() }
    func windowDidBecomeKey(_ notification: Notification) { content?.prepare() }

    func applicationWillBecomeActive(_ notification: Notification) {
        // Launch Services may unhide and focus the window a run-loop turn
        // before delivering the matching reopen. Consume that activation once.
        pendingReopen = !requestedFocus && window?.isVisible == true ? .now : nil
        requestedFocus = false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard session != nil else { return false }
        let returningToFront = pendingReopen.map { $0.duration(to: .now) < .milliseconds(200) } ?? false
        pendingReopen = nil
        // A Dock replacement preview has its own “return to launcher” flow.
        if session.showingSettings && session.pane == .dockApps {
            session.toggleSettings()
            show()
        } else if flag && !returningToFront {
            toggleLauncher()
        } else {
            show()
        }
        return false
    }

    private var launcherFocused: Bool {
        window.isVisible && (window.isKeyWindow || session.presentingCalendar) && !window.isMiniaturized &&
            NSApp.isActive && !NSApp.isHidden && window.isOnActiveSpace
    }

    @objc private func trackpadSettingsChanged(_ notification: Notification) {
        // Defer our own notification until the current reserve/restore transaction ends.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.session.trackpadStatus == .ready ||
                    (self.session.showingSettings && self.session.pane == .trackpad) else { return }
            self.refreshAppsGesture()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if session?.showingSettings == true && session.pane == .trackpad { refreshAppsGesture() }
    }

    private func refreshAppsGesture() {
        let status = appsGesture.inspect(whileActive: session.trackpadStatus == .ready)
        if status != session.appsGestureStatus { session.appsGestureStatus = status }
    }

    private func handleTrackpad(_ signal: TrackpadSignal) {
        if signal == .ended {
            gestureCommitted = false
            revealingWithPinch = false
            return
        }
        guard case let .movement(direction, step) = signal, session.preferences.trackpadEnabled,
              session.trackpadStatus == .ready else { return }
        let threshold = TrackpadSignal.threshold
        if step >= threshold && !gestureCommitted {
            gestureCommitted = true
            guard NSApp.modalWindow == nil, window.attachedSheet == nil, !window.pointer.tracking,
                  !session.recording, !session.busy else { return }
            if session.showingSettings && session.pane == .trackpad {
                // A user may try the gesture immediately after switching to System Settings.
                // The first pinch should both restore the panel and confirm recognition.
                guard launcherFocused || direction == .pinch else { return }
                if !launcherFocused { presentWindow() }
                session.trackpadFeedback = direction == .pinch ? .pinchDetected : .spreadDetected
                return
            }
            if launcherFocused {
                guard !session.modal, (direction == .spread) == session.preferences.spreadToHide else { return }
                session.hide()
            } else if direction == .pinch {
                // Bring back an existing editor without interpreting the rest
                // of this same pinch as a request to dismiss the new key window.
                revealingWithPinch = !window.isVisible && !session.modal
                show()
            }
        }
        guard window.isVisible, !session.modal else { return }
        if revealingWithPinch {
            content.followPinch(CGFloat(step - threshold) / CGFloat(TrackpadSignal.steps - threshold))
        } else if !gestureCommitted && launcherFocused && !session.busy && !window.pointer.tracking &&
                    (direction == .spread) == session.preferences.spreadToHide {
            content.followPinch(1 - CGFloat(step) / CGFloat(threshold) * 0.6)
        }
    }

    // Launch Services sends reopen events for shortcuts configured to open the .app.
    // Order out the window to keep the process, active editor and draft intact.
    func toggleLauncher() {
        guard NSApp.modalWindow == nil, window.attachedSheet == nil else { return }
        if launcherFocused {
            window.pointer.cancel(session)
            session.hide()
        } else {
            show()
        }
    }

    func applicationWillResignActive(_ notification: Notification) {
        window?.endLayoutEditing()
        pendingReopen = nil
        requestedFocus = false
        if let window, window.pointer.tracking { window.pointer.cancel(session) }
    }

    func applicationDidResignActive(_ notification: Notification) {
        // A menu or a file panel can take key status inside Apsio. Only dismiss
        // the launcher when another app actually takes over. A real launch
        // already orders it out at dispatch, before Launch Services replies.
        guard let window, window.isVisible, !session.modal else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !NSApp.isActive, !NSApp.isHidden, !self.requestedFocus,
                  self.window.isVisible, !self.window.isMiniaturized, !self.session.modal,
                  self.window.attachedSheet == nil, NSApp.modalWindow == nil else { return }
            self.session.hide()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppDates.flush()
        CatalogCache.flush()
        #if WINDOW_TESTS
        WindowTests.cleanUpManualRun()
        #endif
        shortcut.disable()
        DistributedNotificationCenter.default().removeObserver(self, name: AppsGesture.change, object: nil)
        trackpad.setEnabled(false)
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
    }

    @objc func show() {
        if !session.modal { session.reopen() }
        presentWindow()
    }

    private func presentWindow() {
        let appearing = (!window.isVisible || NSApp.isHidden) && !window.isMiniaturized &&
            !window.styleMask.contains(.fullScreen) && !session.preferences.fullscreen
        content.prepare()
        if window.isMiniaturized { window.deminiaturize(nil) }
        if window.attachedSheet != nil { bringWindowForward(); return }
        if !window.isVisible || !NSApp.isActive, let display = NSScreen.screens.first(where: {
            $0.frame.contains(NSEvent.mouseLocation)
        }), display != window.screen {
            let frame = display.visibleFrame
            window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2,
                                          y: frame.midY - window.frame.height / 2))
        }
        if NSApp.isHidden { NSApp.unhide(nil) }
        bringWindowForward()
        if !session.modal && window.firstResponder !== window { window.makeFirstResponder(nil) }
        if appearing { content.animateAppearance() }
        if restoreFullscreen {
            restoreFullscreen = false
            DispatchQueue.main.async { [weak session] in session?.requestFullscreen(true) }
        }
    }

    private func bringWindowForward() {
        pendingReopen = nil
        requestedFocus = !NSApp.isActive
        window.makeKeyAndOrderFront(nil)
        // A menu-bar app opened from a hardware key can appear without keyboard
        // focus when the foreground app hasn't yielded activation.
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    }

    private func setAppearance(_ theme: Appearance) {
        switch theme {
        case .system: window.appearance = nil
        case .light: window.appearance = NSAppearance(named: .aqua)
        case .dark: window.appearance = NSAppearance(named: .darkAqua)
        }
        window.backgroundColor = .clear
    }

    @objc private func settings() {
        guard session.editing == nil else { return }
        if !window.isVisible || window.isMiniaturized { show() }
        window.pointer.cancel(session)
        window.makeFirstResponder(nil)
        session.toggleSettings()
    }

    @objc private func statusSettings() {
        guard session.editing == nil else { return }
        if !window.isKeyWindow { show() }
        if !session.showingSettings { settings() }
    }

    @objc private func add() {
        if session.inBoards { session.startWebsite() }
        else { session.createFolder() }
    }
    @objc private func boards() { session.go(Session.boards) }
    @objc private func focusSearch() {
        if session.folderPanel { session.expandedFolder = session.group }
        session.focusRequest += 1
    }
    @objc private func rescan() { Icons.clear(); session.refresh() }
    @objc private func home() { session.go(Layout.home) }
    @objc private func allApps() { session.go(Session.all) }
    @objc private func rare() { session.openSection(Layout.rare) }
    @objc private func recent() { session.openSection(Session.recent) }
    @objc private func undoGrid() { session.history(redo: false) }
    @objc private func redoGrid() { session.history(redo: true) }

    @objc private func toggleShortcut() { setShortcut(!session.shortcutEnabled) }

    private func setShortcut(_ enabled: Bool) {
        session.recording = false
        if enabled {
            let key = session.preferences.desktop.hotkey
            session.shortcutEnabled = session.checkShortcut(key, activate: true)
            if let error = session.keyIssue, !session.showingSettings {
                show()
                session.notice = Session.Notice(key: error.phrase, context: key.display(session.strings))
            }
        } else {
            shortcut.disable()
            session.shortcutEnabled = false
            session.keyIssue = nil
            if session.notice?.key.isShortcutIssue == true { session.notice = nil }
        }
        defaults.set(session.shortcutEnabled, forKey: enabledKey)
    }

    private func applyIconMode(_ mode: IconMode) {
        let policy: NSApplication.ActivationPolicy = mode == .dockAndMenu ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        if mode == .invisible {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
        } else if statusItem == nil {
            setupStatusItem()
        }
        statusMenu.connect(to: statusItem)
        if let window, window.isVisible {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window.isVisible else { return }
                self.bringWindowForward()
            }
        }
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "Apsio")
        item.button?.toolTip = "Apsio"
        statusItem = item
    }

    private func setupMenus() {
        statusMenu.localize(session.strings)
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let dropdown = NSMenu(title: title)
            item.submenu = dropdown
            bar.addItem(item)
            return dropdown
        }
        func command(_ menu: NSMenu, _ title: String, _ key: String, _ action: Selector) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        let app = menu("Apsio")
        command(app, session.t(.settingsMenu), ",", #selector(settings))
        command(app, session.t(.openShortcut, session.shortcutName), "", #selector(toggleShortcut))
        app.addItem(.separator())
        app.addItem(withTitle: session.t(.hide), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: session.t(.quit), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let apps = menu(session.t(.apps))
        command(apps, session.t(.newFolder), "n", #selector(add))
        command(apps, session.t(.find), "f", #selector(focusSearch))
        command(apps, session.t(.rescan), "r", #selector(rescan))
        apps.addItem(.separator())
        command(apps, session.t(.home), "1", #selector(home))
        command(apps, session.t(.all), "2", #selector(allApps))
        command(apps, session.t(.rare), "3", #selector(rare))
        command(apps, session.t(.recent), "4", #selector(recent))
        if session.preferences.showBoards { command(apps, session.t(.boards), "5", #selector(boards)) }

        let edit = menu(session.t(.edit))
        command(edit, session.t(.undoLayout), "z", #selector(undoGrid))
        command(edit, session.t(.redoLayout), "Z", #selector(redoGrid))
        edit.addItem(.separator())
        edit.addItem(withTitle: session.t(.undo), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: session.t(.redo), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: session.t(.cut), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: session.t(.copy), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: session.t(.paste), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: session.t(.selectAll), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windows = menu(session.t(.window))
        command(windows, session.t(.showWindow), "0", #selector(show))
        windows.addItem(withTitle: session.t(.minimize), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: session.t(.close), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(show) { return NSApp.modalWindow == nil }
        if item.action == #selector(settings) || item.action == #selector(statusSettings) {
            return session.editing == nil && session.boardDraft == nil && NSApp.modalWindow == nil
        }
        if item.action == #selector(toggleShortcut) { item.state = session.shortcutEnabled ? .on : .off }
        if item.action == #selector(add) {
            item.title = session.t(session.inBoards ? .boardAddSite : .newFolder)
            if session.readOnly || (session.inBoards && !session.canEditBoards) { return false }
        }
        if item.action == #selector(undoGrid) { return !session.modal && session.canUndo && !(window.firstResponder is NSTextView) }
        if item.action == #selector(redoGrid) { return !session.modal && session.canRedo && !(window.firstResponder is NSTextView) }
        return !session.modal && NSApp.modalWindow == nil
    }
}
