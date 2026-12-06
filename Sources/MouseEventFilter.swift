import AppKit
import ApplicationServices

final class MouseEventFilter {
    private struct Press {
        let down: CGEvent
        let bindings: [MouseTrigger: ActionBinding]
        var gesture: SideButtonGesture

        mutating func move(to location: CGPoint) {
            let origin = down.location
            gesture.updateDisplacement(x: location.x - origin.x, y: location.y - origin.y)
        }
    }

    private struct Click {
        let down: CGEvent
        let up: CGEvent
        let single: ActionBinding?
    }

    private struct PendingClick {
        let click: Click
        let timer: Timer
    }

    private let doubleClickInterval: TimeInterval
    private let longPressNanoseconds: UInt64 = 450_000_000
    private var presses: [Int64: Press] = [:]
    private var pendingClicks: [Int64: PendingClick] = [:]
    private var bindingButton: Int64?

    var configuration = MouseConfiguration.defaults
    var isBinding = false
    var didBind: ((Int64) -> Void)?
    var canPerform: (ActionBinding) -> Bool = { $0.action != .unassigned }
    var perform: (ActionBinding, CGPoint, CGEventFlags) -> Void = { _, _, _ in }
    var replay: (CGEvent) -> Void = { _ in }

    init(doubleClickInterval: TimeInterval = NSEvent.doubleClickInterval) {
        self.doubleClickInterval = doubleClickInterval
    }

    func reset() {
        presses.removeAll()
        for pending in pendingClicks.values { pending.timer.invalidate() }
        pendingClicks.removeAll()
        bindingButton = nil
        isBinding = false
    }

    /// Returns true if the original event should reach the application.
    func handle(type: CGEventType, event: CGEvent) -> Bool {
        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        if type == .otherMouseDown, isBinding, bindingButton == nil,
           MouseConfiguration.supportedButtons.contains(button) {
            flushClick(for: button)
            bindingButton = button
            presses.removeValue(forKey: button)
            return false
        }
        if button == bindingButton {
            if type == .otherMouseUp {
                bindingButton = nil
                if isBinding {
                    isBinding = false
                    didBind?(button)
                }
            }
            return false
        }

        switch type {
        case .otherMouseDown:
            return beginPress(button: button, event: event)
        case .otherMouseDragged:
            guard presses[button] != nil else { return true }
            presses[button]?.move(to: event.location)
            return false
        case .otherMouseUp:
            guard var press = presses.removeValue(forKey: button) else { return true }
            press.move(to: event.location)
            finishPress(press, button: button, event: event)
            return false
        default:
            return true
        }
    }

    private func beginPress(button: Int64, event: CGEvent) -> Bool {
        guard !isBinding, configuration.mappingsEnabled,
              let assigned = configuration.buttons[button] else { return true }

        let bindings = assigned.filter { canPerform($0.value) }
        guard !bindings.isEmpty, let down = event.copy() else { return true }
        presses[button] = Press(down: down, bindings: bindings,
                                gesture: SideButtonGesture(threshold: configuration.dragThreshold))
        return false
    }

    private func finishPress(_ press: Press, button: Int64, event: CGEvent) {
        switch press.gesture.finish() {
        case .drag(let trigger):
            flushClick(for: button)
            if let binding = press.bindings[trigger] { dispatch(binding, event: event) }
        case .discard:
            flushClick(for: button)
        case .click:
            let held = event.timestamp >= press.down.timestamp
                && event.timestamp - press.down.timestamp >= longPressNanoseconds
            if held, let binding = press.bindings[.hold] {
                flushClick(for: button)
                dispatch(binding, event: event)
                return
            }
            finishClick(press, button: button, event: event)
        }
    }

    private func finishClick(_ press: Press, button: Int64, event: CGEvent) {
        let click = Click(down: press.down, up: event.copy() ?? event, single: press.bindings[.click])
        guard let double = press.bindings[.doubleClick] else {
            flushClick(for: button)
            deliver(click)
            return
        }

        if let pending = pendingClicks[button], isDoubleClick(first: pending.click, second: click) {
            pending.timer.invalidate()
            pendingClicks.removeValue(forKey: button)
            dispatch(double, event: event)
            return
        }

        flushClick(for: button)
        let timer = Timer(timeInterval: doubleClickInterval, repeats: false) { [weak self] _ in
            self?.flushClick(for: button)
        }
        pendingClicks[button] = PendingClick(click: click, timer: timer)
        RunLoop.main.add(timer, forMode: .common)
    }

    private func isDoubleClick(first: Click, second: Click) -> Bool {
        let elapsed = second.up.timestamp >= first.up.timestamp ? second.up.timestamp - first.up.timestamp : UInt64.max
        let dx = second.up.location.x - first.up.location.x
        let dy = second.up.location.y - first.up.location.y
        return Double(elapsed) <= doubleClickInterval * 1_000_000_000 && dx * dx + dy * dy <= 64
    }

    private func flushClick(for button: Int64) {
        guard let pending = pendingClicks.removeValue(forKey: button) else { return }
        pending.timer.invalidate()
        deliver(pending.click)
    }

    private func deliver(_ click: Click) {
        if let single = click.single, configuration.mappingsEnabled, canPerform(single) {
            dispatch(single, event: click.up)
        } else {
            let timestamp = DispatchTime.now().uptimeNanoseconds
            click.down.timestamp = timestamp
            click.up.timestamp = timestamp
            replay(click.down)
            replay(click.up)
        }
    }

    private func dispatch(_ binding: ActionBinding, event: CGEvent) {
        guard configuration.mappingsEnabled, canPerform(binding) else { return }
        perform(binding, event.location, event.flags)
    }
}
