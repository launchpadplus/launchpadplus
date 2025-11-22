import Cocoa

protocol SearchViewDelegate: AnyObject {
    func searchView(_ searchView: SearchView, didUpdateQuery query: String)
}

class SearchView: NSView {
    weak var delegate: SearchViewDelegate?

    var searchField: NSSearchField!
    private var visualEffectView: NSVisualEffectView!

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

        setupVisualEffectView()
        setupSearchField()
        setupConstraints()
    }

    private func setupVisualEffectView() {
        visualEffectView = NSVisualEffectView()
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false
        visualEffectView.material = .hudWindow
        visualEffectView.blendingMode = .withinWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 14
        visualEffectView.layer?.borderWidth = 1
        visualEffectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.3).cgColor
        visualEffectView.layer?.shadowColor = NSColor.black.cgColor
        visualEffectView.layer?.shadowOpacity = 0.4
        visualEffectView.layer?.shadowOffset = CGSize(width: 0, height: 2)
        visualEffectView.layer?.shadowRadius = 5
        addSubview(visualEffectView)
    }

    private func setupSearchField() {
        searchField = NSSearchField()
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.cell = LaunchpadSearchFieldCell()
        searchField.placeholderString = "Search"

        searchField.isEnabled = true
        searchField.isEditable = true
        searchField.isSelectable = true
        searchField.allowsEditingTextAttributes = false
        searchField.sendsSearchStringImmediately = true
        searchField.sendsWholeSearchString = false
        searchField.delegate = self

        searchField.drawsBackground = false
        searchField.backgroundColor = .clear
        searchField.isBezeled = false
        searchField.isBordered = false
        searchField.font = NSFont.systemFont(ofSize: 14)
        searchField.focusRingType = .none

        configureButtonCells()

        visualEffectView.addSubview(searchField)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            
            visualEffectView.centerXAnchor.constraint(equalTo: centerXAnchor),
            visualEffectView.centerYAnchor.constraint(equalTo: centerYAnchor),
            visualEffectView.widthAnchor.constraint(equalToConstant: 250),
            visualEffectView.heightAnchor.constraint(equalToConstant: 30),

            searchField.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: 8),
            searchField.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor, constant: -8),
            searchField.centerYAnchor.constraint(equalTo: visualEffectView.centerYAnchor)
        ])
    }

    func clearSearch() {
        if let editor = searchField.currentEditor() {
            editor.string = ""
        }
        searchField.stringValue = ""
        delegate?.searchView(self, didUpdateQuery: "")
    }

    func focusSearchField() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let window = self.window else { return }
            window.makeFirstResponder(self.searchField)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let locationInView = convert(event.locationInWindow, from: nil)
        if let targetView = hitTest(locationInView), targetView === searchField || targetView.isDescendant(of: searchField) {
            focusSearchField()
        }
        super.mouseDown(with: event)
    }
}

extension SearchView: NSSearchFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSSearchField else { return }
        delegate?.searchView(self, didUpdateQuery: field.stringValue)
    }

    func searchFieldDidEndSearching(_ sender: NSSearchField) {
        sender.stringValue = ""
        delegate?.searchView(self, didUpdateQuery: "")
    }
}

private extension SearchView {
    func configureButtonCells() {
        guard let cell = searchField.cell as? NSSearchFieldCell else { return }

        if let searchButtonCell = cell.searchButtonCell {
            searchButtonCell.isBordered = false
            searchButtonCell.controlSize = .small
            if #available(macOS 11.0, *) {
                searchButtonCell.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")
            }
        }

        if let cancelButtonCell = cell.cancelButtonCell {
            cancelButtonCell.isBordered = false
            cancelButtonCell.controlSize = .small
            cancelButtonCell.target = self
            cancelButtonCell.action = #selector(handleCancelButton(_:))
        }
    }

    @objc func handleCancelButton(_ sender: Any?) {
        clearSearch()
        searchField.abortEditing()
    }
}

private final class LaunchpadSearchFieldCell: NSSearchFieldCell {
    private let horizontalPadding: CGFloat = 10
    private let iconSize: CGFloat = 16
    private let cancelSize: CGFloat = 16

    override init(textCell string: String) {
        super.init(textCell: string)
        configureAppearance()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        configureAppearance()
    }

    convenience init() {
        self.init(textCell: "")
    }

    private func configureAppearance() {
        drawsBackground = false
        isBezeled = false
        isBordered = false
        focusRingType = .none
    }

    override func searchTextRect(forBounds rect: NSRect) -> NSRect {
        let base = super.searchTextRect(forBounds: rect)
        return adjustedTextRect(for: base)
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        let base = super.drawingRect(forBounds: rect)
        return adjustedTextRect(for: base)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        let adjusted = adjustedTextRect(for: rect)
        super.edit(withFrame: adjusted, in: controlView, editor: editor, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        let adjusted = adjustedTextRect(for: rect)
        super.select(withFrame: adjusted, in: controlView, editor: editor, delegate: delegate, start: selStart, length: selLength)
    }

    override func searchButtonRect(forBounds rect: NSRect) -> NSRect {
        let size = NSSize(width: iconSize, height: iconSize)
        let origin = NSPoint(x: rect.origin.x + horizontalPadding,
                             y: rect.midY - (size.height / 2))
        return NSRect(origin: origin, size: size)
    }

    override func cancelButtonRect(forBounds rect: NSRect) -> NSRect {
        let size = NSSize(width: cancelSize, height: cancelSize)
        let origin = NSPoint(x: rect.maxX - horizontalPadding - size.width,
                             y: rect.midY - (size.height / 2))
        return NSRect(origin: origin, size: size)
    }

    private func adjustedTextRect(for rect: NSRect) -> NSRect {
        var textRect = rect
        textRect.origin.x += horizontalPadding + iconSize
        textRect.size.width -= (horizontalPadding * 2) + iconSize + cancelSize
        return textRect
    }
}
