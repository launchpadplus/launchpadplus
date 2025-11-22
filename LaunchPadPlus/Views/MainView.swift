import Cocoa

protocol MainViewDelegate: AnyObject {
    func mainView(_ mainView: MainView, didSelectApp app: AppInfo)
    func mainView(_ mainView: MainView, didRightClickApp app: AppInfo, at point: NSPoint)
    func mainView(_ mainView: MainView, didCreateFolder draggedApp: AppInfo, with targetApp: AppInfo)
    func mainView(_ mainView: MainView, didReceiveApp app: AppInfo, from group: AppGroup?)
    func mainView(_ mainView: MainView, didReceiveApp app: AppInfo, from group: AppGroup, at index: Int)
    func mainView(_ mainView: MainView, didSelectGroup group: AppGroup)
    func mainView(_ mainView: MainView, didDropApp app: AppInfo, into group: AppGroup)
    func mainView(_ mainView: MainView, didReorder item: LaunchpadItem, from sourceIndex: Int, to destinationIndex: Int)
}

class MainView: NSView {
    weak var delegate: MainViewDelegate?

    private var pages: [[LaunchpadItem]] = []
    private var currentPageIndex: Int = 0 {
        didSet {
            rebuildPages()
            updatePageIndicator()
        }
    }
    private let appsPerPage: Int = 35
    private let columns: Int = 7
    private let rows: Int = 5

    private var pageContainerView: NSView!
    private var pageIndicatorView: NSView!
    private var pageIndicatorDots: [NSView] = []

    private let itemSize: CGSize = CGSize(width: 100, height: 100)
    private let itemSpacing: CGFloat = 15

    var panGesture: NSPanGestureRecognizer!
    private var lastSwipeTime: TimeInterval = 0
    private var isSwipeInProgress: Bool = false
    private var swipeStartTime: TimeInterval = 0
    private let swipeThreshold: CGFloat = 20 
    private let swipeCooldownTime: TimeInterval = 0.5 
    private let swipeMaxDuration: TimeInterval = 0.1 

    private let acceptedDragTypes: [NSPasteboard.PasteboardType] = [NSPasteboard.PasteboardType("AppInfoType"), .string]
    private let edgeNavigationThreshold: CGFloat = 80
    private let dragNavigationCooldown: TimeInterval = 0.5
    private var lastDragNavigationTime: TimeInterval = 0
    private enum DragNavigationEdge {
        case left
        case right
        case none
    }
    private var lastDragNavigationEdge: DragNavigationEdge = .none

    private var baseItems: [LaunchpadItem] = []
    private var previewItems: [LaunchpadItem]?
    private var currentItemViews: [UUID: NSView] = [:]
    private var currentLayoutEntries: [LayoutEntry] = []
    private lazy var placeholderView = DragPlaceholderView()
    private var dragState: DragState?
    private weak var currentPageView: NSView?
    private var activeItems: [LaunchpadItem] {
        previewItems ?? baseItems
    }

    private struct DragState {
        let item: LaunchpadItem
        let originalIndex: Int
        var previewIndex: Int
        weak var sourceView: NSView?
        let sourceGroup: AppGroup?  
    }

    private struct LayoutEntry {
        let item: LaunchpadItem
        let frame: CGRect
        let globalIndex: Int
        let isPlaceholder: Bool
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        true
    }

    override func resignFirstResponder() -> Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        registerForDraggedTypes(acceptedDragTypes)

