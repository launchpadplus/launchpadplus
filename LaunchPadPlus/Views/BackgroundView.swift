import Cocoa

final class BackgroundView: NSView {
    private let blurView = NSVisualEffectView()
    private let overlayLayer = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupBackground()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupBackground()
    }

    private func setupBackground() {
        wantsLayer = true

        blurView.translatesAutoresizingMaskIntoConstraints = false
        blurView.material = .fullScreenUI
        blurView.blendingMode = .behindWindow
        blurView.state = .active
        blurView.wantsLayer = true

        addSubview(blurView)

        NSLayoutConstraint.activate([
            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        overlayLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        overlayLayer.endPoint = CGPoint(x: 0.5, y: 1.0)

        blurView.layer?.addSublayer(overlayLayer)

        updateOverlayForAppearance()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overlayLayer.frame = bounds
        CATransaction.commit()
    }

    override func updateLayer() {
        super.updateLayer()
        updateOverlayForAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateOverlayForAppearance()
    }

    private func updateOverlayForAppearance() {
        if let appearance = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) {
            if appearance == .darkAqua {
                let topOverlay = NSColor(calibratedWhite: 0.0, alpha: 0.20)
                let middleOverlay = NSColor(calibratedWhite: 0.0, alpha: 0.10)
                let bottomOverlay = NSColor(calibratedWhite: 0.0, alpha: 0.25)

                overlayLayer.colors = [
                    topOverlay.cgColor,
                    middleOverlay.cgColor,
                    bottomOverlay.cgColor
                ]
                overlayLayer.locations = [0.0, 0.45, 1.0]

            } else {
                let topOverlay = NSColor(calibratedWhite: 0.0, alpha: 0.08)
                let middleOverlay = NSColor(calibratedWhite: 0.0, alpha: 0.03)
                let bottomOverlay = NSColor(calibratedWhite: 0.0, alpha: 0.12)

                overlayLayer.colors = [
                    topOverlay.cgColor,
                    middleOverlay.cgColor,
                    bottomOverlay.cgColor
                ]
                overlayLayer.locations = [0.0, 0.45, 1.0]
            }
        }
    }
}
