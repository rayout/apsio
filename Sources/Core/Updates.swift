import Combine
import Foundation

/// Apsio publishes numeric tags, e.g. v0.4.1. Never open a URL supplied by the feed.
struct Release: Equatable {
    let tag: String
    let version: String
    private let numbers: [Int]

    init?(_ tag: String) {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count), parts.allSatisfy({ part in
            (1...9).contains(part.utf8.count) && (part.count == 1 || part.first != "0") &&
                part.utf8.allSatisfy { (48...57).contains($0) }
        }) else { return nil }
        self.tag = tag
        self.version = version
        numbers = parts.compactMap { Int($0) } + Array(repeating: 0, count: 3 - parts.count)
    }

    var page: URL { URL(string: "https://github.com/rayout/apsio/releases/tag/" + tag)! }

    // Serve summaries as static files, without consuming a second GitHub API request.
    // Only the validated numeric version can vary, never the host or repository.
    var notesURL: URL {
        URL(string: "https://raw.githubusercontent.com/rayout/apsio/main/ReleaseNotes/\(version).json")!
    }

    func isNewer(than installed: String) -> Bool {
        guard let local = Release(installed) else { return false }
        return local.numbers.lexicographicallyPrecedes(numbers)
    }

    static func decode(_ data: Data) throws -> Release {
        struct Response: Decodable {
            let tag_name: String
            let draft, prerelease: Bool
            let html_url: String
        }
        let item = try JSONDecoder().decode(Response.self, from: data)
        guard !item.draft, !item.prerelease, let release = Release(item.tag_name),
              item.html_url == release.page.absoluteString else { throw URLError(.cannotParseResponse) }
        return release
    }
}

/// One small, plain-text summary for all languages. The release page remains the source of full notes.
struct ReleaseNotes: Encodable, Equatable {
    let version: String
    let highlights: [String: [String]]

    static let languages: Set<String> = ["en", "ru", "de", "es"]
    static let byteLimit = 12 * 1024
    var complete: Bool { Set(highlights.keys) == Self.languages }

    static func decode(_ data: Data, for release: Release) -> ReleaseNotes? {
        guard data.count <= byteLimit,
              let notes = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              notes["version"] as? String == release.version,
              let translations = notes["highlights"] as? [String: Any] else { return nil }
        // A missing or malformed translation must not invalidate the other languages.
        var valid: [String: [String]] = [:]
        for language in languages {
            guard let lines = translations[language] as? [String], (1...3).contains(lines.count),
                  Set(lines).count == lines.count, lines.allSatisfy(validLine) else { continue }
            valid[language] = lines
        }
        return valid.isEmpty ? nil : Self(version: release.version, highlights: valid)
    }

    private static func validLine(_ line: String) -> Bool {
        (1...96).contains(line.count) && line.utf8.count <= 384 &&
        line == line.trimmingCharacters(in: .whitespacesAndNewlines) &&
        line.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }
}

enum GitHubReleases {
    private static let endpoint = URL(string: "https://api.github.com/repos/rayout/apsio/releases/latest")!

    struct RateLimit: Error {
        let reset: Date

        init?(_ response: HTTPURLResponse, now: Date = Date()) {
            guard [403, 429].contains(response.statusCode),
                  response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0",
                  let value = response.value(forHTTPHeaderField: "X-RateLimit-Reset"),
                  let seconds = Int(value) else { return nil }
            reset = Date(timeIntervalSince1970: TimeInterval(seconds))
            guard reset > now, reset.timeIntervalSince(now) <= 86_400 else { return nil }
        }
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func latest() async throws -> Release {
        let data = try await get(endpoint, accept: "application/vnd.github+json", limit: 512 * 1024)
        return try Release.decode(data)
    }

    static func notes(for release: Release) async throws -> Data {
        try await get(release.notesURL, accept: "application/json, text/plain",
                      limit: ReleaseNotes.byteLimit, timeout: 5)
    }

