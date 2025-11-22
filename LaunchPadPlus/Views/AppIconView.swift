import Cocoa

class AppInfoPasteboardWriter: NSObject, NSPasteboardWriting {
    let app: AppInfo

    init(app: AppInfo) {
        self.app = app
        super.init()
    }

    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        return [
            NSPasteboard.PasteboardType("AppInfoType"),
            NSPasteboard.PasteboardType.string
        ]
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        switch type {
        case NSPasteboard.PasteboardType("AppInfoType"):
            return try? JSONEncoder().encode(app)
        case NSPasteboard.PasteboardType.string:
            return app.name
        default:
            return nil
        }
    }
}

protocol AppIconViewDelegate: AnyObject {
    func appIconView(_ iconView: AppIconView, didSelectApp app: AppInfo)
    func appIconView(_ iconView: AppIconView, didRightClickApp app: AppInfo, at point: NSPoint)
    func appIconView(_ iconView: AppIconView, didBeginDraggingApp app: AppInfo)
    func appIconView(_ iconView: AppIconView, didDropApp droppedApp: AppInfo, onApp targetApp: AppInfo)
    func appIconViewDidFinishDragging(_ iconView: AppIconView)
    func appIconView(_ iconView: AppIconView, didUpdateDragWith info: NSDraggingInfo)
    func appIconView(_ iconView: AppIconView, didRequestDeleteApp app: AppInfo)
}

class AppIconView: NSView {
    weak var delegate: AppIconViewDelegate?

    let app: AppInfo
    private var iconImageView: NSImageView!
    private var nameLabel: NSTextField!
    private var isSelected = false
    private var mouseDownLocation: NSPoint?
    var isDragging = false
    private var originalFrame: NSRect = .zero
    private var dragOffset: NSPoint = .zero
    private var isHovering = false
    private var isShowingGroupPreview = false
    private var groupPreviewView: NSView?
    var allowsGrouping: Bool = true
    private var isInEditMode = false

    private var deleteButtonView: NSView?
    private var longPressTimer: Timer?
    private var jiggleAnimation: CAAnimation?

    private var outsideClickMonitor: Any?

    init(app: AppInfo) {
        self.app = app
        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
        longPressTimer?.invalidate()
    }

