import ApplicationServices
import Foundation

/// Runs on the main run loop alongside the event tap.
final class ScrollProcessor {
    var reverseVertical = true { didSet { if oldValue != reverseVertical { reset() } } }
    var reverseHorizontal = true { didSet { if oldValue != reverseHorizontal { reset() } } }
    var speed = 1.0 { didSet { if oldValue != speed { reset() } } }
    var smooth = false { didSet { if oldValue != smooth { reset() } } }

    private struct Axis {
        let line: CGEventField
        let fixed: CGEventField
        let point: CGEventField
        let accelerated: CGEventField?
        let raw: CGEventField?
    }

    private struct Context: Equatable {
        let location: CGPoint
        let flags: CGEventFlags
        let pixelsPerLine: Double
    }

    private struct Animation {
        let context: Context
        let post: (CGEvent) -> Void
        var remaining: [Int64]
        var frames: [CGEvent]
    }

    private static let axes = [
        Axis(line: .scrollWheelEventDeltaAxis1, fixed: .scrollWheelEventFixedPtDeltaAxis1,
             point: .scrollWheelEventPointDeltaAxis1, accelerated: .scrollWheelEventAcceleratedDeltaAxis1,
             raw: .scrollWheelEventRawDeltaAxis1),
        Axis(line: .scrollWheelEventDeltaAxis2, fixed: .scrollWheelEventFixedPtDeltaAxis2,
             point: .scrollWheelEventPointDeltaAxis2, accelerated: .scrollWheelEventAcceleratedDeltaAxis2,
             raw: .scrollWheelEventRawDeltaAxis2),
        Axis(line: .scrollWheelEventDeltaAxis3, fixed: .scrollWheelEventFixedPtDeltaAxis3,
             point: .scrollWheelEventPointDeltaAxis3, accelerated: nil, raw: nil),
    ]
    private static let frameCount = 6
    private static let frameInterval = 1.0 / 60.0

    private var timer: Timer?
    private var animation: Animation?
    private var fractionalContext: Context?
    private var fractionalPixels = [0.0, 0.0, 0.0]

    deinit { timer?.invalidate() }

    func reset() {
        timer?.invalidate()
        timer = nil
        animation = nil
        fractionalContext = nil
        fractionalPixels = [0, 0, 0]
    }

    /// Returns false when the original event is replaced by smooth scrolling.
    func handle(_ event: CGEvent, post: @escaping (CGEvent) -> Void) -> Bool {
        guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumOptionPhase) == 0,
              !event.flags.contains(.maskControl) else {
            finishAnimation()
            return true
        }

        let factor = speed.isFinite && speed > 0 ? speed : 1
        // Axis 3 is reserved by Quartz. Keep the legacy reversal when both axes reverse.
        let reversed = [reverseVertical, reverseHorizontal, reverseVertical && reverseHorizontal]
        let scales = reversed.map { $0 ? -factor : factor }

        // Keep Shift-scroll in line units so macOS and apps can apply their usual axis mapping.
        if smooth, !event.flags.contains(.maskShift), enqueue(event, scales: scales, post: post) {
            return false
        }

