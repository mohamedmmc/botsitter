import AppKit
import QuartzCore

/// A screen's notch, and where he lives in it: the black goes on at its right, just wide enough for him (one ear only: it
/// takes half as much of the menu bar as two).
struct NotchSpot: Equatable {
    /// The notch itself, on the screen.
    let notch: NSRect

    init?(_ s: NSScreen) {
        guard let r = Self.cutout(s) else { return nil }
        notch = r
    }

    /// The first screen that has one (his Mac's own), nil if none has.
    static func find() -> NotchSpot? { NSScreen.screens.lazy.compactMap(NotchSpot.init).first }

    private static func cutout(_ s: NSScreen) -> NSRect? {
        guard s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, r.minX > l.maxX else { return nil }
        let h = s.safeAreaInsets.top
        return NSRect(x: l.maxX, y: s.frame.maxY - h, width: r.minX - l.maxX, height: h)
    }

    /// How big he is there: his whole height fits, whoever he is.
    func unit(_ b: Build) -> CGFloat { (min(2.5, (notch.height - 8) / (b.head + 0.2)) * 4).rounded(.down) / 4 }
    /// Where he stands: his feet, a little above the ear's lower edge.
    func feet(_ b: Build) -> CGPoint { CGPoint(x: (notch.maxX + 3 + b.half * unit(b)).rounded(), y: notch.minY + 4) }
    /// The ear, beside the notch.
    func ear(_ b: Build) -> NSRect { NSRect(x: notch.maxX, y: notch.minY, width: (2 * b.half * unit(b) + 9).rounded(.up), height: notch.height) }

    /// How far `p` is from the notch, 0 inside it.
    func distance(_ p: CGPoint) -> CGFloat {
        hypot(max(0, notch.minX - p.x, p.x - notch.maxX), max(0, notch.minY - p.y, p.y - notch.maxY))
    }
    /// Held this close to it, he is let in: the ear opens, and he hops in if you let go.
    static let near: CGFloat = 90
    /// How much of his size he keeps on the way there, held at `d` from the notch (`small`: in it).
    static func shrink(_ d: CGFloat, to small: CGFloat) -> CGFloat {
        let k = min(1, max(0, (d - 14) / 170))
        return small + (1 - small) * k * k * (3 - 2 * k)
    }
}

/// The black beside the notch: a window of its own, under his, that clicks go through (his own takes them).
final class NotchEar {
    /// Over the menu bar, under the menus.
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)

    let window = BotPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 40), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let shape = CAShapeLayer()
    private(set) var isOpen = false
    private var spot: NotchSpot?
    private var width: CGFloat = 0

    init() {
        window.configure()
        window.level = NSWindow.Level(rawValue: Self.level.rawValue - 1)
        let v = NSView(frame: window.contentLayoutRect), root = CALayer()
        v.layer = root
        v.wantsLayer = true
        shape.fillColor = .black
        root.addSublayer(shape)
        window.contentView = v
    }

    /// Opens beside that notch, `width` wide, like something soft; at once without `animated`.
    func open(_ s: NotchSpot, _ width: CGFloat, animated: Bool) {
        let moved = s != spot
        guard !isOpen || moved || width != self.width else { return }
        spot = s
        self.width = width
        window.setFrame(NSRect(x: s.notch.midX, y: s.notch.minY - 4, width: s.notch.width / 2 + width + 24, height: s.notch.height + 4), display: false)
        isOpen = true
        window.orderFrontRegardless()
        go(width, animated && !moved || animated && shape.path == nil)
    }

    /// Back behind the notch.
    func close(animated: Bool) {
        guard isOpen else { return }
        isOpen = false
        go(0, animated)
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.3 : 0)) { [weak self] in
            if let self, !self.isOpen { self.window.orderOut(nil); self.shape.path = nil }
        }
    }

    private func go(_ width: CGFloat, _ animated: Bool) {
        guard let s = spot else { return }
        let from = shape.presentation()?.path ?? shape.path ?? path(0, s), to = path(width, s)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = to
        CATransaction.commit()
        guard animated else { shape.removeAllAnimations(); return }
        let a: CABasicAnimation
        if width > 0 {
            let spring = CASpringAnimation(keyPath: "path")
            spring.mass = 1
            spring.stiffness = 420
            spring.damping = 27
            spring.duration = min(0.5, spring.settlingDuration)
            a = spring
        } else {
            a = CABasicAnimation(keyPath: "path")
            a.duration = 0.2
            a.timingFunction = CAMediaTimingFunction(name: .easeIn)
        }
        a.fromValue = from
        a.toValue = to
        shape.add(a, forKey: "path")
    }

    /// From the middle of the notch, where nothing can be seen of it, to `w` past its right edge.
    private func path(_ w: CGFloat, _ s: NotchSpot) -> CGPath {
        var up = CGAffineTransform(translationX: 0, y: 4 + s.notch.height)
        let p = Self.outline(left: 0, right: s.notch.width / 2 + w, down: s.notch.height, round: 9, flare: 6 * min(1, w / 12))
        return p.copy(using: &up) ?? p
    }

    /// The black, from the top of the screen at the middle of the notch: the same corners as the notch's own, and the small
    /// curves that join it to the top of the screen (none at its left if nothing is there). Always as many points: one
    /// turns into another.
    static func outline(left: CGFloat, right: CGFloat, down: CGFloat, round r: CGFloat, flare: CGFloat) -> CGPath {
        let p = CGMutablePath(), l = min(left, r), f = min(left, flare)
        p.move(to: CGPoint(x: l - left, y: -down))
        p.addLine(to: CGPoint(x: right - r, y: -down))
        p.addQuadCurve(to: CGPoint(x: right, y: r - down), control: CGPoint(x: right, y: -down))
        p.addLine(to: CGPoint(x: right, y: -flare))
        p.addQuadCurve(to: CGPoint(x: right + flare, y: 0), control: CGPoint(x: right, y: 0))
        p.addLine(to: CGPoint(x: -left - f, y: 0))
        p.addQuadCurve(to: CGPoint(x: -left, y: -f), control: CGPoint(x: -left, y: 0))
        p.addLine(to: CGPoint(x: -left, y: l - down))
        p.addQuadCurve(to: CGPoint(x: l - left, y: -down), control: CGPoint(x: -left, y: -down))
        p.closeSubpath()
        return p
    }
}
