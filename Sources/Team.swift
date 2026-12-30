import AppKit
import QuartzCore

/// Who plays which session in the opened notch: his own character first, then the others. Nobody changes part nor place
/// as long as his session is there.
struct Cast {
    private(set) var roles: [String: Hero] = [:]
    private(set) var order: [String] = []

    /// `held`: you are looking at them.
    mutating func update(_ ids: [String], lead: Hero, held: Bool) {
        order = order.filter(ids.contains) + ids.filter { !order.contains($0) }
        roles = roles.filter { ids.contains($0.key) }
        if !held, let first = order.first, !roles.values.contains(lead) { roles[first] = lead }
        for id in order where roles[id] == nil {
            // A free one; more sessions than characters: one of those seen the least.
            func seen(_ h: Hero) -> Int { roles.values.filter { $0 == h }.count }
            roles[id] = ([lead] + Hero.allCases).min { seen($0) < seen($1) } ?? lead
        }
    }
}

/// What the opened notch shows, and where, from the top left of its black.
struct TeamPlan: Equatable {
    static let cell = NSSize(width: 112, height: 118), pad: CGFloat = 14, gap: CGFloat = 6, row = 4
    /// As wide as four of them, however many they are: nothing moves as sessions come and go. All of them: rows of four.
    static let width = CGFloat(row) * cell.width + 2 * pad, small = cell.width + SessionBubble.cardWidth + 2 * pad
    /// Him alone: how high his place is, his name over the floor he walks on.
    static let floor: CGFloat = 136

    var size = NSSize.zero, rows = 1
    var cells: [String: NSRect] = [:]
    /// The top left corner of the card, and the room for the gauges.
    var card: CGPoint?
    var gauges = NSRect.zero

    static func rows(_ n: Int) -> Int { max(1, (n + row - 1) / row) }

    /// `strip`: how high the notch is. `all`: the whole team, its one's detail under it; or only the one who waits for
    /// you, his card beside him.
    init(_ ids: [String], chosen: String?, all: Bool, strip: CGFloat, card: CGFloat?, gauges n: Int) {
        let c = Self.cell, pad = Self.pad, top = strip - 8
        if ids == [""], all, card == nil {
            // Him alone: his name at the top left, the gauges at the top right, the whole width below to walk on.
            let w = Self.width, wide = TeamGauge.width(n)
            cells[""] = NSRect(x: pad, y: top, width: w - 2 * pad, height: Self.floor)
            gauges = n > 0 ? NSRect(x: w - pad - 8 - wide, y: top + 4, width: wide, height: TeamGauge.height) : .zero
            size = NSSize(width: w, height: top + Self.floor + 8)
            return
        }
        guard all else {
            chosen.map { cells[$0] = NSRect(origin: CGPoint(x: pad - 6, y: top + 4), size: c) }
            self.card = CGPoint(x: pad + c.width, y: strip + 4)
            size = NSSize(width: Self.small, height: max(top + 4 + c.height, strip + 4 + (card ?? 0)) + 10)
            return
        }
        rows = Self.rows(ids.count)
        let w = Self.width, low = top + CGFloat(rows) * c.height + Self.gap
        for (i, id) in ids.enumerated() {
            let r = i / Self.row, x = (w - CGFloat(min(Self.row, ids.count - r * Self.row)) * c.width) / 2
            cells[id] = NSRect(origin: CGPoint(x: x + CGFloat(i % Self.row) * c.width, y: top + CGFloat(r) * c.height), size: c)
        }
        let wide = TeamGauge.width(n)
        if let card {
            self.card = CGPoint(x: n > 0 ? pad : ((w - SessionBubble.cardWidth) / 2).rounded(), y: low)
            let from = pad + SessionBubble.cardWidth
            gauges = n > 0 ? NSRect(x: from + ((w - from - wide) / 2).rounded(), y: low + 4, width: wide, height: TeamGauge.height) : .zero
            size = NSSize(width: w, height: low + max(card, n > 0 ? TeamGauge.height + 8 : 0) + 12)
        } else {
            gauges = n > 0 ? NSRect(x: ((w - wide) / 2).rounded(), y: low, width: wide, height: TeamGauge.height) : .zero
            size = NSSize(width: w, height: low + (n > 0 ? TeamGauge.height + 10 : 2))
        }
    }
}

/// One of the team: his picture, his session's name, what it is doing.
struct TeamMember: Equatable {
    var id: String              // "" without a session: him alone
    var hero: Hero
    var scene: TeamArt.Scene
    var pixel: Bool
    var name: String, line: String

