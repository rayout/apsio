import SwiftUI

struct TrackpadSettings: View {
    @ObservedObject var session: Session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var problem: Bool {
        session.trackpadStatus == .noTrackpad || session.trackpadStatus == .unavailable
    }

    private var status: Phrase {
        switch session.trackpadStatus {
        case .off: return .trackpadHow
        case .starting: return .trackpadStarting
        case .ready: return session.trackpadFeedback ?? .trackpadReady
        case .noTrackpad: return .trackpadMissing
        case .unavailable: return .trackpadFailure
        }
    }

    private var systemMessage: Phrase {
        switch session.appsGestureStatus {
        case .automatic: return .appsPinchAutomatic
        case .reserved: return .appsPinchReserved
        case .alreadyOff: return .appsPinchOff
        case .override: return session.preferences.trackpadEnabled ? .appsPinchManual : .appsPinchAutomatic
        case .manual: return .trackpadSystem
        case .restoreFailed: return .appsPinchRestoreFailed
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 14) {
                pad.accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.t(.pinchToOpen)).font(.system(size: 15, weight: .semibold))
                    Text(session.t(status))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(problem ? Theme.color(dark: 0xFFBB94, light: 0x9E390F) :
                                            session.trackpadFeedback == nil ? Theme.muted : session.tint)
                        .fixedSize(horizontal: false, vertical: true)
                    if problem {
                        Button(session.t(.trackpadRetry), action: session.retryTrackpad)
                            .buttonStyle(.plain).foregroundStyle(session.tint).fontWeight(.medium)
                    }
                }
                Spacer(minLength: 0)
                Toggle(session.t(.pinchToOpen), isOn: $session.preferences.trackpadEnabled)
                    .toggleStyle(.switch).labelsHidden()
                    .accessibilityLabel(session.t(.pinchToOpen))
                    .accessibilityHint(session.t(.trackpadHow))
                    #if WINDOW_TESTS
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.padSwitch = $0 }
                    #endif
            }
            .padding(14).background(session.tint.opacity(0.065), in: RoundedRectangle(cornerRadius: 14))
            .task(id: session.trackpadFeedback) {
                guard session.trackpadFeedback != nil else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                session.trackpadFeedback = nil
            }

            HStack(spacing: 12) {
                Text(session.t(.trackpadClose)).fontWeight(.medium)
                Spacer(minLength: 0)
                Picker(session.t(.trackpadClose), selection: $session.preferences.spreadToHide) {
                    Text(session.t(.pinchAgain)).tag(false)
                    Text(session.t(.spreadFingers)).tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 304)
                .accessibilityLabel(session.t(.trackpadClose))
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.padMode = $0 }
                #endif
            }
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(session.t(systemMessage)).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: session.appsGestureStatus == .reserved ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(session.tint)
                }
                if session.preferences.spreadToHide {
                    Text(session.t(.spreadConflict)).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Theme.color(dark: 0xFFBB94, light: 0x9E390F))
                }
                Button {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension?MoreGestures") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label(session.t(.trackpadLink), systemImage: "arrow.up.forward.square")
                        .fontWeight(.semibold).foregroundStyle(session.tint)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 13))
            Rectangle().fill(Theme.line).frame(height: 1)
            Label {
                Text(session.t(.trackpadPrivacy)).fixedSize(horizontal: false, vertical: true)
            } icon: { Image(systemName: "lock.shield") }
            .font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        .onAppear(perform: session.checkAppsGesture)
    }

    private var pad: some View {
        let factor: CGFloat = session.trackpadFeedback == .pinchDetected ? 0.48 :
            session.trackpadFeedback == .spreadDetected ? 1.24 : 1
        let offsets: [CGPoint] = [.init(x: -17, y: 11), .init(x: -5, y: -7),
                                  .init(x: 6, y: -11), .init(x: 17, y: -6)]
        return ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Theme.surface.opacity(0.04))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(session.tint.opacity(0.39)))
            ForEach(offsets.indices, id: \.self) { i in
                Circle().fill(session.tint).frame(width: i == 0 ? 9 : 7, height: i == 0 ? 9 : 7)
                    .offset(x: offsets[i].x * factor, y: offsets[i].y * factor)
            }
        }
        .frame(width: 70, height: 48)
        .animation(session.preferences.motion.animation(.panels, reduceMotion: reduceMotion), value: factor)
    }
}
