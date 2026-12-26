import AppKit
import SwiftUI
import Darwin

/// A separate executable. No personal layout, settings, app launches or network requests.
@main @MainActor
struct Performance {
    static func main() throws {
        if CommandLine.arguments.contains("--model") { try model(); return }
        if CommandLine.arguments.contains("--startup") { startup(); return }
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.accessory)
        app.finishLaunching()
        try interface()
    }

    private static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
    private static func report(_ label: String, _ times: [Double]) {
        let s = times.sorted()
        let median = (s[(s.count - 1) / 2] + s[s.count / 2]) * 0.5
        let p95 = s[Int(ceil(Double(s.count) * 0.95)) - 1]
        print(String(format: "%@ n=%d median=%.3f ms p95=%.3f ms", label, s.count, median, p95))
        fflush(stdout)
    }

    private static func measure(_ name: String, _ count: Int, _ run: (Int) throws -> Void) rethrows {
        var times = [Double]()
        for index in 0..<count {
            let start = now()
            try autoreleasepool { try run(index) }
            times.append(now() - start)
        }
        report(name, times)
    }

    private static func memory(_ label: String) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let size = Int(count)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: size) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        precondition(result == KERN_SUCCESS)
        print(String(format: "%@ footprint=%.2f MiB resident=%.2f MiB", label,
                     Double(info.phys_footprint) / 1048576, Double(info.resident_size) / 1048576))
        fflush(stdout)
    }

    private static let terms = ["p", "ph", "pho", "phot", "photo", "Photo 26", "Studio", "Stu",
                                "студ", "фото", "editor", "com.example.tool7", "work", "zzzz", "123", ""]
    private static func fixture(_ n: Int) -> [Installed] {
        (0..<n).map { i in
            let name = ["Studio", "Player", "Photo", "Editor", "Writer", "Tools"][i % 6] + " \(i)"
            let names = ["en": name, "ru": ["Студия", "Плеер", "Фото", "Редактор", "Текст", "Утилиты"][i % 6] + " \(i)",
                         "es": "Herramienta \(i)", "de": "Werkzeug \(i)"]
            return Installed(url: URL(fileURLWithPath: "/Applications/Sample/\(name).app"),
                             bundle: "com.example.tool\(i)", name: name, names: names)
        }
    }

    // Measure preparation of the model separately from AppKit, activation and
    // the time taken by the target application. Never launch an external app.
    private static func startup() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("apsio-start-\(UUID())")
        defer {
            AppDates.flush()
            CatalogCache.flush()
            try? FileManager.default.removeItem(at: root)
        }
        var prefs = Preferences()
        prefs.language = .en
        prefs.popularityDays = 7
        for n in [250, 1000] {
            let store = Store(directory: root.appendingPathComponent("\(n)"))
            var apps = fixture(n)
            let session = Session(store: store, catalog: apps, preferences: prefs) { _, done in done(true) }
            session.query = "p"
            let matches = session.items
            precondition(!matches.isEmpty)
            session.query = ""
            var search = [Double](), opened = [Double]()
            for i in 0..<24 {
                apps[1].lastUsed = Date(timeIntervalSince1970: Double(1000 + i))
                session.load(apps)
                let key = now()
                session.query = "p"
                search.append(now() - key)
                precondition(session.items == matches)
                session.query = ""
                let click = now()
                session.activate(apps[0].id)
                opened.append(now() - click)
                precondition(session.launchCount(apps[0].id) == i + 1)
            }
            report("model.\(n).firstKeyAfterDateChange", search)
            report("model.\(n).successfulLaunchCallback", opened)
        }
        measureCatalog(root: root, preferences: prefs)
    }

    private static func measureCatalog(root: URL, preferences: Preferences) {
        let store = Store(directory: root.appendingPathComponent("catalog"))
        let cache = CatalogCache(directory: root.appendingPathComponent("cache"))
        func scan() -> [Installed] { Catalog.scan(roots: [Catalog.roots[0], Catalog.roots[3]]) }
        let apps = scan()
        let initial = Session(store: store, catalog: apps, preferences: preferences, cache: cache) { _, _ in }
        CatalogCache.flush()
        AppDates.flush()
        let expected = initial.grid
        precondition(!expected.isEmpty)
        print("catalog.systemApps=\(apps.count)")
        measure("catalog.scanAndModel", 12) { _ in
            let live = Session(store: store, catalog: scan(), preferences: preferences) { _, _ in }
            precondition(live.grid == expected)
        }
        measure("catalog.previewAndModel", 12) { _ in
            let start = cache.start(in: store) { preconditionFailure("Expected a valid catalog preview") }
            let preview = Session(store: store, catalog: start.apps, preferences: preferences,
                                  cache: cache, previewLayout: start.previewLayout) { _, _ in }
            precondition(preview.grid == expected)
        }
    }

    private static func model() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("apsio-model-\(UUID())")
        defer { AppDates.flush(); try? FileManager.default.removeItem(at: root) }
        for n in [250, 1000] {
            let store = Store(directory: root.appendingPathComponent("\(n)"))
            let catalog = fixture(n)
            var layout = Layout.initial(catalog)
            for i in 0..<24 {
                let box = try layout.create("Work \(i)", in: Layout.home, items: [catalog[i].id])
                if i.isMultiple(of: 3) { try layout.create("Media \(i)", in: box) }
            }
            try store.save(layout)
            var prefs = Preferences()
            prefs.language = .en
            let s = Session(store: store, catalog: catalog, preferences: prefs) { _, _ in }
            var sum = 0
            measure("model.\(n).firstSearch", 1) { _ in s.query = terms[0] }
            s.query = ""
            measure("model.\(n).search", terms.count * 3) { i in
                s.query = terms[i % terms.count]
                sum += s.items.count
            }
            s.go(Session.all)
            measure("model.\(n).page", 96) { i in
                s.showPage(i % s.pageCount)
                sum += s.grid.count + s.items.count + s.pageCount
            }
            s.go(Layout.home)
            measure("model.\(n).hints32", 36) { _ in
                for id in s.grid { sum += s.pathTitle(id).utf8.count }
            }
            measure("model.\(n).edit", 32) { i in s.pin(catalog[i].id) }
            measure("model.\(n).refresh", 5) { _ in s.load(catalog) }
            let selected = catalog.suffix(48).map(\.id)
            var moving = layout
            try measure("model.\(n).move48", 12) { i in
                try moving.moveBatch(selected, to: i.isMultiple(of: 2) ? Layout.rare : Layout.home, at: .last)
            }
            precondition(moving == layout)
            try moving.validate()
            print("model.\(n) check=\(sum) favorites=\(s.favoriteIDs.count)")
        }
    }

    private static func interface() throws {
        let store = Store(directory: FileManager.default.temporaryDirectory.appendingPathComponent("apsio-perf-\(UUID())"))
        let suite = "local.projectresume.perf." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: store.directory)
            defaults.removePersistentDomain(forName: suite)
        }
        var prefs = Preferences()
        prefs.language = .en
        prefs.motion.speed = .off
        let start = now()
        let apps = autoreleasepool { Catalog.scan(roots: [Catalog.roots[0], Catalog.roots[3]]) }
        let scanned = now()
        let s = Session(store: store, catalog: apps, preferences: prefs) { _, _ in }
        let pointer = GridPointer()
        let checker = UpdateChecker(defaults: defaults)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: Theme.width, height: Theme.height),
                              styleMask: [.titled, .closable, .fullSizeContentView, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.animationBehavior = .none
        window.title = "Apsio Performance"
        let content = LauncherContent(window: window, session: s, pointer: pointer, updates: checker)
        autoreleasepool { content.prepare() }
        window.setContentSize(NSSize(width: Theme.width, height: Theme.height))
        window.center()
        // The profiler never takes focus. Each timed update includes layout and a layer commit.
        func render() {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
        }
        func settle(_ seconds: TimeInterval = 0.16) {
            let end = Date(timeIntervalSinceNow: seconds)
            while end.timeIntervalSinceNow > 0 {
                autoreleasepool { RunLoop.main.run(until: Date(timeIntervalSinceNow: min(0.05, seconds / 4))) }
            }
        }
        window.order(.below, relativeTo: 0)
        render()
        let first = now()
        print("system apps=\(apps.count) pages=\(s.pageCount) window=\(window.isVisible)")
        report("ui.scan", [scanned - start])
        report("ui.initial", [first - start])
        if CommandLine.arguments.contains("--open") {
            // Focus-independent reopen timing, including the SwiftUI layout and layer commit.
            func reopen(_ label: String) {
                settle(0.35)
                var elapsed: [Double] = []
                for _ in 0..<24 {
                    window.orderOut(nil)
                    content.scheduleTrim()
                    settle(0.03)
                    let t = now()
                    autoreleasepool {
                        s.reset(checkForUpdates: true)
                        content.prepare()
                        window.order(.below, relativeTo: 0)
                        render()
                    }
                    elapsed.append(now() - t)
                    settle(0.03)
                }
                precondition(s.atHome && window.isVisible && content.installed)
                report(label, elapsed)
            }
            reopen("ui.open.plain")
            s.preferences.compactHeader = true
            s.editBoard(.group)
            s.boardDraft?.name = "Studio"
            s.saveBoardEditor()
            guard let group = s.homePage?.groups.first?.id, let app = apps.first else { fatalError("Missing test group") }
            s.addHomeShortcut(app, group: group)
            s.clearSelection()
            precondition(s.hasHomeContent)
            render()
            reopen("ui.open.group")
            s.toggleWidget(.week)
            render()
            reopen("ui.open.widget")
            memory("ui.open.end")
            window.close()
            print("Open profile OK")
            return
        }
        // Give the transient AppKit/Metal startup allocations time to settle on both builds.
        settle(1.3)
        memory("ui.home")
        let pages = s.pageCount
        precondition(pages > 1)
        measure("ui.page.first", pages) { i in s.showPage((i + 1) % pages); render() }
        settle()
        memory("ui.browsed")
        measure("ui.page.warm", pages * 5) { i in s.showPage((i + 1) % pages); render() }
        measure("ui.arrow", 24) { _ in s.navigate(1); render() }
        let queries = ["s", "sa", "saf", "safa", "safar", "safari", "", "p", "ph", "pho", "phot", "photo", ""]
        measure("ui.typing", queries.count * 2) { i in s.query = queries[i % queries.count]; render() }
        settle(1.2)
        memory("ui.used")
        measure("ui.reopen", 8) { _ in
            window.orderOut(nil)
            content.scheduleTrim()
            s.reset(checkForUpdates: true)
            content.prepare()
            window.order(.below, relativeTo: 0)
            render()
        }
        settle()
        precondition(s.grid.first.map { pointer.frames[.center($0)] != nil } == true && s.atHome)
        memory("ui.reopened")
        // Exercise repeated transitions with a run-loop turn between pages. Live UI state
        // should be bounded by the current grid and caches, not the number of page visits.
        for batch in 1...2 {
            for i in 0..<(pages * 8) {
                autoreleasepool {
                    s.showPage((i + 1) % pages)
                    render()
                }
                settle(0.01)
            }
            settle(0.35)
            memory("ui.cycle\(batch)")
        }
        window.orderOut(nil)
        content.scheduleTrim()
        settle(1.2)
        precondition(content.installed)
        memory("ui.hidden")
        settle(14.5)
        precondition(content.installed)
        memory("ui.idle")
        measure("ui.afterIdle", 1) { _ in
            s.reset(checkForUpdates: true)
            content.prepare()
            window.order(.below, relativeTo: 0)
            render()
        }
        settle()
        precondition(window.isVisible && s.grid.first.map { pointer.frames[.center($0)] != nil } == true && s.atHome)
        memory("ui.resumed")
        window.orderOut(nil)
        content.handleMemoryPressure()
        settle(0.7)
        precondition(!content.installed && pointer.frames.isEmpty)
        memory("ui.pressureHandler")
        window.close()
        print("Profile OK")
    }
}
