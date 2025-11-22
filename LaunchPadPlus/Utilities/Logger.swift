import Foundation
import os.log

class Logger {
    static let shared = Logger()
    private let appLog = OSLog(subsystem: "net.launchpadplus.app", category: "App")

    func logInfo(_ message: String, type: OSLogType = .default) {
        os_log("%{public}@", log: appLog, type: type, message)
    }

    func logError(_ message: String, error: Error? = nil) {
        let errorMessage = error != nil ? "\(message): \(error!.localizedDescription)" : message
        os_log("%{public}@", log: appLog, type: .error, errorMessage)
    }

    func logAppLaunch(_ app: AppInfo, success: Bool) {
        let message = success ? "Successfully launched app: \(app.name)" : "Failed to launch app: \(app.name)"
        let type: OSLogType = success ? .info : .error
        logInfo(message, type: type)

        if success {
            NotificationCenter.default.post(
                name: Notification.Name(Constants.Notifications.appLaunched),
                object: app
            )
        }
    }
}
