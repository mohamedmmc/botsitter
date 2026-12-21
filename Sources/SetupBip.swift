import AppKit
import SceneKit

/// What Bip feels on each page of the installer.
enum SetupMood: Equatable {
    case hello              // waves, then follows the pointer with his eyes
    case busy               // runs on the spot: he is copying himself into Applications
    case coding             // at his laptop: Claude Code
    case asking(CGFloat)    // a hand up towards -1 (left) or 1 (right): a switch to turn on there
    case love               // heart eyes and a wave: it worked
    case calm               // stands there, follows the pointer: the preferences
    case party              // dances under confetti: the end
    case asleep             // sits and sleeps: the lock screen, with nothing going on

    /// The still picture of the same moment (previews, and a Mac without Metal).
    var art: SetupArt {
        switch self {
        case .hello, .busy: return .hello
        case .coding: return .claude
        case .asking: return .ask
        case .love, .calm, .asleep: return .love
        case .party: return .party
        }
    }
}

/// Bip's moves in the installer, frame by frame: the pose of the page, a hop at each change, his eyes on the
/// pointer, his blinks. Plain state, no view: the live view and the test sheet (`--setup-bip`) both run it.
struct SetupBipDirector {
    let unit: CGFloat
    var reduceMotion = false
    /// In the notch: no room over his head for a hop, nor around him for confetti.
    var confined = false
    private(set) var mood = SetupMood.hello
    private var since: Double = 0                   // when this mood began
    private var lift: CGFloat = 0, liftV: CGFloat = 0
    private var last: Double = -1
    private var nextBlink: Double = 0, blinkUntil: Double = 0
    private var typing = true, typingEnd: Double = 0
    private var nextHop = Double.infinity
    private var enterStart: Double?
    static let enterTime = 1.1, enterFrom: CGFloat = 250

    init(unit: CGFloat) { self.unit = unit }

    /// The frames a second that what he does needs: all of them for a hop, a dance, a wave or a change of pose, few asleep.
    func pace(now: Double) -> Double {
        if lift > 0 || liftV > 0 || mood == .party || mood == .hello || now - since < 1 { return 60 }
        return mood == .asleep ? 15 : 30
    }

    mutating func set(_ m: SetupMood, now: Double, hop: Bool) {
        guard m != mood else { return }
        mood = m
        since = now
        typing = true
        typingEnd = now + 2
        switch m {
        case .party: nextHop = now + 0.5
        case .asking: nextHop = now + 3.5
        default: nextHop = .infinity
        }
        if hop { self.hop(0.9) }
    }

    /// Runs in from the left, then says hello.
    mutating func enter(now: Double) {
        guard !reduceMotion else { return }
        enterStart = now
        since = now + Self.enterTime
    }

    mutating func hop(_ strength: CGFloat) {
        if !reduceMotion && !confined && lift < 0.5 { liftV = 26 * unit * strength }
    }

    /// How far left of his place he still is while running in, in points.
    func offset(now: Double) -> CGFloat {
        guard let s = enterStart else { return 0 }
        let k = CGFloat(min(1, max(0, (now - s) / Self.enterTime)))
        return -Self.enterFrom * (1 - k * (2 - k))      // slows down as he arrives
    }