    init(_ m: BubbleModel, _ h: Hero, pixel: Bool) {
        (id, hero, self.pixel, name, line) = (m.id, h, pixel, m.title, m.line)
        scene = .init(m.state)
        if scene == .wait { line = txt.waitsForYou } else if scene == .done { line = txt.finished }
    }
    /// Him alone: as he was when it opened (asleep, waking up, awake), and whether he may walk about in it.
    enum Nap: Equatable { case awake, asleep, waking }
    var nap = Nap.awake, roams = false
    init(alone h: Hero, pixel: Bool, nap: Nap = .awake, roams: Bool = false) {
        (id, hero, scene, self.pixel, name, line) = ("", h, .rest, pixel, h.name, txt.noSession)
        (self.nap, self.roams) = (nap, roams)
    }
}

extension TeamArt.Scene {
    init(_ s: BubbleModel.State) {
        switch s {
        case .working: self = .work
        case .waiting: self = .wait
        case .done: self = .done
        case .error: self = .error
        }
    }

    /// Its dot.
    var color: NSColor? {
        switch self {
        case .work: return WorkDots.orange
        case .wait: return .systemRed
        case .done: return .systemGreen
        case .error: return .systemYellow
        case .rest, .sleep, .yawn, .walk, .look, .sit: return nil
        }
    }
}

