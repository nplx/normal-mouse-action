enum GestureResult: Equatable {
    case click
    case drag(MouseTrigger)
    case discard
}

struct SideButtonGesture {
    private static let dominance = 1.25
    private static let clickTolerance = 12.0

    private let threshold: Double
    private var horizontal = 0.0
    private var vertical = 0.0
    private var peakHorizontal = 0.0
    private var peakVertical = 0.0
    private var movedBeyondClickTolerance = false

    init(threshold: Double) {
        self.threshold = threshold
    }

    mutating func updateDisplacement(x: Double, y: Double) {
        horizontal = x
        vertical = y
        peakHorizontal = max(peakHorizontal, abs(horizontal))
        peakVertical = max(peakVertical, abs(vertical))
        movedBeyondClickTolerance = movedBeyondClickTolerance ||
            x * x + y * y >= Self.clickTolerance * Self.clickTolerance
    }

    func finish() -> GestureResult {
        let horizontalDistance = abs(horizontal)
        let verticalDistance = abs(vertical)
        if horizontalDistance >= threshold, horizontalDistance >= peakVertical * Self.dominance {
            return .drag(horizontal < 0 ? .dragLeft : .dragRight)
        }
        if verticalDistance >= threshold, verticalDistance >= peakHorizontal * Self.dominance {
            // Quartz deltas use screen coordinates with Y increasing downward.
            return .drag(vertical < 0 ? .dragUp : .dragDown)
        }
        return movedBeyondClickTolerance ? .discard : .click
    }
}
