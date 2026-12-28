import SwiftUI

/// The compact row keeps frequent actions visible. The month is a transient
/// popover so opening or paging through it never reflows the application grid.
struct CompactWidget: View {
    @ObservedObject var session: Session
    let page: BoardPage
    let widget: BoardWidget
    let launch: (BoardWidget) -> Void
    @ViewState private var showMonth = false
    private var locale: Locale { Locale(identifier: session.strings.language.rawValue) }

    var body: some View {
        Group {
            switch widget {
            case .week:
                TimelineView(.everyMinute) { tick in
                    calendar(tick.date)
                }
            case .clock:
                TimelineView(.everyMinute) { tick in
                    clock(tick.date)
                }
            case .note:
                note
            case .folders, .disks:
                EmptyView() // The two filesystem widgets own their own state.
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
            shape.fill(Theme.surface.opacity(0.048))
                .overlay(shape.strokeBorder(Theme.line))
        }
    }

    private func dateLabel(_ date: Date, short: Bool) -> some View {
        HStack(spacing: short ? 6 : 9) {
            Text(date.formatted(.dateTime.day().locale(locale)))
                .font(.system(size: short ? 24 : 28, weight: .semibold, design: .rounded))
                .foregroundStyle(session.tint)
            VStack(alignment: .leading, spacing: 2) {
                let day = date.formatted(.dateTime.weekday(short ? .abbreviated : .wide).locale(locale))
                Text(day.capitalized(with: locale)).font(.system(size: 13, weight: .semibold))
                let month = short ? date.formatted(.dateTime.month(.abbreviated).locale(locale))
                                  : date.formatted(.dateTime.month(.wide).year().locale(locale))
                Text(month.capitalized(with: locale))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
            }
        }
        .lineLimit(1).fixedSize()
    }

    private func calendar(_ date: Date) -> some View {
        HStack(spacing: 4) {
            Button { showMonth.toggle() } label: {
                HStack(spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        dateLabel(date, short: false)
                        dateLabel(date, short: true)
                        Text(date.formatted(.dateTime.day().month(.twoDigits).locale(locale)))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(session.tint)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: showMonth ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                }
                .padding(.leading, 9).padding(.trailing, 6)
                .frame(maxWidth: .infinity, minHeight: 47)
            }
            .buttonStyle(Press(radius: 11))
            .help(session.t(.showMonth)).accessibilityLabel(session.t(.showMonth))
            .accessibilityValue(date.formatted(.dateTime.weekday().day().month().year().locale(locale)))
            #if WINDOW_TESTS
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.compactDate = $0 }
            #endif
            .calendarPopover(session: session, presented: $showMonth) { launch(.week) }
            Rectangle().fill(Theme.line).frame(width: 1, height: 24)
            Button { launch(.week) } label: {
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(session.tint).frame(width: 28, height: 36)
            }
            .buttonStyle(Press(radius: 8))
            .accessibilityLabel(session.t(.openCalendar)).help(session.t(.openCalendar))
            #if WINDOW_TESTS
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.compactCalendarLink = $0 }
            #endif
        }
        .padding(.horizontal, 6)
    }

    private func clock(_ date: Date) -> some View {
        VStack(spacing: 0) {
            Button { launch(.clock) } label: {
                Text(date, format: .dateTime.hour().minute().locale(locale))
                    .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 27)
            }
            .buttonStyle(Press(radius: 8)).help(session.t(.boardClock))
            Button { launch(.week) } label: {
                Text(date, format: .dateTime.day().month(.abbreviated).locale(locale))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(session.tint)
                    .frame(maxWidth: .infinity, minHeight: 21)
            }
            .buttonStyle(Press(radius: 8)).help(session.t(.openCalendar))
        }.padding(.horizontal, 7)
    }

    private var note: some View {
        Button { session.editBoard(.note) } label: {
            HStack(spacing: 8) {
                Image(systemName: "note.text").foregroundStyle(session.tint)
                Text(page.note.isEmpty ? session.t(.boardEmptyNote) : page.note)
                    .multilineTextAlignment(.leading).font(.system(size: 12, weight: .medium))
                    .lineLimit(2).truncationMode(.tail)
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .buttonStyle(Press(radius: 15)).disabled(!session.canEditSurface)
        .accessibilityLabel(session.t(.boardNote)).accessibilityValue(page.note)
        .help(page.note.isEmpty ? session.t(.boardEmptyNote) : page.note)
    }
}
