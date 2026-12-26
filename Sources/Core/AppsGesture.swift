import Foundation

/// Temporarily reserve the inward Apps gesture. Never change the multi-finger
/// driver preference shared with Show Desktop, the Dock, or a symbolic hotkey.
final class AppsGesture {
    enum Status: Equatable {
        case automatic, reserved, alreadyOff, manual, override, restoreFailed
    }

    private enum Value: String {
        case systemDefault, on, off
    }

    static let key = "trackpadAppBrowseEnabled"
    static let change = Notification.Name("com.apple.IOTrackpadPropertyDidChangeNotification")
    private static let originalKey = "appsPinchBeforeApsio"
    private static let manualKey = "appsPinchManualOverride"

    private let defaults: UserDefaults
    private let domain: String?
    private let notify: () -> Void

    init(defaults: UserDefaults, domain: String?, notify: @escaping () -> Void) {
        self.defaults = defaults
        self.domain = domain
        self.notify = notify
    }

    #if !WINDOW_TESTS
    static func system(defaults: UserDefaults) -> AppsGesture {
        // Only use the separate Apps preference on versions with independent toggles.
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let separate = os.majorVersion == 27 && os.minorVersion >= 2
        return AppsGesture(defaults: defaults, domain: separate ? "com.apple.spotlight" : nil) {
            DistributedNotificationCenter.default().postNotificationName(
                change, object: nil, userInfo: nil, deliverImmediately: true
            )
        }
    }
    #endif

    private var original: Value? {
        guard let raw = defaults.string(forKey: Self.originalKey),
              let value = Value(rawValue: raw), value != .off else { return nil }
        return value
    }

    private var overridden: Bool { defaults.bool(forKey: Self.manualKey) }
    var pendingRestore: Bool { original != nil }

    private func read() -> Value? {
        guard let domain else { return nil }
        let app = domain as CFString, key = Self.key as CFString
        guard CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              !CFPreferencesAppValueIsForced(key, app),
              CFPreferencesCopyValue(key, app, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) == nil
        else { return nil }
        let raw = CFPreferencesCopyValue(key, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let raw else {
            // The system pane treats an absent value as enabled. Do not mask an
            // inherited value from another domain or configuration profile.
            return CFPreferencesCopyAppValue(key, app) == nil ? .systemDefault : nil
        }
        guard CFGetTypeID(raw) == CFBooleanGetTypeID(), let flag = raw as? Bool else { return nil }
        return flag ? .on : .off
    }

    private func write(_ value: Value) -> Bool {
        guard let domain else { return false }
        let app = domain as CFString
        let raw: CFBoolean? = value == .systemDefault ? nil : (value == .on ? kCFBooleanTrue : kCFBooleanFalse)
        CFPreferencesSetValue(Self.key as CFString, raw, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              read() == value else { return false }
        notify()
        return true
    }

    private func relinquish(manual: Bool) {
        if manual { defaults.set(true, forKey: Self.manualKey) }
        defaults.removeObject(forKey: Self.originalKey)
        defaults.synchronize()
    }

    // Only an explicit new off/on cycle may supersede a manual change.
    func userEnabled() { defaults.removeObject(forKey: Self.manualKey) }

    func inspect(whileActive: Bool = false) -> Status {
        guard let current = read() else { return original == nil ? .manual : .restoreFailed }
        if original != nil {
            if current == .off { return .reserved }
            relinquish(manual: true)
        }
        if current == .off { return .alreadyOff }
        if whileActive && !overridden { defaults.set(true, forKey: Self.manualKey) }
        return overridden ? .override : .automatic
    }

    /// Called only after the trackpad reader reports a working device.
    func acquire() -> Status {
        let status = inspect()
        guard status == .automatic, let current = read(), current != .off else { return status }
        defaults.set(current.rawValue, forKey: Self.originalKey)
        guard defaults.synchronize(), original == current else {
            relinquish(manual: false)
            return .manual
        }
        // Never act on a stale snapshot after a concurrent change in System Settings.
        guard read() == current else { relinquish(manual: true); return .override }
        if write(.off) { return .reserved }
        return release() == .restoreFailed ? .restoreFailed : .manual
    }

    /// A stored record also covers a previous process exiting without its quit callback.
    @discardableResult
    func release() -> Status {
        guard let saved = original else { return inspect() }
        guard let current = read() else { return .restoreFailed }
        guard current == .off else {
            relinquish(manual: true)
            return .override
        }
        guard write(saved) else { return .restoreFailed }
        relinquish(manual: false)
        return .automatic
    }
}
