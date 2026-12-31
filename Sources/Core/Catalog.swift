import CoreServices
import Foundation
import os

struct Installed: Identifiable, Equatable, Sendable {
    let url: URL
    let bundle: String
    var name: String
    var names: [String: String]
    var added: Date?
    var lastUsed: Date?
    // macOS may omit this value. Never persist it in the layout or catalog cache.
    var useCount: Int = 0
    let id: String
    let englishName: String

    init(url: URL, bundle: String, name: String, names: [String: String] = [:],
         added: Date? = nil, lastUsed: Date? = nil) {
        self.url = url
        self.bundle = bundle
        self.name = name
        self.names = names
        self.added = added
        self.lastUsed = lastUsed
        id = "app:" + url.path
        englishName = url.deletingPathExtension().lastPathComponent
    }

    func hasSameSearchKeys(as other: Installed) -> Bool {
        id == other.id && bundle == other.bundle && name == other.name &&
            englishName == other.englishName && names == other.names
    }
}

enum Catalog {
    static let roots = [
        URL(fileURLWithPath: "/System/Applications"),
        URL(fileURLWithPath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        URL(fileURLWithPath: "/System/Library/CoreServices/Applications")
    ]

    static func localized(_ apps: [Installed], for language: Language) -> [Installed] {
        let code = language.resolved.rawValue
        let locale = Locale(identifier: code)
        return apps.map { app in
            var translated = app
            translated.name = app.names[code] ?? app.name
            return translated
        }.sorted {
            let order = $0.name.compare($1.name, options: [.caseInsensitive, .numeric], locale: locale)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    // Only scan application folders. Never descend into an app's Contents, plug-ins or helpers.
    static func scan(roots: [URL] = roots, includeFinder: Bool = true) -> [Installed] {
        let fm = FileManager.default
        var candidates: [URL] = []
        for root in roots {
            guard let entries = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                              options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                              errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in entries {
                if url.pathExtension.lowercased() == "app" {
                    entries.skipDescendants()
                    candidates.append(url)
                } else if entries.level >= 5 {
                    entries.skipDescendants()
                }
            }
        }
        if includeFinder {
            candidates.append(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
            // Safari is a hidden system link on recent versions of macOS.
            candidates.append(URL(fileURLWithPath: "/Applications/Safari.app"))
        }
        // Metadata and localization can block in LaunchServices and Spotlight. Keep the
        // number of readers bounded, and preserve enumeration order for duplicate links.
        let urls = candidates
        let workers = min(4, max(1, (urls.count + 15) / 16))
        let systemLanguage = Language.system.resolved
        let slots = OSAllocatedUnfairLock(initialState: [Installed?](repeating: nil, count: urls.count))
        DispatchQueue.concurrentPerform(iterations: workers) { worker in
            for index in stride(from: worker, to: urls.count, by: workers) {
                let app = autoreleasepool { inspect(urls[index], systemLanguage: systemLanguage) }
                slots.withLock { $0[index] = app }
            }
        }
        var results = [String: Installed]()
        for case let app? in slots.withLock({ $0 }) where results[app.id] == nil {
            results[app.id] = app
        }
        return results.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    private static let languages = Language.allCases.filter { $0 != .system }.map {
        ($0, Locale.Language(identifier: $0.rawValue))
    }
    private static let usageKeys = [kMDItemLastUsedDate as String, "kMDItemUseCount"] as CFArray

    private static func inspect(_ candidate: URL, systemLanguage: Language) -> Installed? {
        let fm = FileManager.default
        let url = candidate.standardizedFileURL.resolvingSymlinksInPath()
        guard url.pathExtension.lowercased() == "app",
              let info = Bundle(url: url), let identifier = info.bundleIdentifier,
              !identifier.hasPrefix("local.projectresume.launcher"),
              (info.infoDictionary?["LSBackgroundOnly"] as? NSNumber)?.boolValue != true,
              let executable = info.executableURL, fm.isExecutableFile(atPath: executable.path)
        else { return nil }
        let display = fm.displayName(atPath: candidate.path)
        let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
        var app = Installed(url: url, bundle: identifier, name: name)
        let dates = try? candidate.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
        app.added = dates?.addedToDirectoryDate ?? dates?.creationDate
        if let item = MDItemCreateWithURL(nil, url as CFURL) {
            let metadata = MDItemCopyAttributes(item, usageKeys) as? [String: Any]
            app.lastUsed = metadata?[kMDItemLastUsedDate as String] as? Date
            app.useCount = max(0, (metadata?["kMDItemUseCount"] as? NSNumber)?.intValue ?? 0)
        }
        if #available(macOS 15.4, *) {
            for (language, locale) in languages {
                let fallback = language == .en || language != systemLanguage ? app.englishName : name
                let localized = info.localizedString(forKey: "CFBundleDisplayName", value: fallback, table: "InfoPlist",
                                                     localizations: [locale])
                app.names[language.rawValue] = localized.isEmpty ? fallback : localized
            }
        }
        return app
    }
}
