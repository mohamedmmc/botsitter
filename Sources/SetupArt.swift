import AppKit
import SceneKit

/// Pictures of the 3D Bip for the setup assistant and the disk image, rendered once by build.sh
/// (`Botsitter --art <dir>`) into Contents/Resources: nothing is rendered while Bip runs.
enum SetupArt: String, CaseIterable {
    case hello, claude, ask, love, party

    var file: String { "setup-\(rawValue).png" }

    /// The picture shipped in Botsitter.app, or nil (a build without Metal: the assistant draws the pixel Bip).
    var image: NSImage? {
        Bundle.main.url(forResource: "setup-\(rawValue)", withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }

    fileprivate var frame: Bip3DFrame {
        var p = Pose()
        var act = Bot.Act.idle
        var lift: CGFloat = 0
        var mood = Mood3D()
        switch self {
        case .hello:
            act = .wave
            p.eyes = .happy; p.blush = true; p.rightArm = -2
            mood.brows = .soft; mood.mouth = .grin
        case .claude:
            act = .code
            p.crouch = true; p.laptop = true; p.lookY = 1; p.leftArm = 0.5
            mood.brows = .focused; mood.mouth = .tongue
        case .ask:
            act = .alert
            p.leftArm = -2; p.rightArm = -1; p.lookY = -0.3
            mood.brows = .up; mood.mouth = .smile
        case .love:
            act = .wave
            p.blush = true; p.rightArm = -2
            mood.hearts = true; mood.mouth = .grin
        case .party:
            p.eyes = .happy; p.blush = true; p.leftArm = -2; p.rightArm = -2
            lift = 14
            mood.mouth = .grin; mood.brows = .soft; mood.confetti = true
        }
        var f = Bip3DFrame(pose: p, act: act, lift: lift, walkDirX: 0, running: false, now: 1.0, dt: 1.0 / 60)
        f.mood = mood
        return f
    }

    /// Square PNGs with a transparent background, 640 px: sharp at 260 pt on a Retina screen.
    static func render(to dir: String) {
        guard let b = Bip3D() else { return }
        b.layout(size: NSSize(width: 250, height: 216), unit: 8, feetPad: 19, scale: 2)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = b.scene
        renderer.pointOfView = b.cameraNode
        // The very first snapshot comes out without its body (shaders still compiling): one to throw away.
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .multisampling4X)
        for art in allCases {
            var g = art.frame
            for i in 0..<150 {                  // let the smoothing settle (confetti included)
                g.now = art.frame.now + Double(i) / 60
                b.update(g)
            }
            let img = renderer.snapshot(atTime: 0, with: CGSize(width: 1000, height: 864), antialiasingMode: .multisampling4X)
            guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            // A square down to the bottom of the frame (his feet, his laptop), room above for hearts and confetti.
            let w = CGFloat(cg.width), h = CGFloat(cg.height), side = h * 0.78
            guard let crop = cg.cropping(to: CGRect(x: (w - side) / 2, y: h - side, width: side, height: side).integral),
                  let out = CGContext(data: nil, width: 640, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            out.interpolationQuality = .high
            out.draw(crop, in: CGRect(x: 0, y: 0, width: 640, height: 640))
            guard let final = out.makeImage(),
                  let png = NSBitmapImageRep(cgImage: final).representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(art.file))
        }
        Hero.allCases.forEach { portrait($0, to: dir) }
    }

    /// Each character standing, for the settings window: trimmed, centered, his feet near the bottom of a 320 px square.
    private static func portrait(_ who: Hero, to dir: String) {
        guard let b = Bip3D(who) else { return }
        let up = (who.build.up * 8).rounded(), size = NSSize(width: 250, height: 216 + up)
        b.layout(size: size, unit: 8, feetPad: 19, scale: 2)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = b.scene
        renderer.pointOfView = b.cameraNode
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .multisampling4X)
        var f = Bip3DFrame(pose: Pose(), act: .idle, lift: 0, walkDirX: 0, running: false, now: 1, dt: 1.0 / 60)
        f.mood = Mood3D(brows: .soft, mouth: .smile)
        for i in 0..<150 { f.now = 1 + Double(i) / 60; b.update(f) }
        let img = renderer.snapshot(atTime: 0, with: CGSize(width: size.width * 4, height: size.height * 4), antialiasingMode: .multisampling4X)
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil), let box = solid(cg),
              let out = CGContext(data: nil, width: 320, height: 320, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let k = 304 / max(box.width, box.height), w = CGFloat(cg.width) * k, h = CGFloat(cg.height) * k
        out.interpolationQuality = .high
        // Core Graphics counts from the bottom, the picture's rows from the top.
        out.draw(cg, in: CGRect(x: 160 - box.midX * k, y: 8 - (CGFloat(cg.height) - box.maxY) * k, width: w, height: h))
        guard let final = out.makeImage(), let png = NSBitmapImageRep(cgImage: final).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("hero-\(who.rawValue).png"))
    }

    /// What isn't see-through in it (his shadow on the ground is), rows counted from the top.
    private static func solid(_ cg: CGImage) -> CGRect? {
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var (x0, x1, y0, y1) = (w, -1, h, -1)
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 150 { (x0, x1, y0, y1) = (min(x0, x), max(x1, x), min(y0, y), max(y1, y)) } }
        return x1 < 0 ? nil : CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
    }
}

