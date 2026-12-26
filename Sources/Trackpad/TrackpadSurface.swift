import Foundation

struct TrackpadSurface {
    private let size: SIMD2<Double>
    private var recognizer = PinchRecognizer()

    init?(width: Int32, height: Int32) {
        // Hundredths of a millimetre. Exclude mice, Touch Bars and unknown dimensions.
        guard (7_000...22_000).contains(width), (4_000...16_000).contains(height),
              width > height, width < height * 3 else { return nil }
        size = SIMD2(Double(width), Double(height)) / 100
    }

    mutating func receive(_ buffer: UnsafeRawPointer?, count: Int32, time: Double) -> TrackpadSignal? {
        // MultitouchSupport's 64-bit contact record is 96 bytes. Inspect only the path
        // identifier, contact phase, and normalized position. Never retain the buffer.
        if count < 4 && !recognizer.awaitingLift { return nil }
        guard count != 0 else { return recognizer.update([], at: time) }
        guard let buffer, (1...16).contains(count) else { return recognizer.interrupt() }
        var contacts: [PinchRecognizer.Contact] = []
        for offset in 0..<Int(count) {
            let item = buffer.advanced(by: offset * 96)
            let phase = item.loadUnaligned(fromByteOffset: 20, as: Int32.self)
            guard (0...7).contains(phase) else { return recognizer.interrupt() }
            guard phase == 3 || phase == 4 else { continue }
            let x = item.loadUnaligned(fromByteOffset: 32, as: Float.self)
            let y = item.loadUnaligned(fromByteOffset: 36, as: Float.self)
            guard (-0.05...1.05).contains(x), (-0.05...1.05).contains(y) else { return recognizer.interrupt() }
            let id = item.loadUnaligned(fromByteOffset: 16, as: Int32.self)
            contacts.append(.init(id: id, position: SIMD2(Double(x), Double(y)) * size))
        }
        return recognizer.update(contacts, at: time)
    }
}
