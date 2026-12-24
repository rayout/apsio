import Foundation

/// Search keys are independent of the layout. Moving an icon never reindexes the catalog.
struct SearchIndex {
    fileprivate struct Key {
        let original: String
        let folded: String

        init(_ text: String) {
            original = text
            folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        }

        func rank(_ term: Key, prefix: Bool) -> Rank {
            guard folded.range(of: term.folded, options: .literal) != nil else { return .miss }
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

    fileprivate enum Rank: Int { case miss, partial, prefix, exact }

    private struct Entry {
        let id: String
        let primary: Key
        let alias: Key
        let alternatives: [Key]
        let bundle: String

        init(_ app: Installed) {
            id = app.id
            primary = Key(app.name)
            alias = app.englishName == app.name ? primary : Key(app.englishName)
            var seen: Set<String> = [app.name]
            alternatives = app.names.values.compactMap { seen.insert($0).inserted ? Key($0) : nil }
            bundle = app.bundle.lowercased()
        }

        func rank(_ term: Key, english: Key, identifier: String) -> Rank {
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
            if result == .miss && bundle.range(of: identifier, options: .literal) != nil { return .partial }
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

    init(_ apps: [Installed]) { entries = apps.map(Entry.init) }

    func results(for text: String, folders: [String], label: (String) -> String,
                 websites: [Website] = []) -> [String] {
        let term = Key(text)
        let alias = text.replacingOccurrences(of: "colour", with: "color", options: .caseInsensitive)
        let english = alias == text ? term : Key(alias)
        let identifier = text.lowercased()
        var exact: [String] = [], prefix: [String] = [], partial: [String] = []
        func add(_ id: String, _ match: Rank) {
            switch match {
            case .exact: exact.append(id)
            case .prefix: prefix.append(id)
            case .partial: partial.append(id)
            case .miss: break
            }
        }
        for entry in entries {
            add(entry.id, entry.rank(term, english: english, identifier: identifier))
        }
        for id in folders { add(id, Key(label(id)).rank(term, prefix: true)) }
        for site in websites {
            let name = site.title.rank(term, prefix: true)
            let host = site.host.rank(term, prefix: true)
            add(site.id, name.rawValue >= host.rawValue ? name : host)
        }
        exact.append(contentsOf: prefix)
        exact.append(contentsOf: partial)
        return exact
    }
}
