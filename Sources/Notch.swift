import AppKit
import QuartzCore

/// A screen's notch, and where he lives in it: the black goes on at one side of it, just wide enough for him (one ear only:
/// it takes half as much of the menu bar as two).
struct NotchSpot: Equatable {
    /// The notch itself, on the screen.
    let notch: NSRect
    /// The side his ear is at: 1, the right; -1, the left.
    var side: CGFloat = 1

    init?(_ s: NSScreen) {
        guard let r = Self.cutout(s), !Self.isIsland(r, s.frame.width) else { return nil }
        notch = r
    }

    /// The MacBook Pros of late 2026 have no notch but a small island (58 points, against 185 for a notch), in which macOS
    /// shows things of its own, over every app: nowhere to live. As a share of the screen, whatever its scale.
    static func isIsland(_ r: NSRect, _ screen: CGFloat) -> Bool { r.width < screen * 0.08 }
    /// What there is at the top of these screens, for « Report a problem »: « notch 185 × 32 », « island 58 × 31 ».
    static var described: String? {
        NSScreen.screens.lazy.compactMap { s in cutout(s).map { "\(isIsland($0, s.frame.width) ? "island" : "notch") \(Int($0.width)) × \(Int($0.height))" } }.first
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
    /// Where he stands: his feet, a little above the ear's lower edge. `out`: 1, beside the notch; 0, behind it, where
    /// nothing of him can be seen (there is no screen there).
    func feet(_ b: Build, out: CGFloat = 1) -> CGPoint {
        let beside = 3 + b.half * unit(b), behind: CGFloat = -34
        return CGPoint(x: ((side > 0 ? notch.maxX : notch.minX) + side * (behind + (beside - behind) * out)).rounded(), y: notch.minY + 4)
    }
    /// The ear, beside the notch, around him (`b`; nil: he is behind it), and past him, that much for `marks`: past what he
    /// holds at that side too.
    func ear(_ b: Build?, marks: CGFloat = 0) -> NSRect {
        let held = b.map { max(0, ((side > 0 ? $0.reach.right : $0.reach.left) * 9.6 - $0.half) * unit($0) - 3) } ?? 0
        let w = ((b.map { 2 * $0.half * unit($0) + 9 } ?? (marks > 0 ? 8 : 0)) + (marks > 0 ? held + marks + 2 : 0)).rounded(.up)
        return NSRect(x: side > 0 ? notch.maxX : notch.minX - w, y: notch.minY, width: w, height: notch.height)
    }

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

/// What his ear says of your sessions while the notch is closed: a still dot for each, past him, its color what it is doing.
struct EarMarks: Equatable {
    var dots: [TeamArt.Scene] = []
    /// How many others there are: "+2", under them; beside them when the ring has taken that place.
    var more = 0
    /// The fullest limit of your plan, from 90 % until it starts over: a ring, over them.
    var ring: Int?
    private static let dot: CGFloat = 5, gap: CGFloat = 2, round: CGFloat = 10, line: CGFloat = 9
    static let font = NSFont.systemFont(ofSize: 9, weight: .bold)
    var word: String { more > 0 ? "+\(more)" : "" }
    private var worded: CGFloat { more > 0 ? ceil((word as NSString).size(withAttributes: [.font: Self.font]).width) : 0 }
    private var columns: Int { (ring != nil || more > 0) && dots.count > 2 ? 2 : 1 }
    private var dotted: CGFloat { dots.isEmpty ? 0 : CGFloat(columns) * (Self.dot + Self.gap) - Self.gap }
    /// The dots and the ring; then all of it.
    private var column: CGFloat { max(dotted, ring == nil ? 0 : Self.round) }
    var width: CGFloat { more == 0 ? column : ring == nil ? max(column, worded) : column + 3 + worded }

    /// Each dot, the ring, then "+2", in a column `height` high, from its top left.
    func places(_ height: CGFloat) -> (dots: [NSRect], ring: NSRect, more: NSRect) {
        let d = Self.dot, step = d + Self.gap, rows = (dots.count + columns - 1) / columns
        let under = dots.isEmpty ? 0 : CGFloat(rows) * step - Self.gap, over = ring == nil ? 0 : Self.round + (dots.isEmpty ? 0 : 3)
        let below = more > 0 && ring == nil ? Self.gap + Self.line : 0, across = ring == nil ? width : column
        let top = ((height - over - under - below) / 2).rounded(), left = (across - dotted) / 2
        return (dots.indices.map { NSRect(x: left + CGFloat($0 % columns) * step, y: top + over + CGFloat($0 / columns) * step, width: d, height: d) },
                NSRect(x: (across - Self.round) / 2, y: top, width: Self.round, height: Self.round),
                ring == nil ? NSRect(x: 0, y: top + under + Self.gap, width: width, height: Self.line)
                    : NSRect(x: column + 3, y: ((height - Self.line) / 2).rounded(), width: worded, height: Self.line))
    }
}

/// The black beside the notch: a window of its own, under his, that clicks go through (his own takes them).
final class NotchEar {
    /// Over the menu bar, under the menus.
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)

    let window = BotPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 40), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let shape = CAShapeLayer(), column = CALayer(), ring = LimitRing(), more = CATextLayer()
    private var dots: [CALayer] = []
    private(set) var isOpen = false
    private(set) var marks = EarMarks()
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
        root.addSublayer(column)
        ring.isHidden = true
        column.addSublayer(ring)
        more.font = EarMarks.font
        more.fontSize = EarMarks.font.pointSize
        more.foregroundColor = CGColor(gray: 1, alpha: 0.85)
        more.alignmentMode = .center
        more.contentsScale = 2
        more.isHidden = true
        column.addSublayer(more)
        window.contentView = v
    }

    /// These dots, along its outer edge (`open` it as wide as they need). Nothing is drawn again until one changes.
    func show(_ m: EarMarks, animated: Bool) {
        guard m != marks else { return }
        let appears = marks.width == 0
        marks = m
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while dots.count > m.dots.count { dots.removeLast().removeFromSuperlayer() }
        while dots.count < m.dots.count { dots.append(CALayer()); column.addSublayer(dots.last!) }
        placeMarks()
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            for (l, s) in zip(dots, m.dots) { l.backgroundColor = s.color?.cgColor }
        }
        CATransaction.commit()
        if appears { reveal(animated) }
    }

    /// Once the black is there for them.
    private func reveal(_ animated: Bool) {
        column.removeAnimation(forKey: "in")
        guard animated else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 0
        a.duration = 0.2
        a.beginTime = CACurrentMediaTime() + 0.18
        a.fillMode = .backwards
        column.add(a, forKey: "in")
    }

    private func placeMarks() {
        guard let s = spot else { return }
        let h = s.notch.height, out = s.notch.width / 2 + width - 6
        column.frame = NSRect(x: s.side > 0 ? out - marks.width : window.frame.width - out, y: 4, width: marks.width, height: h)
        let p = marks.places(h), up = { (r: NSRect) in NSRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height) }
        for (l, r) in zip(dots, p.dots) {
            l.frame = up(r)
            l.cornerRadius = r.width / 2
        }
        ring.isHidden = marks.ring == nil
        if let n = marks.ring { ring.show(n, in: up(p.ring), width: 2.5) }
        more.isHidden = marks.more == 0
        if marks.more > 0 {
            more.string = marks.word
            more.frame = up(p.more).insetBy(dx: -2, dy: -1)          // (a line of that size is 11 high)
        }
    }

    /// Opens beside that notch, `width` wide, like something soft; at once without `animated`. At another side, or another
    /// notch: from behind it again.
    func open(_ s: NotchSpot, _ width: CGFloat, animated: Bool) {
        let moved = s != spot
        guard !isOpen || moved || width != self.width else { return }
        if moved { shape.removeAllAnimations(); shape.path = nil }
        spot = s
        self.width = width
        // (Room for a wider ear: its window does not move as it grows.)
        let w = s.notch.width / 2 + max(width, 70) + 24
        window.setFrame(NSRect(x: s.side > 0 ? s.notch.midX : s.notch.midX - w, y: s.notch.minY - 4, width: w, height: s.notch.height + 4), display: false)
        let was = column.position
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placeMarks()
        column.opacity = 1
        CATransaction.commit()
        if !isOpen || moved { reveal(animated) } else if animated, column.animation(forKey: "in") == nil, was != column.position {
            let a = CABasicAnimation(keyPath: "position")        // along with the edge
            a.fromValue = NSValue(point: was)
            a.duration = 0.2
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            column.add(a, forKey: "move")
        }
        isOpen = true
        window.orderFrontRegardless()
        go(width, animated)
    }

    /// Back behind the notch.
    func close(animated: Bool) {
        guard isOpen else { return }
        isOpen = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        column.opacity = 0
        CATransaction.commit()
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

    /// From the middle of the notch, where nothing can be seen of it, to `w` past its edge, at his side.
    private func path(_ w: CGFloat, _ s: NotchSpot) -> CGPath {
        var up = CGAffineTransform(a: s.side, b: 0, c: 0, d: 1, tx: s.side > 0 ? 0 : window.frame.width, ty: 4 + s.notch.height)
        let p = Self.outline(left: 0, right: s.notch.width / 2 + w, down: s.notch.height, round: 9, flare: 6 * min(1, w / 12))
        return p.copy(using: &up) ?? p
    }

    /// The black, from the top of the screen at the middle of the notch: the same corners as the notch's own, and the small
    /// curves that join it to the top of the screen (none on a side with nothing there). Always as many points: one turns
    /// into another.
    static func outline(left: CGFloat, right: CGFloat, down: CGFloat, round: CGFloat, flare wide: CGFloat) -> CGPath {
        let p = CGMutablePath(), l = min(left, round), f = min(left, wide), r = min(right, round), flare = min(right, wide)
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
