import Cocoa
import QuartzCore

protocol GroupViewDelegate: AnyObject {
    func groupView(_ groupView: GroupView, didUpdateTitle title: String, for group: AppGroup)
    func groupView(_ groupView: GroupView, didSelectApp app: AppInfo)
    func groupView(_ groupView: GroupView, didDeleteGroup group: AppGroup)
    func groupView(_ groupView: GroupView, didReceiveApp app: AppInfo, from sourceGroup: AppGroup?)
    func groupView(_ groupView: GroupView, didRightClickApp app: AppInfo, at point: NSPoint)
    func groupView(_ groupView: GroupView, didDropApp app: AppInfo, on targetApp: AppInfo)
    func groupView(_ groupView: GroupView, didReorderApp app: AppInfo, from sourceIndex: Int, to destinationIndex: Int)
    func groupView(_ groupView: GroupView, didBeginDraggingApp app: AppInfo, from group: AppGroup)
}

final class GroupView: NSView {
    weak var delegate: GroupViewDelegate?

    private(set) var group: AppGroup
    private var titleContainer: NSView!
    private var titleLabel: NSTextField!
    private var titleClickGesture: NSClickGestureRecognizer!
    private var gridContainer: FlippedView!
    private var gridHeightConstraint: NSLayoutConstraint!
    private var pageIndicatorView: NSView!
    private var pageIndicatorDots: [NSView] = []
    private var appIconViews: [AppIconView] = []
    private var needsGridReload = false
    private var isEditingTitle = false
    private var lastGridWidth: CGFloat = 0
    private var pages: [[AppInfo]] = [[]]
    private var currentItemsPerRow: Int = 1
    private var currentItemsPerPage: Int = 1
    private var currentPageIndex: Int = 0 {
        didSet {
            guard oldValue != currentPageIndex else { return }
            populateCurrentPage()
            updatePageIndicatorAppearance()
        }
    }
    private var panGesture: NSPanGestureRecognizer!
    private var baseRowsForHeight: Int = 1
    private var lastSwipeTime: TimeInterval = 0
    private var swipeStartTime: TimeInterval = 0
    private var previewApps: [AppInfo]?
    private var dragState: DragState?
    private var currentLayoutEntries: [LayoutEntry] = []
    private lazy var placeholderView = DragPlaceholderView()

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool { true }

    override func resignFirstResponder() -> Bool { true }

    private let itemSize = CGSize(width: 100, height: 100)
    private let itemSpacing: CGFloat = 60
    private let minimumItemsPerRow = 1
    private let maximumItemsPerRow = 7
    private let topInset: CGFloat = 8
    private let bottomInset: CGFloat = 24
    private let maximumRowsPerPage = 3
    private let swipeThreshold: CGFloat = 20
    private let swipeCooldownTime: TimeInterval = 0.5
    private let swipeMaxDuration: TimeInterval = 0.1
    private let edgeNavigationThreshold: CGFloat = 80
    private let dragNavigationCooldown: TimeInterval = 0.5
    private var lastDragNavigationTime: TimeInterval = 0
    private enum DragNavigationEdge {
        case left
        case right
        case none
    }
    private var lastDragNavigationEdge: DragNavigationEdge = .none

    private struct DragState {
        let app: AppInfo
        let originalIndex: Int
        var previewIndex: Int
        weak var sourceView: AppIconView?
    }

    private struct LayoutEntry {
        let app: AppInfo
        let frame: CGRect
        let globalIndex: Int
        let isPlaceholder: Bool
    }

    private var activeApps: [AppInfo] {
        previewApps ?? group.apps
    }

    init(group: AppGroup) {
        self.group = group
        super.init(frame: .zero)
        setupView()
        registerForDraggedTypes([NSPasteboard.PasteboardType("AppInfoType"), .string])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let currentWidth = gridContainer?.bounds.width ?? 0
        if abs(currentWidth - lastGridWidth) > .ulpOfOne {
            lastGridWidth = currentWidth
            needsGridReload = true
        }

        rebuildGridIfNeeded()
    }