        setupPageContainer()
        setupPageIndicator()
        setupGestureRecognizers()
    }

    private func setupPageContainer() {
        pageContainerView = NSView()
        pageContainerView.translatesAutoresizingMaskIntoConstraints = false
        pageContainerView.wantsLayer = true
        addSubview(pageContainerView)

        NSLayoutConstraint.activate([
            pageContainerView.topAnchor.constraint(equalTo: topAnchor),
            pageContainerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pageContainerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pageContainerView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -60)
        ])
    }
 
    private func setupPageIndicator() {
        pageIndicatorView = NSView()
        pageIndicatorView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pageIndicatorView)

        NSLayoutConstraint.activate([
            pageIndicatorView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -15),
            pageIndicatorView.centerXAnchor.constraint(equalTo: centerXAnchor),
            pageIndicatorView.heightAnchor.constraint(equalToConstant: 20)
        ])

        updatePageContainerConstraints()
    }

    private func updatePageContainerConstraints() {
        pageContainerView.removeFromSuperview()
        addSubview(pageContainerView)

        NSLayoutConstraint.activate([
            pageContainerView.topAnchor.constraint(equalTo: topAnchor),
            pageContainerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pageContainerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pageContainerView.bottomAnchor.constraint(equalTo: pageIndicatorView.topAnchor, constant: -15)
        ])
    }

    private func setupGestureRecognizers() {
        panGesture = NSPanGestureRecognizer(target: self, action: #selector(handlePanGesture(_:)))
        panGesture.allowedTouchTypes = [.direct]
        panGesture.delegate = self
        self.addGestureRecognizer(panGesture)
    }

    @objc private func handlePanGesture(_ gesture: NSPanGestureRecognizer) {
        let translation = gesture.translation(in: self)
        let currentTime = CACurrentMediaTime()

        switch gesture.state {
        case .began:
            isSwipeInProgress = true
            swipeStartTime = currentTime

        case .changed:
            
            break

        case .ended, .cancelled:
            
            guard currentTime - lastSwipeTime >= swipeCooldownTime else {
                isSwipeInProgress = false
                return
            }

            guard abs(translation.x) >= swipeThreshold else {
                isSwipeInProgress = false
                return
            }

            lastSwipeTime = currentTime

            if translation.x > 0 {
                previousPage()
            } else {
                nextPage()
            }

            isSwipeInProgress = false

        default:
            break
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let deltaX = event.scrollingDeltaX
        let deltaY = event.scrollingDeltaY

        if isSwipeInProgress {
            return
        }

        if abs(deltaX) > abs(deltaY) && abs(deltaX) >= swipeThreshold && abs(deltaX) < 100 {
            handleSwipeGesture(deltaX: deltaX)
            return 
        }

        super.scrollWheel(with: event)
    }

    private func handleSwipeGesture(deltaX: CGFloat) {
        let currentTime = CACurrentMediaTime()

        if isSwipeInProgress {
            if currentTime - swipeStartTime > swipeMaxDuration {
                isSwipeInProgress = false
            } else {
                return
            }
        }

        guard currentTime - lastSwipeTime >= swipeCooldownTime else {
            return
        }

        isSwipeInProgress = true
        swipeStartTime = currentTime
        lastSwipeTime = currentTime

        if deltaX > 0 {
            previousPage()
        } else {
            nextPage()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + swipeMaxDuration) { [weak self] in
            self?.isSwipeInProgress = false
        }
    }

    func updateItems(_ items: [LaunchpadItem]) {
        let isSameOrder = baseItems == items

        if isSameOrder && previewItems == nil {
            return
        }

        baseItems = items

        if let preview = previewItems, preview == items {
            clearDragPreview(commit: true, restoreSourceVisibility: true)
        } else if previewItems != nil {
            if dragState?.sourceGroup == nil {
                clearDragPreview(commit: false, restoreSourceVisibility: true)
            }
        }

        recalculatePages(preservingCurrentPage: true)
    }

    func exitEditMode() {
        for (_, view) in currentItemViews {
            if let appIconView = view as? AppIconView {
                appIconView.exitEditMode()
            }
        }
    }

    func beginDragFromGroupView(app: AppInfo, group: AppGroup) {
        let tempItem = LaunchpadItem.app(app)

        var items = baseItems
        items.append(tempItem)
        let originalIndex = items.count - 1

        dragState = DragState(
            item: tempItem,
            originalIndex: originalIndex,
            previewIndex: originalIndex,
            sourceView: nil,
            sourceGroup: group
        )

        previewItems = items
        recalculatePages(preservingCurrentPage: true)
    }

    func clearDragState() {
        dragState = nil
        previewItems = nil
        placeholderView.removeFromSuperview()
        placeholderView.isHidden = true
        currentLayoutEntries.removeAll(keepingCapacity: false)

        recalculatePages(preservingCurrentPage: true)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)

        window?.makeFirstResponder(self)

        exitEditMode()
    }

    private func recalculatePages(preservingCurrentPage: Bool) {
        let previousPage = preservingCurrentPage ? currentPageIndex : 0
        pages = activeItems.chunked(into: appsPerPage)

        guard !pages.isEmpty else {
            currentPageIndex = 0
            rebuildPages()
            updatePageIndicator()
            return
        }

        let clampedPage = max(0, min(previousPage, pages.count - 1))

        if clampedPage != currentPageIndex {
            currentPageIndex = clampedPage
        } else {
            rebuildPages()
            updatePageIndicator()
        }
    }

    private func itemsForCurrentPage() -> [LaunchpadItem] {
        guard !pages.isEmpty, currentPageIndex < pages.count else {
            return []
        }
        return pages[currentPageIndex]
    }

    private func rebuildPages() {
        pageContainerView.subviews.forEach { $0.removeFromSuperview() }

        guard !pages.isEmpty else { return }

        let containerWidth = pageContainerView.frame.width
        guard containerWidth > 0 else { return }

        if currentPageIndex < pages.count {
            let items = pages[currentPageIndex]
            createPageView(with: items)
        }
    }

    private func createPageView(with items: [LaunchpadItem]) {
        let pageView = NSView()
        pageView.translatesAutoresizingMaskIntoConstraints = false
        currentPageView = pageView
        pageContainerView.addSubview(pageView)

        NSLayoutConstraint.activate([
            pageView.topAnchor.constraint(equalTo: pageContainerView.topAnchor),
            pageView.leadingAnchor.constraint(equalTo: pageContainerView.leadingAnchor),
            pageView.trailingAnchor.constraint(equalTo: pageContainerView.trailingAnchor),
            pageView.bottomAnchor.constraint(equalTo: pageContainerView.bottomAnchor)
        ])

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let currentItems = self.itemsForCurrentPage()
            self.layoutItemsInPageView(pageView, with: currentItems)
        }
    }

    private func updatePageIndicator() {
        pageIndicatorDots.forEach { $0.removeFromSuperview() }
        pageIndicatorDots.removeAll()

        guard pages.count > 1 else {
            return
        }

        let dotSize: CGFloat = 8
        let dotSpacing: CGFloat = 8
        let totalWidth = CGFloat(pages.count) * dotSize + CGFloat(pages.count - 1) * dotSpacing

        for (index, _) in pages.enumerated() {
            let dot = NSView()
            dot.wantsLayer = true
            dot.layer?.cornerRadius = dotSize / 2
            dot.layer?.backgroundColor = (index == currentPageIndex)
                ? NSColor.white.cgColor
                : NSColor.gray.withAlphaComponent(0.5).cgColor

            pageIndicatorView.addSubview(dot)
            pageIndicatorDots.append(dot)

            let x = CGFloat(index) * (dotSize + dotSpacing)
            dot.frame = CGRect(x: x, y: (20 - dotSize) / 2, width: dotSize, height: dotSize)
        }

        pageIndicatorView.removeConstraints(pageIndicatorView.constraints.filter { $0.firstAnchor == pageIndicatorView.widthAnchor })
        pageIndicatorView.widthAnchor.constraint(equalToConstant: totalWidth).isActive = true
    }

    private func nextPage() {
        guard currentPageIndex < pages.count - 1 else {
            return
        }
        currentPageIndex += 1
        animateToCurrentPage()
    }

    private func previousPage() {
        guard currentPageIndex > 0 else {
            return
        }
        currentPageIndex -= 1
        animateToCurrentPage()
    }

    private func animateToCurrentPage() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            rebuildPages()
        }
        updatePageIndicator()
    }

    private func layoutItemsInPageView(_ pageView: NSView, with items: [LaunchpadItem]) {
        let containerWidth = pageContainerView.frame.width
        let containerHeight = pageContainerView.frame.height
        guard containerWidth > 0 && containerHeight > 0 else { return }

        let totalItemsWidth = CGFloat(columns) * itemSize.width
        let availableSpacingWidth = containerWidth - totalItemsWidth
        let dynamicHorizontalSpacing = max(itemSpacing, availableSpacingWidth / CGFloat(columns + 1))
        let hPadding = dynamicHorizontalSpacing

        let availableHeightForIcons = containerHeight
        let minTopBottomMargin: CGFloat = 20
        let availableForGrid = availableHeightForIcons - (minTopBottomMargin * 2)
        let totalItemsHeight = CGFloat(rows) * itemSize.height
        let availableSpacingHeight = availableForGrid - totalItemsHeight
        let dynamicVerticalSpacing = max(10, availableSpacingHeight / CGFloat(rows - 1))
        let actualTotalHeight = totalItemsHeight + CGFloat(rows - 1) * dynamicVerticalSpacing
        let verticalOffset = (availableHeightForIcons - actualTotalHeight) / 2

        var remainingViews = currentItemViews
        var updatedViews: [UUID: NSView] = [:]
        currentLayoutEntries.removeAll(keepingCapacity: true)

        let pageStartIndex = currentPageIndex * appsPerPage

        for (index, item) in items.enumerated() {
            let column = index % columns
            let row = index / columns

            let x = hPadding + CGFloat(column) * (itemSize.width + dynamicHorizontalSpacing)
            let y = availableHeightForIcons - verticalOffset - CGFloat(row + 1) * itemSize.height - CGFloat(row) * dynamicVerticalSpacing
            let frame = CGRect(x: x, y: y, width: itemSize.width, height: itemSize.height)
            let globalIndex = pageStartIndex + index

            if let state = dragState, state.item == item {
                if let hiddenView = remainingViews[item.id] {
                    remainingViews.removeValue(forKey: item.id)
                    hiddenView.isHidden = true
                }

                if placeholderView.superview != pageView {
                    pageView.addSubview(placeholderView)
                }
                placeholderView.frame = frame
                placeholderView.isHidden = false

                currentLayoutEntries.append(LayoutEntry(item: item, frame: frame, globalIndex: globalIndex, isPlaceholder: true))
                continue
            }

            let view: NSView
            if let existingView = remainingViews[item.id] {
                view = existingView
                remainingViews.removeValue(forKey: item.id)
            } else {
                switch item {
                case .app(let app):
                    let iconView = AppIconView(app: app)
                    iconView.delegate = self
                    view = iconView
                case .folder(let group):
                    let folderView = GroupIconView(group: group)
                    folderView.delegate = self
                    view = folderView
                }
            }

            if view.superview != pageView {
                pageView.addSubview(view)
            }

            if currentItemViews[item.id] != nil {
                if dragState != nil {
                    view.frame = frame
                } else {
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0.12
                        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        view.animator().frame = frame
                    }
                }
            } else {
                view.frame = frame
            }

            view.isHidden = false
            updatedViews[item.id] = view
            currentLayoutEntries.append(LayoutEntry(item: item, frame: frame, globalIndex: globalIndex, isPlaceholder: false))
        }

        remainingViews.forEach { $0.value.removeFromSuperview() }

        if dragState == nil {
            placeholderView.removeFromSuperview()
        }

        currentItemViews = updatedViews
    }

    override func layout() {
        super.layout()
        if !pages.isEmpty {
            rebuildPages()
        }
    }
}

