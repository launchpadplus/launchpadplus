import Cocoa
import Combine

protocol GroupIconViewDelegate: AnyObject {
    func groupIconView(_ view: GroupIconView, didSelect group: AppGroup)
    func groupIconView(_ view: GroupIconView, didDropApp app: AppInfo, into group: AppGroup)
    func groupIconView(_ view: GroupIconView, didBeginDragging group: AppGroup)
    func groupIconViewDidFinishDragging(_ view: GroupIconView)
    func groupIconView(_ view: GroupIconView, didUpdateDrag info: NSDraggingInfo)
}

final class GroupIconView: NSView {
    weak var delegate: GroupIconViewDelegate?
    let group: AppGroup

    private var iconImageView: NSImageView!
    private var iconBackgroundView: NSView!
    private var iconGridContainer: NSView!
    private var titleLabel: NSTextField!
    private var cancellables = Set<AnyCancellable>()
    private var isHighlighted: Bool = false {
        didSet { updateAppearance() }
    }
    private var mouseDownLocation: NSPoint?
    private var isDraggingIcon = false

    init(group: AppGroup) {
        self.group = group
        super.init(frame: .zero)
        setupView()
        setupObservers()
        registerForDraggedTypes([
            NSPasteboard.PasteboardType("AppInfoType"),
            .string
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        updateAppearance()

        iconBackgroundView = NSView()
        iconBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        iconBackgroundView.wantsLayer = true
        iconBackgroundView.layer?.cornerRadius = 12
        iconBackgroundView.layer?.borderWidth = 1
        iconBackgroundView.layer?.borderColor = NSColor.separatorColor.cgColor
        iconBackgroundView.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.6).cgColor
        addSubview(iconBackgroundView)

        iconImageView = NSImageView()
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.isHidden = true
        addSubview(iconImageView)

        iconGridContainer = NSView()
        iconGridContainer.translatesAutoresizingMaskIntoConstraints = false
        iconGridContainer.wantsLayer = true
        iconGridContainer.layer?.cornerRadius = 10
        iconGridContainer.layer?.masksToBounds = true
        addSubview(iconGridContainer)

        titleLabel = NSTextField(labelWithString: group.title)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        titleLabel.textColor = NSColor.labelColor
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 2
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            iconBackgroundView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            iconBackgroundView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconBackgroundView.widthAnchor.constraint(equalToConstant: 80),
            iconBackgroundView.heightAnchor.constraint(equalToConstant: 80),

            iconImageView.topAnchor.constraint(equalTo: iconBackgroundView.topAnchor),
            iconImageView.leadingAnchor.constraint(equalTo: iconBackgroundView.leadingAnchor),
            iconImageView.trailingAnchor.constraint(equalTo: iconBackgroundView.trailingAnchor),
            iconImageView.bottomAnchor.constraint(equalTo: iconBackgroundView.bottomAnchor),

            iconGridContainer.topAnchor.constraint(equalTo: iconBackgroundView.topAnchor, constant: 4),
            iconGridContainer.leadingAnchor.constraint(equalTo: iconBackgroundView.leadingAnchor, constant: 4),
            iconGridContainer.trailingAnchor.constraint(equalTo: iconBackgroundView.trailingAnchor, constant: -4),
            iconGridContainer.bottomAnchor.constraint(equalTo: iconBackgroundView.bottomAnchor, constant: -4),

            titleLabel.topAnchor.constraint(equalTo: iconBackgroundView.bottomAnchor, constant: 2),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            titleLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4)
        ])

        renderIconGrid()
    }

    private func setupObservers() {
        group.$title
            .receive(on: RunLoop.main)
            .sink { [weak self] title in
                self?.titleLabel.stringValue = title
            }
            .store(in: &cancellables)

        group.$apps
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.renderIconGrid()
            }
            .store(in: &cancellables)
    }

    private func updateAppearance() {
        if isHighlighted {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    private func renderIconGrid() {
        iconGridContainer.subviews.forEach { $0.removeFromSuperview() }

        let previewApps = Array(group.apps.prefix(4))
        guard !previewApps.isEmpty else { return }

        let containerBounds = iconGridContainer.bounds
        guard containerBounds.width > 0 && containerBounds.height > 0 else {
            return
        }

        let cols = 2
        let rows = 2
        let cellWidth = containerBounds.width / CGFloat(cols)
        let cellHeight = containerBounds.height / CGFloat(rows)

        for (index, app) in previewApps.enumerated() {
            let row = index / cols
            let col = index % cols

            let size = max(12, min(cellWidth, cellHeight) - 6)
            let frame = CGRect(
                x: CGFloat(col) * cellWidth + (cellWidth - size) / 2,
                y: containerBounds.height - CGFloat(row + 1) * cellHeight + (cellHeight - size) / 2,
                width: size,
                height: size
            )

            let placeholderImage = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
            let imageView = NSImageView(image: placeholderImage)
            imageView.translatesAutoresizingMaskIntoConstraints = true
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.wantsLayer = true
            imageView.layer?.cornerRadius = 6
            imageView.layer?.masksToBounds = true
            imageView.frame = frame

            iconGridContainer.addSubview(imageView)

            if let appIcon = app.icon {
                imageView.image = appIcon
            } else {
                IconCacheService.shared.getIconAsync(for: app, size: NSSize(width: 32, height: 32)) { [weak imageView] icon in
                    imageView?.image = icon
                }
            }
        }
    }

    private func startDragSession(with event: NSEvent) {
        let dragImage = createDragImage()
        let writer = NSString(string: group.title)
        let draggingItem = NSDraggingItem(pasteboardWriter: writer)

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

        mouseDownLocation = nil
        let session = beginDraggingSession(with: [draggingItem], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = false
        session.draggingFormation = .none
    }

    private func createDragImage() -> NSImage {
        let snapshotSize = bounds.size
        let image = NSImage(size: snapshotSize)

        guard let representation = bitmapImageRepForCachingDisplay(in: bounds) else {
            return image
        }

        cacheDisplay(in: bounds, to: representation)
        image.addRepresentation(representation)
        return image
    }

    override func layout() {
        super.layout()
        renderIconGrid()
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        mouseDownLocation = convert(event.locationInWindow, from: nil)
        isDraggingIcon = false

        if let mainView = findParentMainView() {
            mainView.window?.makeFirstResponder(mainView)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)

        guard let startLocation = mouseDownLocation else { return }
        let currentLocation = convert(event.locationInWindow, from: nil)
        let distance = hypot(currentLocation.x - startLocation.x, currentLocation.y - startLocation.y)

        if distance >= 5.0 && !isDraggingIcon {
            isDraggingIcon = true
            startDragSession(with: event)
            delegate?.groupIconView(self, didBeginDragging: group)
        }
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        if isDraggingIcon {
            isDraggingIcon = false
            mouseDownLocation = nil
            return
        }
        mouseDownLocation = nil
        delegate?.groupIconView(self, didSelect: group)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingSource is GroupIconView {
            isHighlighted = false
            if let mainView = findParentMainView() {
                return mainView.draggingEntered(sender)
            }
            return []
        }

        guard appInfo(from: sender) != nil else {
            isHighlighted = false
            return []
        }

        isHighlighted = true
        delegate?.groupIconView(self, didUpdateDrag: sender)
        return .move
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingSource is GroupIconView {
            if let mainView = findParentMainView() {
                return mainView.draggingUpdated(sender)
            }
            return []
        }

        if appInfo(from: sender) != nil {
            delegate?.groupIconView(self, didUpdateDrag: sender)
            return .move
        }
        return []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        if let sender = sender, sender.draggingSource is GroupIconView {
            if let mainView = findParentMainView() {
                mainView.draggingExited(sender)
            }
            return
        }
        isHighlighted = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if sender.draggingSource is GroupIconView {
            return false
        }
        return appInfo(from: sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { isHighlighted = false }

        if sender.draggingSource is GroupIconView {
            return false
        }

        guard let app = appInfo(from: sender) else {
            return false
        }

        delegate?.groupIconView(self, didDropApp: app, into: group)
        return true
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
}

extension GroupIconView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return .move
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.allowsImplicitAnimation = true
            self.alphaValue = 1.0
        }

        isDraggingIcon = false
        delegate?.groupIconViewDidFinishDragging(self)

        if let mainView = findParentMainView() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                mainView.panGesture?.isEnabled = true
            }
        }
    }

    private func findParentMainView() -> MainView? {
        var current: NSView? = superview
        while let view = current {
            if let mainView = view as? MainView {
                return mainView
            }
            current = view.superview
        }
        return nil
    }
}
