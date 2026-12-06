import AppKit
import ApplicationServices
import Carbon
import IOKit.hidsystem

final class MouseActionDispatcher {
    // The event tap passes these events through without interpreting them as physical button input.
    static let syntheticEventTag: Int64 = 0x4E4D_4143

    private enum Operation {
        case key(SpaceShortcut)
        case middleClick
        case mediaKey(Int)
        case openApplication(URL)
    }

    private let missionControlApp = installedApplication(named: ["Mission Control"])
    private let appLauncher = installedApplication(named: ["Apps", "Launchpad"])
    private var systemShortcuts: [MouseAction: SpaceShortcut] = [:]
    private(set) var postingAllowed = false

    init() {
        refresh()
    }

    func refresh() {
        postingAllowed = CGPreflightPostEventAccess()
        let entries = SpaceShortcut.readEntries()
        let shortcuts: [MouseAction: SpaceShortcut?] = [
            .spaceLeft: SpaceShortcut.decode(entries["79"], defaultKey: CGKeyCode(kVK_LeftArrow)),
            .spaceRight: SpaceShortcut.decode(entries["81"], defaultKey: CGKeyCode(kVK_RightArrow)),
            .missionControl: SpaceShortcut.decode(entries["32"], defaultKey: CGKeyCode(kVK_UpArrow)),
            .appExpose: SpaceShortcut.decode(entries["33"], defaultKey: CGKeyCode(kVK_DownArrow)),
            .showDesktop: SpaceShortcut.decode(entries["36"], fallback: SpaceShortcut(
                key: CGKeyCode(kVK_F11), flags: .maskSecondaryFn
            )),
            .launchpad: SpaceShortcut.decode(entries["160"]),
        ]
        systemShortcuts = shortcuts.compactMapValues { $0 }
    }

    func isAvailable(_ binding: ActionBinding) -> Bool {
        operation(for: binding) != nil
    }

    func perform(_ binding: ActionBinding, at location: CGPoint, flags: CGEventFlags) {
        guard let operation = operation(for: binding) else { return }
        switch operation {
        case let .key(shortcut):
            shortcut.post(eventTag: Self.syntheticEventTag)
        case .middleClick:
            Self.postMiddleClick(at: location, flags: flags)
        case let .mediaKey(key):
            Self.postMediaKey(key)
        case let .openApplication(url):
            DispatchQueue.main.async {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func operation(for binding: ActionBinding) -> Operation? {
        if postingAllowed, let shortcut = systemShortcuts[binding.action] {
            return .key(shortcut)
        }
        switch binding.action {
        case .missionControl: return missionControlApp.map(Operation.openApplication)
        case .launchpad: return appLauncher.map(Operation.openApplication)
        default: break
        }
        guard postingAllowed else { return nil }

        switch binding.action {
        case .unassigned, .spaceLeft, .spaceRight, .missionControl, .appExpose, .showDesktop, .launchpad:
            return nil
        case .back: return Self.commandKey(kVK_ANSI_LeftBracket)
        case .forward: return Self.commandKey(kVK_ANSI_RightBracket)
        case .middleClick: return .middleClick
        case .copy: return Self.commandKey(kVK_ANSI_C)
        case .paste: return Self.commandKey(kVK_ANSI_V)
        case .zoomIn: return Self.commandKey(kVK_ANSI_Equal, flags: [.maskCommand, .maskShift])
        case .zoomOut: return Self.commandKey(kVK_ANSI_Minus)
        case .volumeUp: return .mediaKey(Int(NX_KEYTYPE_SOUND_UP))
        case .volumeDown: return .mediaKey(Int(NX_KEYTYPE_SOUND_DOWN))
        case .mute: return .mediaKey(Int(NX_KEYTYPE_MUTE))
        case .playPause: return .mediaKey(Int(NX_KEYTYPE_PLAY))
        case .nextTrack: return .mediaKey(Int(NX_KEYTYPE_FAST))
        case .previousTrack: return .mediaKey(Int(NX_KEYTYPE_REWIND))
        case .customShortcut:
            guard let shortcut = binding.shortcut, shortcut.key < 255 else { return nil }
            return .key(SpaceShortcut(key: shortcut.key, flags: CGEventFlags(rawValue: shortcut.flags)))
        }
    }

    private static func commandKey(_ key: Int, flags: CGEventFlags = .maskCommand) -> Operation {
        .key(SpaceShortcut(key: CGKeyCode(key), flags: flags))
    }

    private static func installedApplication(named names: [String]) -> URL? {
        let directory = URL(fileURLWithPath: "/System/Applications", isDirectory: true)
        for name in names {
            let url = directory.appendingPathComponent("\(name).app", isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    private static func postMiddleClick(at location: CGPoint, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(mouseEventSource: source, mouseType: .otherMouseDown,
                                 mouseCursorPosition: location, mouseButton: .center),
              let up = CGEvent(mouseEventSource: source, mouseType: .otherMouseUp,
                               mouseCursorPosition: location, mouseButton: .center) else { return }
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            post(event)
        }
    }

    private static func postMediaKey(_ key: Int) {
        // Auxiliary control data places the key code above the key-down/up event code.
        func makeEvent(_ phase: Int) -> CGEvent? {
            let data = (key << 16) | (phase << 8)
            return NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                      modifierFlags: .init(rawValue: UInt(phase << 8)),
                                      timestamp: 0, windowNumber: 0, context: nil,
                                      subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
                                      data1: data, data2: -1)?.cgEvent
        }
        guard let down = makeEvent(Int(NX_KEYDOWN)), let up = makeEvent(Int(NX_KEYUP)) else { return }
        post(down)
        post(up)
    }

    private static func post(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        event.post(tap: .cghidEventTap)
    }
}
