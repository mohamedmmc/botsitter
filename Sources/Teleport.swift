import AppKit
import Metal
import QuartzCore

/// His way into the notch, and back: he squashes a little, a thin line of light rises from his feet to his head and
/// takes him with it, then one short flash. At the other end, the same backwards. Under a second in all.
///
/// Nothing is worked out frame by frame: one picture of him as he stands (`Bip3D.still`, or his sprite), the same one lit
/// in blue, and Core Animation moves the edge between them. The window server plays it, at the screen's own pace, while
/// Botsitter does nothing at all.
enum Teleport {
    static let blue = NSColor(srgbRed: 0.16, green: 0.52, blue: 1.0, alpha: 1)
    static let core = NSColor(srgbRed: 0.80, green: 0.95, blue: 1.0, alpha: 1)

    /// He squashes, the line crosses him, the flash dies out; then he settles where he arrives.
    static let squash = 0.12, sweep = 0.30, flash = 0.18, settle = 0.14

    /// From under his front feet to over his head, in grid units above the ground.
    static func reach(_ build: Build) -> ClosedRange<CGFloat> { -0.9...(9.35 + build.up) }

    // MARK: Him, in pictures

    /// Him as he stands, on the screen, and the same in the light of the line: blue close to it, near white on its edge.
    struct Still {
        let him: CGImage, lit: CGImage, edge: CGImage
        let floor: CGImage?         // his shadows
        let frame: CGRect           // on the screen
        let feet: CGPoint           // on the screen: his middle, on the ground
        let unit: CGFloat
        let build: Build

        /// `pixels`: BGRA, premultiplied, rows from the top.
        init?(_ pixels: [UInt8], _ w: Int, _ h: Int, floor: CGImage?, frame: CGRect, feet: CGPoint, unit: CGFloat, build: Build) {
            var lit = pixels, edge = pixels
            // Mixed as light is, not as sRGB writes it: his own shades still show under the blue.
            func out(_ v: Float) -> UInt8 { UInt8(max(0, min(255, (v <= 0.0031308 ? 12.92 * v : 1.055 * powf(v, 1 / 2.4) - 0.055) * 255))) }
            let light = (0..<256).map { v -> Float in let c = Float(v) / 255; return c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
            let shade = (0..<256).map { v -> (UInt8, UInt8, UInt8) in      // of how red he is there
                let k = 0.75 + 0.9 * light[v]
                return (out(1.0 * k), out(0.27 * k), out(0.035 * k))
            }
            let white = (out(1.0), out(0.90), out(0.60))
            for i in stride(from: 0, to: w * h * 4, by: 4) {
                let a = Int(pixels[i + 3])
                guard a > 0 else { continue }
                let c = shade[Int(pixels[i + 2])]
                (lit[i], lit[i + 1], lit[i + 2]) = (UInt8(Int(c.0) * a / 255), UInt8(Int(c.1) * a / 255), UInt8(Int(c.2) * a / 255))
                (edge[i], edge[i + 1], edge[i + 2]) = (UInt8(Int(white.0) * a / 255), UInt8(Int(white.1) * a / 255), UInt8(Int(white.2) * a / 255))
            }
            guard let him = Teleport.image(pixels, w, h), let blue = Teleport.image(lit, w, h), let core = Teleport.image(edge, w, h) else { return nil }
            (self.him, self.lit, self.edge, self.floor, self.frame, self.feet, self.unit, self.build) = (him, blue, core, floor, frame, feet, unit, build)
        }

        /// From a picture already drawn (his pixel sprite).
        init?(_ img: CGImage, frame: CGRect, feet: CGPoint, unit: CGFloat, build: Build) {
            let w = img.width, h = img.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: Teleport.bgra) else { return nil }
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            self.init(px, w, h, floor: nil, frame: frame, feet: feet, unit: unit, build: build)
        }
    }

    private static let bgra = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

