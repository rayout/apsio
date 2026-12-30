import Foundation

/// These are actions Apsio knows how to dispatch to an exact installed app.
/// Undocumented URL handlers and synthetic keyboard events are deliberately excluded.
enum AppAction: Equatable {
    case privateWindow, terminalSession, newMessage, homeDirectory

    static func available(for app: Installed) -> Self? {
        switch app.bundle.lowercased() {
        case "com.apple.safari", "com.google.chrome", "com.brave.browser", "com.microsoft.edgemac",
             "org.mozilla.firefox": return .privateWindow
        case "com.apple.terminal": return .terminalSession
        case "com.apple.mail": return .newMessage
        case "com.apple.finder": return .homeDirectory
        default: return nil
        }
    }

    var title: Phrase {
        switch self {
        case .privateWindow: return .privateWindow
        case .terminalSession: return .terminalSession
        case .newMessage: return .newMail
        case .homeDirectory: return .userHome
        }
    }

    var icon: String {
        switch self {
        case .privateWindow: return "eyeglasses"
        case .terminalSession: return "terminal"
        case .newMessage: return "square.and.pencil"
        case .homeDirectory: return "house"
        }
    }

    static func isPrivateCommand(_ title: String, key: String, modifiers: Int, bundle: String) -> Bool {
        let shortcut = bundle.lowercased() == "org.mozilla.firefox" ? "P" : "N"
        guard key.uppercased() == shortcut, modifiers == 1 else { return false }
        let name = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let markers = ["private", "privat", "privée", "частн", "приватн", "инкогнито", "incognito", "incógnito",
                       "inprivate", "privad"]
        return markers.contains(where: name.contains)
    }
}
