import Foundation

/// Tracks one surface. Coordinates are in millimetres, independent of trackpad size.
struct PinchRecognizer {
    struct Contact {
        let id: Int32
        let position: SIMD2<Double>
    }

    private var start: [Contact] = []
    private var center = SIMD2<Double>.zero
    private var radius = 0.0
    private var began = 0.0
    private var blocked = false
    private var direction: TrackpadSignal.Direction?
    private var lastStep = 0
    var awaitingLift: Bool { blocked || !start.isEmpty }

    mutating func interrupt() -> TrackpadSignal? {
        blocked = true
        start.removeAll(keepingCapacity: true)
        guard lastStep > 0 else { return nil }
        lastStep = 0
        return .ended
    }

    mutating func update(_ contacts: [Contact], at time: Double) -> TrackpadSignal? {
        if contacts.isEmpty {
            let end = lastStep > 0
            self = PinchRecognizer()
            return end ? .ended : nil
        }
        guard !blocked else { return nil }
        // Fingers usually arrive a few frames apart. After four contacts have arrived,
        // disarm on a lift, substitution or extra finger until the surface clears.
        if contacts.count < 4 && start.isEmpty { return nil }
        guard contacts.count == 4, time.isFinite,
              contacts.allSatisfy({ abs($0.position.x) < 300 && abs($0.position.y) < 300 })
        else { return interrupt() }
        let midpoint = contacts.reduce(SIMD2<Double>.zero) { $0 + $1.position } / 4
        if start.isEmpty {
            guard Set(contacts.map(\.id)).count == 4 else { return interrupt() }
            start = contacts
            center = midpoint
            began = time
            radius = sqrt(contacts.reduce(0.0) { $0 + squared($1.position - midpoint) } / 4)
            if radius < 7 || radius > 75 { return interrupt() }
            return nil
        }
        guard time >= began, time - began < 1.25, squared(midpoint - center) < pow(radius * 0.60, 2)
        else { return interrupt() }

        // Fit a uniform scale about the centroid. A swipe translates it, a rotation leaves
        // a large tangential residual, and a single free finger cannot move the whole hand.
        var radial = 0.0, travel = 0.0
        var moving = 0
        var seen = 0
        for contact in contacts {
            guard let index = start.firstIndex(where: { $0.id == contact.id }),
                  seen & (1 << index) == 0 else { return interrupt() }
            seen |= 1 << index
            let origin = start[index].position
            let axis = origin - center
            let delta = contact.position - midpoint - axis
            radial += axis.x * delta.x + axis.y * delta.y
            travel += squared(delta)
            if squared(contact.position - origin) > 1.8 * 1.8 { moving += 1 }
        }
        let change = radial / (4 * radius)
        let inward = change < 0
        let threshold = inward ? max(6.5, radius * 0.265) : max(6.5, radius * 0.32)
        let stage = min(TrackpadSignal.steps, Int(abs(change) * Double(TrackpadSignal.threshold) / threshold))
        if stage < 6 { return lastStep > 0 && stage < 3 ? interrupt() : nil }
        guard moving >= 3, 4 * change * change >= travel * 0.57,
              squared(midpoint - center) <= pow(3.0 + abs(change) * 1.10, 2)
        else { return nil }
        let next: TrackpadSignal.Direction = inward ? .pinch : .spread
        if let direction, direction != next { return interrupt() }
        guard stage > lastStep else { return nil }
        direction = next
        lastStep = stage
        return .movement(next, stage)
    }

    private func squared(_ value: SIMD2<Double>) -> Double { value.x * value.x + value.y * value.y }
}
