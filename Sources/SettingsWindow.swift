import AppKit
import SwiftUI

enum SettingsPermission {
    case accessibility, inputMonitoring, eventPosting

    var explanation: String {
        switch self {
        case .accessibility: return "授权后即可使用滚轮调整和按键映射。"
        case .inputMonitoring: return "允许输入监控后即可监听鼠标按键。"
        case .eventPosting: return "如果刚开启辅助功能，请退出并重新打开应用。"
        }
    }

    var buttonTitle: String {
        self == .inputMonitoring ? "打开输入监控设置…" : "打开辅助功能设置…"
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    private let state: SettingsState
    private let loginItem: LoginItemSettings
    private var controller: NSWindowController?

    init(
        configuration: MouseConfiguration,
        loginItem: LoginItemSettings,
        onChange: @escaping (MouseConfiguration) -> Void,
        onRecord: @escaping (Bool) -> Void,
        openPermission: @escaping (SettingsPermission) -> Void
    ) {
        state = SettingsState(
            configuration: configuration, onChange: onChange, onRecord: onRecord, openPermission: openPermission
        )
        self.loginItem = loginItem
        super.init()
    }

    func show() {
        if controller == nil {
            let tabs = SettingsTabs()
            tabs.tabStyle = .toolbar
            tabs.tabViewItems = [
                Self.tab("按键", symbol: "computermouse", view: ButtonSettings(state: state)),
                Self.tab("滚轮", symbol: "arrow.up.arrow.down", view: ScrollSettings(state: state)),
                Self.tab("通用", symbol: "gearshape", view: GeneralSettings(loginItem: loginItem)),
            ]
            let window = NSWindow(contentViewController: tabs)
            window.title = "鼠标设置"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 500, height: 350)
            window.setContentSize(NSSize(width: 620, height: 680))
            window.delegate = self
            window.center()
            tabs.didChangeTab = { [weak state, weak window] index in
                if index != 0 {
                    state?.endShortcutCapture()
                    state?.setMouseRecording(false)
                }
                if let window {
                    Self.resize(window, contentHeight: index == 0 ? 680 : 370)
                }
            }
            controller = NSWindowController(window: window)
        }

        NSApp.activate(ignoringOtherApps: true)
        controller?.showWindow(nil)
        controller?.window?.makeKeyAndOrderFront(nil)
    }

    private static func tab<Content: View>(_ title: String, symbol: String, view: Content) -> NSTabViewItem {
        let hosting = NSHostingController(rootView: view)
        hosting.title = "鼠标设置"
        hosting.sizingOptions = []
        let item = NSTabViewItem(viewController: hosting)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    private static func resize(_ window: NSWindow, contentHeight: CGFloat) {
        guard window.isVisible, let screen = window.screen else { return }
        var frame = window.frame
        let chromeHeight = frame.height - window.contentLayoutRect.height
        let visible = screen.visibleFrame
        frame.size.height = min(contentHeight + chromeHeight, visible.height)
        frame.origin.y = max(visible.minY, min(window.frame.maxY, visible.maxY) - frame.height)
        window.setFrame(frame, display: true, animate: true)
    }

    func update(configuration: MouseConfiguration, canRecord: Bool, isRecording: Bool, permission: SettingsPermission?) {
        if state.configuration != configuration { state.configuration = configuration }
        if state.canRecord != canRecord { state.canRecord = canRecord }
        if state.isRecording != isRecording { state.isRecording = isRecording }
        if state.permission != permission { state.permission = permission }
    }

    func select(button: Int64) {
        state.select(button: button)
    }

    var isVisible: Bool { controller?.window?.isVisible == true }

    func windowDidResignKey(_ notification: Notification) {
        state.endShortcutCapture()
    }

    func windowWillClose(_ notification: Notification) {
        state.endShortcutCapture()
        state.setMouseRecording(false)
    }
}

private final class SettingsTabs: NSTabViewController {
    var didChangeTab: ((Int) -> Void)?

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        didChangeTab?(selectedTabViewItemIndex)
    }

    override func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace] + super.toolbarDefaultItemIdentifiers(toolbar) + [.flexibleSpace]
    }
}

private final class SettingsState: ObservableObject {
    @Published var configuration: MouseConfiguration
    @Published private(set) var selectedButton: Int64
    @Published var canRecord = false
    @Published var isRecording = false
    @Published var permission: SettingsPermission?
    @Published private(set) var shortcutTrigger: MouseTrigger?