    func updateApps() {
        titleLabel.stringValue = group.title
        needsGridReload = true
        needsLayout = true
        previewApps = nil
    }

    func exitEditMode() {
        for iconView in appIconViews {
            iconView.exitEditMode()
        }
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)

        window?.makeFirstResponder(self)

        exitEditMode()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canAccept(sender) else { return [] }

        lastDragNavigationEdge = .none

        if let iconView = sender.draggingSource as? AppIconView,
           iconView.isDescendant(of: gridContainer) {
            beginInternalDragIfNeeded(for: iconView.app, sourceView: iconView)
            updateDragPreview(using: sender)
        }

        return .move
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        handleEdgeNavigation(for: sender)

        guard canAccept(sender) else { return [] }

        if let iconView = sender.draggingSource as? AppIconView,
           iconView.isDescendant(of: gridContainer) {
            beginInternalDragIfNeeded(for: iconView.app, sourceView: iconView)
            updateDragPreview(using: sender)
            return .move
        }

        return .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        guard let sender = sender,
              let iconView = sender.draggingSource as? AppIconView,
              iconView.isDescendant(of: gridContainer) else {
            return
        }

        lastDragNavigationEdge = .none

        let locationInWindow = sender.draggingLocation
        let locationInSelf = convert(locationInWindow, from: nil)

