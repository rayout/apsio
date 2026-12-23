import Foundation

@main
struct DockTests {
    private static var total = 0

    static func check(_ message: String, _ condition: Bool) {
        precondition(condition, message)
        total += 1
        print("✓ \(message)")
    }

    static func main() {
        let suite = "local.projectresume.dock-tests." + UUID().uuidString
        let domain = suite + ".fixture"
        let defaults = UserDefaults(suiteName: suite)!
        let dock = UserDefaults(suiteName: domain)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            dock.removePersistentDomain(forName: domain)
        }
        let path = "/Applications/Test Folder/Apsio.app"
        var refreshes = 0
        func launcher(_ url: String = path, refreshesDock: Bool = true) -> DockLauncher {
            DockLauncher(appURL: URL(fileURLWithPath: url), defaults: UserDefaults(suiteName: suite)!,
                         domain: domain) { refreshes += 1; return refreshesDock }
        }
        typealias Tile = DockLauncher.Tile
        let key = "persistent-apps"
        let apps: Tile = ["GUID": 3123456789, "tile-type": "file-tile", "tile-data": [
            "bundle-identifier": DockLauncher.appsID, "file-label": "Apps", "book": Data([1, 2, 3]),
            "file-data": ["_CFURLString": DockLauncher.appsURL.absoluteString, "_CFURLStringType": 15]
        ] as Tile]
        let a: Tile = ["GUID": 777, "tile-type": "spacer-tile"]
        let b: Tile = ["GUID": 888, "tile-type": "file-tile", "tile-data": ["file-label": "Other"]]
        let original = [a, apps, b]
        func put(_ tiles: [Tile]) { dock.set(tiles, forKey: key); dock.synchronize() }
        func list() -> [Tile] { dock.synchronize(); return dock.array(forKey: key) as! [Tile] }
        func containsExactly(_ tiles: [Tile]) -> Bool { NSArray(array: list()).isEqual(to: tiles) }
        let manager = launcher()
        check("Нет данных Dock, запись запрещена", manager.inspect() == .unavailable(.dockUnavailable))
        put([a, b])
        check("Без значка «Приложения» ничего не добавляется", manager.inspect() == .unavailable(.dockMissing)
              && manager.confirm(.replace) == .dockChanged && containsExactly([a, b]))
        put([apps, apps])
        check("Дубликаты не заменяются", manager.inspect() == .unavailable(.dockConflict))
        put(original)
        dock.set(true, forKey: "contents-immutable")
        check("Заблокированный Dock сохраняется", manager.confirm(.replace) == .dockUnavailable && containsExactly(original))
        dock.removeObject(forKey: "contents-immutable")
        for path in ["/Volumes/Apsio/Apsio.app", "/private/var/temp/AppTranslocation/UUID/d/Apsio.app"] {
            check("Нельзя закрепить временную копию", launcher(path).inspect() == .unavailable(.dockInstall))
        }
        dock.set("unchanged", forKey: "other-key")
        check("Предпросмотр не меняет Dock", manager.inspect() == .replace && containsExactly(original) && refreshes == 0)
        check("Подтверждение замены", manager.confirm(.replace) == .dockReplaced && refreshes == 1)
        let replacement = list()[1]
        let tile = replacement["tile-data"] as! Tile
        let file = tile["file-data"] as! Tile
        let link = URL(string: file["_CFURLString"] as! String)
        check("Новая ссылка ведёт в Apsio и не содержит старой закладки",
              link?.isFileURL == true && link?.path == path && tile["book"] == nil &&
              tile["bundle-identifier"] as? String == DockLauncher.apsioID)
        check("Порядок, другие ключи и данные сохранены", containsExactly([a, replacement, b]) &&
              dock.string(forKey: "other-key") == "unchanged" &&
              NSDictionary(dictionary: defaults.dictionary(forKey: "originalAppsTile")!).isEqual(to: apps))
        check("Повторное подтверждение не переключает обратно", manager.confirm(.replace) == .dockChanged && refreshes == 1)
        let restored = launcher()
        check("Повторный запуск показывает возврат", restored.inspect() == .restore)
        put([replacement, b, a])
        check("Возврат на текущее место сохраняет новую расстановку и исходную закладку",
              restored.confirm(.restore) == .dockRestored && containsExactly([apps, b, a]) &&
              defaults.object(forKey: "originalAppsTile") == nil && refreshes == 2)
        put([a, replacement, b])
        check("Чужое закрепление не изменяется", restored.inspect() == .unavailable(.dockConflict) &&
              restored.confirm(.restore) == .dockChanged && containsExactly([a, replacement, b]))
        put(original)
        check("Отказ перезапуска не теряет возможность возврата",
              launcher(refreshesDock: false).confirm(.replace) == .dockRelogin && restored.inspect() == .restore)
        var changed = replacement
        changed["GUID"] = 444
        put([a, changed, b])
        check("Замена пользователем защищена от устаревшего подтверждения",
              restored.confirm(.restore) == .dockChanged && containsExactly([a, changed, b]) && refreshes == 3)
        print("Dock OK — \(total)")
    }
}