    static func image(_ px: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        CGDataProvider(data: Data(px) as CFData).flatMap {
            CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: bgra), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    // MARK: The line and the flash

    /// The line: a hair of near-white light, thinner towards its ends, in a soft blue glow. For a grid unit of 8.
    static let lineSize = NSSize(width: 168, height: 44)
    static let lineArt = picture(lineSize, 2) { x, y in
        let u = abs(x) / (lineSize.width / 2), taper = max(0, 1 - pow(u, 2.4))
        let core = exp(-pow(y / (0.75 * taper + 0.05), 2)) * taper
        let near = exp(-pow(y / 2.6, 2)) * pow(taper, 1.5)
        let far = exp(-pow(y / 8.5, 2)) * pow(taper, 2.2)
        return (core, min(1, 0.85 * near + 0.34 * far))
    }

    /// The flash: a small round of light and a short streak through it.
    static let flashSize = NSSize(width: 150, height: 90)
    static let flashArt = picture(flashSize, 2) { x, y in
        let r = hypot(x, y)
        let streak = exp(-pow(y / 0.9, 2)) * exp(-pow(x / 30, 2)), up = exp(-pow(x / 0.8, 2)) * exp(-pow(y / 9, 2))
        let core = min(1, exp(-pow(r / 4.2, 2)) * 1.3 + streak + 0.7 * up)
        let halo = 0.75 * exp(-pow(r / 10, 2)) + 0.30 * exp(-pow(r / 24, 2)) + 0.6 * exp(-pow(y / 3, 2)) * exp(-pow(x / 36, 2))
        return (core, min(1, halo))
    }

    /// Light over whatever is behind: `paint` gives, at a point from the middle, how much near-white and how much blue.
    private static func picture(_ size: NSSize, _ scale: CGFloat, _ paint: (CGFloat, CGFloat) -> (CGFloat, CGFloat)) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        func bgr(_ c: NSColor) -> [CGFloat] { [c.blueComponent, c.greenComponent, c.redComponent] }
        let white = bgr(core), blue = bgr(Self.blue)
        for j in 0..<h {
            for i in 0..<w {
                let (c, b) = paint((CGFloat(i) + 0.5) / scale - size.width / 2, (CGFloat(j) + 0.5) / scale - size.height / 2)
                for k in 0..<3 { px[(j * w + i) * 4 + k] = UInt8(min(255, (white[k] * c + blue[k] * b * (1 - c)) * 255)) }
                px[(j * w + i) * 4 + 3] = UInt8(min(255, (c + b * (1 - c)) * 255))
            }
        }
        return image(px, w, h)
    }

    // MARK: Played

    /// One end of the journey, as layers: him, gone under the line and blue just above it, the line, the flash.
    /// `box`: the part of the screen it takes.
    static func stage(_ s: Still, arriving: Bool, at begin: CFTimeInterval, box: CGRect) -> CALayer {
        let root = CALayer(), k = s.unit / 8, size = s.frame.size
        root.frame = CGRect(origin: .zero, size: box.size)
        let feet = CGPoint(x: s.feet.x - s.frame.minX, y: s.feet.y - s.frame.minY), span = reach(s.build)
        let low = feet.y + span.lowerBound * s.unit, high = feet.y + span.upperBound * s.unit, ppu = 9.6 * s.unit

        // He stretches towards the light as it takes him, from his feet up; everything in him follows.
        let body = CALayer()
        body.bounds = CGRect(origin: .zero, size: size)
        body.anchorPoint = CGPoint(x: feet.x / size.width, y: feet.y / size.height)
        body.position = CGPoint(x: s.feet.x - box.minX, y: s.feet.y - box.minY)
        root.addSublayer(body)

        // Leaving, the light gathers speed; arriving, the same film backwards.
        let pace = arriving ? CAMediaTimingFunction(controlPoints: 0.30, 0.45, 0.55, 1) : CAMediaTimingFunction(controlPoints: 0.45, 0, 0.70, 0.55)
        let opens = arriving ? flash * 0.45 : 0         // arriving, the flash first
        func move(_ l: CALayer, _ path: String, _ values: [Any], _ times: [Double]? = nil, from: Double = 0, for length: Double,
                  _ timing: CAMediaTimingFunction? = nil) {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            a.keyTimes = times.map { $0.map { NSNumber(value: $0) } }
            a.beginTime = begin + from
            a.duration = length
            a.timingFunction = timing
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            l.add(a, forKey: path)
        }
        func sweeps(_ l: CALayer) {
            l.position = CGPoint(x: size.width / 2, y: arriving ? low : high)
            move(l, "position.y", arriving ? [high, low] : [low, high], from: opens, for: sweep, pace)
        }
        /// A picture of him that only shows above the line, as `fade` says (nil: whole).
        func him(_ art: CGImage, _ length: CGFloat, _ fade: ((Double) -> Double)?) {
            let l = CALayer()
            l.frame = body.bounds
            l.contents = art
            l.contentsGravity = .resize
            let mask: CALayer
            if let fade {
                let g = CAGradientLayer(), stops = (0...8).map { Double($0) / 8 }
                g.startPoint = CGPoint(x: 0.5, y: 0)
                g.endPoint = CGPoint(x: 0.5, y: 1)
                g.locations = stops.map { NSNumber(value: $0) }
                g.colors = stops.map { CGColor(gray: 0, alpha: $0 == 1 ? 0 : fade($0 * Double(length / ppu))) }
                mask = g
            } else {
                mask = CALayer()
                mask.backgroundColor = CGColor(gray: 0, alpha: 1)
            }
            mask.bounds = CGRect(x: 0, y: 0, width: size.width, height: length)
            mask.anchorPoint = CGPoint(x: 0.5, y: 0)
            l.mask = mask
            body.addSublayer(l)
            sweeps(mask)
        }
        if let f = s.floor {
            let l = CALayer()
            l.frame = body.bounds
            l.contents = f
            l.opacity = arriving ? 1 : 0
            body.addSublayer(l)
            move(l, "opacity", arriving ? [0, 1] : [1, 0], from: arriving ? opens + sweep - 0.06 : 0, for: 0.14)
        }
        him(s.him, size.height * 2, nil)
        him(s.lit, 0.62 * ppu) { 0.95 * exp(-$0 * 8) }
        him(s.edge, 0.14 * ppu) { 0.9 * exp(-$0 * 34) }

        let line = CALayer()
        line.contents = lineArt
        line.bounds = CGRect(x: 0, y: 0, width: lineSize.width * k, height: lineSize.height * k)
        line.opacity = 0
        body.addSublayer(line)
        sweeps(line)
        line.position.x = feet.x
        move(line, "opacity", arriving ? [0, 1, 1, 0] : [0, 1, 1, 0], arriving ? [0, 0.15, 0.82, 1] : [0, 0.18, 0.9, 1], from: opens, for: sweep + 0.05)

        let tall: [CGFloat] = arriving ? [1.10, 1.06, 0.95, 1] : [1 / 0.94, 1.02, 1.10]
        move(body, "transform.scale.y", tall, arriving ? [0, 0.55, 0.78, 1] : [0, 0.3, 1], from: opens, for: arriving ? sweep + settle : sweep)

        let spark = CALayer()
        spark.contents = flashArt
        spark.bounds = CGRect(x: 0, y: 0, width: flashSize.width * k, height: flashSize.height * k)
        spark.position = CGPoint(x: body.position.x, y: s.feet.y - box.minY + span.upperBound * s.unit * 1.04)
        spark.opacity = 0
        root.addSublayer(spark)
        let at = arriving ? 0 : sweep - 0.04
        move(spark, "opacity", [0, 1, 0.75, 0], [0, 0.14, 0.4, 1], from: at, for: flash)
        move(spark, "transform.scale", [0.35, 1, 1.12], [0, 0.3, 1], from: at, for: flash)
        return root
    }

