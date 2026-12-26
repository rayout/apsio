/// The optional reader sends one byte per change. No identifiers, coordinates or timestamps
/// leave that process. Stage 16 commits a gesture. Later stages drive the reveal animation.
enum TrackpadSignal: Equatable {
    enum Direction { case pinch, spread }
    static let threshold = 16
    static let steps = 24

    case ready, noTrackpad, unavailable, ended
    case movement(Direction, Int)

    var byte: UInt8 {
        switch self {
        case .ready: return 1
        case .noTrackpad: return 2
        case .unavailable: return 3
        case .ended: return 4
        case let .movement(direction, stage):
            precondition((1...Self.steps).contains(stage))
            return UInt8((direction == .pinch ? 32 : 64) + stage)
        }
    }

    init?(byte: UInt8) {
        switch Int(byte) {
        case 1: self = .ready
        case 2: self = .noTrackpad
        case 3: self = .unavailable
        case 4: self = .ended
        case 33...(32 + Self.steps): self = .movement(.pinch, Int(byte) - 32)
        case 65...(64 + Self.steps): self = .movement(.spread, Int(byte) - 64)
        default: return nil
        }
    }
}

enum TrackpadStatus: Equatable {
    case off, starting, ready, noTrackpad, unavailable
}