    private static func get(_ url: URL, accept: String, limit: Int, timeout: TimeInterval = 10) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = timeout + 5
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("Apsio", forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("*", forHTTPHeaderField: "Accept-Language")
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse, http.url == url else { throw URLError(.badServerResponse) }
        if let rateLimit = RateLimit(http) { throw rateLimit }
        guard http.statusCode == 200, http.expectedContentLength <= limit else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    enum Status: Equatable { case idle, checking, current, available, failed, rateLimited(Date) }

    let installed: String
    @Published private(set) var status: Status = .idle
    @Published private(set) var available: Release?
    @Published private(set) var notes: ReleaseNotes?
    @Published private(set) var lastChecked: Date?
    @Published private(set) var unread = false

    private let defaults: UserDefaults
    private let fetch: () async throws -> Release
    private let fetchNotes: (Release) async throws -> Data
    private var automatic = false
    private var timer: Task<Void, Never>?
    private var request: Task<Void, Never>?

    convenience init(defaults: UserDefaults) {
        self.init(defaults: defaults, fetch: GitHubReleases.latest, fetchNotes: GitHubReleases.notes)
    }

    init(defaults: UserDefaults,
         installed: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         fetch: @escaping () async throws -> Release,
         fetchNotes: @escaping (Release) async throws -> Data) {
        self.defaults = defaults
        self.installed = installed
        self.fetch = fetch
        self.fetchNotes = fetchNotes
        lastChecked = defaults.object(forKey: "releaseCheckedAt") as? Date
        if let tag = defaults.string(forKey: "releaseTag"), let release = Release(tag) {
            apply(release)
            status = available == nil ? .current : .available
            if available != nil, let data = defaults.data(forKey: "releaseNotes") {
                notes = ReleaseNotes.decode(data, for: release)
            }
        }
    }

    private func apply(_ release: Release) {
        available = release.isNewer(than: installed) ? release : nil
        if let notes, notes.version != available?.version {
            self.notes = nil
            defaults.removeObject(forKey: "releaseNotes")
        }
        unread = available != nil && defaults.string(forKey: "releaseSeen") != release.version
    }

    func highlights(in language: String) -> [String] {
        notes?.highlights[language] ?? []
    }

    func markSeen() {
        guard let available, unread else { return }
        defaults.set(available.version, forKey: "releaseSeen")
        unread = false
    }

    func setAutomatic(_ enabled: Bool) {
        guard automatic != enabled else { return }
        automatic = enabled
        if enabled {
            schedule()
        } else {
            timer?.cancel()
            request?.cancel()
            request = nil
            if status == .checking { status = available == nil ? .idle : .available }
        }
    }

    // Persist attempts, including failed ones, so relaunching offline cannot trigger a request loop.
    static func delay(since attempt: Date?, now: Date) -> TimeInterval {
        guard let attempt, attempt <= now else { return 0 }
        return max(0, 86_400 - now.timeIntervalSince(attempt))
    }

    private func schedule() {
        guard automatic, request == nil else { return }
        let delay = Self.delay(since: defaults.object(forKey: "releaseAttempt") as? Date, now: Date())
        if delay == 0 { checkNow(); return }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(60))
            if !Task.isCancelled { self?.checkNow() }
        }
    }

    func checkNow() {
        guard request == nil else { return }
        timer?.cancel()
        defaults.set(Date(), forKey: "releaseAttempt")
        status = .checking
        request = Task { [weak self, fetch, fetchNotes] in
            do {
                try Task.checkCancellation()
                let release = try await fetch()
                guard let self, !Task.isCancelled else { return }
                let date = Date()
                defaults.set(release.tag, forKey: "releaseTag")
                defaults.set(date, forKey: "releaseCheckedAt")
                lastChecked = date
                apply(release)
                // Make the update actionable immediately, even if its summary is missing or offline.
                if available != nil, notes?.complete != true,
                   let data = try? await fetchNotes(release), !Task.isCancelled,
                   let summary = ReleaseNotes.decode(data, for: release) {
                    notes = summary
                    defaults.set(try? JSONEncoder().encode(summary), forKey: "releaseNotes")
                }
                guard !Task.isCancelled else { return }
                status = available == nil ? .current : .available
            } catch {
                guard !Task.isCancelled else { return }
                if let limit = error as? GitHubReleases.RateLimit {
                    self?.status = .rateLimited(limit.reset)
                } else {
                    self?.status = .failed
                }
            }
            self?.request = nil
            self?.schedule()
        }
    }
}
