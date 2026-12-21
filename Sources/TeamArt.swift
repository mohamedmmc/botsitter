import AppKit
import SceneKit

/// The team in the opened notch: each character at work, waiting for you, done, stopped on an error, or at rest. Short
/// loops drawn once by build.sh from the same 3D models (`Botsitter --team`), and played by Core Animation alone: four of
/// them live took 70 MB each, and half a second before the first one showed.
enum TeamArt {
    enum Scene: String, CaseIterable {
        case work, wait, done, error, rest
        /// Him alone, no session (see `TeamCell.roam`): asleep, waking up (once), walking, looking up at your pointer, sitting.
        case sleep, yawn, walk, look, sit
        /// How many pictures its loop has, about: the exact number is the one that loops best. Waking up: that many, once.
        var length: ClosedRange<Int> {
            switch self {
            case .rest, .sleep, .look, .sit: return 1...1
            case .yawn: return 14...14
            case .walk: return 18...22
            default: return 10...18
            }
        }
        /// Pictures a second: his steps twice as many, for them not to stutter as he goes.
        var fps: Double { self == .walk ? 30 : 15 }
        /// Played once, not looped.
        var once: Bool { self == .yawn }
    }
    /// One picture, in points, his grid unit in it, where his feet are.
    static let size = NSSize(width: 108, height: 80), unit: CGFloat = 4.5, feet: CGFloat = 9

    /// A loop: its pictures side by side.
    struct Strip { let image: CGImage, count: Int, fps: Double }
    private static var strips: [String: Strip] = [:]

    /// `pixel`: as Bip is in pixels, and in a build without Metal.
    static func strip(_ h: Hero, _ s: Scene, pixel: Bool) -> Strip? {
        let name = pixel ? "pixel-\(s.rawValue)" : "team-\(h.rawValue)-\(s.rawValue)"
        if let known = strips[name] { return known }
        guard let strip = pixel ? drawn(s) : stored(name, s.fps) ?? self.strip(h, s, pixel: true) else { return nil }
        strips[name] = strip
        return strip
    }

