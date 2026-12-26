import Foundation
import Darwin
import os

// Keep the private ABI and its callbacks out of the launcher. If a future OS changes the
// driver, the launcher can still start, display an error and turn this feature off.
private typealias Device = UnsafeRawPointer
private typealias FrameHandler = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Void
private struct Driver {
    let list: @convention(c) () -> Unmanaged<CFArray>?
    let dimensions: @convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
    let register: @convention(c) (Device, FrameHandler) -> Void
    let unregister: @convention(c) (Device, FrameHandler) -> Void
    let start: @convention(c) (Device, Int32) -> Int32
    let stop: @convention(c) (Device) -> Int32
    let running: @convention(c) (Device) -> Bool

    init?() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let library = dlopen(path, RTLD_NOW | RTLD_LOCAL),
              let devices = dlsym(library, "MTDeviceCreateList"),
              let size = dlsym(library, "MTDeviceGetSensorSurfaceDimensions"),
              let attach = dlsym(library, "MTRegisterContactFrameCallback"),
              let detach = dlsym(library, "MTUnregisterContactFrameCallback"),
              let open = dlsym(library, "MTDeviceStart"),
              let close = dlsym(library, "MTDeviceStop"),
              let active = dlsym(library, "MTDeviceIsRunning") else { return nil }
        list = unsafeBitCast(devices, to: type(of: list))
        dimensions = unsafeBitCast(size, to: type(of: dimensions))
        register = unsafeBitCast(attach, to: type(of: register))
        unregister = unsafeBitCast(detach, to: type(of: unregister))
        start = unsafeBitCast(open, to: type(of: start))
        stop = unsafeBitCast(close, to: type(of: stop))
        running = unsafeBitCast(active, to: type(of: running))
    }
}

private func send(_ signal: TrackpadSignal) {
    var byte = signal.byte
    if Darwin.write(STDOUT_FILENO, &byte, 1) != 1 { _exit(0) }
}

private struct Surfaces {
    var pads: [UInt: TrackpadSurface] = [:]
    var owner: UInt?
    var ready = false

    mutating func receive(_ device: UInt, _ buffer: UnsafeRawPointer?, _ count: Int32, _ time: Double) {
        guard ready, let signal = pads[device]?.receive(buffer, count: count, time: time) else { return }
        guard owner == nil || owner == device else { return }
        owner = signal == .ended ? nil : device
        send(signal)
    }
}

private let surfaces = OSAllocatedUnfairLock(initialState: Surfaces())
private let frame: FrameHandler = { device, buffer, count, time, _ in
    guard let device else { return }
    // The borrowed driver buffer is only valid for this synchronous callback.
    surfaces.withLockUnchecked { $0.receive(UInt(bitPattern: device), buffer, count, time) }
}

@main
struct TrackpadReader {
    static func main() {
        // This is a private pipe protocol. Exit when the parent goes away, including
        // abnormal termination. There is no daemon, background item or login registration.
        guard CommandLine.arguments.dropFirst() == ["--listen"],
              isatty(STDIN_FILENO) == 0, isatty(STDOUT_FILENO) == 0 else { return }
        signal(SIGPIPE, SIG_IGN)
        #if TRACKPAD_FIXTURE
        // Only the isolated window-test bundle uses this reader. It opens no devices.
        TrackpadFrames.run(send: send)
        #else
        guard let driver = Driver() else { send(.unavailable); return }
        guard let list = driver.list()?.takeRetainedValue() else { send(.noTrackpad); return }
        var active: [Device] = []
        var failed = false
        defer {
            surfaces.withLock { $0.ready = false }
            for device in active {
                driver.unregister(device, frame)
                _ = driver.stop(device)
            }
            withExtendedLifetime(list) {}
        }
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            var width: Int32 = 0, height: Int32 = 0
            guard driver.dimensions(device, &width, &height) == 0,
                  let surface = TrackpadSurface(width: width, height: height) else { continue }
            driver.register(device, frame)
            _ = driver.start(device, 0)
            guard driver.running(device) else {
                driver.unregister(device, frame)
                failed = true
                continue
            }
            let key = UInt(bitPattern: device)
            surfaces.withLock { $0.pads[key] = surface }
            active.append(device)
        }
        guard !active.isEmpty else { send(failed ? .unavailable : .noTrackpad); return }
        let parent = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
        parent.setEventHandler { CFRunLoopStop(CFRunLoopGetMain()) }
        parent.activate()
        defer { parent.cancel() }
        send(.ready)
        surfaces.withLock { $0.ready = true }
        CFRunLoopRun()
        #endif
    }
}