private extension MainView {
    func beginInternalDragIfNeeded(for item: LaunchpadItem, sourceView: NSView) {
        guard dragState == nil else { return }

        let currentItems = previewItems ?? baseItems
        guard let originalIndex = currentItems.firstIndex(of: item) else { return }

        dragState = DragState(item: item, originalIndex: originalIndex, previewIndex: originalIndex, sourceView: sourceView, sourceGroup: nil)
        sourceView.isHidden = true
        previewItems = currentItems
        recalculatePages(preservingCurrentPage: true)
    }

    func updateDragPreview(using sender: NSDraggingInfo) {
        guard dragState != nil else { return }
        guard let pageView = currentPageView else { return }

        let locationInSelf = convert(sender.draggingLocation, from: nil)
        let locationInPage = pageView.convert(locationInSelf, from: self)

        guard let target = targetIndex(for: locationInPage) else { return }
        applyDragPreview(to: target)
    }

    func targetIndex(for location: NSPoint) -> Int? {
        guard !currentLayoutEntries.isEmpty else {
            return dragState?.previewIndex
        }

        let candidates = currentLayoutEntries.filter { !$0.isPlaceholder }
        let searchEntries = candidates.isEmpty ? currentLayoutEntries : candidates

        if let currentPreviewIndex = dragState?.previewIndex {
            if currentPreviewIndex == activeItems.count {
                if let lastEntry = searchEntries.last {
                    if location.x > lastEntry.frame.midX {
                        return activeItems.count
                    }
                }
            }

            if let currentEntry = searchEntries.first(where: { $0.globalIndex == currentPreviewIndex }) {
                let stickyFrame = currentEntry.frame.insetBy(dx: -currentEntry.frame.width * 0.25, dy: -currentEntry.frame.height * 0.25)
                if stickyFrame.contains(location) {
                    return currentPreviewIndex
                }
            }
        }

        var targetRow: Int?
        for entry in searchEntries {
            let expandedYFrame = entry.frame.insetBy(dx: 0, dy: -entry.frame.height * 0.3)
            if location.y >= expandedYFrame.minY && location.y <= expandedYFrame.maxY {
                targetRow = entry.globalIndex / columns
                break
            }
        }

        if targetRow == nil {
            if let closestEntry = searchEntries.min(by: { lhs, rhs in
                let lhsDistance = abs(location.y - lhs.frame.midY)
                let rhsDistance = abs(location.y - rhs.frame.midY)
                return lhsDistance < rhsDistance
            }) {
                targetRow = closestEntry.globalIndex / columns
            }
        }

        guard let row = targetRow else {
            return dragState?.previewIndex
        }

        let sameRowEntries = searchEntries.filter { $0.globalIndex / columns == row }

        guard !sameRowEntries.isEmpty else {
            return min(row * columns, activeItems.count)
        }

        if let rightmost = sameRowEntries.max(by: { $0.frame.maxX < $1.frame.maxX }) {
            if location.x > rightmost.frame.maxX {
                let nextIndex = rightmost.globalIndex + 1
                return min(nextIndex, activeItems.count)
            }
        }

        guard let entry = sameRowEntries.min(by: { lhs, rhs in
            let lhsDistance = abs(location.x - lhs.frame.midX)
            let rhsDistance = abs(location.x - rhs.frame.midX)
            return lhsDistance < rhsDistance
        }) else {
            return dragState?.previewIndex
        }

        if entry.isPlaceholder {
            return entry.globalIndex
        }

        let deltaX = location.x - entry.frame.midX

        if deltaX > 0 {
            return min(entry.globalIndex + 1, activeItems.count)
        } else {
            return entry.globalIndex
        }
    }

