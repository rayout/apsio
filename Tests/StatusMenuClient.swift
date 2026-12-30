import AppKit
import ApplicationServices

// Exercise only our own hidden WindowTests child. No prompt, mouse events or menu commands.
@main
struct StatusMenuClient {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ text: String) { description = text }
    }

    static func attribute<T>(_ item: AXUIElement, _ name: String) throws -> T {
        var result: CFTypeRef?
        let code = AXUIElementCopyAttributeValue(item, name as CFString, &result)
        guard code == .success, let value = result as? T else { throw Failure("\(name) failed (\(code.rawValue))") }
        return value
    }

    static func showMenu(of pid: pid_t) throws {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        let bar: AXUIElement = try attribute(app, "AXExtrasMenuBar")
        let extras: [AXUIElement] = try attribute(bar, "AXChildren")
        guard extras.count == 1, let extra = extras.first,
              try attribute(extra, "AXRole") as String == "AXMenuBarItem",
              try attribute(extra, "AXSubrole") as String == "AXMenuExtra",
              try attribute(extra, "AXDescription") as String == "Apsio",
              try attribute(extra, "AXIdentifier") as String == "local.projectresume.launcher.statusItem" else {
            throw Failure("Expected one Apsio status item")
        }
        var actions: CFArray?
        guard AXUIElementCopyActionNames(extra, &actions) == .success, let names = actions as? [String],
              Set(names) == ["AXPress", "AXShowMenu"] else { throw Failure("Missing or unexpected actions") }
        let children: [AXUIElement] = try attribute(extra, "AXChildren")
        guard children.count == 1, let menu = children.first, try attribute(menu, "AXRole") as String == "AXMenu" else {
            throw Failure("No persistent AXMenu before opening")
        }
        let rows: [AXUIElement] = try attribute(menu, "AXChildren")
        let titles: [String] = try rows.map { try attribute($0, "AXTitle") }
        guard titles == ["Показать Apsio", "Настройки…", "", "Завершить Apsio"] else {
            throw Failure("Wrong AXMenu items \(titles)")
        }
        print("✓ Separate client found AXPress, AXShowMenu and the localized menu")
        let result = AXUIElementPerformAction(extra, "AXShowMenu" as CFString)
        guard result == .success else { throw Failure("AXShowMenu failed (\(result.rawValue))") }
        print("✓ AXShowMenu returned success")
    }

    static func run() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        let bundle = dir.appendingPathComponent("WindowTests.app")
        guard let app = Bundle(url: bundle), app.bundleIdentifier == "local.projectresume.launcher.windowtests",
              let executable = app.executableURL else { throw Failure("Missing test bundle") }
        let host = Process()
        host.executableURL = executable
        let external = AXIsProcessTrusted()
        host.arguments = ["--start-hidden", "--status-menu-window"] + (external ? [] : ["--self-check"])
        let log = dir.appendingPathComponent("status-menu.log")
        try Data().write(to: log)
        let out = try FileHandle(forWritingTo: log)
        defer { try? out.close() }
        host.standardOutput = out
        try host.run()
        defer { if host.isRunning { host.terminate() } }
        let deadline = Date().addingTimeInterval(15)
        var sent = false
        while host.isRunning && Date() < deadline {
            if external, !sent, (try String(contentsOf: log, encoding: .utf8)).contains("Status menu ready") {
                try showMenu(of: host.processIdentifier)
                sent = true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.04))
        }
        let output = try String(contentsOf: log, encoding: .utf8)
        print(output, terminator: "")
        guard !host.isRunning, host.terminationStatus == 0, output.contains("Status menu OK"), sent == external else {
            throw Failure("Status menu test did not finish")
        }
        if !external { print("External AX client skipped (no existing access). Tested the in-process action only.") }
    }

    static func main() {
        do { try run() } catch { print(error); exit(1) }
    }
}
