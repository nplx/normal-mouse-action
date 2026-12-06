import ApplicationServices
import Foundation

struct SpaceShortcut {
    let key: CGKeyCode
    let flags: CGEventFlags

    func post(eventTag: Int64) {
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else {
            return
        }

        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: eventTag)
        up.setIntegerValueField(.eventSourceUserData, value: eventTag)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    static func readEntries() -> [String: Any] {
        let domain = "com.apple.symbolichotkeys" as CFString
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any] ?? [:]
    }

    static func decode(_ entry: Any?, defaultKey: CGKeyCode) -> SpaceShortcut? {
        decode(entry, fallback: SpaceShortcut(key: defaultKey, flags: [.maskControl, .maskSecondaryFn]))
    }

    static func decode(_ entry: Any?, fallback: SpaceShortcut? = nil) -> SpaceShortcut? {
        guard let entry else { return fallback }
        guard let entry = entry as? [String: Any],
              entry["enabled"] as? Bool == true,
              let value = entry["value"] as? [String: Any],
              value["type"] as? String == "standard",
              let parameters = value["parameters"] as? [NSNumber],
              parameters.count == 3,
              let key = CGKeyCode(exactly: parameters[1].intValue), key < 255 else {
            return nil
        }
        return SpaceShortcut(key: key, flags: CGEventFlags(rawValue: parameters[2].uint64Value))
    }
}
