import Foundation

// The two random suites never share a domain with the launcher or Spotlight.
enum AppsGestureTests {
    static func run() {
        let id = "local.projectresume.tests.pinch." + UUID().uuidString
        let domain = id + ".system"
        let owned = UserDefaults(suiteName: id)!
        let system = UserDefaults(suiteName: domain)!
        let key = AppsGesture.key
        defer {
            CFPreferencesSetValue(key as CFString, nil, domain as CFString,
                                  kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            owned.removePersistentDomain(forName: id)
            system.removePersistentDomain(forName: domain)
        }
        var changes = 0
        func newController() -> AppsGesture {
            AppsGesture(defaults: owned, domain: domain) { changes += 1 }
        }
        let controller = newController()
        func set(_ value: Any?) {
            if let value { system.set(value, forKey: key) } else { system.removeObject(forKey: key) }
            system.synchronize()
        }
        func raw() -> Any? { system.synchronize(); return system.object(forKey: key) }
        func check(_ label: String, _ success: Bool) {
            precondition(success, label)
            print("✓", label)
        }
        system.set(true, forKey: "showDesktopGestureEnabled")
        system.set(2, forKey: "TrackpadFourFingerPinchGesture")
        system.set("keep", forKey: "other")
        system.synchronize()
        check("Inspect never changes the default", controller.inspect() == .automatic &&
              raw() == nil && !controller.pendingRestore && changes == 0)
        check("Reserve just Apps after connection", controller.acquire() == .reserved &&
              raw() as? Bool == false && controller.pendingRestore && changes == 1)
        check("Duplicate readiness does not overwrite the original", controller.acquire() == .reserved && changes == 1)
        check("Restore a missing key by removing it", controller.release() == .automatic &&
              raw() == nil && !controller.pendingRestore && changes == 2)
        set(false)
        check("Do not adopt a previously disabled gesture", controller.acquire() == .alreadyOff &&
              controller.release() == .alreadyOff && raw() as? Bool == false && changes == 2)
        set(true)
        check("Restore an explicitly enabled gesture on quit", controller.acquire() == .reserved &&
              controller.release() == .automatic && raw() as? Bool == true && changes == 4)
        check("Crash leaves a persistent restore record", controller.acquire() == .reserved &&
              newController().pendingRestore && raw() as? Bool == false)
        check("Next launch recovers the original setting", newController().release() == .automatic &&
              raw() as? Bool == true && !controller.pendingRestore && changes == 6)
        _ = controller.acquire()
        set(true)
        check("Manual override wins without an extra write", controller.inspect(whileActive: true) == .override &&
              !controller.pendingRestore && controller.release() == .override && raw() as? Bool == true && changes == 7)
        check("A restart respects the user's override", newController().acquire() == .override && changes == 7)
        controller.userEnabled()
        check("A deliberate off/on can reserve again", controller.acquire() == .reserved && changes == 8)
        set(nil)
        check("Manual restoration to defaults wins", controller.release() == .override &&
              raw() == nil && changes == 8)
        controller.userEnabled()
        set("unknown")
        check("Unexpected preferences stay intact", controller.acquire() == .manual &&
              raw() as? String == "unknown" && changes == 8)
        set(true)
        CFPreferencesSetValue(key as CFString, kCFBooleanFalse, domain as CFString,
                              kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        check("A host-specific setting is left alone", controller.acquire() == .manual && changes == 8)
        let unsupported = AppsGesture(defaults: owned, domain: nil) { changes += 1 }
        check("Older macOS uses the manual path", unsupported.acquire() == .manual &&
              unsupported.release() == .manual && changes == 8)
        check("Desktop, pinch driver and unrelated keys are intact", system.bool(forKey: "showDesktopGestureEnabled") &&
              system.integer(forKey: "TrackpadFourFingerPinchGesture") == 2 && system.string(forKey: "other") == "keep")
    }
}
