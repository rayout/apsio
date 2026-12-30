import SwiftUI

/// The material samples the window backdrop. The launcher never captures the
/// desktop. SwiftUI draws interactive surfaces using the system glass style.
private struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct LauncherBackdrop: View {
    @ObservedObject var session: Session
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let glass = session.preferences.liquidGlass && !opaque
        ZStack {
            if glass {
                Backdrop()
                LinearGradient(colors: [session.tint.opacity(0.13), .clear, session.tint.opacity(0.04)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            NightSky().opacity(opaque ? 1 : session.preferences.desktop.opacity * (glass ? 0.59 : 1))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct GlassSurface: View {
    let tint: Color
    let radius: CGFloat
    var depth = 0.46
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            shape.fill(Theme.panel)
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                // Keep foreground controls legible before the backdrop is
                // composited and over bright application icons.
                ZStack {
                    shape.fill(Theme.panel.opacity(depth))
                    Color.clear.glassEffect(.regular.tint(tint.opacity(0.055)), in: shape)
                }
            } else {
                shape.fill(.regularMaterial).overlay(shape.strokeBorder(Theme.line))
            }
            #else
            shape.fill(.regularMaterial).overlay(shape.strokeBorder(Theme.line))
            #endif
        }
    }
}
