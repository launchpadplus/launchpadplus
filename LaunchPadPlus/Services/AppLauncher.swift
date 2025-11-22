import Foundation
import AppKit

class AppLauncher {
    static let shared = AppLauncher()

    private let workspace = NSWorkspace.shared

    private init() {}

    func launch(_ app: AppInfo) -> Bool {
        var success = false
        let semaphore = DispatchSemaphore(value: 0)
        
        workspace.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration()) { runningApp, error in
            if let error = error {
                Logger.shared.logError("Failed to launch app: \(app.name)", error: error)
                Logger.shared.logAppLaunch(app, success: false)
                success = false
            } else {
                success = true
            }
            semaphore.signal()
        }
        
        semaphore.wait()
        return success
    }

    func launchWithOptions(_ app: AppInfo, activates: Bool = true, hides: Bool = false, hidesOthers: Bool = false) -> Bool {
        var success = false
        let semaphore = DispatchSemaphore(value: 0)
        
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        configuration.hides = hides
        configuration.hidesOthers = hidesOthers
        
        workspace.openApplication(at: app.url, configuration: configuration) { runningApp, error in
            if let error = error {
                Logger.shared.logError("Failed to launch app with options: \(app.name)", error: error)
                Logger.shared.logAppLaunch(app, success: false)
                success = false
            } else {
                success = true
            }
            semaphore.signal()
        }
        
        semaphore.wait()
        return success
    }

    func openApplicationFolder(_ app: AppInfo) {
        workspace.selectFile(app.url.path, inFileViewerRootedAtPath: app.url.deletingLastPathComponent().path)
    }

    func showInFinder(_ app: AppInfo) {
        workspace.activateFileViewerSelecting([app.url])
    }

    func getApplicationInfo(_ app: AppInfo) -> [String: Any]? {
        guard let bundle = Bundle(url: app.url) else { return nil }
        return bundle.infoDictionary
    }

    func isApplicationRunning(_ app: AppInfo) -> Bool {
        let runningApps = workspace.runningApplications
        return runningApps.contains { $0.bundleIdentifier == app.bundleIdentifier }
    }

    func terminateApplication(_ app: AppInfo) -> Bool {
        let runningApps = workspace.runningApplications
        guard let runningApp = runningApps.first(where: { $0.bundleIdentifier == app.bundleIdentifier }) else {
            return false
        }
        return runningApp.terminate()
    }
}
