import AppKit
import Carbon.HIToolbox

extension WindowTests {
    /// Real AppKit controls, events and field editor, using only the fixture's
    /// private layout and system catalog. Never post events to another process.
    static func checkWindowModes(_ window: LauncherWindow) async throws {
        let session = window.session!
        let pointer = window.pointer
        NSApp.setActivationPolicy(.prohibited)
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        window.orderBack(nil)
        session.preferences.motion.speed = .off
        session.preferences.desktop.accent = .lime
        session.preferences.desktop.columns = 7
        session.preferences.desktop.rows = 4
        func tap(_ rect: CGRect?, line: Int = #line) async throws {
            guard let rect, !rect.isEmpty else { throw Issue("Нет цели для клика · \(line)") }
            try await click(rect.midX, rect.midY, in: window)
        }
        func key(_ code: Int, _ text: String) {
            let input = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                         context: nil, characters: text, charactersIgnoringModifiers: text,
                                         isARepeat: false, keyCode: UInt16(code))!
            window.sendEvent(input)
        }
        func drag(_ start: CGRect?, _ end: CGRect?, toward target: Destination = .favorites) async throws {
            guard let start, let end else { throw Issue("Нет цели для переноса") }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
                let frame = type == .leftMouseDown ? start : end
                let location = NSPoint(x: frame.midX, y: window.contentView!.bounds.height - frame.midY)
                let input = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                window.sendEvent(input)
                if type == .leftMouseDragged {
                    await settle()
                    try check("Подсветка цели при переносе", session.hovering == target)
                    if target == .favorites { try snapshot(window, "ModePin") }
                }
            }
            await settle()
        }
        await settle()
        let original = session.grid
        let apps = original.compactMap { session.apps[$0] }
        guard apps.count >= 6, let first = apps.first, let normal = pointer.frames[.center(first.id)] else {
            throw Issue("Нет исходных значков")
        }
        try check("По умолчанию вид окна не изменился", session.preferences.windowMode == .standard)
        session.pane = .design
        session.toggleSettings()
        await settle()
        try check("Четыре видимых миниатюры", modeFrames.count == 4 && modeFrames.values.allSatisfy {
            $0.width > 85 && $0.height > 66 && window.contentView!.bounds.contains($0)
        })
        try await tap(modeFrames[.minimal])
        try check("Минималистичный вид сохранён", Preferences(from: defaults).windowMode == .minimal)
        try snapshot(window, "ModeAppearance")
        try await tap(elementButton)
        try check("Настройка элементов внутри оформления", session.pane == .viewOptions &&
                  session.settingsParent == .design && elementSwitches.count == 7)
        try snapshot(window, "ModeElements")
        try await tap(elementSwitches[.showLabels])
        try check("Подписи выключены только для минималистичного вида",
                  !Preferences(from: defaults).showLabels && session.preferences.elements(for: .compact).labels)
        try await tap(elementSwitches[.showLabels])
        key(kVK_Escape, "\u{1B}")
        try check("Esc вернул к оформлению", session.showingSettings && session.pane == .design)
        key(kVK_Escape, "\u{1B}")
        await settle()
        guard let minimal = pointer.frames[.center(first.id)], let pin = pointer.frames[.favorites] else {
            throw Issue("Не найдена зона для первого избранного")
        }
        try check("Пустая полоса не занимает место", !session.showsQuickStrip && quickBars.isEmpty &&
                  minimal.minY < normal.minY - 80 && pin.midY < minimal.minY)
        try snapshot(window, "ModeMinimalEmpty")
        try await drag(minimal, pin)
        try check("Первое избранное появляется без подстановочных значков",
                  session.favoriteIDs == [first.id] && session.showsFavoriteStrip && !session.showsRecentStrip)
        for app in apps[1...2] { session.pin(app.id) }
        for app in apps[3...4] {
            session.activate(app.id)
            window.orderBack(nil)
        }
        await settle()
        try check("Ровно два запуска и два недавних значка",
                  requests == [apps[3].url, apps[4].url] && session.lastOpenedIDs == [apps[4].id, apps[3].id] &&
                  pointer.shortcutFrames.count == 5 && quickBars.count == 2)
        try await drag(pointer.shortcutFrames[first.id], pointer.shortcutFrames[apps[2].id],
                       toward: .moveFavorite(anchor: apps[2].id, after: true))
        try check("Перестановка в узкой полосе меняет только избранное",
                  session.favoriteIDs == [apps[1].id, apps[2].id, first.id] && session.grid == original)
        session.history(redo: false)
        await settle()
        try check("Отмена возвращает порядок", session.favoriteIDs == [first.id, apps[1].id, apps[2].id])
        session.toggleWidget(.week)
        session.toggleWidget(.note)
        guard let page = session.homePage else { throw Issue("Нет страницы с виджетами") }
        session.setCompactWidgets(true, on: page.id)
        session.editBoard(.note)
        session.boardDraft?.name = "Выбрать обложку для альбома"
        session.saveBoardEditor()
        session.editBoard(.group)
        session.boardDraft?.name = "Студия"
        session.saveBoardEditor()
        session.addHomeShortcut(apps[2])
        session.addHomeShortcut(apps[5])
        session.clearSelection()
        await settle()
        let book = try Data(contentsOf: store.homeFile)
        let layout = try Data(contentsOf: store.file)
        try snapshot(window, "ModeMinimal")
        try check("Поиск и страницы по центру",
                  abs(pointer.searchFrame.midX - Theme.width / 2) < 1 &&
                  abs((pointer.frames[.page(0)]?.minX ?? 0) + (pointer.frames[.page(session.pageCount - 1)]?.maxX ?? 0) - Theme.width) < 2)
        session.preferences.elements.favorites = false
        session.preferences.elements.groups = false
        await settle()
        try check("Только недавние и виджеты, скрытые цели неактивны", session.showsRecentStrip &&
                  !session.showsFavoriteStrip && pointer.frames[.favorites] == nil && pointer.shortcutFrames.count == 2 &&
                  session.visibleHomePage?.shortcuts.isEmpty == true && session.visibleHomePage?.widgets.count == 2)
        try snapshot(window, "ModeRecentsOnly")
        try await tap(pointer.shortcutFrames[apps[4].id])
        window.orderBack(nil)
        await settle()
        try check("Недавнее приложение открывается при скрытом избранном",
                  requests == [apps[3].url, apps[4].url, apps[4].url])
        session.preferences.elements.favorites = true
        session.preferences.elements.groups = true
        session.preferences.elements.cards = true
        await settle()
        try snapshot(window, "ModeCards")
        session.preferences.elements.cards = false
        session.preferences.elements.widgets = false
        await settle()
        try check("Виджеты скрыты, группа остаётся", session.visibleHomePage?.widgets.isEmpty == true &&
                  session.visibleHomePage?.shortcuts.count == 2 && session.homePage?.widgets.count == 2)
        session.preferences.elements.widgets = true
        session.toggleSettings()
        await settle()
        try await tap(modeFrames[.appsOnly])
        try snapshot(window, "ModeAppsSettings")
        session.toggleSettings()
        await settle()
        try snapshot(window, "ModeApps")
        try check("Вид «Только приложения» оставил сетку и доступ к меню",
                  session.preferences.windowMode == .appsOnly && !session.hasHomeContent && session.grid == original &&
                  pointer.shortcutFrames.isEmpty && pointer.searchFrame.isNull && !moreFrame.isEmpty &&
                  (pointer.frames[.center(first.id)]?.minY ?? .infinity) < minimal.minY)
        try await tap(pointer.frames[.page(1)])
        try check("Щелчок по точке листает", session.page == 1)
        try await tap(pointer.frames[.page(0)])
        key(kVK_ANSI_S, "s")
        await waitForWindow { window.firstResponder is NSTextView && !pointer.searchFrame.isNull }
        try check("Первая буква показывает поиск и получает фокус", session.query == "s" &&
                  (window.firstResponder as? NSTextView)?.string == "s" && !pointer.searchFrame.isNull)
        try snapshot(window, "ModeSearch")
        key(kVK_RightArrow, "\u{F703}")
        try check("Стрелка после набора в скрытом поиске выбирает следующий значок",
                  session.grid.count > 1 && session.selection == session.grid[1] && session.query == "s")
        key(kVK_Escape, "\u{1B}")
        await settle()
        try check("Esc возвращает сетку", !session.searching && pointer.searchFrame.isNull && window.isVisible)
        session.focusRequest += 1
        await waitForWindow { window.firstResponder is NSTextView && !pointer.searchFrame.isNull }
        try check("Запрос поиска открывает и пустое поле", window.firstResponder is NSTextView &&
                  session.query.isEmpty && !pointer.searchFrame.isNull)
        key(kVK_Escape, "\u{1B}")
        await settle()
        try check("Esc закрывает пустое поле, не окно", pointer.searchFrame.isNull && window.isVisible)
        if let folder = session.grid.first(where: { session.layout.titles[$0] != nil }) {
            try await tap(pointer.frames[.center(folder)])
            guard let back = pointer.frames[.group(Layout.home)] else { throw Issue("Нет кнопки выхода из папки") }
            try snapshot(window, "ModeFolder")
            try await click(back.maxX - 10, back.midY, in: window)
            try check("Область названия папки работает", session.atHome && session.selection == folder)
        }
        let menu = try await menuTitles(moreFrame.midX, moreFrame.midY, in: window, selecting: session.t(.settingsMenu))
        try check("При скрытых значках через ••• открываются настройки, доступны разделы и выход",
                  menu.contains(session.t(.viewSections)) && menu.contains(session.t(.quit)) &&
                  menu.contains(session.t(.movePages)) && session.showingSettings)
        try await tap(modeFrames[.minimal])
        session.toggleSettings()
        await settle()
        let sections = try await menuTitles(sectionsFrame.midX, sectionsFrame.midY, in: window, selecting: session.t(.all))
        try check("Меню разделов открывает все приложения",
                  session.group == Session.all && sections.contains(session.t(.rare)) && sections.contains(session.t(.recent)))
        session.go(Layout.home)
        try check("Возврат сохранил оба файла, последние запуски и избранное",
                  (try? Data(contentsOf: store.homeFile)) == book && (try? Data(contentsOf: store.file)) == layout &&
                  session.lastOpenedIDs.count == 2 && session.favoriteIDs.count == 3 && session.hasHomeContent && requests.count == 3)
        session.preferences.language = .en
        session.preferences.theme = .light
        await settle()
        try snapshot(window, "ModeLight")
        session.toggleSettings()
        for language in [Language.en, .de, .es] {
            session.preferences.language = language
            await settle()
            try snapshot(window, "ModeAppearance-" + language.rawValue)
            try check("Доступность оформления · " + language.rawValue,
                      modeFrames.count == 4 && modeFrames.values.allSatisfy { window.contentView!.bounds.contains($0) })
        }
    }
}
