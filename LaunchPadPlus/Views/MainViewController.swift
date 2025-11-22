import Cocoa
import Combine

private final class LaunchpadRootView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }
    override func resignFirstResponder() -> Bool { true }
}

class MainViewController: NSViewController {
    var appManager: AppManager!
    private var searchService: SearchService!
    var mainView: MainView!
    var searchView: SearchView!
    private var cancellables = Set<AnyCancellable>()
    private var clickOutsideMonitor: Any?

    private var groupOverlayView: NSView?
    var groupContentView: GroupView?
    private var currentGroup: AppGroup?
    var isShowingGroup: Bool = false

    override func loadView() {
        let screenSize = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        view = LaunchpadRootView(frame: NSRect(origin: .zero, size: screenSize))
        view.wantsLayer = true
        setupGradientBackground()
    }

    private func setupGradientBackground() {
        let backgroundView = BackgroundView()
        backgroundView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(backgroundView)
        NSLayoutConstraint.activate([
            backgroundView.topAnchor.constraint(equalTo: view.topAnchor),
            backgroundView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupServices()
        setupViews()
        setupConstraints()
        setupBindings()
        setupKeyboardShortcuts()
        setupClickOutsideBehavior()
    }

    private func setupServices() {
        appManager = AppManager()
        searchService = SearchService(appManager: appManager)
    }

    private func setupViews() {
        searchView = SearchView()
        searchView.translatesAutoresizingMaskIntoConstraints = false
        searchView.wantsLayer = true
        searchView.delegate = self

        mainView = MainView()
        mainView.translatesAutoresizingMaskIntoConstraints = false
        mainView.wantsLayer = true
        mainView.delegate = self

        view.addSubview(searchView)
        view.addSubview(mainView)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            searchView.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
            searchView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            searchView.heightAnchor.constraint(equalToConstant: 80),

            mainView.topAnchor.constraint(equalTo: searchView.bottomAnchor, constant: 20),
            mainView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mainView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mainView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -40)
        ])
    }

    private func setupBindings() {
        searchService.$searchResults
            .receive(on: DispatchQueue.main)
            .sink { [weak self] items in
                self?.mainView.updateItems(items)
            }
            .store(in: &cancellables)

        appManager.$isLoading
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isLoading in
                if isLoading {
                    self?.showLoadingIndicator()
                } else {
                    self?.hideLoadingIndicator()
                }
            }
            .store(in: &cancellables)
    }

    private func showLoadingIndicator() {
    }

    private func hideLoadingIndicator() {
    }

    private func setupKeyboardShortcuts() {
        KeyboardShortcuts.shared.setup(with: self)
    }

    private func setupClickOutsideBehavior() {
        clickOutsideMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self,
                  let window = self.view.window,
                  let contentView = window.contentView else {
                return event
            }

            if window.attachedSheet != nil {
                return event
            }

            if !self.shouldCloseMainWindow() {
                return event
            }

            if let searchField = self.searchView?.searchField {
                let pointInSearchField = searchField.convert(event.locationInWindow, from: nil)
                if searchField.bounds.contains(pointInSearchField) {
                    return event
                }
            }

            let pointInContent = contentView.convert(event.locationInWindow, from: nil)
            guard let hitView = contentView.hitTest(pointInContent) else {
                window.orderOut(nil)
                return nil
            }

            if self.shouldAllowInteraction(with: hitView) {
                return event
            }

            window.orderOut(nil)
            return nil
        }
    }

    private func shouldCloseMainWindow() -> Bool {
        if NSApp.modalWindow != nil {
            return false
        }

        let mainWindow = self.view.window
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

    private func shouldAllowInteraction(with view: NSView) -> Bool {
        if let searchField = searchView?.searchField,
           view === searchField || view.isDescendant(of: searchField) {
            return true
        }

        if let searchView = searchView,
           view === searchView || view.isDescendant(of: searchView) {
            return true
        }

        if view is AppIconView || view is GroupIconView {
            return true
        }

        if let groupContentView = groupContentView,
           view === groupContentView || view.isDescendant(of: groupContentView) {
            return true
        }

        if let groupOverlay = groupOverlayView,
           view === groupOverlay || view.isDescendant(of: groupOverlay) {
            return true
        }

        if let superview = view.superview {
            return shouldAllowInteraction(with: superview)
        }

        return false
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

extension MainViewController: SearchViewDelegate {
    func searchView(_ searchView: SearchView, didUpdateQuery query: String) {
        searchService.updateQuery(query)

        if query.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.view.window?.makeFirstResponder(self.mainView)
            }
        }
    }
}

