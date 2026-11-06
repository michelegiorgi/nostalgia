import AppKit

/// A red "on air" light where Play's menu indicator was, while an emulator runs. The pulse is a Core Animation
/// layer animation, so it runs in the render server: the app does no work per frame, and nothing is drawn
/// while the window is hidden. With Reduce Motion on, the light stays lit.
final class RunningLightView: NSView {
    static let side: CGFloat = 12
    private static let diameter: CGFloat = 6

    private let lamp = CALayer()

    private var pulses: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
        wantsLayer = true
        layer?.masksToBounds = false
        lamp.cornerRadius = Self.diameter / 2
        lamp.shadowOffset = .zero
        lamp.shadowRadius = 3
        lamp.shadowOpacity = 0.9
        layer?.addSublayer(lamp)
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
        lamp.frame = CGRect(
            x: (bounds.width - Self.diameter) / 2,
            y: (bounds.height - Self.diameter) / 2,
            width: Self.diameter,
            height: Self.diameter
        )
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
            lamp.backgroundColor = NSColor.systemRed.cgColor
            lamp.shadowColor = NSColor.systemRed.cgColor
        }
    }

    /// A slow ease in and out between lit and dim, with the glow following the light.
    private func startAnimating() {
        lamp.removeAnimation(forKey: "pulse")
        guard pulses else { return }

        let light = CABasicAnimation(keyPath: "opacity")
        light.fromValue = 1
        light.toValue = 0.3

        let glow = CABasicAnimation(keyPath: "shadowOpacity")
        glow.fromValue = 0.9
        glow.toValue = 0.1

        let pulse = CAAnimationGroup()
        pulse.animations = [light, glow]
        pulse.duration = 0.9
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        lamp.add(pulse, forKey: "pulse")
    }
}
