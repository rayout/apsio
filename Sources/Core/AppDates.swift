import Foundation

// Keep one entry per bundle, so replacing or moving a copy doesn't make it new.
// Only successful Apsio launches write a last-opened date. System dates stay in memory.
struct AppDates {
    private struct Entry: Codable {
        let added: Date?
        var opened: Date?
    }

    private let file: URL
    private var entries: [String: Entry]
    private var hasBaseline: Bool

    init(store: Store) {
        file = store.directory.appendingPathComponent("app-dates.json")
        let data = try? Data(contentsOf: file)
        let saved = data.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) }
        entries = saved ?? [:]
        hasBaseline = saved != nil
    }

    private func save() {
        // This is a rebuildable cache. Failure must not lock or replace the layout.
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: .atomic)
    }

    mutating func observe(_ apps: [Installed], now: Date) {
        var changed = !hasBaseline
        for app in apps where entries[app.bundle] == nil {
            let date: Date?
            if app.url.path.hasPrefix("/System/") || app.bundle == "com.apple.Safari" {
                date = nil
            } else if hasBaseline {
                date = now
            } else {
                date = app.added.flatMap { $0 <= now ? $0 : nil }
            }
            entries[app.bundle] = Entry(added: date)
            changed = true
        }
        hasBaseline = true
        if changed { save() }
    }

    mutating func opened(_ app: Installed, at date: Date) {
        entries[app.bundle]?.opened = date
        save()
    }

    func added(_ app: Installed) -> Date? { entries[app.bundle]?.added }

    func lastUse(_ app: Installed) -> Date? {
        guard let opened = entries[app.bundle]?.opened else { return app.lastUsed }
        return max(opened, app.lastUsed ?? .distantPast)
    }

    func sections(_ catalog: [Installed], layout: Layout, preferences: Preferences, now: Date)
        -> (recent: [String], suggestions: [String]) {
        let day: TimeInterval = 86_400
        let recentCutoff = now.addingTimeInterval(-Double(preferences.recentDays) * day)
        let rareCutoff = now.addingTimeInterval(-Double(preferences.rareDays) * day)
        let favorites = Set(layout.favorites ?? [])
        var hidden = Set<String>()
        var pending = layout.contents[Layout.rare] ?? []
        while let id = pending.popLast() {
            if hidden.insert(id).inserted, let children = layout.contents[id] { pending += children }
        }
        var recent: [(String, Date)] = []
        var suggestions: [(String, Date)] = []
        for app in catalog where !hidden.contains(app.id) {
            let date = added(app)
            if let date, date >= recentCutoff && date <= now {
                recent.append((app.id, date))
            } else if !favorites.contains(app.id), (date ?? .distantPast) <= rareCutoff,
                      let used = lastUse(app), used <= rareCutoff {
                suggestions.append((app.id, used))
            }
        }
        // Stable sorting preserves localized name order for equal timestamps.
        return (recent.sorted { $0.1 > $1.1 }.map(\.0), suggestions.sorted { $0.1 < $1.1 }.map(\.0))
    }
}
