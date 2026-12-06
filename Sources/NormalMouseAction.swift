import AppKit
import ApplicationServices
import OSLog

@main
final class NormalMouseAction: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let enabledKey = "MouseEnhancementsEnabled"
    private let tap = MouseEventTap()
    private let loginItem = LoginItemSettings()
    private let preferences = UserDefaults.standard
    private let logger = Logger(subsystem: "local.normalmouseaction", category: "Input")
    private let activeIcon = StatusBarIcon.active.image()
    private let inactiveIcon = StatusBarIcon.inactive.image()
    private var configuration = MouseConfiguration.defaults
    private var settingsWindow: SettingsWindow?
    private var statusItem: NSStatusItem!
    private var refreshTimer: Timer?
    private var lastStatus: String?
    private var enhancementsEnabled = true
    private var lastAccessibilityTrust: Bool?
    private var isRelaunching = false

    static func main() {
        let app = NSApplication.shared
        let delegate = NormalMouseAction()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        preferences.register(defaults: [Self.enabledKey: true])
        enhancementsEnabled = preferences.bool(forKey: Self.enabledKey)
        configuration = MouseConfiguration.load(from: preferences)
        tap.filter.didBind = { [weak self] button in
            guard let self else { return }
            if self.configuration.buttons[button] == nil {
                self.configuration.buttons[button] = [:]
            }
            self.applyConfiguration(self.configuration)
            self.settingsWindow?.select(button: button)
            self.logger.info("Recorded mouse button \(button + 1, privacy: .public)")
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        refresh()

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer

        let arguments = CommandLine.arguments
        if arguments.contains("--settings") || (arguments.contains("--installed") && pendingPermission != nil) {
            openSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
        tap.stop()
    }

    private func refresh() {
        guard !isRelaunching else { return }
        if settingsWindow?.isVisible == true { loginItem.refresh() }
        guard enhancementsEnabled else {
            tap.stop()
            lastAccessibilityTrust = nil
            updateStatus()
            return
        }

        let trusted = AXIsProcessTrusted()
        let justGrantedAccessibility = lastAccessibilityTrust == false && trusted
        lastAccessibilityTrust = trusted
        tap.dispatcher.refresh()
        tap.apply(configuration)
        if trusted {
            tap.start()
        } else if tap.isRunning {
            tap.stop()
        }
        updateStatus()

        // A process that first checked before authorization can keep a stale
        // answer for synthetic input. Retry in a fresh instance after the grant.
        if justGrantedAccessibility && pendingPermission == .eventPosting {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.pendingPermission == .eventPosting else { return }
                self.relaunch()
            }
        }
    }

    private func applyConfiguration(_ configuration: MouseConfiguration) {
        self.configuration = configuration.normalized()
        self.configuration.save(to: preferences)
        tap.apply(self.configuration)
        updateStatus()
    }

    private var pendingPermission: SettingsPermission? {
        guard enhancementsEnabled else { return nil }
        if !AXIsProcessTrusted() { return .accessibility }
        if !tap.isRunning { return .inputMonitoring }
        if !tap.dispatcher.postingAllowed && (configuration.mappingsEnabled || configuration.smoothScrolling) {
            return .eventPosting
        }
        return nil
    }

    private var isMouseActive: Bool {
        guard enhancementsEnabled, tap.isRunning else { return false }
        if tap.filter.isBinding || configuration.reverseVertical || configuration.reverseHorizontal
            || configuration.scrollSpeed != 1 || (configuration.smoothScrolling && tap.dispatcher.postingAllowed) {
            return true
        }
        return configuration.mappingsEnabled && configuration.buttons.values.contains { bindings in
            bindings.values.contains(where: tap.dispatcher.isAvailable)
        }
    }

    private func status(for permission: SettingsPermission?) -> String {
        if isRelaunching { return "正在重新启动鼠标增强" }
        if !enhancementsEnabled { return "鼠标增强已暂停" }
        switch permission {
        case .accessibility: return "等待授权「辅助功能」"
        case .inputMonitoring: return "等待启动鼠标事件监听"
        case .eventPosting, nil:
            if tap.filter.isBinding { return "请按一下要录入的鼠标按钮" }
            if permission == .eventPosting { return "等待授权鼠标动作" }
            return isMouseActive ? "鼠标功能运行中" : "鼠标功能已暂停"
        }
    }

    private func updateStatus() {
        let permission = pendingPermission
        let status = status(for: permission)
        if let button = statusItem.button {
            let image = isMouseActive ? activeIcon : inactiveIcon
            let title = tap.filter.isBinding ? "录入按键" : (image == nil ? "鼠标" : "")
            if button.image !== image || button.title != title {
                button.image = image
                button.title = title
                button.imagePosition = image == nil ? .noImage : (title.isEmpty ? .imageOnly : .imageLeading)
            }
            let description = "NormalMouseAction · \(status)"
            if button.toolTip != description {
                button.toolTip = description
                button.setAccessibilityLabel(description)
            }
        }
        settingsWindow?.update(
            configuration: configuration, canRecord: tap.isRunning,
            isRecording: tap.filter.isBinding, permission: permission
        )
        if status != lastStatus {
            logger.info("\(status, privacy: .public)")
            lastStatus = status
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
        loginItem.refresh()
        let permission = pendingPermission
        menu.removeAllItems()
        add(status(for: permission), to: menu, action: nil)
        menu.addItem(.separator())

        add(enhancementsEnabled ? "暂停鼠标增强" : "启用鼠标增强", to: menu, action: #selector(toggleEnhancements))
        if let permission {
            let action = permission == .inputMonitoring ? #selector(openInputMonitoring) : #selector(openAccessibility)
            add(permission.buttonTitle, to: menu, action: action)
            if permission == .eventPosting || permission == .inputMonitoring {
                add("重新启动鼠标增强", to: menu, action: #selector(relaunch))
            }
        }

        add("鼠标设置…", to: menu, action: #selector(openSettings))
        add("登录时自动启动", to: menu, action: #selector(toggleLoginItem), checked: loginItem.isRegistered)
        if loginItem.needsApproval {
            menu.items.last?.state = .mixed
            add("打开登录项设置…", to: menu, action: #selector(openLoginItemSettings))
        }
        add("反转垂直滚轮", to: menu, action: #selector(toggleScroll), checked: configuration.reverseVertical)
        add("启用按键映射", to: menu, action: #selector(toggleMappings), checked: configuration.mappingsEnabled)
        menu.addItem(.separator())
        add("退出 NormalMouseAction", to: menu, action: #selector(quit))
    }

    private func add(_ title: String, to menu: NSMenu, action: Selector?, checked: Bool = false) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = action != nil
        item.state = checked ? .on : .off
        menu.addItem(item)
    }

    @objc private func openSettings() {
        loginItem.refresh()
        if settingsWindow == nil {
            settingsWindow = SettingsWindow(
                configuration: configuration,
                loginItem: loginItem,
                onChange: { [weak self] configuration in self?.applyConfiguration(configuration) },
                onRecord: { [weak self] recording in
                    guard let self else { return }
                    self.tap.filter.isBinding = recording && self.tap.isRunning
                    self.updateStatus()
                },
                openPermission: { [weak self] permission in
                    if permission == .inputMonitoring {
                        self?.openInputMonitoring()
                    } else {
                        self?.openAccessibility()
                    }
                }
            )
        }
        updateStatus()
        settingsWindow?.show()
    }

    @objc private func toggleLoginItem() {
        loginItem.refresh()
        loginItem.setEnabled(!loginItem.isRegistered)
        if let message = loginItem.errorMessage {
            let alert = NSAlert()
            alert.messageText = "无法更新登录项"
            alert.informativeText = message
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func openLoginItemSettings() {
        loginItem.openSystemSettings()
    }

    @objc private func toggleScroll() {
        configuration.reverseVertical.toggle()
        applyConfiguration(configuration)
    }

    @objc private func toggleEnhancements() {
        enhancementsEnabled.toggle()
        preferences.set(enhancementsEnabled, forKey: Self.enabledKey)
        refresh()
        if enhancementsEnabled && pendingPermission != nil { openSettings() }
    }

    @objc private func relaunch() {
        guard enhancementsEnabled, !isRelaunching else { return }
        let keepSettings = settingsWindow?.isVisible == true
        isRelaunching = true
        tap.stop()
        updateStatus()

        let launch = NSWorkspace.OpenConfiguration()
        launch.createsNewApplicationInstance = true
        launch.activates = keepSettings
        launch.arguments = keepSettings ? ["--settings"] : []
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: launch) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.logger.error("Could not restart NormalMouseAction: \(error.localizedDescription, privacy: .public)")
                    self.isRelaunching = false
                    self.refresh()
                } else {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
    }

    @objc private func toggleMappings() {
        configuration.mappingsEnabled.toggle()
        applyConfiguration(configuration)
    }

    @objc private func openAccessibility() {
        if !AXIsProcessTrusted() {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        } else if !tap.dispatcher.postingAllowed {
            _ = CGRequestPostEventAccess()
        }
        openPrivacySettings("Privacy_Accessibility")
    }

    @objc private func openInputMonitoring() {
        _ = CGRequestListenEventAccess()
        openPrivacySettings("Privacy_ListenEvent")
    }

    private func openPrivacySettings(_ section: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + section) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
