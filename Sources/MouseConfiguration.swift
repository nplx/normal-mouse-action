import Foundation

enum MouseTrigger: String, CaseIterable, Codable {
    case click, doubleClick, hold, dragLeft, dragRight, dragUp, dragDown

    var title: String {
        switch self {
        case .click: return "单击"
        case .doubleClick: return "双击"
        case .hold: return "长按后松开"
        case .dragLeft: return "向左拖动"
        case .dragRight: return "向右拖动"
        case .dragUp: return "向上拖动"
        case .dragDown: return "向下拖动"
        }
    }
}

enum MouseAction: String, CaseIterable, Codable {
    case unassigned, spaceLeft, spaceRight, missionControl, appExpose, showDesktop, launchpad
    case back, forward, middleClick, copy, paste, zoomIn, zoomOut
    case volumeUp, volumeDown, mute, playPause, nextTrack, previousTrack, customShortcut

    var title: String {
        switch self {
        case .unassigned: return "未绑定"
        case .spaceLeft: return "切换到左侧桌面"
        case .spaceRight: return "切换到右侧桌面"
        case .missionControl: return "调度中心（Mission Control）"
        case .appExpose: return "显示当前应用窗口"
        case .showDesktop: return "显示桌面"
        case .launchpad: return "打开启动台／应用"
        case .back: return "后退"
        case .forward: return "前进"
        case .middleClick: return "鼠标中键"
        case .copy: return "复制"
        case .paste: return "粘贴"
        case .zoomIn: return "放大"
        case .zoomOut: return "缩小"
        case .volumeUp: return "提高音量"
        case .volumeDown: return "降低音量"
        case .mute: return "静音"
        case .playPause: return "播放／暂停"
        case .nextTrack: return "下一首"
        case .previousTrack: return "上一首"
        case .customShortcut: return "自定义键盘快捷键"
        }
    }
}

struct RecordedShortcut: Codable, Equatable {
    var key: UInt16
    var flags: UInt64
    var label: String
}

struct ActionBinding: Codable, Equatable {
    var action: MouseAction
    var shortcut: RecordedShortcut? = nil
}

struct MouseConfiguration: Codable, Equatable {
    static let defaultButton: Int64 = 3
    static let supportedButtons: ClosedRange<Int64> = 2...31
    static let dragThresholdRange: ClosedRange<Double> = 12...400
    private static let storageKey = "MouseConfigurationV2"

    var reverseVertical: Bool
    var reverseHorizontal: Bool
    var scrollSpeed: Double
    var smoothScrolling: Bool
    var mappingsEnabled: Bool
    var dragThreshold: Double
    var buttons: [Int64: [MouseTrigger: ActionBinding]]

    static var defaults: MouseConfiguration {
        MouseConfiguration(
            reverseVertical: true, reverseHorizontal: true, scrollSpeed: 1,
            smoothScrolling: false, mappingsEnabled: true, dragThreshold: 32,
            buttons: [defaultButton: defaultSpaceMapping]
        )
    }

    static let defaultSpaceMapping: [MouseTrigger: ActionBinding] = [
        .dragLeft: ActionBinding(action: .spaceRight),
        .dragRight: ActionBinding(action: .spaceLeft),
    ]

    static func load(from preferences: UserDefaults) -> MouseConfiguration {
        if let data = preferences.data(forKey: storageKey),
           let configuration = try? JSONDecoder().decode(MouseConfiguration.self, from: data) {
            return configuration.normalized()
        }

        var configuration = defaults
        if let reverse = preferences.object(forKey: "ReverseScroll") as? Bool {
            configuration.reverseVertical = reverse
            configuration.reverseHorizontal = reverse
        }
        if let enabled = preferences.object(forKey: "SpaceGesture") as? Bool {
            configuration.mappingsEnabled = enabled
        }
        if let button = preferences.object(forKey: "SideButton") as? NSNumber,
           supportedButtons.contains(button.int64Value) {
            configuration.buttons = [button.int64Value: defaultSpaceMapping]
        }
        return configuration
    }

    func save(to preferences: UserDefaults) {
        if let data = try? JSONEncoder().encode(normalized()) {
            preferences.set(data, forKey: Self.storageKey)
        }
    }

    func normalized() -> MouseConfiguration {
        var configuration = self
        configuration.scrollSpeed = scrollSpeed.isFinite ? min(3, max(0.5, scrollSpeed)) : 1
        let range = Self.dragThresholdRange
        configuration.dragThreshold = dragThreshold.isFinite
            ? min(range.upperBound, max(range.lowerBound, dragThreshold)) : Self.defaults.dragThreshold
        configuration.buttons = buttons.filter { Self.supportedButtons.contains($0.key) }
        return configuration
    }
}
