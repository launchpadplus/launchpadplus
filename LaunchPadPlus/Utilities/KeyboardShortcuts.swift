import Cocoa

class KeyboardShortcuts {
    static let shared = KeyboardShortcuts()

    private var eventMonitor: Any?
    private weak var mainViewController: MainViewController?

    private init() {}

    func setup(with mainViewController: MainViewController) {
        self.mainViewController = mainViewController
        setupGlobalShortcuts()
    }

    private func setupGlobalShortcuts() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            return self?.handleKeyEvent(event) ?? event
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> NSEvent? {
        let modifierFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        switch (event.keyCode, modifierFlags) {
        case (53, []):
            exitEditModeIfActive()

            if mainViewController?.isShowingGroup == true {
                mainViewController?.closeGroupView()
                return nil
            }
            NSApplication.shared.hide(nil)
            return nil

        case (3, [.command]):
            focusSearch()
            return nil

        case (15, [.command]):
            refreshAppList()
            return nil

        case (12, [.command]):
            NSApplication.shared.terminate(nil)
            return nil

        default:
            return event
        }
    }

    private func exitEditModeIfActive() {
        mainViewController?.exitEditModeIfActive()
    }

    private func focusSearch() {
        guard let mainViewController = mainViewController else { return }
        DispatchQueue.main.async {
            mainViewController.view.window?.makeFirstResponder(mainViewController.searchFieldFromSearchView)
        }
    }

    private func refreshAppList() {
        guard let mainViewController = mainViewController else { return }
        DispatchQueue.main.async {
            mainViewController.refreshAppList()
        }
    }

    deinit {
        if let eventMonitor = eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }
}

extension MainViewController {
    var searchFieldFromSearchView: NSSearchField? {
        return searchView.searchField
    }

    func refreshAppList() {
        appManager.loadApplications()
    }

    func exitEditModeIfActive() {
        mainView.exitEditMode()

        if let groupContentView = groupContentView {
            groupContentView.exitEditMode()
        }
    }
}
