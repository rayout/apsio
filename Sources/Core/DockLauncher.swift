import Foundation

// Only an explicit confirmation may edit the current user's pinned applications.
// The only persistent backup is the original Apple tile, never the rest of the Dock.
struct DockLauncher {
    typealias Tile = [String: Any]
    enum Choice: Equatable {
        case replace, restore, unavailable(Phrase)
    }

    static let appsURL = URL(fileURLWithPath: "/System/Applications/Apps.app", isDirectory: true)
    static let appsID = "com.apple.apps.launcher"
    static let apsioID = "local.projectresume.launcher"
    private static let key = "persistent-apps" as CFString
    private static let backup = "originalAppsTile"
    let appURL: URL
    let defaults: UserDefaults
    let domain: String
    let refresh: () -> Bool

    private func pins() -> [Tile]? {
        let name = domain as CFString
        guard CFPreferencesAppSynchronize(name),
              !CFPreferencesAppValueIsForced(Self.key, name),
              CFPreferencesCopyAppValue("contents-immutable" as CFString, name) as? Bool != true,
              CFPreferencesCopyAppValue("static-only" as CFString, name) as? Bool != true
        else { return nil }
        return CFPreferencesCopyAppValue(Self.key, name) as? [Tile]
    }

    private static func identifier(_ tile: Tile) -> String? {
        (tile["tile-data"] as? Tile)?["bundle-identifier"] as? String
    }

    private static func path(_ tile: Tile) -> String? {
        guard let data = tile["tile-data"] as? Tile, let file = data["file-data"] as? Tile,
              let value = file["_CFURLString"] as? String else { return nil }
        if value.hasPrefix("/") { return URL(fileURLWithPath: value).standardizedFileURL.path }
        guard let url = URL(string: value), url.isFileURL else { return nil }
        return url.standardizedFileURL.path
    }

    private static func isApps(_ tile: Tile) -> Bool {
        tile["tile-type"] as? String == "file-tile" &&
            identifier(tile) == appsID && path(tile) == appsURL.path
    }

    private func plan(_ tiles: [Tile]) -> (choice: Choice, index: Int?) {
        let apple = tiles.indices.filter {
            Self.identifier(tiles[$0]) == Self.appsID || Self.path(tiles[$0]) == Self.appsURL.path
        }
        let apsio = tiles.indices.filter {
            Self.identifier(tiles[$0]) == Self.apsioID || Self.path(tiles[$0]) == appURL.path
        }
        guard apple.count + apsio.count == 1, let i = apple.first ?? apsio.first else {
            return (.unavailable(apsio.isEmpty && apple.isEmpty ? .dockMissing : .dockConflict), nil)
        }
        guard let guid = tiles[i]["GUID"] as? NSNumber,
              tiles.filter({ $0["GUID"] as? NSNumber == guid }).count == 1
        else { return (.unavailable(.dockConflict), nil) }

        if Self.isApps(tiles[i]) {
            guard appURL.isFileURL, appURL.pathExtension == "app", !appURL.path.hasPrefix("/Volumes/"),
                  !appURL.pathComponents.contains("AppTranslocation"),
                  !appURL.path.hasPrefix(NSTemporaryDirectory()) else { return (.unavailable(.dockInstall), nil) }
            return (.replace, i)
        }
        guard let original = defaults.dictionary(forKey: Self.backup), Self.isApps(original),
              original["GUID"] as? NSNumber == guid,
              tiles[i]["tile-type"] as? String == "file-tile",
              Self.identifier(tiles[i]) == Self.apsioID, Self.path(tiles[i]) == appURL.path
        else { return (.unavailable(.dockConflict), nil) }
        return (.restore, i)
    }

    func inspect() -> Choice {
        guard let tiles = pins() else { return .unavailable(.dockUnavailable) }
        return plan(tiles).choice
    }

    func confirm(_ requested: Choice) -> Phrase {
        guard let current = pins() else { return .dockUnavailable }
        let action = plan(current)
        guard action.choice == requested, let index = action.index else { return .dockChanged }
        var updated = current
        switch requested {
        case .replace:
            guard let guid = current[index]["GUID"] as? NSNumber else { return .dockChanged }
            defaults.set(current[index], forKey: Self.backup)
            guard defaults.synchronize(), let original = defaults.dictionary(forKey: Self.backup),
                  NSDictionary(dictionary: original).isEqual(to: current[index]) else { return .dockFailure }
            let target = URL(fileURLWithPath: appURL.path, isDirectory: true)
            updated[index] = [
                "GUID": guid, "tile-type": "file-tile",
                "tile-data": [
                    "bundle-identifier": Self.apsioID, "file-label": "Apsio", "file-type": 41,
                    "file-data": ["_CFURLString": target.absoluteString, "_CFURLStringType": 15]
                ] as Tile
            ]
        case .restore:
            guard let original = defaults.dictionary(forKey: Self.backup), Self.isApps(original),
                  original["GUID"] as? NSNumber == current[index]["GUID"] as? NSNumber
            else { return .dockChanged }
            updated[index] = original
        case .unavailable: return .dockUnavailable
        }

        // Re-read after saving the undo record. Never replay a stale array over newer edits.
        guard let latest = pins(), NSArray(array: latest).isEqual(to: current) else { return .dockChanged }
        CFPreferencesSetAppValue(Self.key, updated as CFArray, domain as CFString)
        guard let saved = pins(), NSArray(array: saved).isEqual(to: updated) else { return .dockFailure }
        if requested == .restore { defaults.removeObject(forKey: Self.backup) }
        guard refresh() else { return .dockRelogin }
        return requested == .replace ? .dockReplaced : .dockRestored
    }
}
