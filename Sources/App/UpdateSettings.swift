import SwiftUI

struct UpdateDot: View {
    let tint: Color

    var body: some View {
        Circle().fill(tint).frame(width: 8, height: 8)
            .overlay(Circle().stroke(Theme.panel, lineWidth: 1.5))
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct UpdateSettings: View {
    @ObservedObject var session: Session
    @ObservedObject var updates: UpdateChecker
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable()
                    .frame(width: 54, height: 54).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Apsio \(updates.installed)").font(.system(size: 17, weight: .semibold))
                    Text(checkDate).font(.callout).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button(action: updates.checkNow) {
                    Label(session.t(.checkNow), systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 12).frame(height: 32)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.07), radius: 9))
                .disabled(updates.status == .checking)
            }

            VStack(alignment: .leading, spacing: 8) {
                if let release = updates.available {
                    HStack {
                        Label(session.t(.updateAvailable, release.version), systemImage: "arrow.up.circle.fill")
                            .fontWeight(.medium).foregroundStyle(session.tint)
                        Spacer(minLength: 4)
                        Link(destination: release.page) {
                            HStack(spacing: 6) {
                                Text(session.t(.openRelease))
                                Image(systemName: "arrow.up.right").accessibilityHidden(true)
                            }
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.base)
                            .padding(.horizontal, 12).frame(height: 32)
                            .background(session.tint, in: RoundedRectangle(cornerRadius: 9))
                        }.buttonStyle(.plain)
                    }
                }
                switch updates.status {
                case .checking:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(session.t(.checking))
                    }
                case .failed:
                    Label(session.t(.checkFailed), systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                case .current:
                    Label(session.t(.upToDate), systemImage: "checkmark.circle").foregroundStyle(session.tint)
                case .idle, .available: EmptyView()
                }
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(session.t(.automaticChecks), systemImage: "clock.arrow.circlepath")
                        .fontWeight(.medium)
                    Spacer()
                    Toggle(session.t(.automaticChecks), isOn: $session.preferences.automaticUpdateChecks)
                        .toggleStyle(.switch).labelsHidden()
                        .accessibilityLabel(session.t(.automaticChecks))
                        .accessibilityHint(session.t(.updateHint))
                }
                Text(session.t(.updateHint)).font(.callout).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 26).padding(.trailing, 24)
            }
        }
        .onChange(of: updates.available, initial: true) { _, _ in updates.markSeen() }
    }

    private var checkDate: String {
        guard let date = updates.lastChecked else { return session.t(.checkPrompt) }
        let formatted = date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
        return session.t(.lastChecked, formatted)
    }
}
