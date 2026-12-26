import AppKit
import Carbon.HIToolbox
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
enum SystemActions {
    static func open(_ item: Installed, completion: @escaping @MainActor (Bool) -> Void) {
        launch([], using: item, completion: completion)
    }

    static func launch(_ files: [URL], using item: Installed, completion: @escaping @MainActor (Bool) -> Void) {
        let url = item.url
        guard url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url), bundle.bundleIdentifier == item.bundle,
              let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path)
        else { completion(false); return }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        let finish: @Sendable (NSRunningApplication?, Error?) -> Void = { running, error in
            let success = running != nil && error == nil
            Task { @MainActor in completion(success) }
        }
        if files.isEmpty {
            NSWorkspace.shared.openApplication(at: url, configuration: options, completionHandler: finish)
        } else {
            guard files.allSatisfy({ file in
                guard file.isFileURL, let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isExecutableKey])
                else { return false }
                return values.isRegularFile == true && values.isExecutable != true
            }) else { completion(false); return }
            NSWorkspace.shared.open(files, withApplicationAt: url, configuration: options, completionHandler: finish)
        }
    }
}

// Only Carbon registrations are used. No event tap or global keyboard monitor.
@MainActor
final class Shortcut {
    private var current: (key: KeyBinding, reference: EventHotKeyRef, id: UInt32)?
    private var handler: EventHandlerRef?
    private var nextID: UInt32 = 0
    var activeKey: KeyBinding? { current?.key }
    var onPress: () -> Void = {}

    static func systemUses(_ key: KeyBinding, entries: [[String: Any]]) -> Bool {
        entries.contains { entry in
            guard (entry[kHISymbolicHotKeyEnabled as String] as? NSNumber)?.boolValue == true,
                  (entry[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value == key.code,
                  let modifiers = entry[kHISymbolicHotKeyModifiers as String] as? NSNumber else { return false }
            return modifiers.uint32Value == key.carbonFlags
        }
    }

    /// Probe with an exclusive registration. A normal registration can silently share another app's key.
    func apply(_ key: KeyBinding, activate: Bool) -> Phrase? {
        if let restriction = key.restriction { return restriction }
        if current?.key.matches(key) == true { return nil }

        var symbolic: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&symbolic) == noErr,
              let entries = symbolic?.takeRetainedValue() as? [[String: Any]] else { return .shortcutUnavailable }
        if Self.systemUses(key, entries: entries) { return .shortcutSystem }

        nextID &+= 1
        let identifier = EventHotKeyID(signature: 0x5052534D, id: nextID)
        var candidate: EventHotKeyRef?
        let status = RegisterEventHotKey(key.code, key.carbonFlags, identifier, GetApplicationEventTarget(),
                                         UInt32(kEventHotKeyExclusive), &candidate)
        guard status == noErr, let candidate else {
            return status == OSStatus(eventHotKeyExistsErr) ? .shortcutBusy : .shortcutUnavailable
        }
        guard activate else {
            UnregisterEventHotKey(candidate)
            return nil
        }
        // Keep the previous binding until the replacement and its handler are both ready.
        guard installHandler() else {
            UnregisterEventHotKey(candidate)
            return .shortcutUnavailable
        }
        if let current { UnregisterEventHotKey(current.reference) }
        current = (key, candidate, identifier.id)
        return nil
    }

    private func installHandler() -> Bool {
        if handler != nil { return true }
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                  eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr, key.signature == 0x5052534D else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<Shortcut>.fromOpaque(userData).takeUnretainedValue()
            let id = key.id
            Task { @MainActor in
                if shortcut.current?.id == id { shortcut.onPress() }
            }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        return status == noErr && handler != nil
    }

    func disable() {
        if let current { UnregisterEventHotKey(current.reference) }
        current = nil
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

extension SystemActions {
    static func login(_ desired: Bool?, session: Session) {
        #if WINDOW_TESTS
        if let desired { session.loginEnabled = desired }
        #else
        let service = SMAppService.mainApp
        var message: Phrase?
        if let desired {
            do {
                if desired { try service.register() } else { try service.unregister() }
            } catch { message = .loginFailed }
        }
        let status = service.status
        let enabled = status == .enabled || status == .requiresApproval
        if status == .requiresApproval { message = .loginPending }
        if session.loginEnabled != enabled { session.loginEnabled = enabled }
        if session.loginMessage != message { session.loginMessage = message }
        #endif
    }

    static func backup(importing: Bool, session: Session, window: NSWindow) {
        guard window.attachedSheet == nil, !session.modal else { return }
        if importing {
            guard !session.readOnly else { return }
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.beginSheetModal(for: window) { answer in
                guard answer == .OK, let url = panel.url else { return }
                do {
                    let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard attrs.isRegularFile == true, let size = attrs.fileSize, size <= Layout.backupByteLimit else {
                        throw Issue(.badBackup)
                    }
                    let data = try Data(contentsOf: url)
                    _ = try Layout.restoring(data, apps: session.sorted)
                    let confirmation = NSAlert()
                    confirmation.messageText = session.t(.confirmImport)
                    confirmation.informativeText = session.t(.importDetails)
                    confirmation.addButton(withTitle: session.t(.restore))
                    confirmation.addButton(withTitle: session.t(.cancel))
                    confirmation.beginSheetModal(for: window) { result in
                        if result == .alertFirstButtonReturn { session.restore(data) }
                    }
                } catch { session.notice = Session.Notice(key: .badBackup) }
            }
        } else {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "Apsio-layout.json"
            panel.beginSheetModal(for: window) { answer in
                guard answer == .OK, let url = panel.url else { return }
                do {
                    guard url.standardizedFileURL.resolvingSymlinksInPath() != session.store.file.standardizedFileURL.resolvingSymlinksInPath()
                    else { throw Issue(.saveFailed) }
                    try session.layout.backup().write(to: url, options: .atomic)
                } catch { session.notice = Session.Notice(key: (error as? Issue)?.key ?? .saveFailed) }
            }
        }
    }
}

extension KeyBinding {
    var carbonFlags: UInt32 {
        var modifiers: UInt32 = 0
        if flags & 1 != 0 { modifiers |= UInt32(cmdKey) }
        if flags & 2 != 0 { modifiers |= UInt32(controlKey) }
        if flags & 4 != 0 { modifiers |= UInt32(optionKey) }
        if flags & 8 != 0 { modifiers |= UInt32(shiftKey) }
        return modifiers
    }

    init(event: NSEvent) {
        self.init()
        code = UInt32(event.keyCode)
        flags = 0
        let mods = event.modifierFlags
        if mods.contains(.command) { flags |= 1 }
        if mods.contains(.control) { flags |= 2 }
        if mods.contains(.option) { flags |= 4 }
        if mods.contains(.shift) { flags |= 8 }
        switch Int(code) {
        case kVK_Space: name = ""
        case kVK_LeftArrow: name = "←"
        case kVK_RightArrow: name = "→"
        case kVK_DownArrow: name = "↓"
        case kVK_UpArrow: name = "↑"
        default:
            if let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first,
               (0xF704...0xF726).contains(scalar.value) {
                name = "F\(scalar.value - 0xF704 + 1)"
            } else { name = event.charactersIgnoringModifiers?.uppercased() ?? "" }
        }
    }
}