    /// `look`: where the pointer is from his eyes, -1 … 1 each way (y positive below).
    mutating func frame(now: Double, look: CGPoint) -> Bip3DFrame {
        let dt = CGFloat(last < 0 ? 1.0 / 60 : min(0.1, max(0.001, now - last)))
        last = now
        if let s = enterStart, now - s >= Self.enterTime { enterStart = nil }
        let entering = enterStart != nil
        let k = now - since

        if now >= nextHop {
            switch mood {
            case .party: hop(0.7); nextHop = now + 1.26
            case .asking: hop(0.3); nextHop = now + 4.5     // eager: "here, here!"
            default: nextHop = .infinity
            }
        }
        if lift > 0 || liftV > 0 {
            liftV -= 130 * unit * dt
            lift = min(lift + liftV * dt, 4.8 * unit)
            if lift <= 0 { lift = 0; liftV = 0 }
        }
        if now > nextBlink {
            blinkUntil = now + 0.13
            nextBlink = now + .random(in: 2...5.5)
        }

        var p = Pose()
        var act = Bot.Act.idle
        var m = Mood3D()
        var run: CGFloat = 0
        p.lookX = look.x
        p.lookY = look.y
        let waveArm: CGFloat = Int(now / 0.17) % 2 == 0 ? -2 : -1
        switch mood {
        case .hello:
            // A wave, then again every 9 s while the page stays.
            if k >= 0 && k.truncatingRemainder(dividingBy: 9) < 2.4 {
                act = .wave
                p.eyes = .happy; p.blush = true; p.rightArm = waveArm
                (m.brows, m.mouth) = (.soft, .grin)
            } else {
                (m.brows, m.mouth) = (.soft, .smile)
            }
        case .busy:
            run = 1
            p.lookX = 0.6; p.lookY = 0
            (m.brows, m.mouth) = (.focused, .grin)
            m.sweat = true
        case .coding:
            act = .code
            p.crouch = true; p.laptop = true; p.lookX = 0; p.lookY = 1
            if now > typingEnd {
                typing.toggle()
                typingEnd = now + (typing ? .random(in: 1.4...3.2) : .random(in: 0.5...1.4))
            }
            if typing {
                let t = Int(now / 0.13) % 2
                p.leftArm = t == 0 ? 0 : 0.5
                p.rightArm = t == 0 ? 0.5 : 0
            } else {
                p.leftArm = 0.2; p.rightArm = 0.2
            }
            (m.brows, m.mouth) = (.focused, .tongue)
        case .asking(let side):
            act = .alert
            p.eyes = .wide
            let up: CGFloat = Int(now / 0.32) % 2 == 0 ? -2.2 : -1.6
            if side < 0 { p.leftArm = up } else { p.rightArm = up }
            p.lookX = side * (confined ? 0.3 : 0.7); p.lookY = confined ? 0.6 : -0.3        // (up there, he looks down at you)
            (m.brows, m.mouth) = (.up, .smile)
        case .love:
            m.hearts = true; m.mouth = .grin
            p.blush = true
            if k < 1.8 { act = .wave; p.rightArm = waveArm }
        case .calm:
            (m.brows, m.mouth) = (.soft, .smile)
        case .party:
            act = .dance
            let d = Int(max(0, k) / 0.21) % 4
            p.eyes = .happy; p.blush = true
            p.leftArm = d < 2 ? -2 : 0.5
            p.rightArm = d < 2 ? 0.5 : -2
            p.legs = d % 2 + 1
            (m.brows, m.mouth) = (.soft, .grin)
            m.confetti = !confined && k.truncatingRemainder(dividingBy: 6) < 5.9      // a new shower every 6 s
        case .asleep:
            act = .sleep
            p.crouch = true; p.eyes = .closed; p.lookX = 0; p.lookY = 0
            p.leftArm = 0.5; p.rightArm = 0.5
        }
        if entering {
            act = .walk
            let s = Int(now / 0.09) % 2
            p.legs = s + 1
            p.leftArm = s == 0 ? -0.5 : 0
            p.rightArm = s == 0 ? 0 : -0.5
            p.eyes = .open
            m = Mood3D(brows: .soft, mouth: .grin)
        }
        if now < blinkUntil && (p.eyes == .open || p.eyes == .wide) { p.eyes = .closed }
        if lift > 0.4 * unit && act != .dance && act != .wave {
            p.leftArm = min(p.leftArm, -1.5)
            p.rightArm = min(p.rightArm, -1.5)
        }
        var f = Bip3DFrame(pose: p, act: act, lift: lift, walkDirX: entering ? 1 : 0, running: entering, now: now, dt: dt)
        f.run = run
        f.runDir = 1
        f.runRate = 2.4
        f.actTime = CGFloat(max(0, k))
        f.mood = m
        let moving = entering || run > 0 || lift > 0 || act != .idle || m.confetti || m.sweat
        f.maxFps = act == .sleep ? 15 : moving ? 60 : 30
        return f
    }
}

/// Bip himself in the installer, in 3D and moving, drawn only while the window shows. The 3D engine draws a
/// frame only when he visibly moved (30 to 60 a second at most), and nothing at all once hidden.
final class SetupLiveBip: NSView {
    private let bip: Bip3D
    private var director: SetupBipDirector
    private let unit: CGFloat, feetPad: CGFloat
    private var timer: Timer?
    private var occlusion: NSObjectProtocol?
    /// Says when he moves, instead of what macOS thinks of his window (see `LockScene`).
    var running: Bool? { didSet { wake() } }
    /// For a long time on screen: only as many ticks as `SetupBipDirector.pace` asks for.
    var sparing = false
    private var rate = 60.0
    var confined: Bool { get { director.confined } set { director.confined = newValue } }
    var frames: Int { bip.framesPresented }
    var mood: SetupMood { director.mood }

