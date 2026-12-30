import SwiftUI

struct LabelStylePicker: View {
    @ObservedObject var session: Session

    var body: some View {
        Picker(session.t(.showLabels), selection: $session.preferences.labelStyle) {
            ForEach(LabelStyle.allCases, id: \.self) { style in
                Text(session.t(style.title)).tag(style)
            }
        }
        .labelsHidden().frame(width: 174)
        .accessibilityLabel(session.t(.showLabels))
        .help(session.t(.labelsHint))
    }
}

struct InteractionOptions: View {
    @ObservedObject var session: Session
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            row(.showLabels, .labelsHint, "textformat") { LabelStylePicker(session: session) }
            switchRow(.popupFolders, .popupHint, "rectangle.on.rectangle", $session.preferences.popupFolders)
            switchRow(.liquidGlass, reduceTransparency ? .glassReduced : .glassHint, "drop", $session.preferences.liquidGlass)
                .disabled(reduceTransparency)
            Divider()
            switchRow(.optionEditing, .optionHint, "option", $session.preferences.optionEditing)
            row(.quickReturn, .returnHint, "arrow.uturn.backward") {
                Picker(session.t(.quickReturn), selection: $session.preferences.resumeSeconds) {
                    ForEach(Preferences.returnPeriods, id: \.self) { number in
                        Text(number == 0 ? session.t(.motionOff) : session.t(.returnDelay, String(number))).tag(number)
                    }
                }
                .labelsHidden().frame(width: 112).accessibilityLabel(session.t(.quickReturn))
            }
        }
    }

    private func switchRow(_ title: Phrase, _ hint: Phrase, _ symbol: String, _ flag: Binding<Bool>) -> some View {
        row(title, hint, symbol) {
            Toggle(session.t(title), isOn: flag).toggleStyle(.switch).labelsHidden()
                .accessibilityLabel(session.t(title)).accessibilityHint(session.t(hint))
                #if WINDOW_TESTS
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                    WindowTests.interactionSwitches[title] = $0
                }
                #endif
        }
    }

    private func row<Control: View>(_ title: Phrase, _ hint: Phrase, _ symbol: String,
                                    @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.t(title)).fontWeight(.medium)
                Text(session.t(hint)).font(.callout).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            control()
        }
    }
}
