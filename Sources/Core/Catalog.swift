import Foundation

struct Installed: Identifiable, Equatable, Sendable {
    let url: URL
    let bundle: String
    var name: String
    var names: [String: String] = [:]
    var added: Date? = nil
    var id: String { "app:" + url.path }
    var englishName: String { url.deletingPathExtension().lastPathComponent }

    func matches(_ query: String, english: String) -> Bool {
        name.localizedStandardContains(query) ||
        englishName.localizedStandardContains(english) ||
        bundle.localizedCaseInsensitiveContains(query) ||
        names.values.contains { $0.localizedStandardContains(query) }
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
        var results = [String: Installed]()
        let systemLanguage = Language.system.resolved
        func add(_ candidate: URL) {
            let url = candidate.standardizedFileURL.resolvingSymlinksInPath()
            guard results[url.path] == nil, url.pathExtension.lowercased() == "app",
                  let info = Bundle(url: url), let identifier = info.bundleIdentifier,
                  !identifier.hasPrefix("local.projectresume.launcher"),
                  (info.infoDictionary?["LSBackgroundOnly"] as? NSNumber)?.boolValue != true,
                  let executable = info.executableURL, fm.isExecutableFile(atPath: executable.path)
            else { return }
            let display = fm.displayName(atPath: candidate.path)
            let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
            var app = Installed(url: url, bundle: identifier, name: name)
            let dates = try? candidate.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
            app.added = dates?.addedToDirectoryDate ?? dates?.creationDate
            if #available(macOS 15.4, *) {
                for language in Language.allCases where language != .system {
                    let fallback = language == .en || language != systemLanguage ? app.englishName : name
                    let localized = info.localizedString(forKey: "CFBundleDisplayName", value: fallback, table: "InfoPlist",
                                                         localizations: [Locale.Language(identifier: language.rawValue)])
                    app.names[language.rawValue] = localized.isEmpty ? fallback : localized
                }
            }
            results[url.path] = app
        }
        for root in roots {
            guard let entries = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                              options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                              errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in entries {
                if url.pathExtension.lowercased() == "app" {
                    entries.skipDescendants()
                    add(url)
                } else if entries.level >= 5 {
                    entries.skipDescendants()
                }
            }
        }
        if includeFinder {
            add(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
            // Safari is a hidden system link on recent versions of macOS.
            add(URL(fileURLWithPath: "/Applications/Safari.app"))
        }
        return results.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}