final class TeamCell: NSView {
    private(set) var member: TeamMember?
    private let glow = CALayer(), stage = CALayer(), dot = CALayer()
    private let name = TeamCell.label(12, .semibold, 1), line = TeamCell.label(11, .regular, 0.6)
    private var strip: TeamArt.Strip?
    private(set) var playing = false
    private var waving = false
    var onClick: (() -> Void)?, onMenu: (() -> Void)?
    /// Dragged (the event), then let go. Returns false if he is not to be taken.
    var onGrab: ((NSEvent) -> Bool)?, onDrag: ((NSEvent) -> Void)?, onDrop: ((NSEvent) -> Void)?
    private var downAt: NSPoint?, taken = false, stays = false
    /// Him alone (see `roam(aim:now:dt:)`): what he does, since when, where his feet are, how fast he goes, which way.
    enum Roam: String { case asleep, waking, standing, walking, sitting, waving }
    private(set) var roaming: Roam?
    private(set) var feetX: CGFloat = 0
    private var roamSince = 0.0, cameIn = 0.0, speed: CGFloat = 0, fast = false, heading: CGFloat = 0
    private var scene: TeamArt.Scene?
    private let floorGlow = CAGradientLayer(), zees = (0..<3).map { _ in CATextLayer() }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(origin: .zero, size: TeamPlan.cell))
        wantsLayer = true
        glow.cornerRadius = 14
        glow.cornerCurve = .continuous
        glow.backgroundColor = CGColor(gray: 1, alpha: 0.11)
        glow.opacity = 0
        dot.cornerRadius = 3
        // A warm light on the floor under him, alone (see `roam`), and his z while he sleeps.
        floorGlow.type = .radial
        floorGlow.colors = [CGColor(srgbRed: 0.95, green: 0.55, blue: 0.38, alpha: 0.34), CGColor(srgbRed: 0.95, green: 0.55, blue: 0.38, alpha: 0)]
        floorGlow.startPoint = CGPoint(x: 0.5, y: 0.5)
        floorGlow.endPoint = CGPoint(x: 1, y: 1)
        floorGlow.bounds = CGRect(x: 0, y: 0, width: 220, height: 76)
        floorGlow.isHidden = true
        for l in [glow, floorGlow, stage, dot] + zees {
            l.actions = ["contents": NSNull(), "contentsRect": NSNull(), "position": NSNull(), "bounds": NSNull(), "backgroundColor": NSNull(), "transform": NSNull(),
                         "opacity": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(l)
        }
        for (i, z) in zees.enumerated() {
            z.string = "z"
            z.font = NSFont.systemFont(ofSize: 12, weight: .heavy)
            z.fontSize = [12, 9, 14][i]
            z.foregroundColor = CGColor(gray: 1, alpha: 0.9)
            z.alignmentMode = .center
            z.contentsScale = 2
            z.bounds = CGRect(x: 0, y: 0, width: 16, height: 18)
            z.opacity = 0
        }
        glow.frame = NSRect(x: 2, y: 10, width: bounds.width - 4, height: bounds.height - 10)
        stage.frame = NSRect(x: (bounds.width - TeamArt.size.width) / 2, y: 2, width: TeamArt.size.width, height: TeamArt.size.height)
        for f in [name, line] { addSubview(f) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private static func label(_ size: CGFloat, _ weight: NSFont.Weight, _ white: CGFloat) -> NSTextField {
        let f = NSTextField(labelWithString: "")
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = NSColor(white: 1, alpha: white)
        f.alignment = .center
        f.lineBreakMode = .byTruncatingTail
        return f
    }

    func show(_ m: TeamMember) {
        guard m != member, !waving else { return }
        let was = member
        member = m
        name.stringValue = m.name
        line.stringValue = m.line
        if m.id.isEmpty {                       // him alone, on his floor (walking about only if `roams`)
            setAccessibilityLabel([m.name, m.line].joined(separator: ", "))
            dot.isHidden = true
            if roaming == nil || was?.hero != m.hero || was?.pixel != m.pixel {
                scene = nil
                arrange()
                set(m.nap == .asleep ? .asleep : m.nap == .waking ? .waking : .standing, CACurrentMediaTime())
            }
            return
        }
        roaming = nil
        floorGlow.isHidden = true
        stage.transform = CATransform3DIdentity
        sleeping(false)
        dot.isHidden = m.scene.color == nil
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { dot.backgroundColor = m.scene.color?.cgColor }
        // The dot, then the name, centered together.
        let room = bounds.width - 12, dotted: CGFloat = m.scene.color == nil ? 0 : 10
        let w = min(room - dotted, ceil(name.cell?.cellSize.width ?? 0)), x = ((bounds.width - dotted - w) / 2).rounded()
        dot.frame = NSRect(x: x, y: 91, width: 6, height: 6)
        name.frame = NSRect(x: x + dotted, y: 86, width: w, height: 16)
        let wide: CGFloat = m.id.isEmpty ? 240 : bounds.width - 8        // (alone, there is nobody beside him)
        line.frame = NSRect(x: ((bounds.width - wide) / 2).rounded(), y: 101, width: wide, height: 14)
        setAccessibilityLabel([m.name, m.line].joined(separator: ", "))
        if was?.hero != m.hero || was?.scene != m.scene || was?.pixel != m.pixel {
            let on = playing
            play(false)
            strip = TeamArt.strip(m.hero, m.scene, pixel: m.pixel)
            stage.contents = strip?.image
            stage.contentsRect = CGRect(x: 0, y: 0, width: 1 / CGFloat(strip?.count ?? 1), height: 1)
            play(on)
        }
    }

    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        if roaming != nil { arrange() }
    }

    /// Alone: his name and what he says at the top left, his feet on the floor, where they were (or in the middle).
    private func arrange() {
        name.alignment = .left
        line.alignment = .left
        name.frame = NSRect(x: 12, y: 8, width: 260, height: 17)
        line.frame = NSRect(x: 12, y: 26, width: 260, height: 15)
        if feetX == 0 || roaming == nil { feetX = (bounds.width / 2).rounded() }
        feetX = min(max(feetX, lowX), highX)
        let floorY = bounds.height - 6
        stage.frame = NSRect(x: feetX - TeamArt.size.width / 2, y: floorY + TeamArt.feet - TeamArt.size.height, width: TeamArt.size.width, height: TeamArt.size.height)
        floorGlow.position = CGPoint(x: feetX, y: floorY - 16)
        floorGlow.isHidden = false
        if roaming == .asleep { sleeping(true) }
    }
    private var lowX: CGFloat { TeamArt.size.width / 2 - 14 }
    private var highX: CGFloat { max(lowX, bounds.width - lowX) }

    /// Alone, each tick: `aim`, where your pointer is across the notch, in this view (nil: not over it). Asleep when it
    /// opened, he wakes up and stretches; then he walks to under your pointer, runs when it is far, looks up at it, and sits
    /// down once it holds still. True while he walks (his place moves each tick: 60 a second then).
    @discardableResult
    func roam(aim: CGFloat?, now: Double, dt: Double) -> Bool {
        guard let r = roaming, let m = member else { return false }
        switch r {
        case .asleep:
            if now - roamSince > 0.9 { set(.waking, now) }
        case .waking:
            if now - roamSince > Double(TeamArt.Scene.yawn.length.upperBound) / TeamArt.Scene.yawn.fps + 0.2 { set(.standing, now) }
        case .waving:
            if now - roamSince > 2 { set(.standing, now) }
        case .standing, .sitting, .walking:
            guard m.roams, now - cameIn > 0.6 else { break }         // (he comes in first)
            let target = aim.map { min(max($0, lowX), highX) }
            if r != .walking, let t = target, abs(t - feetX) > 14 {
                fast = abs(t - feetX) > 120
                set(.walking, now)
            }
            if roaming == .walking {
                step(to: target ?? feetX, dt: CGFloat(min(0.05, dt)), now: now)
            } else if r == .standing, now - roamSince > 1.6 {
                set(.sitting, now)
            }
        }
        return roaming == .walking
    }

    /// A step towards `x`, as Bip walks: speeding up, braking near the end.
    private func step(to x: CGFloat, dt: CGFloat, now: Double) {
        let d = x - feetX
        if fast, abs(d) < 60 { fast = false; play(.walk, rate: 1) }
        let top = (fast ? 26 : 11) * TeamArt.unit, brake: CGFloat = fast ? 40 : 18
        speed += (top * min(1, max(0.3, abs(d) / brake)) - speed) * min(1, dt * 20)
        let s = min(abs(d), speed * dt)
        feetX += d > 0 ? s : -s
        if d != 0 { face(d > 0 ? 1 : -1) }
        stage.position.x = feetX
        floorGlow.position.x = feetX
        if abs(x - feetX) < 0.5 { speed = 0; set(.standing, now) }
    }

    private func face(_ dir: CGFloat) {
        guard dir != heading else { return }
        heading = dir
        stage.transform = dir < 0 ? CATransform3DMakeScale(-1, 1, 1) : CATransform3DIdentity
    }

    private func set(_ r: Roam, _ now: Double) {
        roaming = r
        roamSince = now
        if r != .walking { face(0); speed = 0 }
        sleeping(r == .asleep)
        floorGlow.opacity = r == .asleep ? 0.45 : 1
        switch r {
        case .asleep: play(.sleep)
        case .waking: play(.yawn)
        case .standing: play(.look)
        case .sitting: play(.sit)
        case .walking: play(.walk, rate: fast ? 2.2 : 1)
        case .waving: play(.done)
        }
    }

    /// His pictures for that: looped, or once (waking up).
    private func play(_ s: TeamArt.Scene, rate: Float = 1) {
        guard let m = member, let st = TeamArt.strip(m.hero, s, pixel: m.pixel) else { return }
        if scene != s {
            scene = s
            stage.removeAnimation(forKey: "loop")
            stage.contents = st.image
            stage.contentsRect = CGRect(x: 0, y: 0, width: 1 / CGFloat(st.count), height: 1)
        } else if s != .walk { return }
        guard st.count > 1 else { return }
        let a = s.once ? TeamArt.once(st) : TeamArt.loop(st, during: 120)
        a.speed = rate
        stage.add(a, forKey: "loop")
    }

    /// His z, floating up from his head one after the other, while he sleeps.
    private func sleeping(_ on: Bool) {
        for (i, z) in zees.enumerated() {
            z.removeAllAnimations()
            z.opacity = 0
            guard on else { continue }
            let head = CGPoint(x: feetX + 14, y: bounds.height - 6 - 34)
            z.position = head
            let up = CAKeyframeAnimation(keyPath: "position")
            up.values = [head, CGPoint(x: head.x + 7, y: head.y - 14), CGPoint(x: head.x + 14, y: head.y - 30)].map { NSValue(point: $0) }
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0.9, 0.9, 0]
            fade.keyTimes = [0, 0.15, 0.6, 1]
            let g = CAAnimationGroup()
            g.animations = [up, fade]
            g.duration = 2.1
            g.repeatCount = .infinity
            g.beginTime = CACurrentMediaTime() + 0.2 + 0.7 * Double(i)
            g.fillMode = .backwards
            g.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
            z.add(g, forKey: "z")
        }
    }

    /// Under the pointer, or whose detail is shown; and those who are not, a little dimmer.
    func light(_ on: Bool, dim: Bool) {
        let on = on && roaming == nil          // (alone, his whole floor would light up)
        if glow.opacity != (on ? 1 : 0) { glow.opacity = on ? 1 : 0 }
        let a: Float = dim ? 0.55 : 1
        if stage.opacity != a { stage.opacity = a }
    }

    /// His loop (see `TeamArt.loop`), for `seconds` at most.
    func play(_ on: Bool, during seconds: Double = 30) {
        guard roaming == nil, on != playing else { return }
        playing = on
        guard on, let strip, strip.count > 1 else { stage.removeAnimation(forKey: "loop"); return }
        stage.add(TeamArt.loop(strip, during: seconds), forKey: "loop")
    }

    /// Without a session, he waves at your click, and is himself again.
    func wave() {
        if roaming != nil, roaming != .asleep { set(.waving, CACurrentMediaTime()); return }
        guard roaming == nil, let m = member, m.scene == .rest else { return }
        var hello = m
        hello.scene = .done
        show(hello)
        play(false)
        play(true, during: 2)
        waving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.waving = false
            self?.play(false)
            self?.show(m)
        }
    }

    /// He comes in: from his place beside the notch (`from`: where his feet were, in this view, and how big he was there), or
    /// from nowhere, a moment after the one before him. `slow`: how many times longer he takes.
    func enter(from: (feet: CGPoint, scale: CGFloat)?, after delay: Double, slow: Double) {
        func spring(_ key: String, _ a: Any, _ b: Any) -> CASpringAnimation {
            let s = CASpringAnimation(keyPath: key)
            s.mass = 1; s.stiffness = 300 / (slow * slow); s.damping = 22 / slow
            s.duration = min(0.6 * slow, s.settlingDuration)
            s.fromValue = a; s.toValue = b
            s.beginTime = CACurrentMediaTime() + delay
            s.fillMode = .backwards
            return s
        }
        if roaming != nil {
            // Alone: he comes down where he was beside the notch, as near as the floor goes.
            cameIn = CACurrentMediaTime() + delay
            if let f = from { feetX = f.feet.x; arrange() }
        }
        let mine = CGPoint(x: stage.frame.midX, y: stage.frame.maxY - TeamArt.feet)
        let k = from?.scale ?? 0.4, at = from?.feet ?? mine
        // The picture's middle, for its feet to be there at that size.
        let p = CGPoint(x: at.x, y: at.y - (mine.y - stage.position.y) * k)
        stage.add(spring("transform.scale", k, 1), forKey: "in-scale")
        stage.add(spring("position", NSValue(point: p), NSValue(point: stage.position)), forKey: "in-place")
        for l in [name.layer, line.layer, dot, from == nil ? stage : nil].compactMap({ $0 }) {
            let f = CABasicAnimation(keyPath: "opacity")
            f.fromValue = 0; f.duration = 0.15 * slow
            f.beginTime = CACurrentMediaTime() + delay + (l === stage ? 0 : 0.1 * slow)
            f.fillMode = .backwards
            l.add(f, forKey: "in-fade")
        }
    }

    // MARK: The mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && frame.contains(point) ? self : nil }
    /// How far a press slides before it takes him by the hand: any less is a click. (Pressed at the end of a quick gesture,
    /// a trackpad easily slides 5 or 6 points: he came out from under the notch instead of opening the session.)
    static let grip: CGFloat = 10
    /// The second press of a double click takes nobody: the first has opened the session.
    override func mouseDown(with e: NSEvent) { downAt = e.locationInWindow; taken = false; stays = e.clickCount > 1 }
    override func mouseDragged(with e: NSEvent) {
        if taken { onDrag?(e); return }
        guard !stays, let d = downAt, hypot(e.locationInWindow.x - d.x, e.locationInWindow.y - d.y) > Self.grip else { return }
        taken = onGrab?(e) ?? false
        stays = !taken
    }
    override func mouseUp(with e: NSEvent) {
        if taken { taken = false; onDrop?(e) }
        else if downAt != nil, e.clickCount < 2, bounds.contains(convert(e.locationInWindow, from: nil)) { onClick?() }
        downAt = nil
    }
    override func rightMouseDown(with e: NSEvent) { onMenu?() }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }
}

