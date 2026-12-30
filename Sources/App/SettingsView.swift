import SwiftUI

struct SettingsView: View {
    @ObservedObject var session: Session
    @ObservedObject var updates: UpdateChecker
    @ViewState private var choosingKey = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "gearshape").foregroundStyle(session.tint)
                Text(session.t(.settings))
                Spacer()
                Button(action: session.toggleSettings) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26).foregroundStyle(Theme.muted)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.06), radius: 13))
                .accessibilityLabel(session.t(.close))
                .help(session.t(.close) + "  Esc")
            }
            .font(.system(size: 21, weight: .semibold))

            HStack(spacing: 4) {
                ForEach([Phrase.general, .design, .gridOptions, .motion, .updates], id: \.self) { tab in
                    let selected = session.pane == tab || tab == session.settingsParent
                    Button {
                        session.recording = false
                        session.pane = tab
                    } label: {
                        Text(session.t(tab)).font(.system(size: 13, weight: .medium))
                            .lineLimit(1).minimumScaleFactor(0.82)
                            .foregroundStyle(selected ? session.tint : Theme.muted)
                            .frame(maxWidth: .infinity).frame(height: 32)
                    }
                    .buttonStyle(Press(fill: selected ? session.tint.opacity(0.13) : .clear, radius: 8))
                    .overlay(alignment: .topTrailing) {
                        if tab == .updates && session.preferences.automaticUpdateChecks && updates.unread {
                            UpdateDot(tint: session.tint)
                        }
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3).background(Theme.surface.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
            Group {
                switch session.pane {
                case .dockApps: DockSettings(session: session)
                case .trackpad: TrackpadSettings(session: session)
                case .calendarEvents: CalendarSettings(session: session)
                case .design: design
                case .viewOptions: WindowElementsView(session: session)
                case .interactionOptions: InteractionOptions(session: session)
                case .profileSettings: ProfileSettings(session: session)
                case .gridOptions: grid
                case .motion: motion
                case .updates: UpdateSettings(session: session, updates: updates)
                default: general.onAppear { SystemActions.login(nil, session: session) }
                }
            }
            .frame(minHeight: 287, alignment: .top)
            divider
            HStack {
                if let parent = session.settingsParent {
                    Button { session.pane = parent } label: {
                        Label(session.t(parent), systemImage: "chevron.left").foregroundStyle(Theme.muted)
                            .padding(.horizontal, 8).frame(height: 32)
                    }
                    .buttonStyle(Press())
                } else {
                    resetButton
                }
                Spacer()
                Button(action: session.toggleSettings) {
                    Text(session.t(.done)).foregroundStyle(session.pane == .dockApps ? Theme.text : Theme.base)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 21).frame(height: 34)
                }
                .buttonStyle(Press(fill: session.pane == .dockApps ? Theme.surface.opacity(0.08) : session.tint))
            }
        }
        .font(.system(size: 14))
        .frame(width: 466)
        .padding(26)
        .background {
            Group {
                if session.preferences.liquidGlass {
                    GlassSurface(tint: session.tint, radius: 24, depth: 0.95)
                } else {
                    RoundedRectangle(cornerRadius: 24).fill(Theme.panel)
                }
            }
                .shadow(color: .black.opacity(0.28), radius: 32, y: 12)
        }
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.line).allowsHitTesting(false))
    }

    private var resetButton: some View {
        Button(action: session.resetPreferences) {
            Text(session.t(.reset)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 8).frame(height: 32)
        }
        .buttonStyle(Press())
        .disabled(session.preferences == Preferences() && !session.shortcutEnabled)
        .help(session.t(.resetTip))
    }

    private var general: some View {
        VStack(spacing: 8) {
            HStack {
                rowTitle(.language, "globe")
                Spacer()
                Picker(session.t(.language), selection: $session.preferences.language) {
                    ForEach(Language.allCases, id: \.self) { language in
                        Text(language == .system ? session.t(.automatic) : language.nativeName).tag(language)
                    }
                }
                .pickerStyle(.menu).labelsHidden().frame(width: 184)
                .accessibilityLabel(session.t(.language))
            }
            HStack {
                rowTitle(.visibility, "menubar.rectangle")
                Spacer()
                Picker(session.t(.visibility), selection: $session.preferences.desktop.icons) {
                    ForEach(IconMode.allCases, id: \.self) { mode in
                        Text(session.t(mode.title)).tag(mode)
                    }
                }.labelsHidden().frame(width: 213)
            }
            if session.preferences.desktop.icons == .invisible {
                Text(session.t(.reopenHint)).font(.callout).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
            if DockSettings.available {
                detailRow(.dockApps, "dock.rectangle")
            }
            divider
            HStack {
                rowTitle(.shortcut, "keyboard")
                Spacer()
                Button {
                    session.recording.toggle()
                } label: {
                    Text(session.recording ? session.t(.capture) : session.shortcutName)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(session.tint)
                        .padding(.horizontal, 12).frame(height: 27)
                }
                .buttonStyle(Press(fill: session.tint.opacity(0.09), radius: 7, border: session.tint.opacity(0.25)))
                .help(session.t(.editKey))
                Button {
                    session.recording = false
                    choosingKey = true
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold)).frame(width: 27, height: 27)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.06), radius: 7))
                .accessibilityLabel(session.t(.manualShortcut))
                .help(session.t(.manualShortcut))
                .popover(isPresented: $choosingKey, arrowEdge: .bottom) {
                    ShortcutPicker(session: session) { choosingKey = false }
                }
                Toggle(session.t(.openShortcut, session.shortcutName), isOn: Binding(
                    get: { session.shortcutEnabled }, set: session.changeShortcut
                )).toggleStyle(.switch).labelsHidden()
            }
            if session.recording {
                Text(session.t(.keyHint)).font(.callout).foregroundStyle(session.tint)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            } else if let problem = session.keyIssue {
                Label(session.t(problem.phrase, problem.key.display(session.strings)), systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.color(dark: 0xFFBB94, light: 0x9E390F))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
            }
            detailRow(.trackpad, "hand.pinch")
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.padRow = $0 }
                #endif
            detailRow(.calendarEvents, "calendar")
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.calendarRow = $0 }
                #endif
            HStack {
                rowTitle(.login, "power")
                Spacer()
                Toggle(session.t(.login), isOn: Binding(get: { session.loginEnabled }, set: session.requestLogin))
                    .toggleStyle(.switch).labelsHidden()
            }
            if let message = session.loginMessage {
                Text(session.t(message)).font(.callout).foregroundStyle(session.tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                rowTitle(.fullscreen, "arrow.up.left.and.arrow.down.right")
                Spacer()
                Toggle(session.t(.fullscreen), isOn: Binding(get: { session.preferences.fullscreen }, set: session.requestFullscreen))
                    .toggleStyle(.switch).labelsHidden()
            }
        }
    }

    private func detailRow(_ title: Phrase, _ symbol: String) -> some View {
        Button {
            session.recording = false
            session.trackpadFeedback = nil
            session.pane = title
        } label: {
            HStack {
                rowTitle(title, symbol)
                if title == .trackpad {
                    Text("Beta").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(session.tint).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(session.tint.opacity(0.12), in: Capsule())
                    if session.preferences.trackpadEnabled {
                        Image(systemName: session.trackpadStatus == .ready ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.system(size: 12)).foregroundStyle(session.tint)
                    }
                }
                Spacer()
                HStack(spacing: 6) {
                    Text(session.t(.dockConfigure))
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(session.tint)
                .padding(.horizontal, 10).frame(height: 27)
                .background(session.tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(session.t(title) + " · " + session.t(.dockConfigure))
    }

    private var design: some View {
        VStack(alignment: .leading, spacing: 12) {
            WindowModePicker(session: session)
            divider
            VStack(alignment: .leading, spacing: 12) {
                rowTitle(.appearance, "circle.lefthalf.filled")
                HStack(spacing: 12) {
                    ForEach(Appearance.allCases, id: \.self) { mode in
                        themeOption(mode)
                    }
                }
            }
            divider
            HStack {
                rowTitle(.accent, "paintpalette")
                Spacer()
                ColorChoices(session: session, choice: Binding(
                    get: { session.preferences.desktop.accent },
                    set: { session.preferences.desktop.accent = $0 ?? .honey }
                ))
            }
            HStack {
                rowTitle(.opacity, "square.on.square")
                Spacer()
                Slider(value: $session.preferences.desktop.opacity, in: 0.65...1, step: 0.05) {
                    Text(session.t(.opacity))
                }.labelsHidden().frame(width: 156)
                Text("\(Int((session.preferences.desktop.opacity * 100).rounded()))%")
                    .foregroundStyle(Theme.muted).monospacedDigit().frame(width: 43)
            }
        }
    }

    private var motion: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                rowTitle(.motionSpeed, "speedometer")
                Picker(session.t(.motionSpeed), selection: $session.preferences.motion.speed) {
                    ForEach(MotionSpeed.allCases, id: \.self) { speed in
                        Text(session.t(speed.title)).tag(speed)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.large)
                .accessibilityLabel(session.t(.motionSpeed))
            }
            divider
            ForEach(MotionEffect.allCases, id: \.self) { effect in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        rowTitle(effect.title, effect.symbol)
                        if effect == .pages {
                            Text(session.t(.motionPagesHint))
                                .font(.callout).foregroundStyle(Theme.muted).padding(.leading, 28)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                    Toggle(session.t(effect.title), isOn: $session.preferences.motion[effect])
                        .toggleStyle(.switch).labelsHidden()
                        .accessibilityLabel(session.t(effect.title))
                        #if WINDOW_TESTS
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                            if effect == .pages { WindowTests.pageMotionSwitch = $0 }
                        }
                        #endif
                }
                .disabled(session.preferences.motion.speed == .off || reduceMotion)
            }
            if reduceMotion {
                Text(session.t(.motionReduced)).font(.callout).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var grid: some View {
        VStack(spacing: 8) {
            Button { session.pane = .profileSettings } label: {
                HStack {
                    rowTitle(.profileSettings, "person.2")
                    Spacer()
                    Text(session.profileName(session.profiles.active)).lineLimit(1).foregroundStyle(session.tint)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(session.tint)
                }.frame(height: 27)
            }
            .buttonStyle(Press())
            divider
            HStack {
                rowTitle(.columns, "rectangle.split.3x1")
                Spacer()
                Text("\(session.preferences.desktop.columns)").monospacedDigit()
                Stepper(session.t(.columns), value: $session.preferences.desktop.columns, in: 5...10).labelsHidden()
                Spacer().frame(width: 20)
                rowTitle(.rows, "rectangle.split.1x2")
                Spacer()
                Text("\(session.preferences.desktop.rows)").monospacedDigit()
                Stepper(session.t(.rows), value: $session.preferences.desktop.rows, in: 3...6).labelsHidden()
            }
            HStack(spacing: 16) {
                VStack(spacing: 3) {
                    ForEach(0..<session.preferences.desktop.rows, id: \.self) { _ in
                        HStack(spacing: 3) {
                            ForEach(0..<session.preferences.desktop.columns, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 1.5).fill(session.tint.opacity(0.76)).frame(width: 5, height: 5)
                            }
                        }
                    }
                }.frame(width: 80, height: 46).accessibilityHidden(true)
                Text(session.t(.layoutSize, String(session.preferences.desktop.rows * session.preferences.desktop.columns)))
                    .font(.callout).foregroundStyle(Theme.muted)
                Spacer()
            }
            divider
            HStack(spacing: 12) {
                rowTitle(.iconSize, "square.grid.2x2")
                Spacer()
                Slider(value: $session.preferences.iconSize, in: Preferences.sizes, step: 4) {
                    Text(session.t(.iconSize))
                }.labelsHidden().frame(width: 196)
                Text("\(Int(session.preferences.iconSize))").monospacedDigit()
                    .foregroundStyle(Theme.muted).frame(width: 24)
            }
            HStack {
                rowTitle(.showLabels, "textformat")
                Spacer()
                LabelStylePicker(session: session)
            }
            HStack {
                rowTitle(.showRecents, "clock.arrow.circlepath")
                Spacer()
                Toggle(session.t(.showRecents), isOn: $session.preferences.showRecents)
                    .toggleStyle(.switch).labelsHidden()
                    .accessibilityLabel(session.t(.showRecents))
                    .accessibilityHint(session.t(.recentsHint))
            }
            .help(session.t(.recentsHint))
            HStack {
                rowTitle(.lockLayout, "lock")
                Spacer()
                Toggle(session.t(.lockLayout), isOn: $session.preferences.desktop.locked)
                    .toggleStyle(.switch).labelsHidden()
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    rowTitle(.homeOrder, "arrow.up.arrow.down")
                    Spacer()
                    PopularityMenu(session: session)
                        .frame(width: 190, alignment: .trailing)
                }
                Text(session.t(.popularitySource))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 28)
            }
            .help(session.t(.popularityHint))
            divider
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    rowTitle(.boardsToggle, "rectangle.3.group")
                    Text(session.t(.boardsHint)).font(.system(size: 12)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true).padding(.leading, 28)
                }
                Spacer(minLength: 0)
                Toggle(session.t(.boardsToggle), isOn: $session.preferences.showBoards)
                    .toggleStyle(.switch).labelsHidden()
                    .accessibilityLabel(session.t(.boardsToggle))
                    .accessibilityHint(session.t(.boardsHint))
            }
        }
    }

    private var divider: some View { Rectangle().fill(Theme.line).frame(height: 1) }

    private func rowTitle(_ title: Phrase, _ symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(Theme.muted)
            Text(session.t(title)).fontWeight(.medium)
        }
    }

    private func themeOption(_ mode: Appearance) -> some View {
        let selected = session.preferences.theme == mode
        return Button {
            session.preferences.theme = mode
        } label: {
            VStack(spacing: 7) {
                ThemeSample(mode: mode)
                HStack(spacing: 5) {
                    if selected { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                    Text(session.t(mode.title)).font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(selected ? session.tint : Theme.muted)
            }
            .padding(7).frame(maxWidth: .infinity)
        }
        .buttonStyle(Press(fill: selected ? session.tint.opacity(0.09) : Theme.surface.opacity(0.035),
                           radius: 13, border: selected ? session.tint : Theme.line))
        .accessibilityLabel(session.t(mode.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension MotionEffect {
    var symbol: String {
        switch self {
        case .window: return "macwindow"
        case .pages: return "rectangle.portrait.on.rectangle.portrait"
        case .folders: return "folder"
        case .panels: return "slider.horizontal.3"
        }
    }
}

struct PopularityMenu: View {
    @ObservedObject var session: Session

    var body: some View {
        Picker(session.t(.homeOrder), selection: $session.preferences.popularityDays) {
            Text(session.t(.popularityManual)).tag(0)
            ForEach(Preferences.popularityPeriods, id: \.self) { days in
                Text(session.t(.popularityOption, String(days))).tag(days)
            }
        }
        .labelsHidden()
        .accessibilityLabel(session.t(.homeOrder))
        .accessibilityHint(session.t(.popularityHint))
    }
}

private struct ThemeSample: View {
    let mode: Appearance

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if mode != .dark { Color(cgColor: ink(0xEFEAE5)) }
                if mode != .light { Color(cgColor: ink(0x15151F)) }
            }
            VStack(spacing: 6) {
                Capsule().fill(Color.gray.opacity(0.35)).frame(width: 40, height: 5)
                HStack(spacing: 6) {
                    ForEach([0x4FA6EC, 0x79BD84, 0xF5A953, 0xAF8CE3], id: \.self) { hex in
                        RoundedRectangle(cornerRadius: 4).fill(Color(cgColor: ink(hex)))
                            .frame(width: 13, height: 13)
                    }
                }
                Capsule().fill(Color.gray.opacity(0.5)).frame(width: 12, height: 2)
            }
        }
        .frame(height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}

// A click-only alternative for shortcuts intercepted before keyDown reaches Apsio.
private struct ShortcutPicker: View {
    @ObservedObject var session: Session
    let close: () -> Void
    @ViewState private var flags: UInt32 = 0

    // Physical ANSI key codes, matching the Carbon registration and the keyboard recorder.
    private static let rows: [[(UInt32, String)]] = [
        [(122,"F1"), (120,"F2"), (99,"F3"), (118,"F4"), (96,"F5"), (97,"F6"),
         (98,"F7"), (100,"F8"), (101,"F9"), (109,"F10"), (103,"F11"), (111,"F12")],
        [(18,"1"), (19,"2"), (20,"3"), (21,"4"), (23,"5"), (22,"6"), (26,"7"), (28,"8"), (25,"9"), (29,"0")],
        [(12,"Q"), (13,"W"), (14,"E"), (15,"R"), (17,"T"), (16,"Y"), (32,"U"), (34,"I"), (31,"O"), (35,"P")],
        [(0,"A"), (1,"S"), (2,"D"), (3,"F"), (5,"G"), (4,"H"), (38,"J"), (40,"K"), (37,"L")],
        [(6,"Z"), (7,"X"), (8,"C"), (9,"V"), (11,"B"), (45,"N"), (46,"M"), (43,","), (47,"."), (44,"/")],
        [(49,""), (123,"←"), (126,"↑"), (125,"↓"), (124,"→")]
    ]
    private static let modifiers: [(UInt32, String)] = [(2, "⌃"), (4, "⌥"), (8, "⇧"), (1, "⌘")]

    var body: some View {
        VStack(spacing: 7) {
            HStack {
                Text(session.t(.modifierHint)).font(.system(size: 13, weight: .medium))
                Spacer()
                Button(action: close) { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain).accessibilityLabel(session.t(.close))
            }
            HStack(spacing: 8) {
                ForEach(Self.modifiers, id: \.0) { bit, label in
                    let selected = flags & bit != 0
                    Button { flags ^= bit } label: {
                        Text(label).font(.system(size: 17)).frame(width: 62, height: 29)
                            .foregroundStyle(selected ? session.tint : Theme.text)
                    }
                    .buttonStyle(Press(fill: selected ? session.tint.opacity(0.15) : Theme.surface.opacity(0.06),
                                       radius: 7, border: selected ? session.tint : Theme.line))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Divider().padding(.vertical, 3)
            ForEach(Self.rows.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    ForEach(Self.rows[i], id: \.0) { code, name in
                        Button {
                            session.chooseKey(KeyBinding(code: code, flags: flags, name: name))
                            close()
                        } label: {
                            Text(code == 49 ? session.t(.space) : name)
                                .font(.system(size: i == 0 ? 11 : 13, weight: .medium))
                                .frame(width: code == 49 ? 130 : (i == 0 ? 28 : 33), height: 27)
                        }
                        .buttonStyle(Press(fill: Theme.surface.opacity(0.06), radius: 6, border: Theme.line))
                    }
                }
                .disabled(flags & 7 == 0)
            }
        }
        .frame(width: 384)
        .padding(17).background(Theme.panel).foregroundStyle(Theme.text)
        .onAppear { flags = session.keyIssue?.key.flags ?? session.preferences.desktop.hotkey.flags }
    }
}
