import SwiftUI

struct LayoutTools: View {
    @ObservedObject var session: Session
    @ObservedObject var cursor: Session.Cursor

    var body: some View {
        HStack(spacing: 4) {
            if session.atHome || session.onBoard {
                BoardAddMenu(session: session)
            } else {
                control("folder.badge.plus", .newFolder) { session.createFolder() }
            }
            Divider().frame(height: 17)
            if let item = cursor.id, session.canArrange {
                control("arrow.left", .shiftLeft) { session.selectAndShift(item, by: -1) }
                Text(session.label(item)).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 85).font(.system(size: 12, weight: .medium))
                control("arrow.right", .shiftRight) { session.selectAndShift(item, by: 1) }
            } else {
                Label(session.t(.arranging), systemImage: "option")
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: 149)
            }
            Divider().frame(height: 17)
            control("arrow.uturn.backward", .undoLayout) { session.history(redo: false) }.disabled(!session.canUndo)
            control("slider.horizontal.3", .gridOptions) {
                session.toggleSettings()
                session.pane = .gridOptions
            }
        }
        .padding(.horizontal, 6).frame(height: 36)
        .foregroundStyle(session.tint)
        .background(session.tint.opacity(0.09), in: Capsule())
        .overlay(Capsule().strokeBorder(session.tint.opacity(0.3)).allowsHitTesting(false))
        #if WINDOW_TESTS
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { WindowTests.layoutTools = $0 }
        .onDisappear { WindowTests.layoutTools = .null }
        #endif
    }

    private func control(_ icon: String, _ key: Phrase, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 26, height: 28)
        }.buttonStyle(Press(radius: 8)).help(session.t(key)).accessibilityLabel(session.t(key))
    }
}
