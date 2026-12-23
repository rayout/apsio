import SwiftUI

struct DockSettings: View {
    @ObservedObject var session: Session
    @ViewState private var choice: DockLauncher.Choice?
    @ViewState private var outcome: Phrase?

    static let available = Bundle(url: DockLauncher.appsURL)?.bundleIdentifier == DockLauncher.appsID

    #if WINDOW_TESTS
    private let launcher = WindowTests.dock
    #else
    private let launcher = DockLauncher(appURL: Bundle.main.bundleURL, defaults: .standard, domain: "com.apple.dock") {
        // Request a normal restart only of this user's system Dock, never other sessions.
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
        guard running.count == 1, let dock = running.first,
              dock.bundleURL?.path == "/System/Library/CoreServices/Dock.app" else { return false }
        return dock.terminate()
    }
    #endif

    var body: some View {
        VStack(spacing: 13) {
            if let outcome {
                message(outcome, success: outcome == .dockReplaced || outcome == .dockRestored)
            } else if let choice {
                switch choice {
                case .unavailable(let reason): message(reason, success: false)
                case .replace, .restore:
                    HStack(spacing: 16) {
                        preview(apsio: choice == .restore)
                        Image(systemName: "arrow.right").font(.title2).foregroundStyle(session.tint)
                        preview(apsio: choice == .replace)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 8)
                    .background(Theme.surface.opacity(0.055), in: RoundedRectangle(cornerRadius: 19))
                    Text(session.t(choice == .replace ? .dockReplaceHint : .dockRestoreHint))
                        .font(.system(size: 14, weight: .medium))
                    Text(session.t(.dockKeepSpotlight)).foregroundStyle(Theme.muted)
                    Label(session.t(.dockRestart), systemImage: "arrow.clockwise")
                        .foregroundStyle(Theme.muted)
                    Button {
                        guard outcome == nil else { return }
                        outcome = launcher.confirm(choice)
                    } label: {
                        Text(session.t(choice == .replace ? .dockReplace : .dockRestore))
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.base)
                            .padding(.horizontal, 18).frame(height: 34)
                    }
                    .buttonStyle(Press(fill: session.tint))
                }
            }
        }
        .multilineTextAlignment(.center)
        .font(.system(size: 13))
        .frame(maxWidth: .infinity, minHeight: 287)
        .onAppear { choice = launcher.inspect() }
    }

    private func preview(apsio: Bool) -> some View {
        let icon = NSWorkspace.shared.icon(forFile: apsio ? Bundle.main.bundlePath : DockLauncher.appsURL.path)
        return VStack(spacing: 2) {
            Image(nsImage: icon).resizable().frame(width: 50, height: 50).accessibilityHidden(true)
            Text(apsio ? "Apsio" : session.t(.apps)).font(.system(size: 12, weight: .medium))
        }
        .frame(minWidth: 90)
    }

    private func message(_ text: Phrase, success: Bool) -> some View {
        VStack(spacing: 14) {
            Image(systemName: success ? "checkmark.circle" : "info.circle")
                .font(.system(size: 34)).foregroundStyle(session.tint)
            Text(session.t(text)).font(.system(size: 15, weight: .medium))
            Text(session.t(.dockKeepSpotlight)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 18)
    }
}