    /// How long each end lasts, from the line's first light.
    static let leaving = sweep + flash, arriving = flash * 0.45 + sweep + settle

    /// A window just for it, where he stands: played at once. The caller puts it away.
    static func play(_ s: Still, arriving: Bool, level: NSWindow.Level) -> BotPanel {
        let k = s.unit / 8
        let box = s.frame.union(CGRect(x: s.feet.x - lineSize.width * k / 2, y: s.feet.y, width: lineSize.width * k, height: 1)).insetBy(dx: -8, dy: -12 * k).integral
        let w = BotPanel(contentRect: box, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.configure()
        w.level = level
        let v = NSView(frame: NSRect(origin: .zero, size: box.size)), host = CALayer()
        v.layer = host
        v.wantsLayer = true
        w.contentView = v
        let root = stage(s, arriving: arriving, at: CACurrentMediaTime(), box: box)
        func sharp(_ l: CALayer) { l.contentsScale = w.backingScaleFactor; l.sublayers?.forEach(sharp) }
        sharp(root)
        host.addSublayer(root)
        w.setFrame(box, display: false)
        return w
    }

    // MARK: To check how it looks

    /// `Botsitter --teleport out.png [ronin|rivet|omega] [pixel]`: both ends, moment by moment, as the window server
    /// plays them, drawn off screen.
    static func sheet(to path: String, _ who: Hero, pixel: Bool) {
        let moments = [0.02, 0.10, 0.16, 0.22, 0.28, 0.33, 0.40], pad: CGFloat = 19
        guard let dev = MTLCreateSystemDefaultDevice(), let queue = dev.makeCommandQueue() else { return }
        let zoom: CGFloat = 2, cell = NSSize(width: 200, height: 190)
        let full = CGSize(width: cell.width * CGFloat(moments.count) * zoom, height: cell.height * 2 * zoom)
        guard let sheet = CGContext(data: nil, width: Int(full.width), height: Int(full.height), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: bgra) else { return }
        for (row, coming) in [false, true].enumerated() {
            let build = who.build, unit: CGFloat = 8, area = NSSize(width: 250, height: 190 + (build.up * 8).rounded())
            var still: Still?
            if pixel {
                var p = Pose(); p.eyes = .happy
                still = Raster.image(size: CGSize(width: 14 * unit, height: 10 * unit), scale: 2) { _ in Sprite.draw(p, at: CGPoint(x: 0, y: unit), unit: unit) }
                    .flatMap { Still($0, frame: CGRect(x: 100 - 7 * unit, y: 30, width: 14 * unit, height: 10 * unit), feet: CGPoint(x: 100, y: 30), unit: unit, build: build) }
            } else if let b = Bip3D(who) {
                b.layout(size: area, unit: unit, feetPad: pad, scale: 2)
                var p = Pose(); p.eyes = .happy
                var f = Bip3DFrame(pose: p, act: .idle, lift: 0, walkDirX: 0, running: false, now: 1, dt: 1.0 / 60)
                f.mood = Mood3D(brows: .soft, mouth: .smile)
                for i in 0..<60 { f.now = 1 + Double(i) / 60; f.prep = coming ? 0 : 1; b.update(f) }
                _ = b.still()           // the first one comes without its body: its shaders were not ready
                Thread.sleep(forTimeInterval: 0.5)
                still = b.picture(feet: CGPoint(x: 100, y: 30), area: area, feetPad: pad, unit: unit)
            }
            guard let still else { return }
            let box = CGRect(origin: .zero, size: cell), begin = CACurrentMediaTime() + 1
            let root = stage(still, arriving: coming, at: begin, box: box)
            root.transform = CATransform3DMakeScale(zoom, zoom, 1)
            root.frame.origin = .zero
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(cell.width * zoom), height: Int(cell.height * zoom), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .shared
            guard let tex = dev.makeTexture(descriptor: d) else { return }
            let host = CALayer()
            host.frame = CGRect(x: 0, y: 0, width: cell.width * zoom, height: cell.height * zoom)
            host.addSublayer(root)
            let r = CARenderer(mtlTexture: tex, options: [kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, kCARendererMetalCommandQueue: queue])
            r.layer = host
            r.bounds = host.frame
            CATransaction.flush()
            for (n, t) in moments.enumerated() {
                let pd = MTLRenderPassDescriptor()
                pd.colorAttachments[0].texture = tex
                pd.colorAttachments[0].loadAction = .clear
                pd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                pd.colorAttachments[0].storeAction = .store
                if let cb = queue.makeCommandBuffer() { cb.makeRenderCommandEncoder(descriptor: pd)?.endEncoding(); cb.commit(); cb.waitUntilCompleted() }
                r.beginFrame(atTime: begin + t, timeStamp: nil)
                r.addUpdate(r.bounds)
                r.render()
                r.endFrame()
                if let cb = queue.makeCommandBuffer() { cb.commit(); cb.waitUntilCompleted() }
                var px = [UInt8](repeating: 0, count: tex.width * tex.height * 4)
                tex.getBytes(&px, bytesPerRow: tex.width * 4, from: MTLRegionMake2D(0, 0, tex.width, tex.height), mipmapLevel: 0)
                let at = CGRect(x: CGFloat(n) * cell.width * zoom, y: CGFloat(1 - row) * cell.height * zoom, width: cell.width * zoom, height: cell.height * zoom)
                sheet.setFillColor(n % 2 == 0 ? CGColor(red: 0.72, green: 0.60, blue: 0.70, alpha: 1) : CGColor(red: 0.55, green: 0.57, blue: 0.75, alpha: 1))
                sheet.fill(at)
                guard let img = image(px, tex.width, tex.height) else { continue }
                sheet.saveGState()                  // its rows run from the bottom
                sheet.translateBy(x: 0, y: at.minY + at.maxY)
                sheet.scaleBy(x: 1, y: -1)
                sheet.draw(img, in: at)
                sheet.restoreGState()
            }
        }
        if let img = sheet.makeImage() { try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)) }
    }
}

extension Bip3D {
    /// Him as he stands, ready to be teleported: `area`, `feetPad` as he was laid out, his feet at `feet` on the screen.
    func picture(feet: CGPoint, area: NSSize, feetPad: CGFloat, unit: CGFloat) -> Teleport.Still? {
        guard let a = still() else { return nil }
        let floor = still(shadows: true).flatMap { Teleport.image($0.pixels, $0.width, $0.height) }
        let corner = CGPoint(x: feet.x - area.width / 2, y: feet.y - feetPad)
        return Teleport.Still(a.pixels, a.width, a.height, floor: floor, frame: a.frame.offsetBy(dx: corner.x, dy: corner.y), feet: feet, unit: unit, build: hero.build)
    }
}
