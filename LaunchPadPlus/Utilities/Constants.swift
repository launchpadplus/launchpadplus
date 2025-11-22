import Foundation
import AppKit

struct Constants {
    struct Paths {
        static let applicationsDirectory = "/Applications"
        static let utilitiesDirectory = "/Applications/Utilities"
        static let systemApplicationsDirectory = "/System/Applications"
        static let systemCoreServicesDirectory = "/System/Library/CoreServices"
        static var userApplicationsDirectory: String {
            return "/Users/\(NSUserName())/Applications"
        }
    }

    struct Notifications {
        static let appLaunched = "AppLaunchedNotification"
        static let appGroupCreated = "AppGroupCreatedNotification"
        static let appGroupDeleted = "AppGroupDeletedNotification"
        static let appsReloaded = "AppsReloadedNotification"
    }
}
