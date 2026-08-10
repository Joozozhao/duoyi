import Observation
import ServiceManagement

@MainActor
@Observable
final class LoginItemManager {
    private let service: SMAppService

    private(set) var status: SMAppService.Status
    private(set) var errorMessage: String?
    private(set) var isUpdating = false

    init(service: SMAppService = .mainApp) {
        self.service = service
        status = service.status
    }

    var isRequested: Bool {
        status == .enabled || status == .requiresApproval
    }

    var requiresApproval: Bool {
        status == .requiresApproval
    }

    var statusMessage: String {
        switch status {
        case .notRegistered:
            "未启用；双译不会在登录后自动打开。"
        case .enabled:
            "已启用；下次登录此 Mac 时会自动打开双译。"
        case .requiresApproval:
            "macOS 需要你在“登录项”中允许双译自动打开。"
        case .notFound:
            "系统暂时找不到双译的登录项。"
        @unknown default:
            "系统返回了未知的登录项状态。"
        }
    }

    func refresh(clearingError: Bool = true) {
        status = service.status
        if clearingError {
            errorMessage = nil
        }
    }

    func setLaunchAtLogin(_ shouldEnable: Bool) {
        errorMessage = nil
        isUpdating = true
        defer {
            refresh(clearingError: false)
            isUpdating = false
        }

        do {
            if shouldEnable {
                switch service.status {
                case .enabled:
                    break
                case .requiresApproval:
                    SMAppService.openSystemSettingsLoginItems()
                case .notRegistered, .notFound:
                    try service.register()
                @unknown default:
                    try service.register()
                }
            } else {
                switch service.status {
                case .enabled, .requiresApproval:
                    try service.unregister()
                case .notRegistered, .notFound:
                    break
                @unknown default:
                    break
                }
            }
        } catch {
            errorMessage = "无法更新登录项：\(error.localizedDescription)"
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