        if !bounds.contains(locationInSelf) {
            if let state = dragState {
                clearDragPreview(commit: false, restoreSourceVisibility: false)
                delegate?.groupView(self, didBeginDraggingApp: state.app, from: group)
            } else {
                clearDragPreview(commit: false, restoreSourceVisibility: true)
            }
        } else {
            clearDragPreview(commit: false, restoreSourceVisibility: true)
        }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        return canAccept(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let iconView = sender.draggingSource as? AppIconView,
           iconView.isDescendant(of: gridContainer) {
            guard let state = dragState else { return false }
            let sourceIndex = state.originalIndex
            let destinationIndex = state.previewIndex
            let app = state.app
            let shouldCommit = sourceIndex != destinationIndex
            clearDragPreview(commit: shouldCommit, restoreSourceVisibility: !shouldCommit)
            if shouldCommit {
                delegate?.groupView(self, didReorderApp: app, from: sourceIndex, to: destinationIndex)
            }
            return true
        }

        guard let app = appInfo(from: sender) else {
            return false
        }

        if group.apps.contains(app) {
            return false
        }

        let sourceGroup = sourceGroup(from: sender)
        delegate?.groupView(self, didReceiveApp: app, from: sourceGroup)
        needsGridReload = true
        needsLayout = true
        return true
    }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.95).cgColor
        layer?.cornerRadius = 18
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor

        setupTitleContainer()
        setupTitleLabel()
        setupGridContainer()
        setupGestureRecognizers()
    }

    private func setupTitleContainer() {
        titleContainer = NSView()
        titleContainer.translatesAutoresizingMaskIntoConstraints = false
        titleContainer.wantsLayer = false
        addSubview(titleContainer)

        NSLayoutConstraint.activate([
            titleContainer.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            titleContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 40),
            titleContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -40)
        ])
    }

    private func setupTitleLabel() {
        titleLabel = NSTextField()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.stringValue = group.title
        titleLabel.font = NSFont.boldSystemFont(ofSize: 28)
        titleLabel.textColor = NSColor.labelColor
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        titleLabel.isBezeled = false
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        titleLabel.focusRingType = .none
        titleLabel.wantsLayer = false
        titleLabel.setContentHuggingPriority(.required, for: .vertical)
        titleLabel.delegate = self

        let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(handleTitleClick(_:)))
        clickGesture.numberOfClicksRequired = 1
        titleClickGesture = clickGesture
        titleLabel.addGestureRecognizer(titleClickGesture)

        titleContainer.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: titleContainer.topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: titleContainer.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: titleContainer.trailingAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: titleContainer.bottomAnchor)
        ])
    }

    private func setupGridContainer() {
        gridContainer = FlippedView()
        gridContainer.translatesAutoresizingMaskIntoConstraints = false
        gridContainer.wantsLayer = false
        addSubview(gridContainer)

        pageIndicatorView = NSView()
        pageIndicatorView.translatesAutoresizingMaskIntoConstraints = false
        pageIndicatorView.wantsLayer = false
        addSubview(pageIndicatorView)

        gridHeightConstraint = gridContainer.heightAnchor.constraint(equalToConstant: 0)
        gridHeightConstraint.priority = .defaultHigh

        NSLayoutConstraint.activate([
            gridContainer.topAnchor.constraint(equalTo: titleContainer.bottomAnchor, constant: 32),
            gridContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 40),
            gridContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -40),
            gridHeightConstraint
        ])

        NSLayoutConstraint.activate([
            pageIndicatorView.topAnchor.constraint(equalTo: gridContainer.bottomAnchor, constant: 16),
            pageIndicatorView.centerXAnchor.constraint(equalTo: centerXAnchor),
            pageIndicatorView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -32),
            pageIndicatorView.heightAnchor.constraint(equalToConstant: 12),
            pageIndicatorView.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 40),
            pageIndicatorView.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -40)
        ])

        needsGridReload = true
    }

    private func setupGestureRecognizers() {
        panGesture = NSPanGestureRecognizer(target: self, action: #selector(handlePanGesture(_:)))
        panGesture.allowedTouchTypes = [.direct]
        panGesture.delegate = self
        panGesture.delaysPrimaryMouseButtonEvents = false
        addGestureRecognizer(panGesture)
    }

    private func rebuildGridIfNeeded() {
        guard needsGridReload else {
            return
        }

        guard gridContainer.bounds.width > 0 else {
            return
        }

        let containerWidth = gridContainer.bounds.width
        let availableWidth = max(containerWidth, itemSize.width)
        let itemWithSpacing = itemSize.width + itemSpacing
        let calculatedItemsPerRow = Int(floor((availableWidth + itemSpacing) / itemWithSpacing))
        let itemsPerRow = max(minimumItemsPerRow, min(maximumItemsPerRow, calculatedItemsPerRow))
        currentItemsPerRow = max(itemsPerRow, 1)

        let appsPerPage = max(currentItemsPerRow * maximumRowsPerPage, 1)
        currentItemsPerPage = appsPerPage
        let apps = activeApps
        pages = chunkApps(apps, itemsPerPage: appsPerPage)
        if pages.isEmpty {
            pages = [[]]
        }

        let firstPageCount = pages.first?.count ?? 0
        let calculatedRows = Int(ceil(Double(firstPageCount) / Double(currentItemsPerRow)))
        baseRowsForHeight = max(1, calculatedRows)

        rebuildPageIndicator()

        let clampedIndex = max(0, min(currentPageIndex, pages.count - 1))
        needsGridReload = false

        if clampedIndex != currentPageIndex {
            currentPageIndex = clampedIndex
        } else {
            populateCurrentPage()
            updatePageIndicatorAppearance()
        }
    }

    private func populateCurrentPage() {
        guard gridContainer != nil else { return }
        guard gridContainer.bounds.width > 0 else {
            needsGridReload = true
            return
        }

        let draggingViews = appIconViews.filter { $0.isDragging }
        appIconViews.filter { !$0.isDragging }.forEach { $0.removeFromSuperview() }
        appIconViews = draggingViews
        currentLayoutEntries.removeAll(keepingCapacity: true)

        let pageApps = pages.indices.contains(currentPageIndex) ? pages[currentPageIndex] : []
        let itemsPerRow = max(currentItemsPerRow, minimumItemsPerRow)

        let rows = max(1, Int(ceil(Double(pageApps.count) / Double(itemsPerRow))))
        let rowsForHeight = pages.count > 1 ? baseRowsForHeight : rows
        let contentHeight = topInset + bottomInset
            + CGFloat(rowsForHeight) * itemSize.height
            + CGFloat(max(rowsForHeight - 1, 0)) * itemSpacing
        gridHeightConstraint.constant = contentHeight

        let containerWidth = gridContainer.bounds.width
        let totalItemWidth = CGFloat(itemsPerRow) * itemSize.width + CGFloat(itemsPerRow - 1) * itemSpacing
        let horizontalOffset = max((containerWidth - totalItemWidth) / 2, 0)

        let pageStartIndex = currentPageIndex * currentItemsPerPage
        let apps = activeApps

        for (index, app) in pageApps.enumerated() {
            let globalIndex = min(pageStartIndex + index, max(apps.count - 1, 0))
            let column = index % itemsPerRow
            let row = index / itemsPerRow
            let x = horizontalOffset + CGFloat(column) * (itemSize.width + itemSpacing)
            let y = topInset + CGFloat(row) * (itemSize.height + itemSpacing)

            let frame = CGRect(x: x, y: y, width: itemSize.width, height: itemSize.height)

            if let state = dragState, state.app == app {
                if placeholderView.superview != gridContainer {
                    gridContainer.addSubview(placeholderView)
                }
                placeholderView.frame = frame
                placeholderView.isHidden = false
                currentLayoutEntries.append(LayoutEntry(app: app, frame: frame, globalIndex: globalIndex, isPlaceholder: true))
                continue
            }

            if let existing = draggingViews.first(where: { $0.app == app }) {
                existing.frame = frame
                existing.isHidden = false
                existing.allowsGrouping = false
                if !appIconViews.contains(where: { $0 === existing }) {
                    appIconViews.append(existing)
                }
                currentLayoutEntries.append(LayoutEntry(app: app, frame: frame, globalIndex: globalIndex, isPlaceholder: false))
                continue
            }

            let iconView = AppIconView(app: app)
            iconView.translatesAutoresizingMaskIntoConstraints = true
            iconView.delegate = self
            iconView.allowsGrouping = false
            gridContainer.addSubview(iconView)
            iconView.frame = frame
            appIconViews.append(iconView)
            currentLayoutEntries.append(LayoutEntry(app: app, frame: frame, globalIndex: globalIndex, isPlaceholder: false))
        }

        if dragState == nil {
            placeholderView.removeFromSuperview()
        }

        gridContainer.needsDisplay = true
        lastGridWidth = containerWidth
    }

    private func rebuildPageIndicator() {
        pageIndicatorDots.forEach { $0.removeFromSuperview() }
        pageIndicatorDots.removeAll(keepingCapacity: false)

        let pageCount = pages.count
        pageIndicatorView.isHidden = pageCount <= 1
        guard pageCount > 1 else { return }

        let dotSize: CGFloat = 6
        let dotSpacing: CGFloat = 6
        var previousDot: NSView?

        for _ in 0..<pageCount {
            let dot = NSView()
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.wantsLayer = true
            dot.layer?.cornerRadius = dotSize / 2
            pageIndicatorView.addSubview(dot)

            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: dotSize),
                dot.heightAnchor.constraint(equalToConstant: dotSize),
                dot.centerYAnchor.constraint(equalTo: pageIndicatorView.centerYAnchor)
            ])

            if let previous = previousDot {
                NSLayoutConstraint.activate([
                    dot.leadingAnchor.constraint(equalTo: previous.trailingAnchor, constant: dotSpacing)
                ])
            } else {
                NSLayoutConstraint.activate([
                    dot.leadingAnchor.constraint(equalTo: pageIndicatorView.leadingAnchor)
                ])
            }

            previousDot = dot
            pageIndicatorDots.append(dot)
        }

        if let lastDot = previousDot {
            NSLayoutConstraint.activate([
                lastDot.trailingAnchor.constraint(equalTo: pageIndicatorView.trailingAnchor)
            ])
        }
    }

    private func updatePageIndicatorAppearance() {
        guard !pageIndicatorDots.isEmpty else {
            pageIndicatorView.isHidden = pages.count <= 1
            return
        }

        let activeColor = NSColor.controlAccentColor.cgColor
        let inactiveColor = NSColor.controlAccentColor.withAlphaComponent(0.3).cgColor

        for (index, dot) in pageIndicatorDots.enumerated() {
            dot.layer?.backgroundColor = (index == currentPageIndex) ? activeColor : inactiveColor
        }
    }

    private func nextPage() {
        guard currentPageIndex < pages.count - 1 else { return }
        currentPageIndex += 1
    }

    private func previousPage() {
        guard currentPageIndex > 0 else { return }
        currentPageIndex -= 1
    }

    @objc private func handlePanGesture(_ gesture: NSPanGestureRecognizer) {
        guard pages.count > 1 else { return }

        let translation = gesture.translation(in: self)
        let currentTime = CACurrentMediaTime()

        switch gesture.state {
        case .began:
            swipeStartTime = currentTime
        case .ended, .cancelled:

            guard currentTime - lastSwipeTime >= swipeCooldownTime else { return }
            guard abs(translation.x) >= swipeThreshold else { return }
            guard currentTime - swipeStartTime <= swipeMaxDuration else { return }

            lastSwipeTime = currentTime
            if translation.x > 0 {
                previousPage()
            } else {
                nextPage()
            }
        default:
            break
        }
    }

    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)

        guard pages.count > 1 else { return }

        let horizontalDelta = event.scrollingDeltaX
        guard abs(horizontalDelta) > abs(event.scrollingDeltaY) else { return }

        let currentTime = CACurrentMediaTime()
        guard currentTime - lastSwipeTime >= swipeCooldownTime else { return }

        lastSwipeTime = currentTime
        if horizontalDelta > 0 {
            previousPage()
        } else if horizontalDelta < 0 {
            nextPage()
        }
    }

    private func canAccept(_ sender: NSDraggingInfo) -> Bool {
        guard let sourceView = sender.draggingSource as? NSView else {
            return appInfo(from: sender) != nil
        }

        if sourceView.isDescendant(of: gridContainer) {
            return appInfo(from: sender) != nil
        }

        return appInfo(from: sender) != nil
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

    @objc private func handleTitleClick(_ gesture: NSGestureRecognizer) {
        startEditingTitle()
    }

    private func startEditingTitle() {
        guard !isEditingTitle else { return }
        isEditingTitle = true
        titleClickGesture.isEnabled = false

        titleLabel.isEditable = true
        titleLabel.isSelectable = true
        titleLabel.drawsBackground = true
        titleLabel.backgroundColor = NSColor.textBackgroundColor
        titleLabel.focusRingType = .none
        titleLabel.isBezeled = false
        titleLabel.isBordered = false
        titleLabel.cell?.usesSingleLineMode = true

        window?.makeFirstResponder(titleLabel)

        DispatchQueue.main.async { [weak self] in
            guard let self = self, let editor = self.titleLabel.currentEditor() else { return }
            editor.selectedRange = NSRange(location: 0, length: editor.string.count)
        }
    }

    private func finishEditingTitle() {
        guard isEditingTitle else { return }
        isEditingTitle = false

        let trimmed = titleLabel.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTitle = trimmed.isEmpty ? group.title : trimmed

        if newTitle != group.title {
            group.title = newTitle
            delegate?.groupView(self, didUpdateTitle: newTitle, for: group)
        }

        titleLabel.stringValue = newTitle
        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        titleLabel.isBezeled = false
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        titleLabel.backgroundColor = .clear
        titleLabel.focusRingType = .none
        titleClickGesture.isEnabled = true
    }
}

