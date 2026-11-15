import AppKit

/// A red "on air" light where Play's menu indicator was, while an emulator runs. The pulse is a Core Animation
/// layer animation, so it runs in the render server: the app does no work per frame, and nothing is drawn
/// while the window is hidden. With Reduce Motion on, the light stays lit.
final class RunningLightView: NSView {
    static let side: CGFloat = 12
    private static let diameter: CGFloat = 7.2
    /// How far the halo reaches from the lamp's center. The toolbar sets it to almost the edge of Play.
    var haloRadius: CGFloat = diameter * 1.5 {
        didSet { if haloRadius != oldValue { needsLayout = true } }
    }

    /// Everything that pulses together: the halo, then the lamp over it.
    private let light = CALayer()
    /// A soft red disc that fades out, wider than the shadow can spread.
    private let halo = CAGradientLayer()
    /// The lamp's red rim and its glow.
    private let lamp = CALayer()
    /// The lit center, a brighter red, to the rim.
    private let core = CAGradientLayer()

    private var pulses: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
        wantsLayer = true
        layer?.masksToBounds = false

        halo.type = .radial
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        halo.locations = [0, 0.45, 1]

        lamp.cornerRadius = Self.diameter / 2
        lamp.shadowOffset = .zero
        lamp.shadowRadius = 4
        lamp.shadowOpacity = 1

        core.type = .radial
        core.startPoint = CGPoint(x: 0.5, y: 0.5)
        core.endPoint = CGPoint(x: 1, y: 1)
        core.locations = [0, 0.75, 1]
        core.cornerRadius = Self.diameter / 2
        core.masksToBounds = true

        lamp.addSublayer(core)
        light.addSublayer(halo)
        light.addSublayer(lamp)
        layer?.addSublayer(light)
        updateColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Clicks go to the segment underneath, so the light never takes the menu's place.
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        light.frame = bounds
        halo.frame = CGRect(
            x: center.x - haloRadius,
            y: center.y - haloRadius,
            width: haloRadius * 2,
            height: haloRadius * 2
        )
        lamp.frame = CGRect(
            x: center.x - Self.diameter / 2,
            y: center.y - Self.diameter / 2,
            width: Self.diameter,
            height: Self.diameter
        )
        core.frame = lamp.bounds
        lamp.shadowPath = CGPath(ellipseIn: lamp.bounds, transform: nil)
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0
        fadeIn.toValue = 1
        fadeIn.duration = 0.35
        fadeIn.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer?.add(fadeIn, forKey: "fadeIn")
        startAnimating()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let red = NSColor.systemRed
            let hot = NSColor(srgbRed: 1, green: 0.32, blue: 0.27, alpha: 1)
            lamp.backgroundColor = red.cgColor
            lamp.shadowColor = hot.cgColor
            core.colors = [hot, red, red].map(\.cgColor)
            halo.colors = [
                red.withAlphaComponent(0.55).cgColor,
                red.withAlphaComponent(0.3).cgColor,
                red.withAlphaComponent(0).cgColor,
            ]
        }
    }

    /// A slow ease in and out between lit and dim, with the glow and the halo following the light.
    private func startAnimating() {
        light.removeAnimation(forKey: "pulse")
        halo.removeAnimation(forKey: "pulse")
        lamp.removeAnimation(forKey: "pulse")
        guard pulses else { return }

        let dim = CABasicAnimation(keyPath: "opacity")
        dim.fromValue = 1
        dim.toValue = 0.3
        light.add(group(dim), forKey: "pulse")

        let halo = CABasicAnimation(keyPath: "opacity")
        halo.fromValue = 1
        halo.toValue = 0.2
        self.halo.add(group(halo), forKey: "pulse")

        let glow = CABasicAnimation(keyPath: "shadowOpacity")
        glow.fromValue = 1
        glow.toValue = 0.1
        lamp.add(group(glow), forKey: "pulse")
    }

    private func group(_ animation: CABasicAnimation) -> CAAnimationGroup {
        let pulse = CAAnimationGroup()
        pulse.animations = [animation]
        pulse.duration = 0.9
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // The same start for every layer keeps them in step.
        pulse.beginTime = 0
        return pulse
    }
}