/// Another of the team, in his place beside the closed notch: the one whose session asks (see `Bot.updateStand`). The same
/// picture as in the opened one, as small as him there.
final class TeamGuest: NSView {
    private let stage = CALayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        stage.actions = ["contents": NSNull(), "contentsRect": NSNull(), "position": NSNull(), "bounds": NSNull()]
        layer?.addSublayer(stage)
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// His hand up, at that size, his feet at `feet`. A few seconds, then still: you may not be there.
    func raise(_ h: Hero, unit: CGFloat, feet: CGPoint, moving: Bool) {
        guard let strip = TeamArt.strip(h, .wait, pixel: false) else { return }
        let k = unit / TeamArt.unit, size = NSSize(width: TeamArt.size.width * k, height: TeamArt.size.height * k)
        frame = NSRect(x: feet.x - size.width / 2, y: feet.y - TeamArt.feet * k, width: size.width, height: size.height)
        stage.frame = bounds
        stage.contents = strip.image
        stage.contentsRect = CGRect(x: 0, y: 0, width: 1 / CGFloat(strip.count), height: 1)
        stage.removeAllAnimations()
        if moving, strip.count > 1 { stage.add(TeamArt.loop(strip, during: 8), forKey: "loop") }
        isHidden = false
    }

    func leave() {
        isHidden = true
        stage.removeAllAnimations()
        stage.contents = nil
    }
}

