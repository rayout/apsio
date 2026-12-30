import SwiftUI

struct WindowModePicker: View {
    @ObservedObject var session: Session

    private var tip: Phrase {
        switch session.preferences.windowMode {
        case .standard: return .viewStandardTip
        case .compact: return .viewCompactTip
        case .minimal: return .viewMinimalTip
        case .appsOnly: return .viewAppsTip
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(session.t(.windowView), systemImage: "macwindow").fontWeight(.medium)
                Spacer()
                Button { session.pane = .interactionOptions } label: {
                    HStack(spacing: 5) {
                        Text(session.t(.interactionOptions))
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(session.tint)
                    .padding(.horizontal, 8).frame(height: 26)
                }
                .buttonStyle(Press(fill: session.tint.opacity(0.08), radius: 8))
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.interactionButton = $0 }
                #endif
                Button { session.pane = .viewOptions } label: {
                    HStack(spacing: 5) {
                        Text(session.t(.viewElements))
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(session.tint)
                    .padding(.horizontal, 8).frame(height: 26)
                }
                .buttonStyle(Press(fill: session.tint.opacity(0.08), radius: 8))
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.elementButton = $0 }
                #endif
            }
            HStack(spacing: 8) {
                ForEach(LauncherMode.allCases, id: \.self) { mode in
                    let selected = session.preferences.windowMode == mode
                    Button { session.preferences.windowMode = mode } label: {
                        VStack(spacing: 7) {
                            ModeSample(mode: mode, elements: session.preferences.elements(for: mode), tint: session.tint)
                                .frame(height: 53).padding(.horizontal, 6)
                            Text(session.t(mode.title)).font(.system(size: 12, weight: .medium))
                                .fontWidth(mode == .minimal && session.strings.language == .ru ? .condensed : .standard)
                                .lineLimit(2).minimumScaleFactor(0.92).multilineTextAlignment(.center)
                                .foregroundStyle(selected ? session.tint : Theme.text)
                                .frame(height: 28).padding(.horizontal, 4)
                        }
                        .padding(.top, 7).padding(.bottom, 4)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Press(fill: selected ? session.tint.opacity(0.10) : Theme.surface.opacity(0.035),
                                       radius: 12, border: selected ? session.tint : Theme.line))
                    .accessibilityLabel(session.t(mode.title))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    #if WINDOW_TESTS
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        WindowTests.modeFrames[mode] = $0
                    }
                    #endif
                }
            }
            Text(session.t(tip)).font(.callout).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Draw the four layouts without loading icons or accessing the user's catalog.
private struct ModeSample: View {
    let mode: LauncherMode
    let elements: WindowElements
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let muted = Theme.muted.opacity(0.60)
            func mark(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
                let rect = CGRect(x: x, y: y, width: w, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: min(w, h) * 0.32), with: .color(color))
            }
            for i in 0..<3 { mark(5 + CGFloat(i * 3), 5, 2, 2, muted) }
            let center = width / 2
            let full = mode == .standard
            if mode != .appsOnly {
                mark(center - 12, 4, 24, 4, Theme.surface.opacity(0.2))
                if !mode.simplified {
                    for i in 0..<4 {
                        mark((full ? 6 : 17) + CGFloat(i * (full ? 10 : 4)), full ? 11 : 4.5,
                             full ? 8 : 3, 3, i == 0 ? tint : muted)
                    }
                } else {
                    mark(17, 4.5, 10, 3, tint)
                }
                for i in 0..<(mode.simplified ? 2 : 4) {
                    mark(width - 9 - CGFloat(i * 5), 4.5, 3, 3, i == 1 ? tint : muted)
                }
            }
            var top: CGFloat = full ? 17 : (mode == .appsOnly ? 10 : 12)
            if elements.favorites || elements.recents {
                if !mode.simplified { mark(5, top - 1, width - 10, 6, Theme.surface.opacity(0.1)) }
                for i in 0..<6 { mark(center - 19 + CGFloat(i * 7), top, 4, 4, i == 0 ? tint : muted) }
                top += 7
            }
            let side = min(8, (48 - top) / 3 - 1.8)
            for i in 0..<18 {
                let x = 7 + (width - 14 - side) * CGFloat(i % 6) / 5
                let y = top + CGFloat(i / 6) * (48 - top) / 3
                mark(x, y, side, side, [2, 7, 15].contains(i) ? tint : Theme.muted.opacity(0.77))
            }
            if elements.hints { mark(7, 48, 23, 1.8, muted) }
            let start = elements.hints ? width - 22 : center - 7
            mark(start, 48, 6, 2, tint)
            mark(start + 8, 48, 2, 2, muted)
            mark(start + 12, 48, 2, 2, muted)
        }
        .background(Theme.input, in: RoundedRectangle(cornerRadius: 7))
        .accessibilityHidden(true)
    }
}

struct WindowElementsView: View {
    @ObservedObject var session: Session

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(session.t(.viewOptions)).font(.headline)
                Spacer()
                Picker(session.t(.windowView), selection: $session.preferences.windowMode) {
                    ForEach(LauncherMode.allCases, id: \.self) { mode in
                        Text(session.t(mode.title)).tag(mode)
                    }
                }.labelsHidden().frame(width: 192)
            }
            Divider()
            row(.favorites, "star", \.favorites)
            row(.recents, "clock.arrow.circlepath", \.recents)
            row(.showLabels, "textformat", \.labels)
            row(.viewHints, "lightbulb", \.hints)
            Divider()
            row(.viewGroups, "rectangle.3.group", \.groups)
            row(.viewWidgets, "square.grid.2x2", \.widgets)
            row(.viewCards, "rectangle.stack", \.cards)
                .disabled(!session.preferences.elements.widgets && !session.preferences.showBoards)
        }
    }

    private func row(_ key: Phrase, _ icon: String, _ path: WritableKeyPath<WindowElements, Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.muted).frame(width: 18)
            Text(session.t(key)).fontWeight(.medium)
            Spacer()
            Toggle(session.t(key), isOn: Binding(
                get: { session.preferences.elements[keyPath: path] },
                set: { session.preferences.elements[keyPath: path] = $0 }
            ))
            .toggleStyle(.switch).labelsHidden().accessibilityLabel(session.t(key))
            #if WINDOW_TESTS
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                WindowTests.elementSwitches[key] = $0
            }
            #endif
        }
    }
}