    let openPermission: (SettingsPermission) -> Void
    private let onChange: (MouseConfiguration) -> Void
    private let onRecord: (Bool) -> Void
    private var shortcutMonitor: Any?

    init(
        configuration: MouseConfiguration, onChange: @escaping (MouseConfiguration) -> Void,
        onRecord: @escaping (Bool) -> Void, openPermission: @escaping (SettingsPermission) -> Void
    ) {
        self.configuration = configuration
        self.onChange = onChange
        self.onRecord = onRecord
        self.openPermission = openPermission
        selectedButton = configuration.buttons.keys.filter(MouseConfiguration.supportedButtons.contains).min()
            ?? MouseConfiguration.supportedButtons.lowerBound
    }

    deinit {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
    }

    static func buttonTitle(_ button: Int64) -> String {
        button == 2 ? "中键 · 按钮 3" : "按钮 \(button + 1)"
    }

    var configuredButtons: [Int64] { configuration.buttons.keys.sorted() }

    func binding<Value>(_ path: WritableKeyPath<MouseConfiguration, Value>) -> Binding<Value> {
        Binding(get: { self.configuration[keyPath: path] }, set: { self.change(path, to: $0) })
    }

    var bindings: [MouseTrigger: ActionBinding] {
        configuration.buttons[selectedButton] ?? [:]
    }

    func select(button: Int64) {
        guard MouseConfiguration.supportedButtons.contains(button), selectedButton != button else { return }
        endShortcutCapture()
        selectedButton = button
    }

    func change<Value>(_ path: WritableKeyPath<MouseConfiguration, Value>, to value: Value) {
        var updated = configuration
        updated[keyPath: path] = value
        commit(updated)
    }

    func setMouseRecording(_ enabled: Bool) {
        guard enabled != isRecording, !enabled || canRecord else { return }
        if enabled { endShortcutCapture() }
        isRecording = enabled
        onRecord(enabled)
    }

    func setBinding(_ binding: ActionBinding?, for trigger: MouseTrigger) {
        endShortcutCapture()
        var revised = bindings
        revised[trigger] = binding
        saveBindings(revised)
    }

    var canSwapHorizontalBindings: Bool {
        bindings[.dragLeft] != bindings[.dragRight]
    }

    func swapHorizontalBindings() {
        endShortcutCapture()
        var revised = bindings
        let left = revised[.dragLeft]
        revised[.dragLeft] = revised[.dragRight]
        revised[.dragRight] = left
        saveBindings(revised)
    }

    func removeButtonBindings() {
        endShortcutCapture()
        saveBindings([:])
        if let next = configuration.buttons.keys.filter(MouseConfiguration.supportedButtons.contains).min() {
            select(button: next)
        }
    }

    func beginShortcutCapture(for trigger: MouseTrigger) {
        endShortcutCapture()
        setMouseRecording(false)
        shortcutTrigger = trigger
    }

    func monitorShortcutCapture(in field: NSButton, for trigger: MouseTrigger) {
        guard shortcutTrigger == trigger, shortcutMonitor == nil else { return }
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak field] event in
            guard let self, let field, let window = field.window, window.isKeyWindow,
                  window.firstResponder === field, event.window == nil || event.window === window else {
                return event
            }
            if event.isARepeat { return nil }
            if event.keyCode == 53 {
                self.endShortcutCapture()
            } else {
                let shortcut = Self.recordedShortcut(from: event)
                self.setBinding(ActionBinding(action: .customShortcut, shortcut: shortcut), for: trigger)
            }
            return nil
        }
    }

    func endShortcutCapture() {
        if let shortcutMonitor {
            NSEvent.removeMonitor(shortcutMonitor)
            self.shortcutMonitor = nil
        }
        if shortcutTrigger != nil { shortcutTrigger = nil }
    }

    private func saveBindings(_ bindings: [MouseTrigger: ActionBinding]) {
        var updated = configuration
        updated.buttons[selectedButton] = bindings.isEmpty ? nil : bindings
        commit(updated)
    }

    private func commit(_ updated: MouseConfiguration) {
        guard configuration != updated else { return }
        configuration = updated
        onChange(updated)
    }

    private static func recordedShortcut(from event: NSEvent) -> RecordedShortcut {
        let modifiers: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        let pressed = modifiers.filter { event.modifierFlags.contains($0.0) }
        let flags = pressed.reduce(UInt64(0)) { $0 | UInt64($1.0.rawValue) }
        let prefix = pressed.map { $0.1 }.joined()
        let namedKeys: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "空格", 51: "⌫", 76: "数字键盘 ↩", 114: "帮助",
            115: "Home", 116: "Page Up", 117: "⌦", 119: "End", 121: "Page Down",
            123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
            105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
            80: "F19", 90: "F20",
        ]
        let characters = event.charactersIgnoringModifiers?.trimmingCharacters(in: .controlCharacters)
        let title = namedKeys[event.keyCode] ??
            characters.flatMap { $0.isEmpty ? nil : $0.uppercased() } ?? "键码 \(event.keyCode)"
        return RecordedShortcut(key: event.keyCode, flags: flags, label: prefix + title)
    }
}