/// A limit of your plan, or how full a session's context is: a ring and its figure.
final class TeamGauge: NSView {
    struct Figure: Equatable { var name: String, value: String, share: Double?, percent: Int }
    static let height: CGFloat = 58
    private static func ring(_ n: Int) -> CGFloat { n > 3 ? 32 : 40 }
    static func width(_ n: Int) -> CGFloat { n == 0 ? 0 : CGFloat(n) * (ring(n) + 8) }

    private let track = CAShapeLayer(), arc = CAShapeLayer()
    private let value = NSTextField(labelWithString: ""), name = NSTextField(labelWithString: "")
    private var figure: Figure?
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for l in [track, arc] {
            l.fillColor = nil
            l.lineCap = .round
            l.actions = ["path": NSNull(), "strokeColor": NSNull(), "strokeEnd": NSNull()]
            layer?.addSublayer(l)
        }
        track.strokeColor = CGColor(gray: 1, alpha: 0.17)
        for (f, white) in [(value, 1.0), (name, 0.6)] {
            f.alignment = .center
            f.textColor = NSColor(white: 1, alpha: white)
            f.lineBreakMode = .byClipping
            addSubview(f)
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ f: Figure, _ r: NSRect, of n: Int) {
        if frame != r { frame = r; figure = nil }
        guard f != figure else { return }
        figure = f
        let d = Self.ring(n), w: CGFloat = n > 3 ? 3 : 3.5, c = CGPoint(x: r.width / 2, y: d / 2)
        let circle = CGMutablePath()
        circle.addArc(center: c, radius: (d - w) / 2, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        for l in [track, arc] { l.path = circle; l.lineWidth = w }
        arc.strokeEnd = min(1, max(0, f.share ?? 0))
        arc.isHidden = (f.share ?? 0) <= 0
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { arc.strokeColor = ClaudeUsage.color(f.percent).cgColor }
        value.font = .monospacedDigitSystemFont(ofSize: f.value.count > 3 ? d / 4.2 : d / 3.3, weight: .semibold)
        value.stringValue = f.value
        name.font = .systemFont(ofSize: n > 3 ? 9.5 : 10.5)
        name.stringValue = f.name
        let h = ceil(value.cell?.cellSize.height ?? 14)
        value.frame = NSRect(x: 0, y: ((d - h) / 2).rounded(), width: r.width, height: h)
        name.frame = NSRect(x: -6, y: d + 3, width: r.width + 12, height: 14)
    }
}

/// The notch opened: the black comes down from it, with the team in it. A window of its own over the ear's, under his (in
/// which the card is); it starts as the ear, and ends as it.
final class NotchTeam {
    let window = BotPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let root = NSView(), board = Board()
    private let shape = CAShapeLayer(), mask = CAShapeLayer()
    private var spot: NotchSpot?, ear: CGFloat = 0
    private(set) var isOpen = false
    private(set) var plan: TeamPlan?
    private var closedAt = 0.0
    private(set) var cells: [String: TeamCell] = [:]
    private var gauges: [TeamGauge] = []
    let more = MorePill(plain: true)
    /// A click on one of them, his menu, and him taken by the hand.
    var onClick: ((String) -> Void)?, onMenu: (() -> Void)?, onMore: (() -> Void)?
    var onGrab: ((String, NSEvent) -> Bool)?, onDrag: ((NSEvent) -> Void)?, onDrop: ((NSEvent) -> Void)?

