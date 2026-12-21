import AppKit
import QuartzCore

/// The limits of your plan that are nearly reached: each is told once from 90 %, once more at 100 %, until it starts over.
struct LimitNews: Codable, Equatable {
    private struct Told: Codable, Equatable { var percent: Int, until: Date? }
    private var told: [String: Told] = [:]
    static let near = 90

    /// Those to tell you about now. (An empty list says nothing: Claude Code did not answer.)
    mutating func hear(_ limits: [ClaudeUsage.Limit], now: Date = Date()) -> [ClaudeUsage.Limit] {
        guard !limits.isEmpty else { return [] }
        forget(now)
        var news: [ClaudeUsage.Limit] = [], still: [String: Told] = [:]
        for l in limits where l.percent >= Self.near {
            let until = ClaudeLink.resumeDate([l.resets], now: now)
            if let until, until <= now { continue }         // old figures: it has just started over
            let key = "\(l.kind)", before = told[key].flatMap { l.percent < $0.percent - 4 ? nil : $0 }       // (lower than before: it started over)
            if before == nil || before!.percent < 100 && l.percent >= 100 { news.append(l) }
            still[key] = Told(percent: max(l.percent, before?.percent ?? 0), until: until)
        }
        told = still
        return news
    }

    /// Those that have started over since.
    mutating func forget(_ now: Date = Date()) { told = told.filter { $0.value.until.map { $0 > now } ?? true } }
    /// The fullest of them.
    var fullest: Int? { told.values.map(\.percent).max() }

    // Kept from one launch to the next: told once is told.
    static var saved: LimitNews { UserDefaults.standard.data(forKey: "limitsTold").flatMap { try? JSONDecoder().decode(LimitNews.self, from: $0) } ?? LimitNews() }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "limitsTold") }
}

/// A ring as full as a limit of your plan, in its color.
final class LimitRing: CALayer {
    private let track = CAShapeLayer(), arc = CAShapeLayer()

    override init() {
        super.init()
        for l in [track, arc] {
            l.fillColor = nil
            l.lineCap = .round
            addSublayer(l)
        }
        track.strokeColor = CGColor(gray: 1, alpha: 0.22)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ percent: Int, in r: NSRect, width w: CGFloat) {
        frame = r
        let circle = CGMutablePath()
        circle.addArc(center: CGPoint(x: r.width / 2, y: r.height / 2), radius: (r.width - w) / 2, startAngle: .pi / 2, endAngle: -1.5 * .pi, clockwise: true)
        for l in [track, arc] { l.path = circle; l.lineWidth = w }
        arc.strokeEnd = min(1, CGFloat(percent) / 100)
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { arc.strokeColor = ClaudeUsage.color(percent).cgColor }
    }
}

/// A small tongue of black that comes down under the notch to tell you something, then goes back up: as wide as the notch,
/// so over no menu. A window of its own, that clicks go through.
final class NotchTongue {
    static let height: CGFloat = 38, stay = 6.0

    let window = BotPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let shape = CAShapeLayer(), words = NSView(), ring = LimitRing(), dot = CALayer()
    private let title = NSTextField(labelWithString: ""), note = NSTextField(labelWithString: "")
    private(set) var isOpen = false
    private(set) var saying = ""
    private var notch = NSSize.zero

    init() {
        window.configure()
        window.level = NSWindow.Level(rawValue: NotchEar.level.rawValue - 1)
        let v = NSView(frame: window.contentLayoutRect), root = CALayer()
        v.layer = root
        v.wantsLayer = true
        shape.fillColor = .black
        root.addSublayer(shape)
        window.contentView = v
        words.wantsLayer = true
        v.addSubview(words)
        words.layer?.addSublayer(ring)
        words.layer?.addSublayer(dot)
        for (f, font, white) in [(title, NSFont.systemFont(ofSize: 12, weight: .semibold), 1.0), (note, .systemFont(ofSize: 10.5), 0.62)] {
            f.font = font
            f.textColor = NSColor(white: 1, alpha: white)
            f.lineBreakMode = .byTruncatingTail
            words.addSubview(f)
        }
    }

    func say(_ l: ClaudeUsage.Limit, under s: NotchSpot, animated: Bool) {
        title.stringValue = l.percent >= 100 ? txt.limitReached(ClaudeUsage.short(l)) : txt.limitNear(ClaudeUsage.short(l), ClaudeUsage.share(l.percent))
        let back = ClaudeLink.resumeTime([l.resets])
        note.stringValue = back.map { txt.limitBack($0.time, day: $0.day) } ?? ""
        if let day = back?.day, Self.wide(note) > Self.room(s, 20) { note.stringValue = txt.limitBack(nil, day: day) }       // the day alone, never cut
        dot.isHidden = true
        ring.isHidden = false
        come(s, sign: 20, animated) { ring.show(l.percent, in: $0, width: 3) }
    }

