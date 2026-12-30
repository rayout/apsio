import SwiftUI
import ApplicationServices

@MainActor
extension SystemActions {
    static func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func run(_ action: AppAction, in app: Installed, completion: @escaping @MainActor (Bool) -> Void) {
        guard AppAction.available(for: app) == action,
              app.url.isFileURL, let bundle = Bundle(url: app.url), bundle.bundleIdentifier == app.bundle,
              let file = bundle.executableURL, FileManager.default.isExecutableFile(atPath: file.path)
        else { completion(false); return }
        let config = NSWorkspace.OpenConfiguration()
        config.addsToRecentItems = false
        if action == .privateWindow {
            guard AXIsProcessTrusted() else { completion(false); return }
            // Ask the browser for its actual menu command. Never send a key
            // to whichever application happens to be in the foreground.
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundle).first(where: {
                !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath() == app.url.resolvingSymlinksInPath()
            }) {
                privateWindow(in: running, app: app, completion: completion)
                return
            }
            config.activates = false
            NSWorkspace.shared.openApplication(at: app.url, configuration: config) { running, error in
                Task { @MainActor in
                    guard let running, error == nil else { completion(false); return }
                    privateWindow(in: running, app: app, completion: completion)
                }
            }
            return
        }
        let url = action == .newMessage ? URL(string: "mailto:")! : FileManager.default.homeDirectoryForCurrentUser
        NSWorkspace.shared.open([url], withApplicationAt: app.url, configuration: config) { process, error in
            let opened = process?.bundleIdentifier == app.bundle && error == nil
            Task { @MainActor in completion(opened) }
        }
    }

    private static func privateWindow(in running: NSRunningApplication, app: Installed,
                                      completion: @escaping @MainActor (Bool) -> Void) {
        guard running.bundleIdentifier == app.bundle,
              running.bundleURL?.resolvingSymlinksInPath() == app.url.resolvingSymlinksInPath() else {
            completion(false)
            return
        }
        let pid = running.processIdentifier
        Task { @MainActor in
            let success = await Task.detached(priority: .userInitiated) {
                PrivateWindowMenu.invoke(pid: pid, bundle: app.bundle)
            }.value
            if success && !running.isTerminated { running.activate(options: []) }
            completion(success)
        }
    }
}

private enum PrivateWindowMenu {
    private static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    static func invoke(pid: pid_t, bundle: String) -> Bool {
        let target = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(target, 0.35)
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        repeat {
            if let item = value(target, kAXMenuBarAttribute), CFGetTypeID(item) == AXUIElementGetTypeID() {
                let menuBar = item as! AXUIElement
                // Browser File menu only. Do not query open tabs, documents or windows.
                let bar = children(menuBar)
                if bar.count >= 3, let file = children(bar[2]).first {
                    for command in children(file) {
                        guard let key = value(command, kAXMenuItemCmdCharAttribute) as? String,
                              let flags = value(command, kAXMenuItemCmdModifiersAttribute) as? Int,
                              let title = value(command, kAXTitleAttribute) as? String,
                              AppAction.isPrivateCommand(title, key: key, modifiers: flags, bundle: bundle),
                              value(command, kAXEnabledAttribute) as? Bool == true else { continue }
                        return AXUIElementPerformAction(command, kAXPressAction as CFString) == .success
                    }
                    if !children(file).isEmpty { return false }
                }
            }
            Thread.sleep(forTimeInterval: 0.1)
        } while ContinuousClock.now < deadline
        return false
    }
}

struct AppCommands: View {
    let session: Session
    let app: Installed

    var body: some View {
        if let action = AppAction.available(for: app) {
            Button { session.perform(action, on: app.id) } label: {
                Label(session.t(action.title), systemImage: action.icon)
            }
        }
        Menu(session.t(.quickActions)) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
                session.hide()
                session.reset()
            } label: { Label(session.t(.revealApp), systemImage: "folder") }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(app.url.path, forType: .string)
            } label: { Label(session.t(.copyAppPath), systemImage: "doc.on.doc") }
            if !session.readOnly {
                Button { session.begin(.aliases(app.id)) } label: {
                    Label(session.t(.aliases), systemImage: "text.magnifyingglass")
                }
            }
        }
    }
}

/// Drops are routed to a single application. An app dropped on an existing
/// favorite is still a request to pin it, never a request to execute it.
struct DocumentTarget: ViewModifier {
    let session: Session
    let id: String
    let acceptsPins: Bool
    @ViewState private var active = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: 9).strokeBorder(session.tint, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                if acceptsPins && !urls.isEmpty && urls.allSatisfy({ $0.isFileURL && $0.pathExtension.lowercased() == "app" }) {
                    return session.addFavoriteApplications(urls)
                }
                return session.documents(urls, to: id)
            } isTargeted: { hit in active = hit && !session.modal }
    }
}