    private final class Board: NSView {
        var onMenu: (() -> Void)?
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) { onMenu?() }
    }

    init() {
        window.configure()
        window.level = NSWindow.Level(rawValue: NotchEar.level.rawValue - 1)
        window.appearance = NSAppearance(named: .darkAqua)
        root.wantsLayer = true
        window.contentView = root
        for l in [shape, mask] { l.fillColor = .black; l.actions = ["position": NSNull()] }
        root.layer?.addSublayer(shape)
        root.layer?.mask = mask
        board.autoresizingMask = [.width, .height]
        board.onMenu = { [weak self] in self?.onMenu?() }
        root.addSubview(board)
        more.flat = true
        more.isHidden = true
        more.onClick = { [weak self] in self?.onMore?() }
        board.addSubview(more)
    }

    /// How far down it may come.
    private static func room(_ s: NotchSpot) -> CGFloat {
        (NSScreen.screens.first { $0.frame.intersects(s.notch) }?.frame.height ?? 900) - 80
    }
    /// How many of them that makes, with a card under them.
    static func most(_ s: NotchSpot) -> Int { max(2, Int((room(s) - s.notch.height - 300) / TeamPlan.cell.height)) * TeamPlan.row }

    /// The black, on the screen.
    var frame: NSRect {
        guard let s = spot, let p = plan else { return .zero }
        return NSRect(x: s.notch.midX - p.size.width / 2, y: s.notch.maxY - p.size.height, width: p.size.width, height: p.size.height)
    }
    /// A point of the plan, on the screen.
    func screen(_ p: CGPoint) -> CGPoint { CGPoint(x: frame.minX + p.x, y: frame.maxY - p.y) }
    func cell(at p: CGPoint) -> String? {
        let f = frame, q = CGPoint(x: p.x - f.minX, y: f.maxY - p.y)
        return plan?.cells.first { $0.value.contains(q) }?.key
    }