private struct ButtonSettings: View {
    @ObservedObject var state: SettingsState

    var body: some View {
        Form {
            PermissionSection(state: state)
            Section("鼠标按键") {
                Toggle("启用按键映射", isOn: state.binding(\.mappingsEnabled))

                Picker("配置按键", selection: Binding(get: { state.selectedButton }, set: state.select(button:))) {
                    if !state.configuredButtons.isEmpty {
                        Section("已配置") {
                            buttonChoices(state.configuredButtons)
                        }
                    }
                    Section("其他按键") {
                        buttonChoices(MouseConfiguration.supportedButtons.filter { !state.configuredButtons.contains($0) })
                    }
                }
                .pickerStyle(.menu)

                LabeledContent {
                    Button(state.isRecording ? "取消录入" : "录入按键…") {
                        state.setMouseRecording(!state.isRecording)
                    }
                    .disabled(!state.canRecord && !state.isRecording)
                } label: {
                    Text(state.isRecording ? "请按一下中键或侧键" : "从鼠标录入按键")
                }
            }

            Section("按键动作") {
                actionRow(.click)
                actionRow(.doubleClick)
                actionRow(.hold)
            }

            Section("拖动动作") {
                actionRow(.dragLeft)
                actionRow(.dragRight)
                actionRow(.dragUp)
                actionRow(.dragDown)
                SettingsSlider(
                    title: "拖动阈值", value: state.binding(\.dragThreshold),
                    range: MouseConfiguration.dragThresholdRange, step: 4,
                    formatted: String(format: "%.0f pt", state.configuration.dragThreshold),
                    showsTickMarks: false
                )
                .help("按住按键并拖动。松开时，指针离起点越远，越容易达到阈值。")
                Button("交换左右拖动动作") { state.swapHorizontalBindings() }
                    .disabled(!state.canSwapHorizontalBindings)
            }

            Section {
                Button("移除此按键的映射", role: .destructive) { state.removeButtonBindings() }
                    .disabled(state.bindings.isEmpty)
            }
        }
        .formStyle(.grouped)
    }

    private func buttonChoices(_ buttons: [Int64]) -> some View {
        ForEach(buttons, id: \.self) { button in
            Text(SettingsState.buttonTitle(button)).tag(button)
        }
    }

    private func actionRow(_ trigger: MouseTrigger) -> some View {
        HStack {
            Text(trigger.title)
                .accessibilityHidden(true)
            Spacer()
            if state.shortcutTrigger == trigger {
                ShortcutCaptureControl(state: state, trigger: trigger)
                    .frame(width: 172, height: 23)
            } else {
                actionMenu(for: trigger)
            }
        }
    }

    private func actionMenu(for trigger: MouseTrigger) -> some View {
        let binding = state.bindings[trigger]
        let title = binding?.shortcut?.label ?? binding?.action.title ?? MouseAction.unassigned.title
        return Menu {
            Button("清除动作") { state.setBinding(nil, for: trigger) }
                .disabled(binding == nil)
            Section("桌面与窗口") {
                actionChoices([.spaceLeft, .spaceRight, .missionControl, .appExpose, .showDesktop, .launchpad], for: trigger)
            }
            Section("浏览与编辑") {
                actionChoices([.back, .forward, .middleClick, .copy, .paste, .zoomIn, .zoomOut], for: trigger)
            }
            Section("声音与媒体") {
                actionChoices([.volumeUp, .volumeDown, .mute, .playPause, .nextTrack, .previousTrack], for: trigger)
            }
            Divider()
            Button("录入自定快捷键…") { state.beginShortcutCapture(for: trigger) }
        } label: {
            Text(title)
        }
        .accessibilityLabel("\(trigger.title)的动作")
        .accessibilityValue(title)
        .help(title)
    }