private extension GroupView {
    func handleEdgeNavigation(for sender: NSDraggingInfo) {
        guard dragState != nil else {
            lastDragNavigationEdge = .none
            return
        }

        guard pages.count > 1 else { return }
        let now = CACurrentMediaTime()
        guard now - lastDragNavigationTime >= dragNavigationCooldown else { return }
        guard let gridContainer = gridContainer else { return }

        let locationInSelf = convert(sender.draggingLocation, from: nil)
        let locationInGrid = gridContainer.convert(locationInSelf, from: self)
        let bounds = gridContainer.bounds
        let threshold = min(edgeNavigationThreshold, bounds.width / 5)

        guard bounds.width > 0 else { return }

        if bounds.contains(locationInGrid) {
            if locationInGrid.x >= bounds.width - threshold {
                guard currentPageIndex < pages.count - 1 else { return }
                guard lastDragNavigationEdge != .right else { return }
                lastDragNavigationTime = now
                lastDragNavigationEdge = .right
                nextPage()
                return
            }

            if locationInGrid.x <= threshold {
                guard currentPageIndex > 0 else { return }
                guard lastDragNavigationEdge != .left else { return }
                lastDragNavigationTime = now
                lastDragNavigationEdge = .left
                previousPage()
                return
            }

            lastDragNavigationEdge = .none
        } else {
            lastDragNavigationEdge = .none
        }
    }

