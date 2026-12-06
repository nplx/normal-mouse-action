import AppKit
import ApplicationServices

@main
enum MouseEventTests {
    static func main() {
        testScroll()
        testSideButtons()
        testConfiguration()
        testShortcuts()
        print("Mouse event, configuration and shortcut checks passed")
    }

    private static func testScroll() {
        let scroll = ScrollProcessor()
        let wheel = makeScroll(units: .line)
        let fields: [CGEventField] = [
            .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2, .scrollWheelEventDeltaAxis3,
            .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis3,
            .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventPointDeltaAxis3,
        ]
        wheel.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 2.5)
        wheel.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 19)
        let original = fields.map { wheel.getDoubleValueField($0) }
        let before = NSEvent(cgEvent: wheel)!
        expect(scroll.handle(wheel, post: unexpectedPost), "wheel passes through")
        expect(fields.map { wheel.getDoubleValueField($0) } == original.map { -$0 }, "all wheel deltas reverse")
        let after = NSEvent(cgEvent: wheel)!
        expect(after.scrollingDeltaY == -before.scrollingDeltaY && after.scrollingDeltaX == -before.scrollingDeltaX,
               "AppKit sees reversed deltas")

        let pixel = makeScroll(units: .pixel)
        let phased = makeScroll(units: .line)
        phased.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        let momentum = makeScroll(units: .line)
        momentum.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
        for event in [pixel, phased, momentum] {
            let deltas = fields.map { event.getDoubleValueField($0) }
            _ = scroll.handle(event, post: unexpectedPost)
            expect(fields.map { event.getDoubleValueField($0) } == deltas, "continuous, phased and momentum input passes unchanged")
        }

        scroll.reverseVertical = false
        scroll.speed = 2
        let adjusted = makeScroll(units: .line)
        let y = adjusted.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let x = adjusted.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        _ = scroll.handle(adjusted, post: unexpectedPost)
        expect(adjusted.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == y * 2,
               "vertical speed changes with vertical direction preserved")
        expect(adjusted.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == x * -2,
               "horizontal axis reverses independently")

        scroll.smooth = true
        let smoothWheel = makeScroll(units: .line, vertical: 8, horizontal: 0, third: 0)
        let expectedY = smoothWheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) * 2
        var synthetic: [CGEvent] = []
        expect(!scroll.handle(smoothWheel, post: { synthetic.append($0) }), "smooth replaces discrete input")
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        expect(synthetic.count > 1, "smooth emits multiple events")
        expect(synthetic.allSatisfy { $0.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 }, "smooth posts pixel events")
        let sumY = synthetic.reduce(Int64(0)) { $0 + $1.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) }
        expect(sumY == expectedY, "smooth preserves the total scaled travel")
        scroll.reset()
    }

    private static func testSideButtons() {
        let filter = MouseEventFilter(doubleClickInterval: 0.08)
        var replayed: [CGEventType] = []
        var actions: [MouseAction] = []
        var boundButton: Int64?
        filter.replay = { replayed.append($0.type) }
        filter.perform = { binding, _, _ in actions.append(binding.action) }
        filter.didBind = { boundButton = $0 }
        var cursor = CGPoint(x: 400, y: 300)

        @discardableResult
        func send(
            _ type: CGEventType, button: UInt32 = 3, dx: Int64 = 0, dy: Int64 = 0,
            time: UInt64 = 0, rawDX: Int64? = nil
        ) -> Bool {
            cursor.x += CGFloat(dx)
            cursor.y += CGFloat(dy)
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: cursor,
                                mouseButton: CGMouseButton(rawValue: button)!)!
            event.timestamp = time
            event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
            event.setIntegerValueField(.mouseEventDeltaX, value: rawDX ?? dx)
            event.setIntegerValueField(.mouseEventDeltaY, value: dy)
            return filter.handle(type: type, event: event)
        }

        expect(!send(.otherMouseDown) && !send(.otherMouseUp), "configured click is intercepted")
        expect(replayed == [.otherMouseDown, .otherMouseUp], "plain click is replayed with both events")
        expect(send(.otherMouseDown, button: 4) && send(.otherMouseUp, button: 4), "other button is untouched")

        send(.otherMouseDown)
        expect(!send(.otherMouseDragged, dx: -48), "associated drag is suppressed")
        expect(actions.isEmpty, "movement alone does not dispatch")
        send(.otherMouseUp)
        expect(actions == [.spaceRight], "left drag switches to right Space")
        expect(send(.otherMouseUp), "duplicate release does not repeat")

        send(.otherMouseDown)
        send(.otherMouseDragged, dx: 60)
        send(.otherMouseUp)
        expect(actions == [.spaceRight, .spaceLeft], "right drag switches to left Space")
        expect(replayed.count == 2, "gesture does not replay the click")

        filter.configuration.dragThreshold = 200
        send(.otherMouseDown)
        send(.otherMouseDragged, dx: 12, rawDX: 600)
        send(.otherMouseUp)
        expect(actions.count == 2 && replayed.count == 2, "raw movement cannot trigger or replay an undersized drag")
        send(.otherMouseDown)
        send(.otherMouseDragged, dx: 199)
        send(.otherMouseUp)
        expect(actions.count == 2, "199 screen points are below a 200-point threshold")
        send(.otherMouseDown)
        send(.otherMouseDragged, dx: 200)
        send(.otherMouseUp, dx: -15)
        expect(actions.count == 2, "returning below the threshold before release cancels the gesture")
        send(.otherMouseDown)
        send(.otherMouseDragged, dx: 200, rawDX: 5)
        send(.otherMouseUp)
        expect(actions.last == .spaceLeft && actions.count == 3, "200 screen points trigger even with a small raw delta")
        actions.removeLast()
        filter.configuration.dragThreshold = MouseConfiguration.defaults.dragThreshold

        filter.configuration.buttons[4] = [
            .click: ActionBinding(action: .back),
            .doubleClick: ActionBinding(action: .forward),
            .hold: ActionBinding(action: .showDesktop),
            .dragUp: ActionBinding(action: .missionControl),
            .dragDown: ActionBinding(action: .appExpose),
        ]

        send(.otherMouseDown, button: 4, time: 1)
        send(.otherMouseUp, button: 4, time: 10)
        expect(actions.count == 2, "double-click binding delays the single")
        send(.otherMouseDown, button: 4, time: 20)
        send(.otherMouseUp, button: 4, time: 30)
        expect(actions.last == .forward && actions.count == 3, "double click fires exactly once")
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        expect(actions.count == 3, "double click cancels the pending single")

        send(.otherMouseDown, button: 4, time: 100_000_000)
        send(.otherMouseUp, button: 4, time: 120_000_000)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        expect(actions.last == .back && actions.count == 4, "pending single fires when the interval expires")
        send(.otherMouseDown, button: 4, time: 300_000_000)
        send(.otherMouseUp, button: 4, time: 900_000_000)
        expect(actions.last == .showDesktop && actions.count == 5, "hold fires on release")

        send(.otherMouseDown, button: 4)
        send(.otherMouseDragged, button: 4, dy: -44)
        send(.otherMouseUp, button: 4)
        send(.otherMouseDown, button: 4)
        send(.otherMouseDragged, button: 4, dy: 44)
        send(.otherMouseUp, button: 4)
        expect(actions.suffix(2) == [.missionControl, .appExpose], "vertical drag actions dispatch independently")

        filter.isBinding = true
        expect(!send(.otherMouseDown, button: 2) && !send(.otherMouseUp, button: 2), "recording consumes its click")
        expect(boundButton == 2 && !filter.isBinding, "recording identifies the middle button without firing a mapping")
        expect(!send(.otherMouseDown, button: 4), "recording another button preserves prior mappings")
        filter.reset()
        expect(send(.otherMouseUp, button: 4), "tap reset prevents stale action")
        filter.configuration.mappingsEnabled = false
        expect(send(.otherMouseDown, button: 4) && send(.otherMouseUp, button: 4), "disabled mapping leaves the button alone")
    }

    private static func testConfiguration() {
        let domain = "local.normalmouseaction.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(false, forKey: "ReverseScroll")
        defaults.set(false, forKey: "SpaceGesture")
        defaults.set(4, forKey: "SideButton")
        var configuration = MouseConfiguration.load(from: defaults)
        expect(!configuration.reverseVertical && !configuration.reverseHorizontal && !configuration.mappingsEnabled,
               "upgrade migrates the old scroll and enable settings")
        expect(configuration.buttons[4]?[.dragLeft]?.action == .spaceRight
               && configuration.buttons[3] == nil, "upgrade preserves the recorded button and repairs its direction")

        configuration.buttons[2] = [
            .click: ActionBinding(action: .customShortcut, shortcut: RecordedShortcut(key: 8, flags: 1_048_576, label: "⌘C")),
        ]
        configuration.scrollSpeed = 1.6
        configuration.dragThreshold = 280
        configuration.save(to: defaults)
        defaults.set(8, forKey: "SideButton")
        expect(MouseConfiguration.load(from: defaults) == configuration, "custom actions and scroll settings round-trip")
        configuration.dragThreshold = 900
        expect(configuration.normalized().dragThreshold == 400, "high threshold is clamped to the settings limit")
    }

    private static func testShortcuts() {
        let defaultLeft = SpaceShortcut.decode(nil, defaultKey: 123)
        expect(defaultLeft?.key == 123 && defaultLeft?.flags.contains(.maskControl) == true, "default left shortcut")
        expect(SpaceShortcut.decode(["enabled": false], defaultKey: 124) == nil, "disabled shortcut is honored")
        let custom: [String: Any] = [
            "enabled": true, "value": ["parameters": [65535, 46, 786432], "type": "standard"],
        ]
        let shortcut = SpaceShortcut.decode(custom, defaultKey: 124)
        expect(shortcut?.key == 46 && shortcut?.flags.rawValue == 786432, "custom key and modifiers are honored")
    }

    private static func makeScroll(units: CGScrollEventUnit, vertical: Int32 = 2, horizontal: Int32 = -3, third: Int32 = 4) -> CGEvent {
        CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 3, wheel1: vertical, wheel2: horizontal, wheel3: third)!
    }

    private static func unexpectedPost(_ event: CGEvent) { fatalError("Unexpected synthetic event") }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
    }
}