extension MainViewController: MainViewDelegate {
    func mainView(_ mainView: MainView, didSelectApp app: AppInfo) {
        _ = AppLauncher.shared.launch(app)
    }

    func mainView(_ mainView: MainView, didRightClickApp app: AppInfo, at point: NSPoint) {
        showContextMenu(for: app, at: point, in: mainView)
    }

    func mainView(_ mainView: MainView, didCreateFolder draggedApp: AppInfo, with targetApp: AppInfo) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            if let existingGroup = self.appManager.findGroup(containing: targetApp) {
                self.appManager.addAppToGroup(draggedApp, group: existingGroup)
                self.openGroupView(group: existingGroup)
            } else {
                let targetIndex = self.appManager.indexOfLaunchpadItem(for: targetApp) ?? self.appManager.launchpadItems.count
                let result = self.appManager.createGroupFromApps(draggedApp, targetApp, insertIndex: targetIndex)

                switch result {
                case .success(let group):
                    self.openGroupView(group: group)
                case .failure(let error):
                    Logger.shared.logError("Failed to create group: \(error.localizedDescription)")
                }
            }

            self.searchService.updateQuery("")
        }
    }

    func mainView(_ mainView: MainView, didReceiveApp app: AppInfo, from group: AppGroup?) {
        if let sourceGroup = group {
            appManager.removeAppFromGroup(app, group: sourceGroup)
            appManager.insertTopLevelApp(app, at: appManager.launchpadItems.count)

            if currentGroup?.id == sourceGroup.id {
                reloadCurrentGroupView()
            }
        }

        refreshSearchResults()
    }

    func mainView(_ mainView: MainView, didReceiveApp app: AppInfo, from group: AppGroup, at index: Int) {
        appManager.removeAppFromGroup(app, group: group)

        appManager.insertTopLevelApp(app, at: index)

        if group.apps.isEmpty {
            appManager.deleteGroup(group)
        }

        refreshSearchResults()
    }

    func mainView(_ mainView: MainView, didSelectGroup group: AppGroup) {
        openGroupView(group: group)
    }

    func mainView(_ mainView: MainView, didDropApp app: AppInfo, into group: AppGroup) {
        guard !group.apps.contains(app) else {
            mainView.clearDragState()
            return
        }

        if let sourceGroup = appManager.findGroup(containing: app) {
            appManager.removeAppFromGroup(app, group: sourceGroup)

            if sourceGroup.apps.isEmpty {
                appManager.deleteGroup(sourceGroup)
            }
        }

        appManager.addAppToGroup(app, group: group)

        mainView.clearDragState()

        mainView.updateItems(searchService.searchResults)

        refreshSearchResults()

        if currentGroup?.id == group.id {
            reloadCurrentGroupView()
        }
    }

    func mainView(_ mainView: MainView, didReorder item: LaunchpadItem, from sourceIndex: Int, to destinationIndex: Int) {
        guard sourceIndex != destinationIndex else { return }
        appManager.reorderLaunchpadItem(item, from: sourceIndex, to: destinationIndex)
        refreshSearchResults()
    }

    private func openGroupView(group: AppGroup) {
        currentGroup = group
        isShowingGroup = true

        if let existing = groupOverlayView {
            existing.removeFromSuperview()
        }

        let groupContainer = ClickCaptureView()
        groupContainer.controller = self
        groupContainer.translatesAutoresizingMaskIntoConstraints = false
        groupContainer.wantsLayer = true
        groupContainer.layer?.backgroundColor = NSColor.clear.cgColor

        let groupContent = GroupView(group: group)
        groupContent.translatesAutoresizingMaskIntoConstraints = false
        groupContent.delegate = self

        groupContainer.addSubview(groupContent)
        view.addSubview(groupContainer)

        NSLayoutConstraint.activate([
            groupContainer.topAnchor.constraint(equalTo: view.topAnchor),
            groupContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            groupContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            groupContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            groupContent.leadingAnchor.constraint(equalTo: groupContainer.leadingAnchor, constant: 60),
            groupContent.trailingAnchor.constraint(equalTo: groupContainer.trailingAnchor, constant: -60),
            groupContent.centerYAnchor.constraint(equalTo: groupContainer.centerYAnchor),
            groupContent.topAnchor.constraint(greaterThanOrEqualTo: groupContainer.topAnchor, constant: 40),
            groupContent.bottomAnchor.constraint(lessThanOrEqualTo: groupContainer.bottomAnchor, constant: -40)
        ])

        groupOverlayView = groupContainer
        groupContentView = groupContent

        searchView.isHidden = true
        mainView.isHidden = true
        groupContainer.alphaValue = 1.0

        groupContentView?.updateApps()

        view.window?.makeFirstResponder(groupContainer)
    }

    private func reloadCurrentGroupView() {
        guard let current = currentGroup,
              let contentView = groupContentView,
              contentView.group.id == current.id else {
            return
        }

        contentView.updateApps()
    }

    private func refreshSearchResults() {
        let currentQuery = searchService.searchFilter.query
        searchService.updateQuery(currentQuery)
    }

    fileprivate func handleDropOutsideGroup(_ app: AppInfo) {
        guard let group = currentGroup else { return }

        appManager.removeAppFromGroup(app, group: group)

        if group.apps.isEmpty {
            appManager.deleteGroup(group)
            appManager.insertTopLevelApp(app, at: appManager.launchpadItems.count)
        }
        else if let groupIndex = appManager.indexOfLaunchpadItem(for: group) {
            appManager.insertTopLevelApp(app, at: groupIndex + 1)
        } else {
            appManager.insertTopLevelApp(app, at: appManager.launchpadItems.count)
        }
        refreshSearchResults()

        closeGroupView()
    }

    fileprivate func closeGroupViewDeferred() {
        DispatchQueue.main.async { [weak self] in
            self?.closeGroupView()
        }
    }

    @objc func closeGroupView() {
        guard let groupContainer = groupOverlayView else { return }
        guard isShowingGroup else { return }

        isShowingGroup = false

        searchView.isHidden = false
        mainView.isHidden = false
        searchView.alphaValue = 1.0
        mainView.alphaValue = 1.0
        searchView.layer?.transform = CATransform3DIdentity
        mainView.layer?.transform = CATransform3DIdentity

        groupContainer.removeFromSuperview()

        groupOverlayView = nil
        groupContentView = nil
        currentGroup = nil

        if let window = view.window {
            let originalLevel = window.level
            window.level = .floating
            window.makeKeyAndOrderFront(nil)
            window.level = originalLevel
        }
    }

    private func showContextMenu(for app: AppInfo, at point: NSPoint, in view: NSView) {
        let menu = NSMenu()

        let launchItem = NSMenuItem(title: "Open", action: #selector(launchApp(_:)), keyEquivalent: "")
        launchItem.representedObject = app
        launchItem.target = self
        menu.addItem(launchItem)

        let showInFinderItem = NSMenuItem(title: "Show in Finder", action: #selector(showInFinder(_:)), keyEquivalent: "")
        showInFinderItem.representedObject = app
        showInFinderItem.target = self
        menu.addItem(showInFinderItem)

        if app.isDeletable {
            menu.addItem(NSMenuItem.separator())

            let deleteItem = NSMenuItem(title: "Delete", action: #selector(deleteApp(_:)), keyEquivalent: "")
            deleteItem.representedObject = app
            deleteItem.target = self
            menu.addItem(deleteItem)
        }

        menu.popUp(positioning: nil, at: point, in: view)
    }

    @objc private func launchApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? AppInfo else { return }
        _ = AppLauncher.shared.launch(app)
    }

    @objc private func showInFinder(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? AppInfo else { return }
        AppLauncher.shared.showInFinder(app)
    }

    @objc private func deleteApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? AppInfo else { return }
        performDeleteApp(app)
    }

    func performDeleteApp(_ app: AppInfo) {
        mainView.exitEditMode()
        groupContentView?.exitEditMode()
    }
}

