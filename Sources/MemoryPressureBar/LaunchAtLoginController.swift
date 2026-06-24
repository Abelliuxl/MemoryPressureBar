import Foundation
import ServiceManagement

enum LaunchAtLoginController {
    static var isSupported: Bool {
        if #available(macOS 13.0, *) {
            true
        } else {
            false
        }
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            SMAppService.mainApp.status == .enabled
        } else {
            false
        }
    }

    static var requiresApproval: Bool {
        if #available(macOS 13.0, *) {
            SMAppService.mainApp.status == .requiresApproval
        } else {
            false
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        guard isSupported else {
            return
        }

        if #available(macOS 13.0, *) {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
        }
    }
}