    private static func stored(_ name: String, _ fps: Double) -> Strip? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "heic"), let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        return Strip(image: cg, count: max(1, Int((CGFloat(cg.width) / (size.width * 2)).rounded())), fps: fps)
    }

    private static func drawn(_ s: Scene) -> Strip? {
        let n = [Scene.work: 4, .wait: 10, .done: 5, .walk: 4, .yawn: 4][s] ?? 1, u: CGFloat = 5, fps = s == .walk ? 6.25 : s == .yawn ? 4.3 : 15
        return Raster.image(size: CGSize(width: size.width * CGFloat(n), height: size.height), scale: 2) { _ in
            for i in 0..<n {
                Sprite.draw(frame(s, 100 + Double(i) / fps, 100).pose, at: CGPoint(x: size.width * CGFloat(i) + ((size.width - 14 * u) / 2).rounded(), y: size.height - feet - 9 * u), unit: u)
            }
        }.map { Strip(image: $0, count: n, fps: fps) }
    }

    /// Its pictures one after the other, for `seconds` or so: macOS turns them by itself, 15 a second, and nothing is drawn here.
    static func loop(_ s: Strip, during seconds: Double) -> CAAnimation {
        let a = pictures(s)
        a.repeatCount = Float((seconds / a.duration).rounded(.up))
        return a
    }
    /// Its pictures once, the last one kept.
    static func once(_ s: Strip) -> CAAnimation {
        let a = pictures(s)
        a.fillMode = .forwards
        a.isRemovedOnCompletion = false
        return a
    }
    private static func pictures(_ s: Strip) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: "contentsRect"), w = 1 / CGFloat(s.count)
        a.values = (0..<s.count).map { NSValue(rect: NSRect(x: CGFloat($0) * w, y: 0, width: w, height: 1)) }
        a.calculationMode = .discrete
        a.duration = Double(s.count) / s.fps
        a.preferredFrameRateRange = CAFrameRateRange(minimum: Float(min(8, s.fps)), maximum: Float(max(30, s.fps)), preferred: Float(s.fps))     // (a range that does not hold its preferred rate throws)
        return a
    }

    /// The notch is closed for a while, or he has left it.
    static func forget() { strips = [:] }

    // MARK: - Drawn by build.sh

    private static func frame(_ s: Scene, _ now: Double, _ since: Double) -> Bip3DFrame {
        var p = Pose(), m = Mood3D(), act = Bot.Act.idle
        switch s {
        case .work:
            act = .code
            p.crouch = true; p.laptop = true; p.lookY = 1
            let k = Int(now / 0.13) % 2
            p.leftArm = k == 0 ? 0 : 0.5
            p.rightArm = k == 0 ? 0.5 : 0
            (m.brows, m.mouth) = (.focused, .flat)
        case .wait:
            act = .alert
            p.eyes = .wide; p.lookX = 0.2; p.lookY = 0.2
            p.rightArm = Int(now / 0.32) % 2 == 1 ? -1.6 : -2.2
            (m.brows, m.mouth) = (.up, .o)
        case .done:
            act = .wave
            p.eyes = .happy; p.blush = true
            p.rightArm = Int(now / 0.17) % 2 == 0 ? -2 : -1
            (m.brows, m.mouth) = (.soft, .grin)
        case .error:
            p.lookY = 0.5
            (m.brows, m.mouth) = (.worried, .wavy)
            m.sweat = true
        case .rest:
            (m.brows, m.mouth) = (.soft, .smile)
        case .sleep:
            act = .sleep
            p.crouch = true; p.eyes = .closed; p.leftArm = 0.5; p.rightArm = 0.5
        case .yawn:
            // Arms up and a yawn, then his eyes open and his arms come down.
            let k = now - since
            act = k < 0.62 ? .stretch : .idle
            p.eyes = k < 0.62 ? .closed : .open
            let arms = k < 0.62 ? -2.5 : -2.5 * max(0, 1 - (k - 0.62) / 0.28)
            p.leftArm = arms; p.rightArm = arms
            (m.brows, m.mouth) = k < 0.62 ? (.soft, .yawn) : (.soft, .smile)
        case .walk:
            act = .walk
            p.legs = Int(now / 0.16) % 2 + 1
            (m.brows, m.mouth) = (.soft, .smile)
        case .look:
            p.lookY = -0.9
            (m.brows, m.mouth) = (.soft, .smile)
        case .sit:
            p.crouch = true; p.eyes = .happy; p.blush = true
            (m.brows, m.mouth) = (.soft, .grin)
        }
        var f = Bip3DFrame(pose: p, act: act, lift: 0, walkDirX: s == .walk ? 1 : 0, running: false, now: now, dt: 1.0 / 60)
        f.actTime = CGFloat(now - since)
        f.mood = m
        return f
    }

    /// `Botsitter --team <dir> [character]`: one character per process, all at the same time.
    static func render(to dir: String, _ heroes: [Hero] = Hero.allCases) {
        for h in heroes {
            guard let b = Bip3D(h) else { return }
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            renderer.scene = b.scene
            renderer.pointOfView = b.cameraNode
            b.layout(size: size, unit: unit, feetPad: feet, scale: 2)
            _ = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .multisampling4X)
            for (i, s) in Scene.allCases.enumerated() {
                guard let cg = draw(b, renderer, s, from: 100 + 100 * Double(i)), let out = CGImageDestinationCreateWithURL(
                    URL(fileURLWithPath: dir).appendingPathComponent("team-\(h.rawValue)-\(s.rawValue).heic") as CFURL, "public.heic" as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(out, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
                CGImageDestinationFinalize(out)
            }
        }
    }

    private static func draw(_ b: Bip3D, _ renderer: SCNRenderer, _ s: Scene, from start: Double) -> CGImage? {
        let w = Int(size.width * 2), hgt = Int(size.height * 2)
        var now = start, shots: [CGContext] = []
        func shoot() {
            let img = renderer.snapshot(atTime: 0, with: CGSize(width: w * 2, height: hgt * 2), antialiasingMode: .multisampling4X)
            guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil), let c = context(w, hgt) else { return }
            c.interpolationQuality = .high
            c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: hgt))
            shots.append(c)
        }
        func go(_ n: Int, _ scene: Scene, since: Double) { for _ in 0..<n { now += 1.0 / 60; b.update(frame(scene, now, since)) } }
        let few = s.length.upperBound, step = Int(60 / s.fps)
        let best: (from: Int, count: Int)?
        if s.once {
            go(180, .sleep, since: start)           // asleep, then he wakes up: from the start
            let since = now
            for _ in 0..<few { go(step, s, since: since); shoot() }
            best = shots.count == few ? (0, few) : nil
        } else {
            go(180, s, since: start)                // settled
            for _ in 0..<(few == 1 ? 1 : few * 2 + 12) { go(step, s, since: start); shoot() }
            best = loop(shots, s.length)
        }
        guard let best, let out = context(w * best.count, hgt) else { return nil }
        for i in 0..<best.count { shots[best.from + i].makeImage().map { out.draw($0, in: CGRect(x: i * w, y: 0, width: w, height: hgt)) } }
        return out.makeImage()
    }

    /// Where the loop starts, and its length: the one whose end comes back closest to its beginning.
    private static func loop(_ shots: [CGContext], _ lengths: ClosedRange<Int>) -> (from: Int, count: Int)? {
        guard !shots.isEmpty else { return nil }
        guard lengths.upperBound > 1 else { return (0, 1) }
        var best: (from: Int, count: Int, gap: Int)?
        for n in lengths {
            for a in 0..<max(0, shots.count - n - 1) {
                let gap = apart(shots[a], shots[a + n]) + apart(shots[a + 1], shots[a + n + 1])
                if best.map({ gap < $0.gap }) ?? true { best = (a, n, gap) }
            }
        }
        return best.map { ($0.from, $0.count) }
    }

    private static func apart(_ a: CGContext, _ b: CGContext) -> Int {
        guard let p = a.data?.assumingMemoryBound(to: UInt8.self), let q = b.data?.assumingMemoryBound(to: UInt8.self) else { return .max / 4 }
        var sum = 0
        for i in stride(from: 0, to: a.bytesPerRow * a.height, by: 5) { sum += abs(Int(p[i]) - Int(q[i])) }
        return sum
    }

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}
