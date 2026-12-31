import Foundation

/// Search keys are independent of the layout. Moving an icon never reindexes the catalog.
final class SearchIndex {
    /// Map physical keys, not sounds. Never change the field editor, the current
    /// input source, pasted URLs or strings that mix alphabets.
    struct Alternate: Equatable {
        let text: String
        let direction: String

        private static let latin = Array("qwertyuiop[]asdfghjkl;'zxcvbnm,.")
        private static let russian = Array("йцукенгшщзхъфывапролджэячсмитьбю")
        private static let toRussian = Dictionary(uniqueKeysWithValues: zip(latin, russian))
        private static let toLatin = Dictionary(uniqueKeysWithValues: zip(russian, latin))

        init?(_ query: String) {
            guard query.utf8.count <= 256, query.count >= 2 else { return nil }
            let source = query.lowercased()
            guard let first = source.first(where: \.isLetter) else { return nil }
            let fromRussian = Self.toLatin[first] != nil
            let map = fromRussian ? Self.toLatin : Self.toRussian
            var result = ""
            for key in source {
                if let replacement = map[key] {
                    result.append(replacement)
                } else if key == " " || key == "-" || (key.isASCII && key.isNumber) {
                    result.append(key)
                } else {
                    return nil
                }
            }
            text = result
            direction = fromRussian ? "RU → EN" : "EN → RU"
        }
    }

    struct Results {
        var ids: [String] = []
        var alternate: Alternate?
        var corrected: Set<String> = []

        func correction(for id: String?) -> Alternate? {
            guard let id, corrected.contains(id) else { return nil }
            return alternate
        }
    }

    fileprivate struct Key {
        let original: String
        let folded: String
        private let bytes: UInt64

        init(_ text: String) {
            original = text
            folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            // A literal substring can only contain bytes found in the name.
            // Collisions in this 64-bit mask just fall through to the full match.
            bytes = folded.utf8.reduce(0) { $0 | (1 &<< $1) }
        }

        func rank(_ term: Key, prefix: Bool) -> Rank {
            guard bytes & term.bytes == term.bytes,
                  folded.range(of: term.folded, options: .literal) != nil else { return .miss }
            // An unaccented query can find an accented name without outranking the exact spelling.
            if folded == term.folded && original.localizedCaseInsensitiveCompare(term.original) == .orderedSame {
                return .exact
            }
            if prefix && folded.hasPrefix(term.folded) &&
                original.range(of: term.original, options: [.anchored, .caseInsensitive]) != nil {
                return .prefix
            }
            return .partial
        }
    }

    fileprivate enum Rank: Int { case miss, partial, prefix, keyword, exact }

    private struct Entry {
        let id: String
        let primary: Key
        let alias: Key
        let alternatives: [Key]
        let keywords: [Key]
        let bundle: String

        init(_ app: Installed, aliases: [String]) {
            id = app.id
            primary = Key(app.name)
            alias = app.englishName == app.name ? primary : Key(app.englishName)
            var seen: Set<String> = [app.name]
            alternatives = app.names.values.compactMap { seen.insert($0).inserted ? Key($0) : nil }
            bundle = app.bundle.lowercased()
            let builtIn = SearchIndex.commonNames[app.bundle.lowercased()] ??
                SearchIndex.byName[app.englishName.lowercased()] ?? []
            keywords = (aliases + builtIn).filter { seen.insert($0).inserted }.map(Key.init)
        }

        func rank(_ term: Key, english: Key, identifier: String?) -> Rank {
            var result = primary.rank(term, prefix: true)
            if result == .exact { return result }
            if alias.original != primary.original || english.original != term.original {
                let other = alias.rank(english, prefix: true)
                if other == .exact { return other }
                if other.rawValue > result.rawValue { result = other }
            }
            // Alternate localizations can be exact matches, but only the display name and
            // the English file name qualify for prefix priority.
            for name in alternatives {
                if result != .miss && name.folded != term.folded { continue }
                switch name.rank(term, prefix: false) {
                case .exact: return .exact
                case .partial where result == .miss: result = .partial
                default: break
                }
            }
            // A short prefix of a synonym must not crowd out the real names.
            if !keywords.isEmpty && term.folded.count >= 2 {
                for keyword in keywords {
                    switch keyword.rank(term, prefix: true) {
                    case .exact: return .keyword
                    case .prefix where result == .miss && term.folded.count >= 3: result = .partial
                    default: break
                    }
                }
            } else if keywords.contains(where: { $0.folded == term.folded }) { return .keyword }
            if result == .miss, let identifier, bundle.range(of: identifier, options: .literal) != nil { return .partial }
            return result
        }
    }

    /// Index visible Home and board links once, outside the per-keystroke search path.
    struct Website {
        let id: String
        fileprivate let title: Key
        fileprivate let host: Key

