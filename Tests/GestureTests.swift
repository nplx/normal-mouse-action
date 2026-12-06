@main
struct GestureTests {
    static func main() {
        check("stationary press", moves: [], expected: .click)
        check("small jitter", moves: [(3, 2), (-5, 1), (2, -4)], expected: .click)
        check("right at the threshold", moves: [(12, 1), (10, -1), (8, 0)], expected: .drag(.dragRight))
        check("left with incidental vertical motion", moves: [(-13, 6), (-20, -4)], expected: .drag(.dragLeft))
        check("direction at release", moves: [(34, 0), (-65, 0)], expected: .drag(.dragLeft))
        check("downward drag", moves: [(5, 35)], expected: .drag(.dragDown))
        check("upward drag", moves: [(-5, -35)], expected: .drag(.dragUp))
        check("diagonal drag", moves: [(25, 25)], expected: .discard)
        check("diagonal drag beyond horizontal threshold", moves: [(35, 32)], expected: .discard)
        check("vertical excursion followed by horizontal motion", moves: [(0, 35), (32, -35)], expected: .discard)
        check("drag back to the starting point", moves: [(35, 0), (-35, 0)], expected: .discard)
        check("short drag under a high threshold is cancelled", moves: [(100, 0)], threshold: 200, expected: .discard)
        check("high threshold can be reached", moves: [(199, 0), (1, 0)], threshold: 200, expected: .drag(.dragRight))
        check("small jitter still counts as a click at a high threshold", moves: [(5, 5)], threshold: 400, expected: .click)
        print("Gesture tests passed")
    }

    private static func check(
        _ name: String,
        moves: [(Double, Double)],
        threshold: Double = 30,
        expected: GestureResult
    ) {
        var gesture = SideButtonGesture(threshold: threshold)
        var x = 0.0
        var y = 0.0
        for (dx, dy) in moves {
            x += dx
            y += dy
            gesture.updateDisplacement(x: x, y: y)
        }
        let actual = gesture.finish()
        precondition(actual == expected, "\(name): expected \(expected); got \(actual)")
    }
}