    private func setupView() {
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = false

        setupIconImageView()
        setupNameLabel()
        setupConstraints()
        setupTrackingArea()
        setupDragAndDrop()

        updateAppearance()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    private func setupIconImageView() {
        iconImageView = NSImageView()
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        iconImageView.wantsLayer = true
        iconImageView.layer?.cornerRadius = 12
        iconImageView.layer?.shadowColor = NSColor.black.cgColor
        iconImageView.layer?.shadowOpacity = 0.3
        iconImageView.layer?.shadowOffset = CGSize(width: 0, height: 2)
        iconImageView.layer?.shadowRadius = 4

        if let appIcon = app.icon {
            iconImageView.image = appIcon
        } else {
            iconImageView.image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
            IconCacheService.shared.getIconAsync(for: app, size: NSSize(width: 64, height: 64)) { [weak self] icon in
                self?.iconImageView.image = icon
            }
        }
        addSubview(iconImageView)
    }

    private func setupNameLabel() {
        nameLabel = NSTextField(labelWithString: app.name)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        nameLabel.textColor = NSColor.labelColor
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.maximumNumberOfLines = 2
        addSubview(nameLabel)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            iconImageView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            iconImageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 80),
            iconImageView.heightAnchor.constraint(equalToConstant: 80),

            nameLabel.topAnchor.constraint(equalTo: iconImageView.bottomAnchor, constant: 2),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            nameLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4)
        ])
    }

    private func setupTrackingArea() {
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
    }

    private func updateAppearance() {
        if isSelected {
            layer?.backgroundColor = NSColor.selectedControlColor.cgColor
            nameLabel.textColor = NSColor.selectedControlTextColor
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            nameLabel.textColor = NSColor.labelColor
        }
    }

    func setSelected(_ selected: Bool) {
        isSelected = selected
        updateAppearance()
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovering = true
        if !isDragging && !isSelected {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovering = false
        if !isDragging && !isSelected {
            layer?.backgroundColor = NSColor.clear.cgColor
        } else if !isDragging {
            updateAppearance()
        }
    }

    func resetHoverState() {
        if isHovering && !isSelected && !isDragging {
            isHovering = false
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)

        mouseDownLocation = convert(event.locationInWindow, from: nil)
        originalFrame = frame
        isDragging = false

        if let mouseDownLocation = mouseDownLocation {
            dragOffset = mouseDownLocation
        }

        if let mainView = findParentMainView() {
            mainView.window?.makeFirstResponder(mainView)
        } else if let groupView = findParentGroupView() {
            groupView.window?.makeFirstResponder(groupView)
        }

        if !isInEditMode {
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
                self?.enterEditMode()
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        longPressTimer?.invalidate()
        longPressTimer = nil

        if !isDragging && event.clickCount == 1 && !isInEditMode {
            delegate?.appIconView(self, didSelectApp: app)
        }

        isDragging = false
        mouseDownLocation = nil

        updateAppearance()
    }

    override func rightMouseDown(with event: NSEvent) {
        super.rightMouseDown(with: event)
        let locationInView = convert(event.locationInWindow, from: nil)
        delegate?.appIconView(self, didRightClickApp: app, at: locationInView)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        setupTrackingArea()
    }

    private func setupDragAndDrop() {
        registerForDraggedTypes([
            NSPasteboard.PasteboardType("AppInfoType"),
            NSPasteboard.PasteboardType.string
        ])
    }

    private func startStandardDragSession(with event: NSEvent) {
        let dragImage = createDragImage()
        let pasteboardWriter = AppInfoPasteboardWriter(app: app)
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardWriter)

        let mouseLocation = convert(event.locationInWindow, from: nil)
        draggingItem.draggingFrame = NSRect(
            x: mouseLocation.x - dragImage.size.width / 2,
            y: mouseLocation.y - dragImage.size.height / 2,
            width: dragImage.size.width,
            height: dragImage.size.height
        )
        draggingItem.imageComponentsProvider = {
            let component = NSDraggingImageComponent(key: .icon)
            component.contents = dragImage
            component.frame = NSRect(origin: .zero, size: dragImage.size)
            return [component]
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.allowsImplicitAnimation = true
            self.alphaValue = 0.5
        }
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    private func createDragImage() -> NSImage {
        guard let originalImage = iconImageView.image else {
            return NSImage()
        }
        let size = NSSize(width: 48, height: 48)
        let dragImage = NSImage(size: size)
        dragImage.lockFocus()
        originalImage.draw(in: NSRect(origin: .zero, size: size),
                           from: NSRect(origin: .zero, size: originalImage.size),
                           operation: .sourceOver,
                           fraction: 0.8)
        dragImage.unlockFocus()
        return dragImage
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        longPressTimer?.invalidate()
        longPressTimer = nil

        if isInEditMode { return }

        guard let mouseDownLocation = mouseDownLocation else { return }
        let currentLocation = convert(event.locationInWindow, from: nil)
        let dx = currentLocation.x - mouseDownLocation.x
        let dy = currentLocation.y - mouseDownLocation.y
        let distance = sqrt(dx*dx + dy*dy)

        if distance >= 5.0 && !isDragging {
            isDragging = true
            startStandardDragSession(with: event)
            delegate?.appIconView(self, didBeginDraggingApp: app)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard allowsGrouping else { return [] }
        if sender.draggingSource is GroupIconView {
            hideGroupPreview()
            delegate?.appIconView(self, didUpdateDragWith: sender)
            return .move
        }
        if let source = sender.draggingSource as? AppIconView, source == self {
            hideGroupPreview()
            return []
        }
        showGroupPreview()
        return .move
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard allowsGrouping else { return [] }
        if sender.draggingSource is GroupIconView {
            delegate?.appIconView(self, didUpdateDragWith: sender)
            return .move
        }
        if let source = sender.draggingSource as? AppIconView, source == self { return [] }
        delegate?.appIconView(self, didUpdateDragWith: sender)
        return .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        hideGroupPreview()
        updateAppearance()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard allowsGrouping else { return false }
        if sender.draggingSource is GroupIconView {
            hideGroupPreview()
            updateAppearance()
            return false
        }
        let pasteboard = sender.draggingPasteboard

        if let sourceView = sender.draggingSource as? AppIconView {
            if sourceView == self { return false }
            let droppedApp = sourceView.app
            hideGroupPreview()
            delegate?.appIconView(self, didDropApp: droppedApp, onApp: app)
            updateAppearance()
            return true
        }

        if let data = pasteboard.data(forType: NSPasteboard.PasteboardType("AppInfoType")),
           let droppedApp = try? JSONDecoder().decode(AppInfo.self, from: data) {
            guard droppedApp != app else {
                hideGroupPreview()
                updateAppearance()
                return false
            }
            hideGroupPreview()
            delegate?.appIconView(self, didDropApp: droppedApp, onApp: app)
            updateAppearance()
            return true
        }
        return false
    }

    private func showGroupPreview() {
        guard !isShowingGroupPreview else { return }
        isShowingGroupPreview = true

        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor

        let previewView = NSView()
        previewView.wantsLayer = true
        previewView.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
        previewView.layer?.cornerRadius = 12
        previewView.layer?.borderWidth = 2
        previewView.layer?.borderColor = NSColor.controlAccentColor.cgColor
        previewView.frame = iconImageView.frame.insetBy(dx: -8, dy: -8)

        previewView.alphaValue = 0
        addSubview(previewView, positioned: .below, relativeTo: iconImageView)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.allowsImplicitAnimation = true
            previewView.alphaValue = 1.0
        }
        groupPreviewView = previewView
    }

    private func hideGroupPreview() {
        guard isShowingGroupPreview else { return }
        isShowingGroupPreview = false

        if let previewView = groupPreviewView {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.15
                context.allowsImplicitAnimation = true
                previewView.alphaValue = 0
            }) {
                previewView.removeFromSuperview()
            }
            groupPreviewView = nil
        }
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    private func enterEditMode() {
        guard !isInEditMode else { return }
        isInEditMode = true
        startJiggleAnimation()

        if app.isDeletable {
        }

        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, self.isInEditMode else { return event }
            let p = self.convert(event.locationInWindow, from: nil)
            if !self.bounds.contains(p) {
                self.exitEditMode()
            }
            return event
        }
    }

    func exitEditMode() {
        guard isInEditMode else { return }
        isInEditMode = false
        stopJiggleAnimation()
        hideDeleteButton()

        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private func startJiggleAnimation() {
        let rotationAnimation = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rotationAnimation.values = [-0.03, 0.03, -0.03]
        rotationAnimation.keyTimes = [0, 0.5, 1]
        rotationAnimation.duration = 0.15
        rotationAnimation.repeatCount = .infinity

        let positionAnimation = CAKeyframeAnimation(keyPath: "transform.translation")
        positionAnimation.values = [
            NSValue(point: NSPoint(x: -1, y: -1)),
            NSValue(point: NSPoint(x: 1, y: 1)),
            NSValue(point: NSPoint(x: -1, y: -1))
        ]
        positionAnimation.keyTimes = [0, 0.5, 1]
        positionAnimation.duration = 0.15
        positionAnimation.repeatCount = .infinity

        let group = CAAnimationGroup()
        group.animations = [rotationAnimation, positionAnimation]
        group.duration = 0.15
        group.repeatCount = .infinity

        layer?.add(group, forKey: "jiggle")
        jiggleAnimation = group
    }

    private func stopJiggleAnimation() {
        layer?.removeAnimation(forKey: "jiggle")
        jiggleAnimation = nil
    }

    private func showDeleteButton() {
        guard deleteButtonView == nil else { return }

        let deleteView = NSView()
        deleteView.translatesAutoresizingMaskIntoConstraints = false
        deleteView.wantsLayer = true

        if let layer = deleteView.layer {
            layer.backgroundColor = NSColor.systemRed.cgColor
            layer.masksToBounds = true
            layer.borderWidth = 2
            layer.borderColor = NSColor.white.cgColor
            layer.cornerRadius = 12
        }

        let xmark = NSImageView(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Delete")!)
        xmark.translatesAutoresizingMaskIntoConstraints = false
        xmark.contentTintColor = .white
        xmark.imageScaling = .scaleProportionallyUpOrDown

        deleteView.addSubview(xmark)
        addSubview(deleteView, positioned: .above, relativeTo: iconImageView)

        NSLayoutConstraint.activate([
            deleteView.leadingAnchor.constraint(equalTo: iconImageView.leadingAnchor, constant: -6),
            deleteView.topAnchor.constraint(equalTo: iconImageView.topAnchor, constant: -6),
            deleteView.widthAnchor.constraint(equalToConstant: 24),
            deleteView.heightAnchor.constraint(equalToConstant: 24),

            xmark.centerXAnchor.constraint(equalTo: deleteView.centerXAnchor),
            xmark.centerYAnchor.constraint(equalTo: deleteView.centerYAnchor),
            xmark.widthAnchor.constraint(equalToConstant: 10),
            xmark.heightAnchor.constraint(equalToConstant: 10)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(deleteButtonTapped))
        deleteView.addGestureRecognizer(click)

        deleteView.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            deleteView.alphaValue = 1.0
        }

        deleteButtonView = deleteView
        needsLayout = true
    }

    private func hideDeleteButton() {
        guard let view = deleteButtonView else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            context.allowsImplicitAnimation = true
            view.alphaValue = 0
        }) {
            view.removeFromSuperview()
        }
        deleteButtonView = nil
    }

    override func layout() {
        super.layout()
        if let v = deleteButtonView, let layer = v.layer {
            layer.cornerRadius = min(v.bounds.width, v.bounds.height) / 2
        }
    }

    @objc private func deleteButtonTapped() {
        delegate?.appIconView(self, didRequestDeleteApp: app)
    }
}

extension AppIconView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return .move
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.allowsImplicitAnimation = true
            self.alphaValue = 1.0
        }

        isDragging = false
        updateAppearance()

        if let mainView = findParentMainView() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                mainView.panGesture?.isEnabled = true
            }
        }

        delegate?.appIconViewDidFinishDragging(self)
    }

    private func findParentMainView() -> MainView? {
        var currentView: NSView? = self.superview
        while let view = currentView {
            if let mainView = view as? MainView {
                return mainView
            }
            currentView = view.superview
        }
        return nil
    }

    private func findParentGroupView() -> GroupView? {
        var currentView: NSView? = self.superview
        while let view = currentView {
            if let groupView = view as? GroupView {
                return groupView
            }
            currentView = view.superview
        }
        return nil
    }
}
