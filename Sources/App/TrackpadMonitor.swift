import AppKit

/// The helper owns the device handles. A failed, missing or incompatible reader must not
/// block launch or take the keyboard shortcut down with it.
@MainActor
final class TrackpadMonitor: NSObject {
    var statusChanged: (TrackpadStatus) -> Void = { _ in }
    var received: (TrackpadSignal) -> Void = { _ in }
    private var enabled = false
    private var suspended = Set<Notification.Name>()
    private var task: Process?
    private var parent: FileHandle?
    private var stream: DispatchSourceRead?
    private var startup: Task<Void, Never>?
    private var resume: Task<Void, Never>?
    private let events: [Notification.Name: Notification.Name] = [
        NSWorkspace.didWakeNotification: NSWorkspace.willSleepNotification,
        NSWorkspace.screensDidWakeNotification: NSWorkspace.screensDidSleepNotification,
        NSWorkspace.sessionDidBecomeActiveNotification: NSWorkspace.sessionDidResignActiveNotification
    ]

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        enabled = value
        let center = NSWorkspace.shared.notificationCenter
        if value {
            for name in Array(events.keys) + Array(events.values) {
                center.addObserver(self, selector: #selector(workspaceChanged), name: name, object: nil)
            }
            restart()
        } else {
            center.removeObserver(self)
            suspended.removeAll()
            stop(.off)
        }
    }

    @objc private func workspaceChanged(_ notification: Notification) {
        guard enabled else { return }
        if let began = events[notification.name] {
            suspended.remove(began)
            guard suspended.isEmpty else { return }
            resume?.cancel()
            resume = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                self?.restart()
            }
        } else {
            suspended.insert(notification.name)
            stop(.starting)
        }
    }

    func restart() {
        guard enabled, suspended.isEmpty else { return }
        stop(.starting)
        let child = Process()
        child.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ApsioTrackpad")
        child.arguments = ["--listen"]
        let input = Pipe(), output = Pipe()
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        do { try child.run() } catch { stop(.unavailable); return }
        task = child
        parent = input.fileHandleForWriting
        let file = output.fileHandleForReading
        let descriptor = file.fileDescriptor
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) != -1 else {
            stop(.unavailable)
            return
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        source.setEventHandler { [weak self, weak child] in
            guard let self, let child, self.task === child else { return }
            var buffer = [UInt8](repeating: 0, count: 128)
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count < 0 && (errno == EINTR || errno == EAGAIN) { return }
            guard count > 0 else { self.stop(.unavailable); return }
            for byte in buffer.prefix(count) {
                guard let signal = TrackpadSignal(byte: byte) else { self.stop(.unavailable); return }
                switch signal {
                case .ready:
                    self.startup?.cancel()
                    self.startup = nil
                    self.statusChanged(.ready)
                case .noTrackpad: self.stop(.noTrackpad); return
                case .unavailable: self.stop(.unavailable); return
                case .movement, .ended:
                    if self.startup == nil { self.received(signal) }
                }
            }
        }
        source.setCancelHandler { try? file.close() }
        stream = source
        startup = Task { [weak self, weak child] in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            if let self, let child, self.task === child { self.stop(.unavailable) }
        }
        source.activate()
    }

    private func stop(_ status: TrackpadStatus) {
        resume?.cancel()
        resume = nil
        startup?.cancel()
        startup = nil
        stream?.cancel()
        stream = nil
        try? parent?.close()
        parent = nil
        if let child = task {
            // EOF normally unregisters callbacks immediately. A hung driver should not keep
            // the device open or block the main thread while the user turns the option off.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if child.isRunning { child.terminate() }
            }
        }
        task = nil
        received(.ended)
        statusChanged(status)
    }

    #if WINDOW_TESTS
    var childPID: Int32? { task?.processIdentifier }
    func simulate(_ scales: [UInt8]) throws {
        guard let parent else { throw CocoaError(.fileNoSuchFile) }
        try parent.write(contentsOf: Data(scales))
    }
    #endif
}