    func applyDragPreview(to targetIndex: Int) {
        guard var state = dragState else { return }
        var workingItems = previewItems ?? baseItems
        guard let currentIndex = workingItems.firstIndex(of: state.item) else { return }

        let destination = max(0, min(targetIndex, workingItems.count))

        let item = workingItems.remove(at: currentIndex)
        var insertPosition = destination
        
        if destination < workingItems.count && destination > currentIndex {
            insertPosition -= 1
        }
        insertPosition = max(0, min(insertPosition, workingItems.count))

        if insertPosition == state.previewIndex { return }

        workingItems.insert(item, at: insertPosition)
        previewItems = workingItems

        state.previewIndex = insertPosition
        dragState = state
        recalculatePages(preservingCurrentPage: true)
    }

    func clearDragPreview(commit: Bool, restoreSourceVisibility: Bool) {
        let placeholderFrame = placeholderView.frame
        if restoreSourceVisibility, let sourceView = dragState?.sourceView {
            if commit {
                sourceView.frame = placeholderFrame
            }
            sourceView.isHidden = false
        }

        if commit, let preview = previewItems {
            baseItems = preview
        }

        dragState = nil
        previewItems = nil
        placeholderView.removeFromSuperview()
        currentLayoutEntries.removeAll(keepingCapacity: false)
    }

