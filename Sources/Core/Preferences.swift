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

enum MotionSpeed: String, Codable, CaseIterable {
    case automatic, smooth, quick, off

    var title: Phrase {
        switch self {
        case .automatic: return .motionAuto
        case .smooth: return .motionSmooth
        case .quick: return .motionQuick
        case .off: return .motionOff
        }
    }
}

enum MotionEffect: String, Codable, CaseIterable {
    case window, pages, folders, panels

    var title: Phrase {
        switch self {
        case .window: return .motionWindow
        case .pages: return .motionPages
        case .folders: return .motionFolders
        case .panels: return .motionPanels
        }
    }
}

struct MotionOptions: Codable, Equatable {
    var speed: MotionSpeed = .automatic
    private var disabled: Set<MotionEffect> = []

    subscript(_ effect: MotionEffect) -> Bool {
        get { !disabled.contains(effect) }
        set {
            if newValue { disabled.remove(effect) }
            else { disabled.insert(effect) }
        }
    }

    func duration(_ effect: MotionEffect, reduceMotion: Bool) -> TimeInterval {
        guard !reduceMotion, self[effect] else { return 0 }
        let base: TimeInterval
        switch effect {
        case .window: base = 0.09
        case .pages: base = 0.20
        case .folders: base = 0.18
        case .panels: base = 0.16
        }
        switch speed {
        case .automatic: return base
        case .smooth: return base * 1.25
        case .quick: return base * 0.60
        case .off: return 0
        }
    }
}

struct Preferences: Equatable {
    var desktop = DesktopOptions()
    var motion = MotionOptions()
    var language: Language = .system
    var theme: Appearance = .dark
    var iconSize: Double = 76
    var showLabels = true
    var showRecents = true
    var compactHeader = false
    var showCalendarEvents = false
    var showBoards = false
    var hideHomeExtras = false
    var automaticUpdateChecks = false
    var trackpadEnabled = false
    var spreadToHide = false
    static let popularityPeriods = [7, 14, 30]
    var popularityDays = 0
    var rankByLaunches: Bool { Self.popularityPeriods.contains(popularityDays) }
    static let rarePeriods = [30, 60, 90]
    static let recentPeriods = [7, 14, 30]
    var rareDays = 30
    var recentDays = 30
    var fullscreen = false
    static let sizes = 52.0...80.0

    init() {}

