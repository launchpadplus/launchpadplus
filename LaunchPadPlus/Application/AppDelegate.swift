import Cocoa
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var mainWindowController: MainWindowController!
    private let fsEventsMonitor = FSEventsMonitor.shared

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        setupMenuBar()

        mainWindowController = MainWindowController()
        mainWindowController.showWindow(nil)
        window = mainWindowController.window
        NSApp.activate(ignoringOtherApps: true)

        setupFSEventsMonitor()

        if let mainVC = mainWindowController.contentViewController as? MainViewController {
            mainVC.appManager.validateAndSyncApps()
        }
    }

    private func deleteDatabase() {
        let fileManager = FileManager.default
        let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let appDirectory = appSupportURL.appendingPathComponent("LaunchpadPlus")
        let dbPath = appDirectory.appendingPathComponent("launchpad.db").path

        if fileManager.fileExists(atPath: dbPath) {
            _ = try? fileManager.removeItem(atPath: dbPath)
        }
    }

    func applicationWillTerminate(_ aNotification: Notification) {
        fsEventsMonitor.stopMonitoring()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let windowController = mainWindowController else {
            return true
        }

        if windowController.window?.isVisible == false {
            windowController.showWindow(nil)
        }

        windowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        return true
    }

    private func setupFSEventsMonitor() {
        fsEventsMonitor.onAppChanged = { [weak self] in
            guard let self = self,
                  let mainVC = self.mainWindowController.contentViewController as? MainViewController else {
                return
            }

            mainVC.appManager.validateAndSyncApps()
        }

        fsEventsMonitor.startMonitoring()
    }

    private func setupMenuBar() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()

        let aboutItem = NSMenuItem(
            title: "About LaunchPad+",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(aboutItem)
        appMenu.addItem(NSMenuItem.separator())
        
        let hideItem = NSMenuItem(
            title: "Hide LaunchPad+",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(hideItem)

        let hideOthersItem = NSMenuItem(
            title: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)

        let showAllItem = NSMenuItem(
            title: "Show All",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(showAllItem)

        appMenu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "Quit LaunchPad+",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenu.addItem(quitItem)

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