    func refreshLayoutAfterCommit() {
        let items = activeItems
        pages = items.chunked(into: appsPerPage)

        guard let pageView = currentPageView else {
            rebuildPages()
            updatePageIndicator()
            return
        }

        let pageStartIndex = currentPageIndex * appsPerPage
        let pageItems = Array(items.dropFirst(pageStartIndex).prefix(appsPerPage))

        layoutItemsInPageView(pageView, with: pageItems)
        updatePageIndicator()
    }

    func isInternalDrag(_ sender: NSDraggingInfo) -> Bool {
        if sender.draggingSource is GroupIconView || sender.draggingSource is AppIconView {
            return true
        }

        guard let sourceView = sender.draggingSource as? NSView else {
            return false
        }
        return sourceView.isDescendant(of: self)
    }

    func launchpadItem(from sender: NSDraggingInfo) -> LaunchpadItem? {
        if let iconView = sender.draggingSource as? AppIconView {
            return .app(iconView.app)
        }
        if let groupView = sender.draggingSource as? GroupIconView {
            return .folder(groupView.group)
        }

        if let app = appInfo(from: sender) {
            return .app(app)
        }

        return nil
    }
}

extension MainView: AppIconViewDelegate {
    func appIconView(_ iconView: AppIconView, didSelectApp app: AppInfo) {
        delegate?.mainView(self, didSelectApp: app)
    }