    /// Opens, or shows something else. `lead`: the one who comes from beside the notch, where his feet are and how big he is.
    /// `slow`: how many times longer it takes to open. `more`: what its "+2" says, if there is one.
    func show(_ s: NotchSpot, ear width: CGFloat, _ p: TeamPlan, _ members: [TeamMember], chosen: String?, more word: String?, _ figures: [TeamGauge.Figure],
              lead: (id: String, feet: CGPoint, scale: CGFloat)?, slow: Double, animated: Bool) {
        let opening = !isOpen, was = plan
        // As high as it takes for one row of them and a card; higher for all of them.
        let h = min(max(680, (p.size.height / 40).rounded(.up) * 40 + 40), Self.room(s))
        if opening || window.frame.height < h {
            let f = NSRect(x: (s.notch.midX - TeamPlan.width / 2 - 30).rounded(), y: s.notch.maxY - h, width: TeamPlan.width + 60, height: h)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if window.frame != f { window.setFrame(f, display: false) }
            board.frame = root.bounds
            for l in [shape, mask] { l.position = CGPoint(x: s.notch.midX - f.minX, y: f.height) }
            if opening { board.layer?.removeAllAnimations(); board.alphaValue = 1 }
            CATransaction.commit()
        }
        (spot, ear, plan, isOpen) = (s, width, p, true)
        let x0 = frame.minX - window.frame.minX
        for (id, c) in cells where !members.contains(where: { $0.id == id }) || p.cells[id] == nil { c.removeFromSuperview(); cells[id] = nil }
        for (i, m) in members.enumerated() {
            guard let r = p.cells[m.id]?.offsetBy(dx: x0, dy: 0) else { continue }
            let known = cells[m.id], c = known ?? make(m.id)
            c.show(m)
            if known == nil || opening {
                c.frame = r
                if animated {
                    let from = lead.flatMap { l in l.id == m.id && opening ? l : nil }
                    c.enter(from: from.map { l in (CGPoint(x: l.feet.x - window.frame.minX - r.minX, y: window.frame.maxY - l.feet.y - r.minY), l.scale) },
                            after: opening ? 0.04 * slow * Double(i) : 0, slow: opening ? slow : 1)
                }
            } else if c.frame != r {
                let old = c.layer?.position
                c.frame = r
                if animated, let old, let l = c.layer {
                    let a = CABasicAnimation(keyPath: "position")
                    a.fromValue = NSValue(point: old)
                    a.duration = 0.22
                    a.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    l.add(a, forKey: "move")
                }
            }
        }
        let small = p.size.width < TeamPlan.width
        GlassPill.show(more, word != nil && !small)
        if let word {
            more.setText(word)
            let w = min(38, more.beadWidth + 8)
            more.frame = NSRect(x: x0 + p.size.width - TeamPlan.pad - w, y: ((s.notch.height - 22) / 2).rounded(), width: w, height: 22)
            more.setRadius(11)
        }
        while gauges.count < figures.count { let g = TeamGauge(); gauges.append(g); board.addSubview(g) }
        let step = figures.isEmpty ? 0 : p.gauges.width / CGFloat(figures.count)
        for (i, g) in gauges.enumerated() {
            g.isHidden = i >= figures.count || p.gauges.isEmpty
            if !g.isHidden { g.show(figures[i], NSRect(x: x0 + p.gauges.minX + CGFloat(i) * step, y: p.gauges.minY, width: step, height: TeamGauge.height), of: figures.count) }
        }
        if opening {
            window.orderFrontRegardless()
            go(from: path(beside: s, width), path(p.size), animated ? .spring(slow) : .none)
        } else if let was, was.size != p.size {
            // Higher, at once: the card it makes room for is already there. Lower, softly. As wide as the team, or another row
            // of them: as it opens.
            let more = p.size.width > was.size.width || p.rows > was.rows, higher = p.size.height > was.size.height && p.size.width == was.size.width
            go(from: shape.presentation()?.path, path(p.size), !animated ? .none : more ? .spring(1) : higher ? .none : .soft)
        }
    }

