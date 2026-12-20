import AppKit
import SceneKit

/// The team in the opened notch: each character at work, waiting for you, done, stopped on an error, or at rest. Short
/// loops drawn once by build.sh from the same 3D models (`Botsitter --team`), and played by Core Animation alone: four of
/// them live took 70 MB each, and half a second before the first one showed.
enum TeamArt {
    enum Scene: String, CaseIterable {
        case work, wait, done, error, rest
        /// How many pictures its loop has, about: the exact number is the one that loops best.
        var length: ClosedRange<Int> { self == .rest ? 1...1 : 10...18 }
    }
    /// One picture, in points, his grid unit in it, where his feet are.
    static let size = NSSize(width: 108, height: 80), unit: CGFloat = 4.5, feet: CGFloat = 9
    static let fps: Double = 15

    /// A loop: its pictures side by side.
    struct Strip { let image: CGImage, count: Int }
    private static var strips: [String: Strip] = [:]

    /// `pixel`: as Bip is in pixels, and in a build without Metal.
    static func strip(_ h: Hero, _ s: Scene, pixel: Bool) -> Strip? {
        let name = pixel ? "pixel-\(s.rawValue)" : "team-\(h.rawValue)-\(s.rawValue)"
        if let known = strips[name] { return known }
        guard let strip = pixel ? drawn(s) : stored(name) ?? self.strip(h, s, pixel: true) else { return nil }
        strips[name] = strip
        return strip
    }

    private static func stored(_ name: String) -> Strip? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "heic"), let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        return Strip(image: cg, count: max(1, Int((CGFloat(cg.width) / (size.width * 2)).rounded())))
    }

    private static func drawn(_ s: Scene) -> Strip? {
        let n = [Scene.work: 4, .wait: 10, .done: 5][s] ?? 1, u: CGFloat = 5
        return Raster.image(size: CGSize(width: size.width * CGFloat(n), height: size.height), scale: 2) { _ in
            for i in 0..<n {
                Sprite.draw(frame(s, 100 + Double(i) / fps, 100).pose, at: CGPoint(x: size.width * CGFloat(i) + ((size.width - 14 * u) / 2).rounded(), y: size.height - feet - 9 * u), unit: u)
            }
        }.map { Strip(image: $0, count: n) }
    }

    /// Its pictures one after the other, for `seconds` or so: macOS turns them by itself, 15 a second, and nothing is drawn here.
    static func loop(_ s: Strip, during seconds: Double) -> CAAnimation {
        let a = CAKeyframeAnimation(keyPath: "contentsRect"), w = 1 / CGFloat(s.count)
        a.values = (0..<s.count).map { NSValue(rect: NSRect(x: CGFloat($0) * w, y: 0, width: w, height: 1)) }
        a.calculationMode = .discrete
        a.duration = Double(s.count) / fps
        a.repeatCount = Float((seconds / a.duration).rounded(.up))
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: Float(fps))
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
        }
        var f = Bip3DFrame(pose: p, act: act, lift: 0, walkDirX: 0, running: false, now: now, dt: 1.0 / 60)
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
        func go(_ n: Int) { for _ in 0..<n { now += 1.0 / 60; b.update(frame(s, now, start)) } }
        go(180)                                     // settled
        let few = s.length.upperBound
        for _ in 0..<(few == 1 ? 1 : few * 2 + 12) { go(60 / Int(fps)); shoot() }
        guard let best = loop(shots, s.length), let out = context(w * best.count, hgt) else { return nil }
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