    func appIconView(_ iconView: AppIconView, didRightClickApp app: AppInfo, at point: NSPoint) {
        let pointInMainView = iconView.convert(point, to: self)
        delegate?.mainView(self, didRightClickApp: app, at: pointInMainView)
    }

    func appIconView(_ iconView: AppIconView, didBeginDraggingApp app: AppInfo) {
        panGesture.isEnabled = false
        beginInternalDragIfNeeded(for: .app(app), sourceView: iconView)
    }

    func appIconView(_ iconView: AppIconView, didDropApp droppedApp: AppInfo, onApp targetApp: AppInfo) {
        guard droppedApp != targetApp else {
            panGesture.isEnabled = true
            return
        }

        delegate?.mainView(self, didCreateFolder: droppedApp, with: targetApp)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.panGesture.isEnabled = true
        }
    }

    func appIconViewDidFinishDragging(_ iconView: AppIconView) {
        guard let state = dragState else { return }

        let shouldCommit = state.originalIndex != state.previewIndex
        clearDragPreview(commit: shouldCommit, restoreSourceVisibility: !shouldCommit)

        if shouldCommit {
            refreshLayoutAfterCommit()
        } else {
            recalculatePages(preservingCurrentPage: true)
        }

        if shouldCommit {
            delegate?.mainView(self, didReorder: state.item, from: state.originalIndex, to: state.previewIndex)
        }
    }

    func appIconView(_ iconView: AppIconView, didUpdateDragWith info: NSDraggingInfo) {
        updateDragPreview(using: info)
    }

    func appIconView(_ iconView: AppIconView, didRequestDeleteApp app: AppInfo) {
        if let mainViewController = window?.contentViewController as? MainViewController {
            mainViewController.performDeleteApp(app)
        }
    }
}

extension MainView: GroupIconViewDelegate {
    func groupIconView(_ view: GroupIconView, didSelect group: AppGroup) {
        delegate?.mainView(self, didSelectGroup: group)
    }

    func groupIconView(_ view: GroupIconView, didDropApp app: AppInfo, into group: AppGroup) {
        delegate?.mainView(self, didDropApp: app, into: group)
    }

    func groupIconView(_ view: GroupIconView, didBeginDragging group: AppGroup) {
        panGesture.isEnabled = false
        beginInternalDragIfNeeded(for: .folder(group), sourceView: view)
    }

    func groupIconViewDidFinishDragging(_ view: GroupIconView) {
        guard let state = dragState else { return }

        let shouldCommit = state.originalIndex != state.previewIndex
        clearDragPreview(commit: shouldCommit, restoreSourceVisibility: !shouldCommit)

        if shouldCommit {
            refreshLayoutAfterCommit()
        } else {
            recalculatePages(preservingCurrentPage: true)
        }

        if shouldCommit {
            delegate?.mainView(self, didReorder: state.item, from: state.originalIndex, to: state.previewIndex)
        }
    }

    func groupIconView(_ view: GroupIconView, didUpdateDrag info: NSDraggingInfo) {
        updateDragPreview(using: info)
    }
}

extension MainView: NSGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer) -> Bool {
        return false
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        if gestureRecognizer == panGesture {
            let location = gestureRecognizer.location(in: self)

            if let hitView = hitTest(location) {
                var currentView: NSView? = hitView
                while let view = currentView {
                    if view is AppIconView || view is GroupIconView {
                        return false
                    }
                    currentView = view.superview
                }
            }
        }
        return true
    }
}

extension MainView {
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canAccept(sender) else {
            return []
        }

        if dragState != nil {
            updateDragPreview(using: sender)
            return .move
        }

        if isInternalDrag(sender) {
            guard let sourceView = sender.draggingSource as? NSView,
                  let item = launchpadItem(from: sender) else {
                return []
            }
            beginInternalDragIfNeeded(for: item, sourceView: sourceView)
            updateDragPreview(using: sender)
            return .move
        }

        return .move
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        handleEdgeNavigation(for: sender)

        guard canAccept(sender) else { return [] }

        if dragState != nil {
            updateDragPreview(using: sender)
            return .move
        }