        init(id: String, title: String, host: String) {
            self.id = id
            self.title = Key(title)
            self.host = Key(host)
        }
    }

    private let entries: [Entry]
    private var order: [Int]

    init(_ apps: [Installed], aliases: [String: [String]] = [:],
         frequency: (Installed) -> Int = { $0.useCount }) {
        entries = apps.map { Entry($0, aliases: aliases[$0.id] ?? []) }
        order = Self.ranked(apps.map(frequency))
    }

    // Visit apps in frequency order once per query. Each match tier retains
    // that order, with the original localized catalog order breaking ties.
    private static func ranked(_ counts: [Int]) -> [Int] {
        counts.indices.sorted { counts[$0] > counts[$1] }
    }

    func updateFrequency(_ frequency: (String) -> Int) {
        order = Self.ranked(entries.map { frequency($0.id) })
    }

    static let commonNames: [String: [String]] = [
        "com.apple.safari": ["браузер", "сафари", "browser", "navegador"],
        "com.apple.finder": ["файлы", "файндер", "files", "archivos", "dateien"],
        "com.apple.mail": ["почта", "email", "correo"],
        "com.apple.systempreferences": ["системные", "параметры", "settings", "einstellungen", "ajustes"],
        "com.apple.terminal": ["терминал", "shell"],
        "com.apple.ical": ["календарь", "agenda"],
        "com.adobe.photoshop": ["фотошоп", "photoshop", "ps"],
        "com.google.chrome": ["хром", "гугл хром"],
        "org.mozilla.firefox": ["лиса", "фаерфокс"],
        "com.microsoft.vscode": ["вскод", "код", "vscode", "vs code"]
    ]
    static let byName: [String: [String]] = [
        "dropterm": ["консоль", "дроптерм", "console", "konsole", "consola"],
        "telegram": ["телеграм", "телега", "тг", "tg"],
        "whatsapp": ["ватсап", "вотсап"]
    ]

    func results(for text: String, folders: [String], label: (String) -> String,
                 websites: [Website] = []) -> Results {
        let term = Key(text)
        // The period is the Russian ю key ("k.lb" → "люди"). Only suppress
        // conversion when the dotted query actually matches a host or bundle.
        let identifier = text.lowercased()
        let address = text.contains(".") && (
            websites.contains { $0.host.folded.contains(term.folded) } ||
            entries.contains { $0.bundle.contains(identifier) }
        )
        var result = Results(alternate: address ? nil : Alternate(text))
        let other = result.alternate.map { Key($0.text) }
        let alias = text.replacingOccurrences(of: "colour", with: "color", options: .caseInsensitive)
        let english = alias == text ? term : Key(alias)
        var synonyms: [String] = [], prefix: [String] = [], partial: [String] = []
        var correctedSynonyms: [String] = []
        var correctedExact: [String] = [], correctedPrefix: [String] = [], correctedPartial: [String] = []
        // Literal names and prefixes win. A corrected prefix outranks a coincidental
        // substring ("аш" → Finder before "Домашние"). Emit each item only once.
        func add(_ id: String, _ match: Rank, alternate: (Key) -> Rank) {
            if match == .exact { result.ids.append(id); return }
            // An alias must not shadow a real application with this exact name.
            if match == .keyword { synonyms.append(id); return }
            if match == .prefix { prefix.append(id); return }
            let fallback = other.map(alternate) ?? .miss
            switch fallback {
            case .exact: correctedExact.append(id)
            case .keyword: correctedSynonyms.append(id)
            case .prefix: correctedPrefix.append(id)
            case .partial where match == .miss: correctedPartial.append(id)
            default:
                if match == .partial { partial.append(id) }
                return
            }
            result.corrected.insert(id)
        }
        for index in order {
            let entry = entries[index]
            add(entry.id, entry.rank(term, english: english, identifier: identifier)) {
                entry.rank($0, english: $0, identifier: nil)
            }
        }
        for id in folders {
            let name = Key(label(id))
            add(id, name.rank(term, prefix: true)) { name.rank($0, prefix: true) }
        }
        for site in websites {
            func rank(_ key: Key) -> Rank {
                let name = site.title.rank(key, prefix: true)
                let host = site.host.rank(key, prefix: true)
                return name.rawValue >= host.rawValue ? name : host
            }
            add(site.id, rank(term), alternate: rank)
        }
        result.ids.append(contentsOf: synonyms)
        result.ids.append(contentsOf: prefix)
        result.ids.append(contentsOf: correctedExact)
        result.ids.append(contentsOf: correctedSynonyms)
        result.ids.append(contentsOf: correctedPrefix)
        result.ids.append(contentsOf: partial)
        result.ids.append(contentsOf: correctedPartial)
        return result
    }
}
