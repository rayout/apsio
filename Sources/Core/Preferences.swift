import Foundation

enum Language: String, CaseIterable {
    case system, ru, en, es, de

    static func preferred(_ identifiers: [String]) -> Language {
        for identifier in identifiers {
            if let code = Locale(identifier: identifier).language.languageCode?.identifier,
               let value = Language(rawValue: code), value != .system { return value }
        }
        return .en
    }

    var resolved: Language {
        self == .system ? Self.preferred(Locale.preferredLanguages) : self
    }

    var nativeName: String {
        switch self {
        case .system: return resolved.nativeName
        case .ru: return "Русский"
        case .en: return "English"
        case .es: return "Español"
        case .de: return "Deutsch"
        }
    }
}

enum Appearance: String, CaseIterable {
    case system, light, dark

    var title: Phrase {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return .system
        }
    }
}

enum IconMode: String, Codable, CaseIterable {
    case dockAndMenu, menuOnly, invisible
    var title: Phrase { Phrase(rawValue: rawValue)! }
}

struct KeyBinding: Codable, Equatable {
    var code: UInt32 = 49
    var flags: UInt32 = 6
    var name: String = ""

    var restriction: Phrase? {
        guard flags & 7 != 0, flags < 16, code < 128, ![36, 48, 51, 53, 76].contains(code),
              code == 49 || (!name.isEmpty && name.count < 20) else { return .badKey }
        // Leave standard commands and the system's Space combinations alone.
        if flags == 1 && [12, 13, 4, 46, 43, 6, 7, 8, 9, 0].contains(code) { return .shortcutReserved }
        if code == 49 && [1, 5, 2].contains(flags) { return .shortcutReserved }
        return nil
    }

    var allowed: Bool { restriction == nil }

    func matches(_ other: KeyBinding) -> Bool { code == other.code && flags == other.flags }

    func display(_ strings: Strings) -> String {
        let modifiers = [(2, "⌃"), (4, "⌥"), (8, "⇧"), (1, "⌘")]
        return modifiers.map { flags & UInt32($0.0) != 0 ? $0.1 : "" }.joined() +
            (code == 49 ? strings.text(.space) : name)
    }
}

struct DesktopOptions: Codable, Equatable {
    var icons: IconMode = .menuOnly
    var columns = 8
    var rows = 4
    var accent: Accent = .honey
    var opacity = 1.0
    var locked = false
    var hotkey = KeyBinding()

    mutating func normalize() {
        columns = min(10, max(5, columns))
        rows = min(6, max(3, rows))
        opacity = min(1, max(0.65, opacity))
        if !hotkey.allowed { hotkey = KeyBinding() }
    }
}

struct Preferences: Equatable {
    var desktop = DesktopOptions()
    var language: Language = .system
    var theme: Appearance = .dark
    var iconSize: Double = 76
    var showLabels = true
    var fullscreen = false
    static let sizes = 52.0...80.0

    init() {}

    init(from defaults: UserDefaults) {
        if let data = defaults.data(forKey: "desktopOptions"),
           let value = try? JSONDecoder().decode(DesktopOptions.self, from: data) {
            desktop = value
            desktop.normalize()
        }
        language = Language(rawValue: defaults.string(forKey: "interfaceLanguage") ?? "") ?? .system
        theme = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .dark
        let size = defaults.double(forKey: "gridIconSize")
        if Self.sizes.contains(size) { iconSize = size }
        fullscreen = defaults.bool(forKey: "fullscreen")
        showLabels = defaults.object(forKey: "showLabels") as? Bool ?? true
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(desktop), forKey: "desktopOptions")
        defaults.set(language.rawValue, forKey: "interfaceLanguage")
        defaults.set(theme.rawValue, forKey: "appearance")
        defaults.set(iconSize, forKey: "gridIconSize")
        defaults.set(fullscreen, forKey: "fullscreen")
        defaults.set(showLabels, forKey: "showLabels")
    }
}

enum Phrase: String, CaseIterable {
    case settings, settingsMenu, language, automatic, appearance, system
    case light, dark, iconSize, showLabels, shortcut, space
    case toggleShortcut, shortcutUnavailable, reset, resetTip, done, home
    case all, rare, utilities, apps, hide, quit
    case find, rescan, edit, undo, redo, cut
    case copy, paste, selectAll, window, showWindow, minimize
    case close, actions, search, clearSearch, closeSearch, back
    case results, total, ofTotal, refresh, page, nextPage
    case previousPage, moveHere, moveToPage, moveToFolder, rareHint, dragHint
    case menuHint, noResults, empty, tryAgain, emptyHint, folder
    case open, homeFirst, toHome, toRare, moveTo, toNew
    case shiftLeft, shiftRight, toPage, renameMenu, dissolveMenu, newFolder
    case createFolder, renameFolderMenu, dissolveFolderMenu, renameFolder, confirmDissolve, create
    case save, dissolve, dissolveInfo, folderName, cancel, badLayout
    case folderLoop, layoutChanged, missingName, chooseAnother, chooseFolder, locked
    case launchFailed, saveFailed
    case general, design, gridOptions, visibility, dockAndMenu, menuOnly
    case invisible, reopenHint, login, loginPending, loginFailed, capture
    case keyHint, badKey, editKey, columns, rows, accent
    case opacity, fullscreen, lockLayout, lockedHint, recent, recentHint
    case favorite, unfavorite, favorites, selectedCount, clearMarks, select
    case locate, pageName, addPage, renamePage, clearName, emptyPage
    case needsPageName, insertGap, removeGap, compact, moveSlot, styleFolder
    case emoji, noColor, honey, lilac, sea, coral
    case sky, rose, exportLayout, importLayout, confirmImport, importDetails
    case restore, badBackup, dropFailed, undoLayout, redoLayout, quickHint
    case layoutSize, showLauncher, movePages, openShortcut
    case shortcutBusy, shortcutSystem, shortcutReserved, manualShortcut, modifierHint, lime

    var isShortcutIssue: Bool {
        [.shortcutBusy, .shortcutSystem, .shortcutReserved, .shortcutUnavailable, .badKey].contains(self)
    }
}

/// Read the chosen localization directly, without changing macOS or AppleLanguages.
struct Strings {
    let language: Language
    let values: [String: String]

    init(_ choice: Language) {
        language = choice.resolved
        let file = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources")
        let root = Bundle.main.bundleURL.pathExtension == "app" ? file : Bundle.main.bundleURL
        let path = root.appendingPathComponent(language.rawValue + ".lproj/Localizable.strings")
        if let data = try? Data(contentsOf: path),
           let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] {
            values = table
        } else {
            values = [:]
        }
    }

    func text(_ key: Phrase, _ value: String = "") -> String {
        let template = values[key.rawValue] ?? key.rawValue
        return template.replacingOccurrences(of: "%@", with: value)
    }
}