    private func make(_ id: String) -> TeamCell {
        let c = TeamCell()
        c.onClick = { [weak self] in self?.onClick?(id) }
        c.onMenu = { [weak self] in self?.onMenu?() }
        c.onGrab = { [weak self] e in self?.onGrab?(id, e) ?? false }
        c.onDrag = { [weak self] e in self?.onDrag?(e) }
        c.onDrop = { [weak self] e in self?.onDrop?(e) }
        board.addSubview(c)
        cells[id] = c
        return c
    }

    /// Back behind the notch, or beside it, as wide as the ear is now.
    /// `held`: he is being taken out of it. The window under your hand goes on taking the mouse until you let go.
    func close(ear width: CGFloat, animated: Bool, held: Bool = false) {
        guard isOpen, let s = spot else { return }
        isOpen = false
        ear = width
        closedAt = CACurrentMediaTime() + (animated ? 0.24 : 0)
        window.ignoresMouseEvents = !held
        cells.values.forEach { $0.play(false) }
        go(from: shape.presentation()?.path, path(beside: s, ear), animated ? .soft : .none)
        guard animated, let l = board.layer else { board.alphaValue = 0; return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1; a.toValue = 0; a.duration = 0.1
        l.add(a, forKey: "out")
        board.alphaValue = 0
    }

    /// Away once it has closed, and not while he is in your hand: your hand took him in this window, which must be there
    /// until you let go.
    func tidy(held: Bool) {
        guard !isOpen, window.isVisible, !held else { return }
        if !window.ignoresMouseEvents { window.ignoresMouseEvents = true }
        guard CACurrentMediaTime() >= closedAt else { return }
        window.orderOut(nil)
        cells.values.forEach { $0.removeFromSuperview() }
        cells = [:]
        plan = nil
    }

    private enum Pace { case none, spring(Double), soft }
    private func go(from: CGPath?, _ to: CGPath, _ pace: Pace) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [shape, mask] {
            let old = from ?? l.path
            l.path = to
            l.removeAnimation(forKey: "path")
            let a: CABasicAnimation
            switch pace {
            case .none: continue
            case .spring(let slow):
                let s = CASpringAnimation(keyPath: "path")
                s.mass = 1; s.stiffness = 340 / (slow * slow); s.damping = 28 / slow
                s.duration = min(0.55 * slow, s.settlingDuration)
                a = s
            case .soft:
                a = CABasicAnimation(keyPath: "path")
                a.duration = 0.22
                a.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.2, 1)
            }
            a.fromValue = old
            a.toValue = to
            l.add(a, forKey: "path")
        }
        CATransaction.commit()
    }
    private func path(_ s: NSSize) -> CGPath { path(s.width / 2, s.width / 2, s.height, 22) }
    /// As the ear is, closed.
    private func path(beside s: NotchSpot, _ ear: CGFloat) -> CGPath {
        let out = s.notch.width / 2 + ear
        return path(s.side > 0 ? 0 : out, s.side > 0 ? out : 0, s.notch.height, 9)
    }
    private func path(_ left: CGFloat, _ right: CGFloat, _ down: CGFloat, _ r: CGFloat) -> CGPath {
        NotchEar.outline(left: left, right: right, down: down, round: r, flare: 6)
    }
}
