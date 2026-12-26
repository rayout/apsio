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
        VStack(alignment: .leading, spacing: updates.available == nil ? 18 : 13) {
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
                    HStack(spacing: 6) {
                        if updates.status == .checking {
                            ProgressView().controlSize(.small).accessibilityHidden(true)
                            Text(session.t(.checking))
                        } else {
                            Label(session.t(.checkNow), systemImage: "arrow.clockwise")
                        }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12).frame(height: 32)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.07), radius: 9))
                .fixedSize()
                .disabled(updates.status == .checking)
            }

            VStack(alignment: .leading, spacing: 8) {
                if let release = updates.available { releaseCard(release) }
                switch updates.status {
                case .failed:
                    Label(session.t(.checkFailed), systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                case .rateLimited(let reset):
                    let minute = Date(timeIntervalSince1970: ceil(reset.timeIntervalSince1970 / 60) * 60)
                    let when = minute.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(locale))
                    Label(session.t(.checkLimited, when), systemImage: "clock")
                        .fixedSize(horizontal: false, vertical: true)
                case .current:
                    Label(session.t(.upToDate), systemImage: "checkmark.circle").foregroundStyle(session.tint)
                case .checking, .idle, .available: EmptyView()
                }
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, alignment: .leading)

            if updates.available == nil { Rectangle().fill(Theme.line).frame(height: 1) }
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

    private func releaseCard(_ release: Release) -> some View {
        let items = updates.highlights(in: session.strings.language.rawValue)
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(session.tint).accessibilityHidden(true)
                Text(session.t(items.isEmpty ? .updateAvailable : .whatsNew, release.version))
                    .font(.system(size: 15, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 2)
                Link(destination: release.page) {
                    HStack(spacing: 5) {
                        Text(session.t(.openRelease))
                        Image(systemName: "arrow.up.right").accessibilityHidden(true)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(session.tint).padding(.horizontal, 10).frame(height: 28)
                }
                .buttonStyle(Press(fill: session.tint.opacity(0.12), radius: 8))
                .fixedSize()
            }
            if items.isEmpty {
                if updates.status != .checking {
                    Text(session.t(.noReleaseNotes)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(items, id: \.self) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(session.tint).frame(width: 5, height: 5)
                                .alignmentGuide(.firstTextBaseline) { $0.height + 2 }
                                .accessibilityHidden(true)
                            Text(verbatim: item).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                .help(item)
                        }
                    }
                }
                .padding(.leading, 5)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .background(LinearGradient(colors: [session.tint.opacity(0.09), session.tint.opacity(0.025)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
        .overlay(shape.strokeBorder(session.tint.opacity(0.21)).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
    }

    private var checkDate: String {
        guard let date = updates.lastChecked else { return session.t(.checkPrompt) }
        let formatted = date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
        return session.t(.lastChecked, formatted)
    }
}
