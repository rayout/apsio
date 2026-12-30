import AppKit
import Carbon.HIToolbox

extension WindowTests {
    static func checkWorkspace(_ delegate: AppDelegate, window: LauncherWindow) async throws {
        NSApp.setActivationPolicy(.prohibited)
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        window.orderBack(nil)
        let session = window.session!
        let pointer = window.pointer
        session.preferences.motion.speed = .off
        session.preferences.desktop.accent = .lime
        session.preferences.desktop.columns = 7
        session.preferences.desktop.rows = 4
        session.preferences.windowMode = .minimal
        session.openFolder = { revealDisk($0) }
        func tap(_ frame: CGRect?, line: Int = #line) async throws {
            guard let frame, !frame.isEmpty else { throw Issue("Missing fixture target \(line)") }
            try await click(frame.midX, frame.midY, in: window)
        }
        func key(_ code: Int, _ chars: String, _ flags: NSEvent.ModifierFlags = [], type: NSEvent.EventType = .keyDown) {
            let input = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                         context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                         isARepeat: false, keyCode: UInt16(code))!
            window.sendEvent(input)
        }
        func option(_ down: Bool) async {
            key(kVK_Option, "", down ? [.option] : [], type: .flagsChanged)
            await settle()
        }
        func fill(_ title: String) async throws {
            await waitForWindow { window.firstResponder is NSTextView }
            guard let field = window.firstResponder as? NSTextView else { throw Issue("Missing text editor for \(title)") }
            field.selectAll(nil)
            field.insertText(title, replacementRange: field.selectedRange())
            await settle()
        }
        func drag(_ frame: CGRect, x: CGFloat, y: CGFloat) async {
            let start = CGPoint(x: frame.midX, y: window.contentView!.bounds.height - frame.midY)
            for step in 0...5 {
                let t = CGFloat(min(4, step)) / 4
                let point = CGPoint(x: start.x + t * x, y: start.y - t * y)
                let event = NSEvent.mouseEvent(with: step == 0 ? .leftMouseDown : (step == 5 ? .leftMouseUp : .leftMouseDragged),
                    location: point, modifierFlags: [.option], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                window.sendEvent(event)
                await Task.yield()
            }
            await settle()
        }
        await settle()
        let apps = session.grid.compactMap { session.apps[$0] }
        guard apps.count >= 12 else { throw Issue("Insufficient system apps") }
        let first = apps[0]
        try check("Начальное состояние без новых панелей", !session.preferences.popupFolders &&
                  !session.preferences.liquidGlass && !session.optionHeld && session.preferences.labelStyle == .always)
        session.pane = .design
        session.toggleSettings()
        await settle()
        try snapshot(window, "WorkspaceAppearance")
        try await tap(interactionButton)
        try check("Панель поведения доступна из оформления", session.pane == .interactionOptions &&
                  interactionSwitches.count == 3)
        try await tap(interactionSwitches[.popupFolders])
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            try await tap(interactionSwitches[.liquidGlass])
            try check("Переключатель Liquid Glass работает", session.preferences.liquidGlass)
        }
        session.preferences.labelStyle = .smart
        await settle()
        try check("Новый вид и подписи сохранены", session.preferences.popupFolders &&
                  Preferences(from: defaults).labelStyle == .smart)
        try snapshot(window, "WorkspaceInteraction")
        session.pane = .gridOptions
        await settle()
        try snapshot(window, "WorkspaceGridSettings")
        session.toggleSettings()
        // cacheDisplay does not include WindowServer's live glass layers.
        session.preferences.liquidGlass = false
        await settle()
        session.begin(.create(parent: Layout.home, items: Array(apps[2...6]).map(\.id)))
        session.draft = "Студия"
        session.submit()
        await settle()
        guard let folder = session.selection, let frame = pointer.frames[.center(folder)] else {
            throw Issue("No created folder")
        }
        try await tap(frame)
        try check("В папке пять значков в три столбца", session.folderPanel && session.columns == 3 && session.rows == 2 &&
                  session.grid == Array(apps[2...6]).map(\.id))
        try snapshot(window, "WorkspaceFolder")
        key(kVK_RightArrow, "\u{F703}")
        key(kVK_DownArrow, "\u{F701}")
        try check("Стрелки знают ширину раскрытой папки", session.selection == apps[5].id)
        try await tap(expandFolderFrame)
        try check("Разворачивание сохраняет выбор", !session.folderPanel && session.group == folder &&
                  session.selection == apps[5].id && session.columns == 7)
        key(kVK_Escape, "\u{1B}")
        await settle()
        try check("Esc вернул родительскую сетку", session.atHome && session.selection == folder)
        try await tap(pointer.frames[.center(folder)])
        try check("Повторный вход открывает карточку", session.folderPanel && session.group == folder &&
                  !pointer.folderFrame.isEmpty && !pointer.folderFrame.contains(CGPoint(x: 72, y: 152)))
        try await click(72, 152, in: window)
        try check("Щелчок вне папки вернул к значку", session.group == Layout.home && session.selection == folder)
        _ = session.navigateFolder(forward: true)
        await settle()
        session.hide()
        session.reopen()
        window.orderBack(nil)
        await settle()
        try check("Короткое закрытие сохранило папку", session.folderPanel && session.group == folder)
        key(kVK_ANSI_S, "s")
        await waitForWindow { window.firstResponder is NSTextView }
        try check("Поиск поверх папки принимает первую букву", session.query == "s" && !session.folderPanel &&
                  (window.firstResponder as? NSTextView)?.string == "s")
        key(kVK_Escape, "\u{1B}")
        await settle()
        try check("Выход из поиска снова показывает папку", session.folderPanel)
        session.back()
        await settle()
        session.begin(.aliases(first.id))
        try await fill("сеть, проекты")
        try snapshot(window, "WorkspaceAliases")
        key(kVK_Return, "\r")
        await settle()
        session.query = "проекты"
        try check("Псевдоним из поля находит приложение", session.selection == first.id &&
                  session.layout.aliases?[first.id] == ["сеть", "проекты"])
        session.query = ""
        let original = session.items
        guard let month = session.addGridWidget(.calendar, at: 0),
              let note = session.addGridWidget(.note, at: 2), let disk = session.addGridWidget(.disk, at: 4) else {
            throw Issue("Could not add all widgets")
        }
        await settle()
        try check("Занятые виджетами ячейки исключены из сетки",
                  pointer.frames[.slot(0)] == nil && pointer.frames[.slot(7)] == nil &&
                  session.items.filter { !Layout.isGap($0) } == original && session.pageWidgets.count == 3)
        try await tap(widgetBounds[note])
        try await fill("Отобрать фото для альбома")
        try snapshot(window, "WorkspaceNote")
        key(kVK_Return, "\r")
        await settle()
        try check("Редактор виджета получил ввод", !session.modal &&
                  session.pageWidgets.first(where: { $0.id == note })?.note == "Отобрать фото для альбома")
        try check("Календарь шире и выше диска", (widgetBounds[month]?.height ?? 0) > (widgetBounds[disk]?.height ?? 0) * 2 &&
                  (widgetBounds[month]?.width ?? 0) > (widgetBounds[disk]?.width ?? 0) * 2)
        session.navigate(1)
        await settle()
        try check("Стрелки пропускают занятые ячейки", session.selection == first.id)
        try snapshot(window, "WorkspaceTiles")
        let prior = pointer.frames[.center(first.id)]
        await option(true)
        try check("Удержание ⌥ открывает управление без сдвига значков", session.editingLayout &&
                  !layoutTools.isEmpty && pointer.frames[.center(first.id)] == prior)
        try snapshot(window, "WorkspaceOption")
        guard let grip = widgetGrips[disk] else { throw Issue("No widget grip") }
        guard let secondIcon = pointer.frames[.center(apps[1].id)] else { throw Issue("No icon during edit") }
        await drag(secondIcon, x: 0, y: 0)
        try check("⌥ и щелчок выбирают программу для правки без запуска",
                  session.selection == apps[1].id && session.editingLayout && requests.isEmpty)
        await drag(grip, x: 118, y: 0)
        try check("Перенос диска за ручку на одну колонку",
                  session.pageWidgets.first(where: { $0.id == disk })?.column == 5)
        await option(false)
        try check("Отпускание ⌥ снова скрывает управление", !session.editingLayout && layoutTools.isEmpty)
        session.preferences.optionEditing = false
        await option(true)
        try check("Настройка отключает удержание ⌥", !session.editingLayout && layoutTools.isEmpty)
        await option(false)
        session.preferences.optionEditing = true
        session.history(redo: false)
        await settle()
        try check("Отмена возвращает диск и оставляет все приложения",
                  session.pageWidgets.first(where: { $0.id == disk })?.column == 4 && session.homeOrder == original)
        session.preferences.desktop.columns = 10
        session.preferences.desktop.rows = 6
        await settle()
        try snapshot(window, "WorkspaceDense")
        session.preferences.desktop.columns = 7
        session.preferences.desktop.rows = 4
        session.preferences.labelStyle = .always
        await settle()
        try snapshot(window, "WorkspaceFull")
        session.editDivider(above: 1)
        session.draft = "Инструменты"
        session.submit()
        await settle()
        try check("Разделитель обходит календарь", GridScreen(session).dividerSpan(above: 1, columns: 7) == 2..<7 &&
                  session.pageDividers[1] == "Инструменты")
        try snapshot(window, "WorkspaceDivider")
        session.history(redo: false)
        session.preferences.theme = .light
        await settle()
        try snapshot(window, "WorkspaceLight")
        session.preferences.theme = .dark
        session.toggleSettings()
        session.pane = .profileSettings
        await settle()
        try await tap(profileAdd)
        try await fill("Работа")
        key(kVK_Return, "\r")
        await settle()
        try check("Создание профиля клавишей Return", session.profiles.entries.count == 2 &&
                  session.profiles.active.name == "Работа" && session.pageWidgets.count == 3)
        let second = session.profiles.selected
        session.enableProfileLink(true, for: second)
        guard let link = session.profiles.active.link else { throw Issue("No profile link") }
        try snapshot(window, "WorkspaceProfiles")
        session.toggleSettings()
        session.selectProfile(LayoutProfile.primary)
        session.removeGridWidget(note)
        // Exercise the same Launch Services event as a Shortcuts Open URLs
        // action, pinned to this isolated test bundle and its own URL scheme.
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.createsNewApplicationInstance = false
        config.promptsUserIfNeeded = false
        config.addsToRecentItems = false
        config.arguments = ["--start-hidden", "--no-new-fixture"]
        let receiver = try await NSWorkspace.shared.open([link], withApplicationAt: Bundle.main.bundleURL, configuration: config)
        try check("Launch Services доставила ссылку той же копии", receiver.processIdentifier == ProcessInfo.processInfo.processIdentifier)
        await waitForWindow { session.profiles.selected == second }
        await settle()
        try check("Вход из «Команд» открыл отдельную раскладку", session.profiles.selected == second &&
                  session.pageWidgets.count == 3)
        session.enableProfileLink(false, for: second)
        session.selectProfile(LayoutProfile.primary)
        delegate.application(NSApp, open: [link])
        try check("Отключённая ссылка больше не переключает", session.profiles.selected == LayoutProfile.primary &&
                  session.pageWidgets.count == 2)
        session.preferences.liquidGlass = false
        session.preferences.theme = .light
        session.toggleSettings()
        for language in [Language.en, .de, .es] {
            session.preferences.language = language
            session.pane = .interactionOptions
            await settle()
            try snapshot(window, "WorkspaceInteraction-" + language.rawValue)
            session.pane = .design
            await settle()
            try snapshot(window, "WorkspaceAppearance-" + language.rawValue)
            session.pane = .profileSettings
            await settle()
            try snapshot(window, "WorkspaceProfiles-" + language.rawValue)
        }
        session.toggleSettings()
        session.preferences.language = .ru
        session.preferences.theme = .dark
        session.reopen()
        await settle()
        try check("Без настоящих запусков и открытий Finder", requests.isEmpty && revealedDisks.isEmpty)
        try await checkDocumentDrops(session, in: window, first: first, recent: apps[1])
    }

    private static func checkDocumentDrops(_ session: Session, in window: LauncherWindow,
                                          first: Installed, recent: Installed) async throws {
        let document = store.directory.appendingPathComponent("Apsio-fixture.txt")
        try Data("Apsio".utf8).write(to: document)
        var delivered: [String] = []
        session.openDocuments = { urls, app, done in
            if urls == [document] { delivered.append(app.id) }
            done(urls == [document])
        }
        func send(_ frame: CGRect?, _ app: Installed, _ name: String) async throws {
            guard let frame else { throw Issue("Missing drop target \(name)") }
            let drop = ImageDrop()
            drop.includeTiles = true
            drop.draggingLocation = CGPoint(x: frame.midX, y: window.contentView!.bounds.height - frame.midY)
            let count = delivered.count
            try drop.send(document, to: window)
            await waitForWindow { delivered.count > count }
            try check(name, delivered.count == count + 1 && delivered.last == app.id && !window.isVisible)
            window.orderBack(nil)
            await settle()
        }
        session.pin(first.id)
        await settle()
        try await send(window.pointer.frames[.center(recent.id)], recent, "Файл на значке сетки передан выбранному приложению")
        try await send(window.pointer.shortcutFrames[recent.id], recent, "Файл принят в недавних")
        try await send(window.pointer.shortcutFrames[first.id], first, "Файл принят в избранном")
        session.editBoard(.group)
        session.boardDraft?.name = "Группа"
        session.saveBoardEditor()
        guard let group = session.homePage?.groups.first?.id else { throw Issue("Missing shortcut group") }
        session.addHomeShortcut(recent, group: group)
        guard let shortcut = session.boardCursor else { throw Issue("No shortcut") }
        await settle()
        try await send(boardItemFrames[shortcut], recent, "Файл принят ярлыком в группе")
        session.preferences.desktop.locked = true
        await settle()
        try await send(boardItemFrames[shortcut], recent, "При закреплённой раскладке документ по-прежнему открывается")
        try check("Файлы не закреплены и не запускались отдельно", session.favoriteIDs == [first.id] && requests.isEmpty)

        // Exercise the real transport without opening any external application.
        let receiver = Installed(url: Bundle.main.bundleURL, bundle: Bundle.main.bundleIdentifier!, name: "WindowTests")
        var sent: Bool?
        SystemActions.launch([document], using: receiver) { sent = $0 }
        await waitForWindow { sent != nil && deliveredFiles.count == 1 }
        try check("NSWorkspace доставил документ одному тестовому получателю", sent == true &&
                  deliveredFiles.map { $0.resolvingSymlinksInPath() } == [document.resolvingSymlinksInPath()])
        var rejected: Bool?
        SystemActions.launch([store.directory], using: receiver) { rejected = !$0 }
        try check("Каталог не отправляется как документ", rejected == true && deliveredFiles.count == 1)
    }
}