extension MainViewController: GroupViewDelegate {
    func groupView(_ groupView: GroupView, didUpdateTitle title: String, for group: AppGroup) {
        appManager.updateGroupTitle(group, title: title)
    }

    func groupView(_ groupView: GroupView, didSelectApp app: AppInfo) {
        _ = AppLauncher.shared.launch(app)
    }

    func groupView(_ groupView: GroupView, didDeleteGroup group: AppGroup) {
        appManager.deleteGroup(group)
        searchService.updateQuery("")

        if let window = groupView.window {
            window.close()
        }
    }

    func groupView(_ groupView: GroupView, didReceiveApp app: AppInfo, from sourceGroup: AppGroup?) {
        if let sourceGroup = sourceGroup, sourceGroup.id != groupView.group.id {
            appManager.removeAppFromGroup(app, group: sourceGroup)
        }

        appManager.addAppToGroup(app, group: groupView.group)
        groupView.updateApps()
        reloadCurrentGroupView()
        refreshSearchResults()
    }

    func groupView(_ groupView: GroupView, didRightClickApp app: AppInfo, at point: NSPoint) {
        showContextMenu(for: app, at: point, in: groupView)
    }

    func groupView(_ groupView: GroupView, didDropApp app: AppInfo, on targetApp: AppInfo) {
    }

