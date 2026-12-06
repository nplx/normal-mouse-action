import ServiceManagement
import SwiftUI

final class LoginItemSettings: ObservableObject {
    private let service = SMAppService.mainApp
    @Published private(set) var status: SMAppService.Status = .notRegistered
    @Published private(set) var errorMessage: String?

    init() {
        refresh()
    }

    var isRegistered: Bool {
        status == .enabled || status == .requiresApproval
    }

    var needsApproval: Bool { status == .requiresApproval }

    func refresh() {
        let current = service.status
        if status != current { status = current }
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        errorMessage = nil
        guard isRegistered != enabled else { return }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            refresh()
        } catch {
            refresh()
            if isRegistered != enabled { errorMessage = error.localizedDescription }
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