    /// Something else, with a dot of that color.
    func say(_ what: String, _ more: String, _ color: NSColor, under s: NotchSpot, animated: Bool) {
        title.stringValue = what
        note.stringValue = more
        dot.isHidden = false
        ring.isHidden = true
        come(s, sign: 8, animated) { r in
            dot.frame = r
            dot.cornerRadius = r.width / 2
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { dot.backgroundColor = color.cgColor }
        }
    }

    private static let gap: CGFloat = 9
    private static func wide(_ f: NSTextField) -> CGFloat { ceil(f.cell!.cellSize.width) }
    private static func room(_ s: NotchSpot, _ sign: CGFloat) -> CGFloat { s.notch.width - 20 - sign - gap }

    /// Down it comes with its words, and a sign `d` wide before them.
    private func come(_ s: NotchSpot, sign d: CGFloat, _ animated: Bool, _ draw: (NSRect) -> Void) {
        let fresh = !isOpen || notch != s.notch.size, gap = Self.gap, room = Self.room(s, d)
        isOpen = true
        notch = s.notch.size
        saying = [title.stringValue, note.stringValue].filter { !$0.isEmpty }.joined(separator: " · ")
        window.setFrame(NSRect(x: s.notch.minX, y: s.notch.minY - Self.height - 4, width: notch.width, height: notch.height + Self.height + 4), display: false)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let sizes = [title, note].map { f -> NSSize in NSSize(width: min(room, Self.wide(f)), height: ceil(f.cell!.cellSize.height)) }
        let all = d + gap + max(sizes[0].width, sizes[1].width), high = sizes[0].height + (note.stringValue.isEmpty ? 0 : sizes[1].height), base = ((Self.height - high) / 2).rounded() + 1
        words.frame = NSRect(x: ((notch.width - all) / 2).rounded(), y: 4, width: all, height: Self.height)
        draw(NSRect(x: 0, y: (Self.height - d) / 2 + 1, width: d, height: d))
        note.frame = NSRect(x: d + gap, y: base, width: sizes[1].width, height: sizes[1].height)
        title.frame = NSRect(x: d + gap, y: base + high - sizes[0].height, width: sizes[0].width, height: sizes[0].height)
        CATransaction.commit()
        window.orderFrontRegardless()
        guard fresh else { return }             // (already down: only its words change)
        go(to: Self.height, animated)
        fade(1, animated, after: 0.14)
    }

    func close(animated: Bool) {
        guard isOpen else { return }
        isOpen = false
        saying = ""
        fade(0, animated, after: 0)
        go(to: 0, animated)
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.3 : 0)) { [weak self] in
            if let self, !self.isOpen { self.window.orderOut(nil); self.shape.path = nil }
        }
    }

    private func fade(_ alpha: Float, _ animated: Bool, after: Double) {
        guard let l = words.layer else { return }
        let from = l.presentation()?.opacity ?? 1 - alpha
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.opacity = alpha
        CATransaction.commit()
        l.removeAnimation(forKey: "fade")
        guard animated else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = alpha > 0 ? 0 : from
        a.duration = alpha > 0 ? 0.22 : 0.12
        a.beginTime = CACurrentMediaTime() + after
        a.fillMode = .backwards
        l.add(a, forKey: "fade")
    }

    private func go(to down: CGFloat, _ animated: Bool) {
        let from = shape.presentation()?.path ?? shape.path ?? path(0), to = path(down)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = to
        CATransaction.commit()
        shape.removeAllAnimations()
        guard animated else { return }
        let a: CABasicAnimation
        if down > 0 {
            let spring = CASpringAnimation(keyPath: "path")
            spring.mass = 1
            spring.stiffness = 300
            spring.damping = 26
            spring.duration = min(0.6, spring.settlingDuration)
            a = spring
        } else {
            a = CABasicAnimation(keyPath: "path")
            a.duration = 0.22
            a.timingFunction = CAMediaTimingFunction(name: .easeIn)
        }
        a.fromValue = from
        a.toValue = to
        shape.add(a, forKey: "path")
    }

    private func path(_ down: CGFloat) -> CGPath {
        var up = CGAffineTransform(translationX: notch.width / 2, y: notch.height + Self.height + 4)
        let p = NotchEar.outline(left: notch.width / 2, right: notch.width / 2, down: notch.height + down, round: 12, flare: 0)
        return p.copy(using: &up) ?? p
    }
}
