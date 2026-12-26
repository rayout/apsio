import Foundation
import os

// Keep one entry per bundle, so replacing or moving a copy doesn't make it new.
// Only successful Apsio launches write a last-opened date. System dates stay in memory.
struct AppDates {
    static let recentsLimit = 4
    // Display-only suggestions, in a fixed order independent of the interface language.
    private static let starterBundles = [
        "com.apple.Safari", "com.apple.Notes", "com.apple.iCal", "com.apple.calculator",
        "com.apple.Preview", "com.apple.Music", "com.apple.Maps", "com.apple.TextEdit",
        "com.apple.mail", "com.apple.Photos"
    ]
    // Catalog resolves /Applications/Safari.app to a system volume on recent macOS releases.
    private static let safariLink = URL(fileURLWithPath: "/Applications/Safari.app")
    private static let safariPath = safariLink.resolvingSymlinksInPath().path

    private static func canSuggest(_ app: Installed) -> Bool {
        guard starterBundles.contains(app.bundle) else { return false }
        let path = app.url.path
        if path.hasPrefix("/System/Applications/") { return true }
        return app.bundle == "com.apple.Safari" && (path == safariLink.path || path == safariPath)
    }

    private struct Entry: Codable, Sendable {
        let added: Date?
        var opened: Date?
        // Distinguish two installed copies with the same bundle identifier.
        var openedID: String?
        var launches: [Date]?
    }

    private typealias Snapshot = [String: Entry]
    private static let writer = DispatchQueue(label: "Apsio.app-dates", qos: .utility)
    private let pending = OSAllocatedUnfairLock<Snapshot?>(initialState: nil)
    private let file: URL
    private var entries: [String: Entry]
    private var hasBaseline: Bool

    init(store: Store) {
        let url = store.directory.appendingPathComponent("app-dates.json")
        file = url
        let data = Self.writer.sync { try? Data(contentsOf: url) }
        let saved = data.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
        entries = saved ?? [:]
        hasBaseline = saved != nil
    }

    // Keep at most one waiting snapshot per session. In-memory history changes
    // immediately, even when a previous atomic write is still running.
    private func save() {
        let schedule = pending.withLock { next in
            let idle = next == nil
            next = entries
            return idle
        }
        guard schedule else { return }
        Self.writer.async { [pending, file] in
            let snapshot = pending.withLock { next -> Snapshot? in
                defer { next = nil }
                return next
            }
            guard let snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: file, options: .atomic)
        }
    }

    static func flush() { writer.sync {} }

    mutating func observe(_ apps: [Installed], now: Date) {
        var changed = pruneLaunches(at: now) || !hasBaseline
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

    mutating func opened(_ app: Installed, at date: Date, count: Bool = false, now: Date? = nil) {
        // A slower, earlier request can complete after a newer one. Keep the
        // most recent selection and count both successes at their request times.
        if entries[app.bundle] == nil { entries[app.bundle] = Entry(added: nil) }
        if (entries[app.bundle]?.opened ?? .distantPast) <= date {
            entries[app.bundle]?.opened = date
            entries[app.bundle]?.openedID = app.id
        }
        if count && !app.bundle.isEmpty {
            if entries[app.bundle]?.launches == nil { entries[app.bundle]?.launches = [] }
            entries[app.bundle]?.launches?.append(date)
        }
        _ = pruneLaunches(at: now ?? date)
        save()
    }

    // Keep an exact rolling window. The separate last-used value supports Rarely Used
    // but neither it nor Spotlight metadata can reconstruct a launch count.
    private mutating func pruneLaunches(at now: Date) -> Bool {
        let oldest = now.addingTimeInterval(-30 * 86_400)
        var changed = false
        for (bundle, entry) in entries {
            guard let dates = entry.launches, dates.contains(where: { $0 <= oldest || $0 > now }) else { continue }
            let kept = dates.filter { $0 > oldest && $0 <= now }
            entries[bundle]?.launches = kept.isEmpty ? nil : kept
            changed = true
        }
        return changed
    }

    func counts(days: Int, now: Date) -> [String: Int] {
        guard Preferences.popularityPeriods.contains(days) else { return [:] }
        let start = now.addingTimeInterval(-Double(days) * 86_400)
        return entries.compactMapValues { entry -> Int? in
            guard let dates = entry.launches else { return nil }
            let hits = dates.reduce(into: 0) { n, date in
                if date > start && date <= now { n += 1 }
            }
            return hits > 0 ? hits : nil
        }
    }

    func added(_ app: Installed) -> Date? { entries[app.bundle]?.added }

    func lastUse(_ app: Installed) -> Date? {
        guard let opened = entries[app.bundle]?.opened else { return app.lastUsed }
        return max(opened, app.lastUsed ?? .distantPast)
    }

    func sections(_ catalog: [Installed], layout: Layout, preferences: Preferences, now: Date)
        -> (recent: [String], suggestions: [String], lastOpened: [String], starters: [String]) {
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
        var opened: [(String, Date)] = []
        var starters: [String: String] = [:]
        // Older caches only know the bundle. Don't guess when several copies exist.
        var ambiguous = Set<String>()
        if preferences.showRecents {
            var seen = Set<String>()
            for app in catalog where !seen.insert(app.bundle).inserted { ambiguous.insert(app.bundle) }
        }
        for app in catalog where !hidden.contains(app.id) {
            if preferences.showRecents, !favorites.contains(app.id), !app.bundle.isEmpty {
                if let entry = entries[app.bundle], let stamp = entry.opened {
                    if stamp <= now, entry.openedID.map({ $0 == app.id }) ?? !ambiguous.contains(app.bundle) {
                        opened.append((app.id, stamp))
                    }
                } else if opened.count < Self.recentsLimit, !ambiguous.contains(app.bundle), Self.canSuggest(app) {
                    starters[app.bundle] = app.id
                }
            }
            let date = added(app)
            if let date, date >= recentCutoff && date <= now {
                recent.append((app.id, date))
            } else if !favorites.contains(app.id), (date ?? .distantPast) <= rareCutoff,
                      let used = lastUse(app), used <= rareCutoff {
                suggestions.append((app.id, used))
            }
        }
        // Stable sorting preserves localized name order for equal timestamps.
        let lastOpened = opened.sorted { $0.1 > $1.1 }.prefix(Self.recentsLimit).map(\.0)
        let remaining = Self.recentsLimit - lastOpened.count
        return (recent.sorted { $0.1 > $1.1 }.map(\.0),
                suggestions.sorted { $0.1 < $1.1 }.map(\.0),
                lastOpened, Array(Self.starterBundles.lazy.compactMap { starters[$0] }.prefix(remaining)))
    }
}