    init?(frame: NSRect, unit: CGFloat, feetPad: CGFloat, hero: Hero = .bip) {
        guard let b = Bip3D(hero) else { return nil }
        bip = b
        self.unit = unit
        self.feetPad = feetPad
        director = SetupBipDirector(unit: unit)
        director.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true                 // running in from the left: he appears at the edge
        layer?.addSublayer(b.layer)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(hero.name)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func set(_ m: SetupMood, hop: Bool) {
        director.set(m, now: CACurrentMediaTime(), hop: hop)
        wake()
    }

    func enter() {
        director.enter(now: CACurrentMediaTime())
        wake()
    }

    func hop() {
        director.hop(0.6)
        wake()
    }

    override func layout() {
        super.layout()
        place()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        place()
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bip.layer.frame = bounds
        CATransaction.commit()
        bip.layout(size: bounds.size, unit: unit, feetPad: feetPad, scale: max(1, window?.backingScaleFactor ?? 2))
    }

    // MARK: Running only while seen

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let o = occlusion { NotificationCenter.default.removeObserver(o) }
        occlusion = nil
        guard let w = window else { return stop() }
        occlusion = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w,
                                                           queue: .main) { [weak self] _ in self?.wake() }
        place()
        wake()
    }

    private var seen: Bool { running ?? window.map { $0.occlusionState.contains(.visible) && !$0.isMiniaturized } ?? false }

    private func wake() {
        guard seen else { return stop() }
        guard timer == nil else { return }
        start()
        tick()
    }

    private func start() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / rate, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        if sparing { t.tolerance = 0.12 / rate }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func tick() {
        guard seen else { return stop() }
        let now = CACurrentMediaTime()
        bip.update(director.frame(now: now, look: look()))
        let dx = director.offset(now: now)
        if abs(bip.layer.frame.minX - dx) > 0.01 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bip.layer.frame.origin.x = dx
            CATransaction.commit()
        }
        guard sparing else { return }
        let pace = director.pace(now: now)
        if pace != rate { rate = pace; start() }
    }

    /// The pointer, from his eyes (a little above the middle of his body).
    private func look() -> CGPoint {
        guard let w = window else { return .zero }
        let eyes = w.convertPoint(toScreen: convert(NSPoint(x: bounds.midX, y: feetPad + 7 * unit), to: nil))
        let m = NSEvent.mouseLocation
        func clamp(_ v: CGFloat) -> CGFloat { min(1, max(-1, v)) }
        return CGPoint(x: clamp((m.x - eyes.x) / 280), y: clamp((eyes.y - m.y) / 280))
    }

    deinit {
        timer?.invalidate()
        if let o = occlusion { NotificationCenter.default.removeObserver(o) }
    }
}

extension SetupLiveBip {
    /// `Bip --setup-bip <file.png>`: each mood (a row) at a few moments (columns), as the installer draws him,
    /// to check the moves without watching them.
    static func sheet(to path: String) {
        guard let b = Bip3D(), let device = MTLCreateSystemDefaultDevice() else { return }
        let size = NSSize(width: 252, height: 252), unit: CGFloat = 10
        b.layout(size: size, unit: unit, feetPad: 34, scale: 1)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = b.scene
        renderer.pointOfView = b.cameraNode
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 64, height: 64), antialiasingMode: .multisampling4X)
        let moods: [(String, SetupMood, Bool)] = [("hello (arrivée)", .hello, true), ("busy", .busy, false), ("coding", .coding, false),
                                                  ("asking", .asking(1), false), ("love", .love, false), ("calm", .calm, false),
                                                  ("party", .party, false)]
        let times = [0.15, 0.5, 0.9, 1.4, 2.0, 3.0, 4.2]
        let cell: CGFloat = 180, labelW: CGFloat = 120
        let W = Int(labelW + cell * CGFloat(times.count)), H = Int(cell * CGFloat(moods.count) + 24)
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(NSColor(srgbRed: 1, green: 0.93, blue: 0.88, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        let g = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.current = g
        for (i, t) in times.enumerated() {
            NSAttributedString(string: String(format: "t = %.2f s", t), attributes: [.font: NSFont.systemFont(ofSize: 12)])
                .draw(at: NSPoint(x: labelW + CGFloat(i) * cell + 8, y: CGFloat(H) - 18))
        }
        for (row, (name, mood, enter)) in moods.enumerated() {
            let y0 = CGFloat(H) - 24 - cell * CGFloat(row + 1)
            NSAttributedString(string: name, attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
                .draw(at: NSPoint(x: 8, y: y0 + cell / 2))
            var d = SetupBipDirector(unit: unit)
            let start = 100.0
            d.set(.calm, now: start - 5, hop: false)
            d.set(mood, now: start, hop: !enter)
            if enter { d.enter(now: start) }
            var now = start - 1
            for (col, t) in times.enumerated() {
                while now < start + t {              // 60 frames a second up to that moment
                    now += 1.0 / 60
                    b.update(d.frame(now: now, look: CGPoint(x: 0.3, y: 0.2)))
                }
                let img = renderer.snapshot(atTime: now, with: CGSize(width: size.width * 2, height: size.height * 2),
                                            antialiasingMode: .multisampling4X)
                guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                let x0 = labelW + CGFloat(col) * cell + d.offset(now: now) * cell / size.width
                ctx.saveGState()
                ctx.clip(to: CGRect(x: labelW + CGFloat(col) * cell, y: y0, width: cell, height: cell))
                ctx.draw(cg, in: CGRect(x: x0, y: y0, width: cell, height: cell))
                ctx.restoreGState()
            }
        }
        NSGraphicsContext.current = nil
        guard let out = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
