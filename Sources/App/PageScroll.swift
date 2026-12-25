import AppKit

/// Bounds are in the launcher's top-left coordinate space. Keep just the two
/// edges so that ordinary scrolling does not invalidate the SwiftUI hierarchy.
struct PageScrollArea: Equatable {
    let id: UUID
    let viewport: CGRect
    let canScrollUp: Bool
    let canScrollDown: Bool

    init(id: UUID, viewport: CGRect, content: CGRect) {
        self.id = id
        self.viewport = viewport
        // Ignore fractional layout differences and elastic overscroll.
        let overflow = content.height > viewport.height + 1
        canScrollUp = overflow && content.minY < viewport.minY - 1
        canScrollDown = overflow && content.maxY > viewport.maxY + 1
    }

    func canScroll(at location: CGPoint, delta: CGFloat) -> Bool {
        viewport.contains(location) && (delta < 0 ? canScrollDown : canScrollUp)
    }
}

/// A trackpad gesture belongs to the page or its contents until the fingers lift.
/// A mouse detent may turn a page if it starts at the corresponding edge.
struct PageScroll {
    enum Action: Equatable { case content, ignore, turn(Int) }

    private enum Target { case undecided, content(UUID), paging, turned }
    private var target = Target.undecided
    private var distance: CGFloat = 0
    private var lastTurn: TimeInterval = -.infinity
    private var lastInput: TimeInterval = -.infinity
    private var horizontal = false

    mutating func route(x: CGFloat, y: CGFloat, precise: Bool, phase: NSEvent.Phase,
                        momentum: NSEvent.Phase, time: TimeInterval, location: CGPoint,
                        area: PageScrollArea?) -> Action {
        if !momentum.isEmpty {
            if case .content(let id) = target, id == area?.id { return .content }
            return .ignore
        }
        let sideways = abs(x) > abs(y)
        if phase.isEmpty {
            // Some smooth wheels never send a lift event. Recheck the edge on
            // each sample, preserving only a short run of motion on one axis.
            guard time - lastTurn > 0.22 else { return .ignore }
            if !precise || time - lastInput > 0.25 || sideways != horizontal ||
                distance * (sideways ? x : y) < 0 {
                distance = 0
            }
            target = .undecided
        } else if phase.contains(.began) || phase.contains(.mayBegin) {
            target = .undecided
            distance = 0
        }
        lastInput = time
        if phase.contains(.ended) || phase.contains(.cancelled) {
            // Remember which view should receive any following momentum.
            if case .content(let id) = target, id == area?.id { return .content }
            return .ignore
        }
        if case .undecided = target {
            guard x != 0 || y != 0 else {
                return area?.viewport.contains(location) == true ? .content : .ignore
            }
            horizontal = sideways
            if !horizontal, let area, area.canScroll(at: location, delta: y) {
                distance = 0
                target = .content(area.id)
            } else {
                target = .paging
            }
        }
        switch target {
        case .content(let id): return id == area?.id ? .content : .ignore
        case .turned, .undecided: return .ignore
        case .paging:
            distance += horizontal ? x : y
            guard abs(distance) > (precise ? 24 : 0) else { return .ignore }
            let step = distance < 0 ? 1 : -1
            distance = 0
            lastTurn = time
            target = .turned
            return .turn(step)
        }
    }
}
