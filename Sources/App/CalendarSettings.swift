import AppKit
import SwiftUI
import EventKit

struct CalendarSettings: View {
    @ObservedObject var session: Session
    @ViewState private var access: CalendarAccess = .notDetermined
    @ViewState private var requesting = false
    @ViewState private var failed = false

    private var blocked: Bool { access == .denied || access == .restricted }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 11) {
                Image(systemName: "calendar").font(.system(size: 19, weight: .medium))
                    .foregroundStyle(session.tint).frame(width: 38, height: 38)
                    .background(session.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                Text(session.t(.calendarShowEvents)).font(.system(size: 16, weight: .semibold))
                Spacer()
                if requesting { ProgressView().controlSize(.small) }
                Toggle(session.t(.calendarShowEvents), isOn: Binding(
                    get: { session.preferences.showCalendarEvents }, set: change
                ))
                .toggleStyle(.switch).labelsHidden()
                .disabled(requesting || (blocked && !session.preferences.showCalendarEvents))
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.eventSwitch = $0 }
                #endif
            }
            Text(session.t(.calendarDescription)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.raised.fill").foregroundStyle(session.tint)
                Text(session.t(.calendarPermission))
                    .font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))

            if access != .notDetermined || failed {
                HStack(spacing: 10) {
                    if access == .full {
                        Label(session.t(.calendarAllowed), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(session.tint)
                    } else {
                        Text(session.t(access == .restricted ? .calendarRestricted :
                                      (access == .notDetermined ? .calendarAccessFailed : .calendarDenied)))
                            .foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if access != .restricted {
                        Button(action: privacySettings) {
                            HStack(spacing: 4) {
                                Text(session.t(.calendarOpenSettings))
                                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                            }
                            .padding(.horizontal, 9).frame(height: 28).fixedSize()
                        }
                        .buttonStyle(Press(fill: Theme.surface.opacity(0.07), radius: 8))
                    }
                }
                .font(.system(size: 12, weight: .medium))
            }
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in refresh() }
    }

    private func refresh() { access = CalendarService.provider.access() }

    private func change(_ enabled: Bool) {
        guard !requesting else { return }
        guard enabled else { session.preferences.showCalendarEvents = false; return }
        refresh()
        guard !blocked else { return }
        if access == .full {
            session.preferences.showCalendarEvents = true
            return
        }
        requesting = true
        failed = false
        Task { @MainActor in
            do { try await CalendarService.provider.requestAccess() }
            catch { failed = true }
            refresh()
            requesting = false
            if access == .notDetermined { failed = true }
            if access == .full && session.showingSettings && session.pane == .calendarEvents {
                session.preferences.showCalendarEvents = true
            }
        }
    }

    private func privacySettings() {
        #if !WINDOW_TESTS
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}
