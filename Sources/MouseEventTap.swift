import ApplicationServices

final class MouseEventTap {
    let filter = MouseEventFilter()
    let dispatcher = MouseActionDispatcher()
    private let scroll = ScrollProcessor()

    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    init() {
        filter.canPerform = { [weak dispatcher] binding in dispatcher?.isAvailable(binding) ?? false }
        filter.perform = { [weak dispatcher] binding, location, flags in
            dispatcher?.perform(binding, at: location, flags: flags)
        }
        filter.replay = Self.postMouseEvent
    }

    func apply(_ configuration: MouseConfiguration) {
        filter.configuration = configuration
        scroll.reverseVertical = configuration.reverseVertical
        scroll.reverseHorizontal = configuration.reverseHorizontal
        scroll.speed = configuration.scrollSpeed
        scroll.smooth = configuration.smoothScrolling && dispatcher.postingAllowed
    }

    var isRunning: Bool {
        guard let port else { return false }
        return CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port)
    }

    func start() {
        if isRunning { return }
        stop()

        let types: [CGEventType] = [.scrollWheel, .otherMouseDown, .otherMouseDragged, .otherMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: mouseTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }

        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return
        }
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let port { CFMachPortInvalidate(port) }
        source = nil
        port = nil
        filter.reset()
        scroll.reset()
    }

    fileprivate func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            filter.reset()
            scroll.reset()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == MouseActionDispatcher.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }

        let pass: Bool
        if type == .scrollWheel {
            pass = scroll.handle(event, post: Self.postMouseEvent)
        } else {
            pass = filter.handle(type: type, event: event)
        }
        return pass ? Unmanaged.passUnretained(event) : nil
    }

    private static func postMouseEvent(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: MouseActionDispatcher.syntheticEventTag)
        event.post(tap: .cgSessionEventTap)
    }
}

private func mouseTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MouseEventTap>.fromOpaque(userInfo).takeUnretainedValue()
    return tap.handle(proxy: proxy, type: type, event: event)
}