    func groupView(_ groupView: GroupView, didReorderApp app: AppInfo, from sourceIndex: Int, to destinationIndex: Int) {
        guard sourceIndex != destinationIndex else { return }
        appManager.saveDisplayOrder()
        groupView.updateApps()
        refreshSearchResults()
    }

    func groupView(_ groupView: GroupView, didBeginDraggingApp app: AppInfo, from group: AppGroup) {
        mainView.beginDragFromGroupView(app: app, group: group)

        closeGroupView()
    }
}

class ClickCaptureView: NSView {
    weak var controller: MainViewController?
    private var shouldCloseOnMouseUp = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([
            NSPasteboard.PasteboardType("AppInfoType"),
            .string
        ])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([
            NSPasteboard.PasteboardType("AppInfoType"),
            .string
        ])
    }

    override var acceptsFirstResponder: Bool {
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0 else {
            return nil
        }

        if let hitView = super.hitTest(point) {
            return hitView
        }

        return bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        handleClickOutside(event: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        handleClickOutside(event: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        handleClickOutside(event: event)
    }

    override func mouseUp(with event: NSEvent) {
        if shouldCloseOnMouseUp {
            shouldCloseOnMouseUp = false
            controller?.closeGroupViewDeferred()
        }
    }

    override func rightMouseUp(with event: NSEvent) {
        if shouldCloseOnMouseUp {
            shouldCloseOnMouseUp = false
            controller?.closeGroupViewDeferred()
        }
    }

    override func otherMouseUp(with event: NSEvent) {
        if shouldCloseOnMouseUp {
            shouldCloseOnMouseUp = false
            controller?.closeGroupViewDeferred()
        }
    }

    private func handleClickOutside(event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        if let hit = hitTest(location), hit !== self,
           let groupView = controller?.groupContentView,
           hit === groupView || hit.isDescendant(of: groupView) {
            shouldCloseOnMouseUp = false
            return
        }

        shouldCloseOnMouseUp = true
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard appInfo(from: sender) != nil else {
            return []
        }

        if let groupView = controller?.groupContentView {
            let location = convert(sender.draggingLocation, from: nil)
            if let hit = hitTest(location), hit !== self,
               hit === groupView || hit.isDescendant(of: groupView) {
                return []
            }
        }

        return .move
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        return appInfo(from: sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let app = appInfo(from: sender) else {
            return false
        }

        controller?.handleDropOutsideGroup(app)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { 
            if let viewController = self.window?.contentViewController as? MainViewController {
                viewController.keyDown(with: event)
                
                return
            }
        }
        
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func appInfo(from sender: NSDraggingInfo) -> AppInfo? {
        if let iconView = sender.draggingSource as? AppIconView {
            return iconView.app
        }

        let pasteboard = sender.draggingPasteboard
        if let data = pasteboard.data(forType: NSPasteboard.PasteboardType("AppInfoType")),
           let app = try? JSONDecoder().decode(AppInfo.self, from: data) {
            return app
        }

        return nil
    }
}
