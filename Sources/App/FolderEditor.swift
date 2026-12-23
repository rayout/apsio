import SwiftUI

struct FolderEditor: View {
    @ObservedObject var session: Session
    let action: FolderAction
    @FocusState private var focused: Bool

    private var page: Bool { if case .namePage = action { return true }; return false }
    private var title: String {
        switch action {
        case .namePage: return session.t(.pageName)
        case .create: return session.t(.newFolder)
        case .rename: return session.t(.renameFolder)
        case .dissolve: return session.t(.confirmDissolve)
        }
    }

    private var button: String {
        switch action {
        case .create: return session.t(.create)
        case .rename, .namePage: return session.t(.save)
        case .dissolve: return session.t(.dissolve)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 10) {
                Image(systemName: page ? "rectangle.stack" : "folder").foregroundStyle(session.tint)
                Text(title)
            }
            .font(.system(size: 19, weight: .semibold))
            if case .dissolve = action {
                Text(session.t(.dissolveInfo, session.draft))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                TextField(session.t(page ? .pageName : .folderName), text: $session.draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($focused)
                    .onSubmit { session.submit() }
                    .padding(12)
                    .background(Theme.input, in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(session.tint.opacity(0.7)))
                    .onAppear { DispatchQueue.main.async { focused = true } }
                if !page {
                    HStack {
                        Button { session.decoration.color = nil } label: {
                            Image(systemName: "circle.slash").font(.system(size: 16))
                        }
                        .buttonStyle(.plain).help(session.t(.noColor))
                        ColorChoices(session: session, choice: $session.decoration.color)
                        Spacer()
                        TextField("☆", text: $session.decoration.symbol)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 19)).multilineTextAlignment(.center)
                            .frame(width: 49).accessibilityLabel(session.t(.emoji))
                            .onChange(of: session.decoration.symbol) { _, value in
                                if value.count > 1 { session.decoration.symbol = String(value.suffix(1)) }
                            }
                    }
                    HStack(spacing: 10) {
                        ForEach(["💼", "🎮", "📸", "🎵", "✏️", "💻", "🧰"], id: \.self) { emoji in
                            Button { session.decoration.symbol = emoji } label: {
                                Text(emoji).font(.system(size: 19)).frame(width: 30, height: 30)
                            }
                            .buttonStyle(Press(fill: session.decoration.symbol == emoji ? session.tint.opacity(0.2) : .clear))
                        }
                        Button { session.decoration.symbol = "" } label: {
                            Image(systemName: "xmark.circle").frame(width: 26, height: 30)
                        }.buttonStyle(.plain).help(session.t(.noColor))
                    }
                }
            }
            if let message = session.notice {
                Text(session.t(message.key, message.context)).font(.system(size: 13)).foregroundStyle(session.tint)
            }
            HStack {
                Spacer()
                Button(action: session.cancel) {
                    Text(session.t(.cancel)).padding(.horizontal, 15).frame(height: 34)
                }
                .buttonStyle(Press(fill: Theme.surface.opacity(0.07)))
                Button(action: session.submit) {
                    Text(button).foregroundStyle(Theme.base).fontWeight(.semibold)
                        .padding(.horizontal, 16).frame(height: 34)
                }
                .buttonStyle(Press(fill: session.tint))
            }
        }
        .padding(24)
        .frame(width: 382)
        .background {
            RoundedRectangle(cornerRadius: 21).fill(Theme.panel)
                .shadow(color: .black.opacity(0.28), radius: 25, y: 10)
        }
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(Theme.line).allowsHitTesting(false))
    }
}
