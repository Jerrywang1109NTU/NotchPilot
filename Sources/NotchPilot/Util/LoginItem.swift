import ServiceManagement

/// Launch-at-login via the modern SMAppService API.
/// Note: for this to persist, run NotchPilot.app from a stable location (e.g. /Applications).
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    @discardableResult
    static func setEnabled(_ on: Bool) -> Bool {
        do {
            if on {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else {
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            }
            return true
        } catch {
            NSLog("NotchPilot login item error: \(error)")
            return false
        }
    }
}
