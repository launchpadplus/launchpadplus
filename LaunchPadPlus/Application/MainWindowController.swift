import Cocoa

class MainWindowController: NSWindowController {
    private var mainViewController: MainViewController!

    override init(window: NSWindow?) {
        super.init(window: window)
        setupWindow()
    }

    convenience init() {
        let targetScreen = Self.getCurrentScreen()
        let visibleRect = targetScreen.visibleFrame

        let window = LaunchpadWindow(
            contentRect: visibleRect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.init(window: window)
    }

    private static func getCurrentScreen() -> NSScreen {
        let mouseLocation = NSEvent.mouseLocation

        for screen in NSScreen.screens {
            if screen.visibleFrame.contains(mouseLocation) {
                return screen
            }
            if screen.frame.contains(mouseLocation) {
                return screen
            }
        }

        if let mainScreen = NSScreen.main {
            return mainScreen
        }

        if let firstScreen = NSScreen.screens.first {
            return firstScreen
        }

        fatalError("No screens available")
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupWindow()
    }

    private func setupWindow() {
        guard let window = window else { return }

        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.styleMask.remove(.resizable)
        window.styleMask.remove(.titled)
        window.styleMask.insert(.fullSizeContentView)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        window.level = .normal
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.isMovableByWindowBackground = false

        mainViewController = MainViewController()
        window.contentViewController = mainViewController
        window.acceptsMouseMovedEvents = true
        window.makeFirstResponder(mainViewController.view)
        window.makeKeyAndOrderFront(nil)

        setupKeyboardMonitoring()
    }

    private func setupKeyboardMonitoring() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                if let mainVC = self?.mainViewController, mainVC.isShowingGroup {
                    mainVC.closeGroupView()
                    return nil
                }

                if self?.shouldCloseMainWindow() == true {
                    self?.window?.orderOut(nil)
                }
                return nil
            }
            return event
        }
    }

    private func shouldCloseMainWindow() -> Bool {
        if NSApp.modalWindow != nil {
            return false
        }

        let mainWindow = self.window
        for window in NSApp.windows {
            if window === mainWindow {
                continue
            }

            if window.isVisible && !window.isSheet {
                return false
            }
        }

        return true
    }
}
