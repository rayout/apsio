import Foundation

@main
struct TrackpadTests {
    typealias Point = TrackpadFrames.Point
    typealias Direction = TrackpadSignal.Direction
    static let hand = TrackpadFrames.hand
    static let place = TrackpadFrames.place
    static let pinch = [1.0, 0.90, 0.80, 0.72, 0.60, 0.52].map(place)

    static func main() {
        AppsGestureTests.run()
        for byte in UInt8.min...UInt8.max {
            if let value = TrackpadSignal(byte: byte) { precondition(value.byte == byte) }
        }
        precondition(TrackpadSignal(byte: 0) == nil && TrackpadSignal(byte: 255) == nil)
        precondition(TrackpadSurface(width: 3500, height: 9800) == nil)
        precondition(TrackpadSurface(width: 19000, height: 900) == nil)
        precondition(TrackpadSurface(width: .max, height: .max) == nil)
        precondition(TrackpadSurface(width: 13000, height: 8600) != nil)

        func trial(_ title: String, _ path: [[Point]], expected: [Direction] = [], interval: Double = 0.016) {
            var pad = TrackpadSurface(width: 15600, height: 9600)!
            var last = 0, events: [Direction] = []
            for (i, contacts) in (path + [[]]).enumerated() {
                let signal = TrackpadFrames.feed(&pad, contacts, at: Double(i) * interval)
                if let signal { precondition(TrackpadSignal(byte: signal.byte) == signal) }
                switch signal {
                case let .movement(direction, step):
                    precondition(step > last && step <= TrackpadSignal.steps, title)
                    if step >= TrackpadSignal.threshold && last < TrackpadSignal.threshold { events.append(direction) }
                    last = step
                case .ended: last = 0
                case nil: break
                default: preconditionFailure(title)
                }
            }
            precondition(last == 0 && events == expected, title + " " + String(describing: events))
            print("✓", title)
        }

        let two = pinch.map { Array($0.prefix(2)) }
        let three = pinch.map { Array($0.prefix(3)) }
        let five = pinch.map { $0 + [[32,10]] }
        trial("Pinch, hold and return", pinch + pinch.reversed(), expected: [.pinch])
        trial("Open then spread", pinch + [[]] + pinch.reversed(), expected: [.pinch, .spread])
        trial("New contact sequence", pinch + [[]] + pinch, expected: [.pinch, .pinch])
        trial("Staggered entry", [two[0], three[0]] + pinch, expected: [.pinch])
        trial("Fast pinch", [hand, place(0.52)], expected: [.pinch])
        trial("Slight drift", [hand, place(0.61).map { $0 + Point(5, 2) }], expected: [.pinch])
        trial("Asymmetric pinch", [hand, [[-19,-12],[-7,6],[4,9],[17,5]]], expected: [.pinch])
        trial("Two-finger zoom", two)
        trial("Three-finger drag", three)
        trial("Extra finger", five + pinch)
        trial("Early release", [hand, place(0.81), two[2], place(0.52)])
        trial("Premature reversal", [hand, place(0.83), hand, place(1.37)])
        trial("Horizontal swipe", [hand, hand.map { $0 + Point(27,0) }, place(0.6)])
        trial("Vertical swipe", [hand, hand.map { $0 + Point(0,20) }])
        trial("Diagonal swipe with slight convergence", [hand, place(0.71).map { $0 + Point(10,9) }])
        trial("Rotate", [hand, hand.map { Point(-$0.y,$0.x) }])
        trial("Tap", [hand, hand, hand])
        trial("Small motion", [hand, place(0.92), place(0.82)])
        trial("Resting contacts", [hand, place(0.5)], interval: 2)
        trial("Starting too close", [place(0.15), hand])
        trial("Stationary palm", [hand, [hand[0],hand[1],[2,2],[5,4]]])
        trial("Out-of-range coordinates", [hand, [[200,30],hand[1],hand[2],hand[3]],place(0.51)])
        trial("Non-finite coordinates", [hand, [[.nan,12],hand[1],hand[2],hand[3]],place(0.51)])
        var pad = TrackpadSurface(width: 15600, height: 9600)!
        precondition(TrackpadFrames.feed(&pad, hand, phase: 3) == nil)
        precondition(TrackpadFrames.feed(&pad, place(0.5), ids: [1,2,3,7]) == nil)
        precondition(TrackpadFrames.feed(&pad, place(0.5)) == nil)
        precondition(TrackpadFrames.feed(&pad, hand, phase: 5) == nil)
        precondition(TrackpadFrames.feed(&pad, hand) == nil)
        precondition(TrackpadFrames.feed(&pad, place(0.5), ids: [1,2,3,3]) == nil)
        precondition(TrackpadFrames.feed(&pad, []) == nil)
        precondition(TrackpadFrames.feed(&pad, hand, phase: 2) == nil)
        precondition(TrackpadFrames.feed(&pad, hand) == nil)
        let reversed = Array(place(0.5).reversed())
        precondition(TrackpadFrames.feed(&pad, reversed, ids: [4,3,2,1]) == .movement(.pinch, 24))
        precondition(TrackpadFrames.feed(&pad, hand, phase: 5) == .ended)
        precondition(pad.receive(nil, count: 6, time: 0) == nil)
        precondition(pad.receive(nil, count: 999, time: 0) == nil)
        print("✓ Finger identity, record order, invalid frames and lift")
        print("Trackpad OK")
    }
}
