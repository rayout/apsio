import SwiftUI

struct AgendaList: View {
    let session: Session
    let month: CalendarMonth
    let selected: Date
    let now: Date
    let phase: AgendaModel.Phase
    let settings: () -> Void
    let retry: () -> Void

    private var locale: Locale { Locale(identifier: session.strings.language.rawValue) }
    private var today: Bool { month.calendar.isDate(selected, inSameDayAs: now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    let weekday = selected.formatted(.dateTime.weekday(.wide).locale(locale)).capitalized(with: locale)
                    HStack(spacing: 7) {
                        Text(today ? session.t(.boardToday) : weekday)
                            .font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.82)
                        if case .ready(let agenda) = phase, let count = agenda.days[selected]?.events.count, count > 4 {
                            Text(String(count))
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Theme.surface.opacity(0.09), in: Capsule())
                                .accessibilityLabel(session.t(.agendaCount, String(count)))
                        }
                    }
                    let date = selected.formatted(.dateTime.day().month(.wide).locale(locale))
                    Text(today ? weekday + ", " + date : date)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.86)
                }
                Spacer(minLength: 0)
                Button(action: settings) {
                    Image(systemName: "gearshape").font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.muted).frame(width: 26, height: 26)
                }
                .buttonStyle(Press(radius: 8))
                .accessibilityLabel(session.t(.calendarEvents)).help(session.t(.calendarEvents))
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("AgendaPopup")) } action: { WindowTests.agendaGear = $0 }
                #endif
            }
            .padding(.leading, 16).padding(.trailing, 10).frame(height: 64)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 15)
            Group {
                switch phase {
                case .inactive, .loading:
                    ProgressView().controlSize(.small).accessibilityLabel(session.t(.agendaLoading))
                case .failed:
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle").font(.title2)
                        Text(session.t(.agendaFailed)).multilineTextAlignment(.center)
                        Button(action: retry) {
                            Text(session.t(.agendaRetry)).foregroundStyle(session.tint)
                                .padding(.horizontal, 12).frame(height: 28)
                        }
                        .buttonStyle(Press(fill: session.tint.opacity(0.1)))
                        #if WINDOW_TESTS
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("AgendaPopup")) } action: { WindowTests.agendaRetry = $0 }
                        #endif
                    }
                    .font(.system(size: 13)).foregroundStyle(Theme.muted).padding(.horizontal, 16)
                case .ready(let agenda):
                    appointments(agenda.days[selected]?.events ?? [])
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func appointments(_ events: [AgendaEvent]) -> some View {
        Group {
            if events.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 26, weight: .light)).foregroundStyle(session.tint)
                    Text(session.t(.agendaEmpty)).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 14)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(events.indices, id: \.self) { i in
                            row(events[i])
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 7)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(selected)
                .privacySensitive()
            }
        }
        #if WINDOW_TESTS
        .onChange(of: events, initial: true) { _, value in WindowTests.visibleEvents = value }
        .onDisappear { WindowTests.visibleEvents = [] }
        #endif
    }

    private func row(_ event: AgendaEvent) -> some View {
        let current = event.isCurrent(at: now)
        let title = event.title.isEmpty ? session.t(.agendaUntitled) : event.title
        let hours = event.timeLabel(day: selected, calendar: month.calendar, strings: session.strings)
        let color = agendaColor(event.rgb, fallback: session.tint)
        return HStack(alignment: .top, spacing: 9) {
            Capsule().fill(color).frame(width: 3, height: 32).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(hours).font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.82)
                    if current {
                        Text(session.t(.agendaCurrent)).font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(session.tint)
                    }
                }
                Text(title).font(.system(size: 13, weight: .medium))
                    .multilineTextAlignment(.leading).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(current ? session.tint.opacity(0.085) : .clear, in: RoundedRectangle(cornerRadius: 9))
        .help(hours + "\n" + title)
        .accessibilityElement(children: .combine)
    }
}
