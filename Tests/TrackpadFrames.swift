import Foundation

// Only linked into the standalone recognizer tests and the window-test helper.
// All points are artificial. No system events are posted or recorded.
enum TrackpadFrames {
    typealias Point = SIMD2<Double>
    static let hand: [Point] = [[-29,-28], [-11,7], [10,14], [30,7]]
    static func place(_ scale: Double) -> [Point] { hand.map { $0 * scale } }

    static func feed(_ pad: inout TrackpadSurface, _ points: [Point], at time: Double = 0,
                     ids: [Int32]? = nil, phase: Int32 = 4) -> TrackpadSignal? {
        var data = [UInt8](repeating: 0, count: points.count * 96)
        return data.withUnsafeMutableBytes { raw in
            for (index, point) in points.enumerated() {
                let base = index * 96
                raw.storeBytes(of: ids?[index] ?? Int32(index + 1), toByteOffset: base + 16, as: Int32.self)
                raw.storeBytes(of: phase, toByteOffset: base + 20, as: Int32.self)
                raw.storeBytes(of: Float(0.5 + point.x / 156), toByteOffset: base + 32, as: Float.self)
                raw.storeBytes(of: Float(0.5 + point.y / 96), toByteOffset: base + 36, as: Float.self)
            }
            return pad.receive(raw.baseAddress, count: Int32(points.count), time: time)
        }
    }

    #if TRACKPAD_FIXTURE
    static func run(send: (TrackpadSignal) -> Void) {
        var pad = TrackpadSurface(width: 15600, height: 9600)!
        send(.ready)
        var scale: UInt8 = 0
        while Darwin.read(STDIN_FILENO, &scale, 1) == 1 {
            if scale == 255 { return }
            if scale == 254 { send(.noTrackpad); return }
            let contacts = scale == 0 ? [] : place(Double(scale) / 100)
            if let event = feed(&pad, contacts) { send(event) }
        }
    }
    #endif
}