        if isInternalDrag(sender) {
            updateDragPreview(using: sender)
            return .move
        }

        return .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        guard let sender = sender else { return }

        if let state = dragState, state.sourceGroup != nil {
            return
        }

        if dragState != nil || isInternalDrag(sender) {
            clearDragPreview(commit: false, restoreSourceVisibility: true)
            recalculatePages(preservingCurrentPage: true)
        }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        return canAccept(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let state = dragState, let sourceGroup = state.sourceGroup {
            guard case .app(let app) = state.item else { return false }
            let dropIndex = state.previewIndex

            let adjustedIndex: Int
            if dropIndex > state.originalIndex {
                adjustedIndex = dropIndex - 1  
            } else {
                adjustedIndex = dropIndex
            }

            clearDragPreview(commit: false, restoreSourceVisibility: false)
            delegate?.mainView(self, didReceiveApp: app, from: sourceGroup, at: adjustedIndex)
            return true
        }

        if isInternalDrag(sender) {
            guard let item = launchpadItem(from: sender) else { return false }
            guard let state = dragState else { return false }

            let sourceIndex = state.originalIndex
            let destinationIndex = state.previewIndex

            clearDragPreview(commit: true, restoreSourceVisibility: false)
            refreshLayoutAfterCommit()

            delegate?.mainView(self, didReorder: item, from: sourceIndex, to: destinationIndex)
            return true
        }

        guard let app = appInfo(from: sender) else {
            return false
        }

        let sourceGroup = sourceGroup(from: sender)
        delegate?.mainView(self, didReceiveApp: app, from: sourceGroup)
        return true
    }

    private func canAccept(_ sender: NSDraggingInfo) -> Bool {
        if isInternalDrag(sender) {
            return launchpadItem(from: sender) != nil
        }

        return appInfo(from: sender) != nil
    }

    private func appInfo(from sender: NSDraggingInfo) -> AppInfo? {
        if let sourceIcon = sender.draggingSource as? AppIconView {
            return sourceIcon.app
        }

        let pasteboard = sender.draggingPasteboard
        if let data = pasteboard.data(forType: NSPasteboard.PasteboardType("AppInfoType")),
           let app = try? JSONDecoder().decode(AppInfo.self, from: data) {
            return app
        }

        return nil
    }

    private func sourceGroup(from sender: NSDraggingInfo) -> AppGroup? {
        guard let sourceView = sender.draggingSource as? NSView else {
            return nil
        }

        var current: NSView? = sourceView
        while let view = current {
            if let groupView = view as? GroupView {
                return groupView.group
            }
            current = view.superview
        }
        return nil
    }

    private func handleEdgeNavigation(for sender: NSDraggingInfo) {
        guard pages.count > 1 else { return }

        let now = CACurrentMediaTime()
        guard now - lastDragNavigationTime >= dragNavigationCooldown else { return }

        let locationInView = convert(sender.draggingLocation, from: nil)
        guard bounds.contains(locationInView) else { return }

        let threshold = min(edgeNavigationThreshold, bounds.width / 5)

        if locationInView.x > threshold && locationInView.x < bounds.width - threshold {
            lastDragNavigationEdge = .none
            return
        }

        if locationInView.x >= bounds.width - threshold {
            guard currentPageIndex < pages.count - 1 else { return }
            guard lastDragNavigationEdge != .right else { return }
            lastDragNavigationTime = now
            lastDragNavigationEdge = .right
            nextPage()
        } else if locationInView.x <= threshold {
            guard currentPageIndex > 0 else { return }
            guard lastDragNavigationEdge != .left else { return }
            lastDragNavigationTime = now
            lastDragNavigationEdge = .left
            previousPage()
        }
    }
}

private final class DragPlaceholderView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CAShapeLayer()
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        updateAppearance()
    }

    private func updateAppearance() {
        guard let shapeLayer = layer as? CAShapeLayer else { return }
        let insetRect = bounds.insetBy(dx: 6, dy: 6)
        shapeLayer.path = CGPath(
            roundedRect: insetRect,
            cornerWidth: 14,
            cornerHeight: 14,
            transform: nil
        )
        shapeLayer.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.15).cgColor
        shapeLayer.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.7).cgColor
        shapeLayer.lineDashPattern = [6, 4]
        shapeLayer.lineWidth = 2
    }
}