    init(from defaults: UserDefaults) {
        if let data = defaults.data(forKey: "desktopOptions"),
           let value = try? JSONDecoder().decode(DesktopOptions.self, from: data) {
            desktop = value
            desktop.normalize()
        }
        if let data = defaults.data(forKey: "motionOptions"),
           let value = try? JSONDecoder().decode(MotionOptions.self, from: data) {
            motion = value
        }
        language = Language(rawValue: defaults.string(forKey: "interfaceLanguage") ?? "") ?? .system
        theme = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .dark
        let size = defaults.double(forKey: "gridIconSize")
        if Self.sizes.contains(size) { iconSize = size }
        fullscreen = defaults.bool(forKey: "fullscreen")
        compactHeader = defaults.bool(forKey: "compactHeader")
        showCalendarEvents = defaults.bool(forKey: "showCalendarEvents")
        showBoards = defaults.bool(forKey: "showBoards")
        hideHomeExtras = defaults.bool(forKey: "hideHomeExtras")
        automaticUpdateChecks = defaults.bool(forKey: "automaticUpdateChecks")
        trackpadEnabled = defaults.bool(forKey: "trackpadEnabled")
        spreadToHide = defaults.bool(forKey: "spreadToHide")
        let popularity = defaults.integer(forKey: "popularityDays")
        if Self.popularityPeriods.contains(popularity) { popularityDays = popularity }
        let rare = defaults.integer(forKey: "rareDays")
        let recent = defaults.integer(forKey: "recentDays")
        if Self.rarePeriods.contains(rare) { rareDays = rare }
        if Self.recentPeriods.contains(recent) { recentDays = recent }
        showLabels = defaults.object(forKey: "showLabels") as? Bool ?? true
        showRecents = defaults.object(forKey: "showRecents") as? Bool ?? true
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(desktop), forKey: "desktopOptions")
        defaults.set(try? JSONEncoder().encode(motion), forKey: "motionOptions")
        defaults.set(language.rawValue, forKey: "interfaceLanguage")
        defaults.set(theme.rawValue, forKey: "appearance")
        defaults.set(iconSize, forKey: "gridIconSize")
        defaults.set(fullscreen, forKey: "fullscreen")
        defaults.set(showLabels, forKey: "showLabels")
        defaults.set(showRecents, forKey: "showRecents")
        defaults.set(compactHeader, forKey: "compactHeader")
        defaults.set(showCalendarEvents, forKey: "showCalendarEvents")
        defaults.set(showBoards, forKey: "showBoards")
        defaults.set(hideHomeExtras, forKey: "hideHomeExtras")
        defaults.set(automaticUpdateChecks, forKey: "automaticUpdateChecks")
        defaults.set(trackpadEnabled, forKey: "trackpadEnabled")
        defaults.set(spreadToHide, forKey: "spreadToHide")
        defaults.set(popularityDays, forKey: "popularityDays")
        defaults.set(rareDays, forKey: "rareDays")
        defaults.set(recentDays, forKey: "recentDays")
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
    case suggestions, manualRare, suggestionsHint, noSuggestions, rareEmptyHint, noRecent, timeRange, days, lastUsed, addedDate
    case favorite, unfavorite, favorites, favoriteDragHint, selectedCount, clearMarks, select
    case pinMoveHint, orderFavorites
    case folderWidget, quickDownloads, quickDesktop, quickDocuments, changeFolder, resetFolders, missingFolder, duplicateFolder
    case recents, showRecents, recentsHint, recentsEmpty, starterApp
    case locate, pageName, addPage, renamePage, clearName, emptyPage
    case needsPageName, insertGap, removeGap, compact, moveSlot, styleFolder
    case emoji, noColor, honey, lilac, sea, coral
    case iconGallery, iconEmoji, iconPicture, iconAuto, automaticIcon, choosePicture, replacePicture, dropPicture
    case invalidPicture, largePicture, largeLayout, pictureFit, pictureFill, folderColor
    case artWork, artCode, artDesign, artPhoto, artGames, artMusic, artVideo, artChat
    case artWeb, artTools, artFinance, artStudy, artFiles, artModeling, artSecurity, artSpace
    case sky, rose, exportLayout, importLayout, confirmImport, importDetails
    case restore, badBackup, dropFailed, undoLayout, redoLayout, quickHint
    case layoutSize, showLauncher, movePages, openShortcut
    case dockApps, dockConfigure, dockReplace, dockRestore, dockReplaceHint, dockRestoreHint
    case dockKeepSpotlight, dockRestart, dockMissing, dockConflict, dockUnavailable, dockInstall
    case dockChanged, dockFailure, dockRelogin, dockReplaced, dockRestored
    case compactHeader, compactHeaderHint
    case motion, motionSpeed, motionAuto, motionSmooth, motionQuick, motionOff
    case motionWindow, motionPages, motionPagesHint, motionFolders, motionPanels, motionReduced
    case updates, automaticChecks, updateHint, checkNow, checking, updateAvailable
    case upToDate, checkFailed, checkLimited, lastChecked, openRelease, checkPrompt, whatsNew, noReleaseNotes
    case shortcutBusy, shortcutSystem, shortcutReserved, manualShortcut, modifierHint, lime
    case trackpad, pinchToOpen, trackpadHow, trackpadPrivacy, trackpadSystem, trackpadLink
    case trackpadClose, pinchAgain, spreadFingers, spreadConflict, trackpadReady, trackpadStarting
    case trackpadMissing, trackpadFailure, trackpadRetry, pinchDetected, spreadDetected
    case appsPinchAutomatic, appsPinchReserved, appsPinchOff, appsPinchManual, appsPinchRestoreFailed

    case boards, boardsToggle, boardsHint, boardToday, boardQuick, boardAdd
    case boardNew, boardRename, boardName, boardStart, boardNewGroup, boardGroup
    case boardGroupName, boardRenameGroup, boardAddSite, boardEditSite, boardAddApp, boardChooseApp
    case boardTo, boardAddress, boardSiteName, boardNameHint, boardIcon, boardIconHint
    case boardResetIcon, boardIconError, boardWidgets, boardClock, boardWeek, boardNote
    case previousMonth, nextMonth, openCalendar
    case calendarEvents, calendarConnect, calendarShowEvents, calendarDescription, calendarPermission
    case calendarAllowed, calendarDenied, calendarRestricted, calendarOpenSettings, calendarAccessFailed
    case agendaLoading, agendaEmpty, agendaFailed, agendaRetry, agendaAllDay, agendaUntitled
    case agendaCurrent, agendaFrom, agendaUntil, agendaCount
    case compactWidgets, showMonth, rowDivider, addDivider, editDivider, removeDivider
    case dividerName, dividerRow, dividerNeedsName
    case boardDisks, diskAutomatic, diskFree, diskOf, diskCapacityUnknown, diskOpen, diskUnavailable
    case diskEject, diskConfirm, diskEjectInfo, diskEjectFailed, diskOpenFailed, diskLoading
    case boardEmptyNote, boardNoteLimit, boardHideWidget, boardAppleWidgets, boardRemove, boardDelete
    case boardDeleteGroup, boardDeleteAction, boardConfirmDelete, boardConfirmGroup, boardUp, boardDown
    case boardSearch, boardEmpty, boardDragHint, boardMissingApp, boardInvalidURL, boardDuplicate
    case boardNameError, boardUnreadable, boardLimit
    case boardSystemHint, boardPhoneHint, boardAppleGuide, boardLocate
    case popularity, popularityHint, popularityPeriod, popularityCount, popularityManual
    case homeOrder, popularityOption, popularitySource
    case homeShow, homeHide, homeShortcut, homeUnreadable, homeGroupDrop, homeLocate, homeApps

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
        guard template.utf8.contains(UInt8(ascii: "%")) else { return template }
        return template.replacingOccurrences(of: "%@", with: value)
    }
}