        finishAnimation()
        for (axis, scale) in zip(Self.axes, scales) where scale != 1 {
            let line = event.getDoubleValueField(axis.line) * scale
            let fixed = event.getDoubleValueField(axis.fixed) * scale
            let point = event.getDoubleValueField(axis.point) * scale
            guard line != 0 || fixed != 0 || point != 0 else { continue }

            // Quartz recomputes finer deltas when the line field is set.
            event.setIntegerValueField(axis.line, value: Self.integerDelta(line))
            event.setDoubleValueField(axis.fixed, value: Self.fixedDelta(fixed))
            event.setIntegerValueField(axis.point, value: Self.integerDelta(point))
            for field in [axis.accelerated, axis.raw].compactMap({ $0 }) {
                let delta = event.getDoubleValueField(field)
                if delta != 0 { event.setDoubleValueField(field, value: delta * scale) }
            }
        }
        return true
    }

    private func enqueue(_ event: CGEvent, scales: [Double], post: @escaping (CGEvent) -> Void) -> Bool {
        let source = CGEventSource(event: event)
        let sourceScale = source?.pixelsPerLine ?? 10
        let pixelsPerLine = sourceScale.isFinite && sourceScale > 0 ? sourceScale : 10
        let context = Context(location: event.location, flags: event.flags, pixelsPerLine: pixelsPerLine)
        if fractionalContext != context { finishAnimation() }

        let pixels = zip(Self.axes, scales).map { axis, scale in
            let point = event.getDoubleValueField(axis.point)
            if point != 0 { return point * scale }
            let fixed = event.getDoubleValueField(axis.fixed)
            let line = fixed != 0 ? fixed : event.getDoubleValueField(axis.line)
            return line * pixelsPerLine * scale
        }
        guard pixels.contains(where: { $0 != 0 }) else { return false }

        var pending = animation ?? Animation(context: context, post: post, remaining: [0, 0, 0], frames: [])
        let blended = zip(pixels, fractionalPixels).map(+)
        let wholePixels = blended.map(Self.integerDelta)
        if wholePixels.contains(where: { $0 != 0 }) {
            // Allocate up front. The original event can still pass if an allocation fails.
            while pending.frames.count < Self.frameCount {
                guard let frame = CGEvent(scrollWheelEvent2Source: source, units: .pixel,
                                          wheelCount: 3, wheel1: 0, wheel2: 0, wheel3: 0) else {
                    return false
                }
                frame.location = context.location
                frame.flags = context.flags
                pending.frames.append(frame)
            }
            pending.remaining = zip(pending.remaining, wholePixels).map { remaining, delta in
                Self.integerDelta(Double(remaining + delta))
            }
            animation = pending
            if timer == nil {
                let timer = Timer(timeInterval: Self.frameInterval, repeats: true) { [weak self] _ in
                    self?.advanceAnimation()
                }
                self.timer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        fractionalContext = context
        fractionalPixels = zip(blended, wholePixels).map { value, whole in
            let fraction = value - Double(whole)
            return abs(fraction) < 1 ? fraction : 0
        }
        return true
    }

    private func advanceAnimation() {
        guard var pending = animation, let event = pending.frames.popLast() else { return }
        let count = pending.frames.count + 1
        // Weight frames from six down to one for a quick onset and a gentle finish.
        let weight = 2.0 / Double(count + 1)
        let step = pending.remaining.map { Int64((Double($0) * weight).rounded(.awayFromZero)) }
        pending.remaining = zip(pending.remaining, step).map(-)
        if pending.remaining.allSatisfy({ $0 == 0 }) || pending.frames.isEmpty {
            timer?.invalidate()
            timer = nil
            animation = nil
        } else {
            animation = pending
        }
        Self.emit(event, pixels: step, animation: pending)
    }

    private func finishAnimation() {
        let pending = animation
        reset()
        if let pending, let event = pending.frames.last {
            Self.emit(event, pixels: pending.remaining, animation: pending)
        }
    }

    private static func emit(_ event: CGEvent, pixels: [Int64], animation: Animation) {
        guard pixels.contains(where: { $0 != 0 }) else { return }
        for (axis, point) in zip(axes, pixels) where point != 0 {
            let line = Double(point) / animation.context.pixelsPerLine
            event.setIntegerValueField(axis.line, value: integerDelta(line.rounded(.awayFromZero)))
            event.setDoubleValueField(axis.fixed, value: fixedDelta(line))
            event.setIntegerValueField(axis.point, value: point)
        }
        event.timestamp = DispatchTime.now().uptimeNanoseconds
        animation.post(event)
    }

    private static func integerDelta(_ value: Double) -> Int64 {
        Int64(max(Double(Int32.min), min(Double(Int32.max), value.rounded())))
    }

    private static func fixedDelta(_ value: Double) -> Double {
        let scale = 65_536.0
        return max(Double(Int32.min) / scale, min(Double(Int32.max) / scale, value))
    }
}
