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

enum GitHubReleases {
    private static let endpoint = URL(string: "https://api.github.com/repos/rayout/apsio/releases/latest")!

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func latest() async throws -> Release {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: endpoint, timeoutInterval: 10)
        request.setValue("Apsio", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == endpoint, data.count <= 512 * 1024 else { throw URLError(.badServerResponse) }
        return try Release.decode(data)
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    enum Status { case idle, checking, current, available, failed }

    let installed: String
    @Published private(set) var status: Status = .idle
    @Published private(set) var available: Release?
    @Published private(set) var lastChecked: Date?
    @Published private(set) var unread = false

    private let defaults: UserDefaults
    private let fetch: () async throws -> Release
    private var automatic = false
    private var timer: Task<Void, Never>?
    private var request: Task<Void, Never>?

    init(defaults: UserDefaults,
         installed: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         fetch: @escaping () async throws -> Release = GitHubReleases.latest) {
        self.defaults = defaults
        self.installed = installed
        self.fetch = fetch
        lastChecked = defaults.object(forKey: "releaseCheckedAt") as? Date
        if let tag = defaults.string(forKey: "releaseTag"), let release = Release(tag) {
            apply(release)
        }
    }

    private func apply(_ release: Release) {
        available = release.isNewer(than: installed) ? release : nil
        status = available == nil ? .current : .available
        unread = available != nil && defaults.string(forKey: "releaseSeen") != release.version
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
        request = Task { [weak self, fetch] in
            do {
                try Task.checkCancellation()
                let release = try await fetch()
                guard let self, !Task.isCancelled else { return }
                let date = Date()
                defaults.set(release.tag, forKey: "releaseTag")
                defaults.set(date, forKey: "releaseCheckedAt")
                lastChecked = date
                apply(release)
            } catch {
                guard !Task.isCancelled else { return }
                self?.status = .failed
            }
            self?.request = nil
            self?.schedule()
        }
    }
}