    private func actionChoices(_ actions: [MouseAction], for trigger: MouseTrigger) -> some View {
        ForEach(actions, id: \.self) { action in
            Button {
                state.setBinding(ActionBinding(action: action), for: trigger)
            } label: {
                if state.bindings[trigger]?.action == action {
                    Label(action.title, systemImage: "checkmark")
                } else {
                    Text(action.title)
                }
            }
        }
    }
}

private struct ScrollSettings: View {
    @ObservedObject var state: SettingsState

    var body: some View {
        Form {
            PermissionSection(state: state)
            Section("滚动方向") {
                Toggle("反转垂直滚动", isOn: state.binding(\.reverseVertical))
                Toggle("反转水平滚动", isOn: state.binding(\.reverseHorizontal))
            }
            Section("滚动方式") {
                SettingsSlider(
                    title: "滚动速度", value: state.binding(\.scrollSpeed), range: 0.5...3, step: 0.1,
                    formatted: String(format: "%.1f×", state.configuration.scrollSpeed)
                )
                Toggle("平滑滚动", isOn: state.binding(\.smoothScrolling))
            }
        }
        .formStyle(.grouped)
    }
}

private struct GeneralSettings: View {
    @ObservedObject var loginItem: LoginItemSettings

    var body: some View {
        Form {
            Section("启动") {
                Toggle("登录时自动启动", isOn: Binding(
                    get: { loginItem.isRegistered }, set: loginItem.setEnabled
                ))

                if loginItem.needsApproval {
                    LabeledContent {
                        Button("打开登录项设置…", action: loginItem.openSystemSettings)
                    } label: {
                        Text("等待在系统设置中允许")
                            .foregroundStyle(.secondary)
                    }
                }
                if let message = loginItem.errorMessage {
                    Text(message).foregroundStyle(.secondary)
                }
            }

            Section("关于 Normal Mouse") {
                LabeledContent("版本", value: appInfo("CFBundleShortVersionString"))
                LabeledContent("构建号", value: appInfo("CFBundleVersion"))
                LabeledContent("最低 macOS 版本", value: appInfo("LSMinimumSystemVersion"))
            }
        }
        .formStyle(.grouped)
    }

    private func appInfo(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "—"
    }
}

private struct SettingsSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let formatted: String
    var showsTickMarks = true

    var body: some View {
        LabeledContent(title) {
            slider
                .labelsHidden()
                .frame(width: 144)
            Text(formatted)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 49, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var slider: some View {
        if showsTickMarks {
            Slider(value: $value, in: range, step: step) { Text(title) }
        } else {
            Slider(value: steppedValue, in: range) { Text(title) }
        }
    }

    private var steppedValue: Binding<Double> {
        Binding(get: { value }, set: { proposed in
            let steps = ((proposed - range.lowerBound) / step).rounded()
            value = min(range.upperBound, range.lowerBound + steps * step)
        })
    }
}

private struct PermissionSection: View {
    @ObservedObject var state: SettingsState

    var body: some View {
        if let permission = state.permission {
            Section("系统权限") {
                LabeledContent {
                    Button(permission.buttonTitle) { state.openPermission(permission) }
                } label: {
                    Text(permission.explanation)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct ShortcutCaptureControl: NSViewRepresentable {
    let state: SettingsState
    let trigger: MouseTrigger

    func makeNSView(context: Context) -> ShortcutCaptureButton {
        let field = ShortcutCaptureButton()
        field.title = "按下快捷键 · Esc 取消"
        field.bezelStyle = .rounded
        field.setAccessibilityLabel("\(trigger.title)的快捷键录入")
        field.setAccessibilityHelp("按下快捷键进行录入，按 Esc 或再次点按取消")
        field.activateCapture = { [weak state] field in state?.monitorShortcutCapture(in: field, for: trigger) }
        field.cancelCapture = { [weak state] in state?.endShortcutCapture() }
        field.target = field
        field.action = #selector(ShortcutCaptureButton.cancel)
        return field
    }

    func updateNSView(_ nsView: ShortcutCaptureButton, context: Context) {}
}

private final class ShortcutCaptureButton: NSButton {
    var activateCapture: ((NSButton) -> Void)?
    var cancelCapture: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, window.isKeyWindow,
                  window.makeFirstResponder(self) else { return }
            self.activateCapture?(self)
        }
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window?.firstResponder !== self else { return }
                self.cancel()
            }
        }
        return resigned
    }

    @objc func cancel() {
        cancelCapture?()
    }
}