    func beginInternalDragIfNeeded(for app: AppInfo, sourceView: AppIconView) {
        guard dragState == nil else { return }

        let apps = activeApps
        guard let originalIndex = apps.firstIndex(of: app) else { return }

        dragState = DragState(app: app, originalIndex: originalIndex, previewIndex: originalIndex, sourceView: sourceView)
        sourceView.isHidden = true
        previewApps = apps
        lastDragNavigationEdge = .none
        lastDragNavigationTime = 0
        needsGridReload = true
        needsLayout = true
        rebuildGridIfNeeded()
    }

    func updateDragPreview(using sender: NSDraggingInfo) {
        guard dragState != nil else { return }
        guard let gridContainer = gridContainer else { return }

        let locationInSelf = convert(sender.draggingLocation, from: nil)
        let locationInGrid = gridContainer.convert(locationInSelf, from: self)

        guard let target = targetIndex(for: locationInGrid) else { return }
        applyDragPreview(to: target)
    }

    func targetIndex(for location: NSPoint) -> Int? {
        guard !currentLayoutEntries.isEmpty else {
            return dragState?.previewIndex
        }

        let candidates = currentLayoutEntries.filter { !$0.isPlaceholder }
        let searchEntries = candidates.isEmpty ? currentLayoutEntries : candidates

        if let currentPreviewIndex = dragState?.previewIndex {
            if currentPreviewIndex == activeApps.count {
                if let lastEntry = searchEntries.last {
                    if location.x > lastEntry.frame.midX {
                        return activeApps.count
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
                targetRow = entry.globalIndex / currentItemsPerRow
                break
            }
        }

        if targetRow == nil {
            if let closestEntry = searchEntries.min(by: { lhs, rhs in
                let lhsDistance = abs(location.y - lhs.frame.midY)
                let rhsDistance = abs(location.y - rhs.frame.midY)
                return lhsDistance < rhsDistance
            }) {
                targetRow = closestEntry.globalIndex / currentItemsPerRow
            }
        }

        guard let row = targetRow else {
            return dragState?.previewIndex
        }

        let sameRowEntries = searchEntries.filter { $0.globalIndex / currentItemsPerRow == row }

        guard !sameRowEntries.isEmpty else {
            return min(row * currentItemsPerRow, activeApps.count)
        }

        if let rightmost = sameRowEntries.max(by: { $0.frame.maxX < $1.frame.maxX }) {
            if location.x > rightmost.frame.maxX {
                let nextIndex = rightmost.globalIndex + 1
                return min(nextIndex, activeApps.count)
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
            return min(entry.globalIndex + 1, activeApps.count)
        } else {
            return entry.globalIndex
        }
    }

    func applyDragPreview(to targetIndex: Int) {
        guard var state = dragState else { return }
        var apps = previewApps ?? group.apps
        guard let currentIndex = apps.firstIndex(of: state.app) else { return }

        let destination = max(0, min(targetIndex, apps.count))

        let app = apps.remove(at: currentIndex)
        var insertPosition = destination
        if destination < apps.count && destination > currentIndex {
            insertPosition -= 1
        }
        insertPosition = max(0, min(insertPosition, apps.count))

        if insertPosition == state.previewIndex { return }

        apps.insert(app, at: insertPosition)
        previewApps = apps

        state.previewIndex = insertPosition
        dragState = state

        needsGridReload = true
        needsLayout = true
        rebuildGridIfNeeded()
    }

    func clearDragPreview(commit: Bool, restoreSourceVisibility: Bool) {
        if restoreSourceVisibility, let sourceView = dragState?.sourceView {
            sourceView.isHidden = false
        }

        if commit, let preview = previewApps {
            group.apps = preview
        }

        dragState = nil
        previewApps = nil
        placeholderView.removeFromSuperview()
        currentLayoutEntries.removeAll(keepingCapacity: false)
        lastDragNavigationEdge = .none
        needsGridReload = true
        needsLayout = true
        rebuildGridIfNeeded()
    }
}

extension GroupView: AppIconViewDelegate {
    func appIconView(_ iconView: AppIconView, didSelectApp app: AppInfo) {
        delegate?.groupView(self, didSelectApp: app)
    }

    func appIconView(_ iconView: AppIconView, didRightClickApp app: AppInfo, at point: NSPoint) {
        let pointInGroupView = iconView.convert(point, to: self)
        delegate?.groupView(self, didRightClickApp: app, at: pointInGroupView)
    }

    func appIconView(_ iconView: AppIconView, didBeginDraggingApp app: AppInfo) {
        panGesture?.isEnabled = false
        beginInternalDragIfNeeded(for: app, sourceView: iconView)
    }

    func appIconView(_ iconView: AppIconView, didDropApp droppedApp: AppInfo, onApp targetApp: AppInfo) {
        guard droppedApp != targetApp else { return }

        delegate?.groupView(self, didDropApp: droppedApp, on: targetApp)
    }

    func appIconViewDidFinishDragging(_ iconView: AppIconView) {
        panGesture?.isEnabled = true
        guard let state = dragState else {
            needsGridReload = true
            needsLayout = true
            return
        }

        let shouldCommit = state.originalIndex != state.previewIndex
        let app = state.app
        let sourceIndex = state.originalIndex
        let destinationIndex = state.previewIndex
        clearDragPreview(commit: shouldCommit, restoreSourceVisibility: !shouldCommit)

        if shouldCommit {
            delegate?.groupView(self, didReorderApp: app, from: sourceIndex, to: destinationIndex)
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

extension GroupView: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        finishEditingTitle()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            finishEditingTitle()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            titleLabel.stringValue = group.title
            finishEditingTitle()
            return true
        }
        return false
    }
}

extension GroupView: NSGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        guard pages.count > 1 else { return false }

        if gestureRecognizer === panGesture {
            let location = gestureRecognizer.location(in: self)
            if let hitView = hitTest(location) {
                var current: NSView? = hitView
                while let view = current {
                    if view is AppIconView {
                        return false
                    }
                    current = view.superview
                }
            }
        }

        return true
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer) -> Bool {
        return false
    }
}

private extension GroupView {
    func chunkApps(_ apps: [AppInfo], itemsPerPage: Int) -> [[AppInfo]] {
        guard itemsPerPage > 0 else { return apps.isEmpty ? [] : [apps] }

        var result: [[AppInfo]] = []
        var index = 0

        while index < apps.count {
            let end = Swift.min(index + itemsPerPage, apps.count)
            result.append(Array(apps[index..<end]))
            index += itemsPerPage
        }

        return result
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
            cornerWidth: 16,
            cornerHeight: 16,
            transform: nil
        )
        shapeLayer.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
        shapeLayer.fillColor = NSColor.clear.cgColor
        shapeLayer.lineWidth = 2
        shapeLayer.lineDashPattern = [6, 4]
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