/// The disk image window's background (`Botsitter --dmg-background <dir>`): warm paper, one sentence in each of Bip's
/// languages, and a halo with click ripples around the only icon there, "Install Botsitter": a double-click and the
/// installer does the rest (nothing to drag).
enum DiskImageArt {
    static let size = NSSize(width: 640, height: 400)
    static let iconCenter = NSPoint(x: 320, y: 212)     // Finder coordinates: from the top left

    /// background.png (1x) and background@2x.png, for make-dmg.sh to join into one TIFF.
    static func render(to dir: String) {
        for scale in [1, 2] {
            let px = NSSize(width: size.width * CGFloat(scale), height: size.height * CGFloat(scale))
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px.width), pixelsHigh: Int(px.height),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            NSGraphicsContext.current = ctx
            ctx.cgContext.translateBy(x: 0, y: size.height)    // draw y-down, like Finder counts
            ctx.cgContext.scaleBy(x: 1, y: -1)
            draw()
            NSGraphicsContext.restoreGraphicsState()
            let name = scale == 1 ? "background.png" : "background@2x.png"
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        }
    }

    private static func draw() {
        let bounds = NSRect(origin: .zero, size: size)
        let top = NSColor(srgbRed: 1.0, green: 0.975, blue: 0.955, alpha: 1)
        let bottom = NSColor(srgbRed: 1.0, green: 0.88, blue: 0.81, alpha: 1)
        NSGradient(starting: top, ending: bottom)?.draw(in: bounds, angle: 90)

        // Soft round spots, like the installer's.
        NSColor.white.withAlphaComponent(0.7).setFill()
        for (x, y, r) in [(40.0, 50.0, 7.0), (600, 70, 5), (60, 350, 5), (585, 330, 9), (110, 210, 4), (520, 40, 4), (540, 230, 5)] {
            NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)).fill()
        }
        // A halo where the icon sits, and two click ripples at its corner: "double-click me".
        let c = iconCenter
        let halo = NSGradient(colors: [NSColor.white.withAlphaComponent(0.9), NSColor.white.withAlphaComponent(0)])
        halo?.draw(fromCenter: c, radius: 0, toCenter: c, radius: 118, options: [])
        let tap = NSPoint(x: c.x + 46, y: c.y + 30)
        for (i, r) in [CGFloat(13), 22].enumerated() {
            let ring = NSBezierPath()
            ring.appendArc(withCenter: tap, radius: r, startAngle: -60, endAngle: 150)
            ring.lineWidth = 3
            ring.lineCapStyle = .round
            Palette.body.withAlphaComponent(i == 0 ? 0.85 : 0.45).setStroke()
            ring.stroke()
        }

        // The two sentences: Bip's languages, English first like the README.
        func centered(_ s: String, _ font: NSFont, _ color: NSColor, y: CGFloat) {
            let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
            let w = a.size().width
            // Text draws upside down in the flipped transform: flip it back around its own baseline.
            NSGraphicsContext.saveGraphicsState()
            let t = NSAffineTransform()
            t.translateX(by: 0, yBy: y)
            t.scaleX(by: 1, yBy: -1)
            t.concat()
            a.draw(at: NSPoint(x: (size.width - w) / 2, y: 0))
            NSGraphicsContext.restoreGraphicsState()
        }
        let ink = NSColor(srgbRed: 0.24, green: 0.16, blue: 0.13, alpha: 1)
        centered("Double-click to install me", SetupStyle.rounded(26, .bold), ink, y: 78)
        centered("Double-clique pour m'installer", SetupStyle.rounded(15, .medium), ink.withAlphaComponent(0.55), y: 104)

        // A little heart beside the icon.
        let h = NSPoint(x: c.x - 74, y: c.y - 46)
        let heart = NSBezierPath()
        let r: CGFloat = 6
        heart.move(to: NSPoint(x: h.x, y: h.y + r * 1.6))
        heart.curve(to: NSPoint(x: h.x - r * 1.7, y: h.y - r * 0.2), controlPoint1: NSPoint(x: h.x - r * 0.6, y: h.y + r),
                    controlPoint2: NSPoint(x: h.x - r * 1.7, y: h.y + r * 0.6))
        heart.appendArc(withCenter: NSPoint(x: h.x - r * 0.85, y: h.y - r * 0.35), radius: r * 0.87, startAngle: 190, endAngle: 360)
        heart.appendArc(withCenter: NSPoint(x: h.x + r * 0.85, y: h.y - r * 0.35), radius: r * 0.87, startAngle: 180, endAngle: 350)
        heart.curve(to: NSPoint(x: h.x, y: h.y + r * 1.6), controlPoint1: NSPoint(x: h.x + r * 1.7, y: h.y + r * 0.6),
                    controlPoint2: NSPoint(x: h.x + r * 0.6, y: h.y + r))
        Palette.heart.setFill()
        heart.fill()

        // Below the icon: what happens then.
        let small = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        centered("I'll take you through the rest  ·  Je m'occupe du reste, pas à pas", small, ink.withAlphaComponent(0.45), y: 352)
    }
}
