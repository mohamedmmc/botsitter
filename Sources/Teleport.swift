import AppKit
import SceneKit

/// His way into the notch, and back: he squashes a little, a thin line of light rises from his feet to his head and
/// takes him with it, then one short flash. At the other end, the same backwards. Under a second in all.
///
/// The blue on his body is worked out by the graphics card, in his own materials. The line and the flash are two
/// pictures drawn once, moved by Core Animation: nothing else is computed for them.
enum Teleport {
    static let blue = NSColor(srgbRed: 0.16, green: 0.52, blue: 1.0, alpha: 1)
    static let core = NSColor(srgbRed: 0.80, green: 0.95, blue: 1.0, alpha: 1)

    /// From under his front feet to over his head, in points above the ground, for a grid unit of 1.
    static func reach(_ build: Build) -> ClosedRange<CGFloat> { -0.9...(9.35 + build.up) }

    // MARK: The light on him

    /// Added to all he is made of while it lasts: gone under the line, and blue just above it, as if it lit him.
    /// Heights are the camera's, so the cut is level on screen.
    static let shader = """
        #pragma arguments
        float line;
        #pragma body
        {
            float above = _surface.position.y - line;
            if (above < 0.0) { discard_fragment(); }
            float lit = exp(-above * 6.0), edge = exp(-above * 34.0);
            float3 blue = float3(0.035, 0.27, 1.0), core = float3(0.60, 0.90, 1.0);
            _output.color.rgb = mix(_output.color.rgb, blue * (0.75 + 0.9 * _output.color.r), 0.95 * lit * _output.color.a);
            _output.color.rgb = mix(_output.color.rgb, core * _output.color.a, 0.9 * edge);
        }
        """

    /// Every material he is made of, the ground's aside.
    static func materials(_ n: SCNNode, except ground: [SCNNode]) -> [SCNMaterial] {
        if ground.contains(where: { $0 === n }) { return [] }
        return (n.geometry?.materials ?? []) + n.childNodes.flatMap { materials($0, except: ground) }
    }

    // MARK: The two pictures

    /// The line: a hair of near-white light, thinner towards its ends, in a soft blue glow. `size` in points.
    static let lineSize = NSSize(width: 168, height: 44)
    static func line(scale: CGFloat) -> CGImage? {
        picture(lineSize, scale) { x, y in
            let u = abs(x) / (lineSize.width / 2), taper = max(0, 1 - pow(u, 2.4))
            let core = exp(-pow(y / (0.75 * taper + 0.05), 2)) * taper
            let near = exp(-pow(y / 2.6, 2)) * pow(taper, 1.5)
            let far = exp(-pow(y / 8.5, 2)) * pow(taper, 2.2)
            return (core, min(1, 0.85 * near + 0.34 * far))
        }
    }

    /// The flash: a small round of light and a short streak through it.
    static let flashSize = NSSize(width: 150, height: 90)
    static func flash(scale: CGFloat) -> CGImage? {
        picture(flashSize, scale) { x, y in
            let r = hypot(x, y)
            let streak = exp(-pow(y / 0.9, 2)) * exp(-pow(x / 30, 2)), up = exp(-pow(x / 0.8, 2)) * exp(-pow(y / 9, 2))
            let core = min(1, exp(-pow(r / 4.2, 2)) * 1.3 + streak + 0.7 * up)
            let halo = 0.75 * exp(-pow(r / 10, 2)) + 0.30 * exp(-pow(r / 24, 2)) + 0.6 * exp(-pow(y / 3, 2)) * exp(-pow(x / 36, 2))
            return (core, min(1, halo))
        }
    }

    /// Light over whatever is behind: `paint` gives, at a point from the middle, how much near-white and how much blue.
    private static func picture(_ size: NSSize, _ scale: CGFloat, _ paint: (CGFloat, CGFloat) -> (CGFloat, CGFloat)) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        func rgb(_ c: NSColor) -> [CGFloat] { [c.redComponent, c.greenComponent, c.blueComponent] }
        let white = rgb(core), blue = rgb(Self.blue)
        for j in 0..<h {
            for i in 0..<w {
                let (c, b) = paint((CGFloat(i) + 0.5) / scale - size.width / 2, (CGFloat(j) + 0.5) / scale - size.height / 2)
                let a = c + b * (1 - c)
                for k in 0..<3 { px[(j * w + i) * 4 + k] = UInt8(min(255, (white[k] * c + blue[k] * b * (1 - c)) * 255)) }
                px[(j * w + i) * 4 + 3] = UInt8(min(255, a * 255))
            }
        }
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        return c.makeImage()
    }

    // MARK: Stills, to choose the look

    /// `Botsitter --teleport out.png [white|dark]`: four moments, drawn by his real 3D.
    static func sheet(to path: String, _ who: Hero, _ paper: String?) {
        guard let b = Bip3D(who) else { return }
        let unit: CGFloat = 8, pad: CGFloat = 19, k: CGFloat = 4, area = NSSize(width: 250, height: 216 + (who.build.up * unit).rounded())
        b.layout(size: area, unit: unit, feetPad: pad, scale: 2)
        var dressed = Set<ObjectIdentifier>()
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = b.scene
        renderer.pointOfView = b.cameraNode
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .multisampling4X)
        let span = reach(who.build), ppu = 9.6 * unit

        /// Him at one moment: the line's way up (0 feet, 1 head), how squashed.
        func him(_ s: CGFloat, prep: CGFloat, _ eyes: EyeStyle, _ look: CGFloat) -> CGImage? {
            var p = Pose()
            p.eyes = eyes
            p.lookY = look
            var f = Bip3DFrame(pose: p, act: .wave, lift: 0, walkDirX: 0, running: false, now: 1, dt: 1.0 / 60)
            f.prep = prep
            f.mood = Mood3D(brows: .soft, mouth: .smile)
            for i in 0..<120 { f.now = 1 + Double(i) / 60; b.update(f) }
            let y = (span.lowerBound + (span.upperBound - span.lowerBound) * s) * unit / ppu
            // From the ground to the middle of what the camera sees.
            b.groundNodes.forEach { $0.opacity = max(0, 1 - s * 4) }
            // Now, not before: the others put on and take off parts as they move.
            for m in materials(b.scene.rootNode, except: b.groundNodes) {
                if dressed.insert(ObjectIdentifier(m)).inserted {
                    var own = m.shaderModifiers ?? [:]
                    own[.fragment] = shader.replacingOccurrences(of: "#pragma body\n", with: "#pragma body\n" + (own[.fragment] ?? "") + "\n")
                    m.shaderModifiers = own
                }
                m.setValue(Float(y - (area.height / 2 - pad) / ppu), forKey: "line")
            }
            return renderer.snapshot(atTime: 0, with: CGSize(width: area.width * k, height: area.height * k), antialiasingMode: .multisampling4X)
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        let lineArt = line(scale: k), flashArt = flash(scale: k)
        let panel = NSSize(width: 250, height: 176), gap: CGFloat = 14, foot: CGFloat = 30
        let full = NSSize(width: (panel.width * 2 + gap * 3) * k / 2, height: ((panel.height + foot) * 2 + gap * 3) * k / 2)
        let sheet = NSImage(size: full)
        sheet.lockFocus()
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: k / 2, y: k / 2)
        NSColor(srgbRed: 0.10, green: 0.10, blue: 0.09, alpha: 1).setFill()
        NSRect(origin: .zero, size: full).fill()

        func wallpaper(_ r: NSRect) {
            switch paper {
            case "white": NSColor.white.setFill(); r.fill()
            case "dark": NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1).setFill(); r.fill()
            default:
                NSGradient(colors: [NSColor(srgbRed: 0.38, green: 0.48, blue: 0.73, alpha: 1), NSColor(srgbRed: 0.80, green: 0.61, blue: 0.66, alpha: 1),
                                    NSColor(srgbRed: 0.95, green: 0.78, blue: 0.62, alpha: 1)])?.draw(in: r, angle: -20)
            }
        }
        /// Him with his feet at `feet`, `z` times his size, gone under the line.
        func draw(_ cg: CGImage?, feet: NSPoint, _ z: CGFloat, line s: CGFloat?, flash: CGFloat = 0, glow: CGFloat = 1) {
            let o = NSPoint(x: feet.x - area.width / 2 * z, y: feet.y - pad * z)
            let cut = feet.y + (span.lowerBound + (span.upperBound - span.lowerBound) * (s ?? 0)) * unit * z
            if let cg {
                ctx.saveGState()
                ctx.draw(cg, in: CGRect(x: o.x, y: o.y, width: area.width * z, height: area.height * z))
                ctx.restoreGState()
            }
            if s != nil, let lineArt {
                ctx.saveGState()
                ctx.setAlpha(glow)
                ctx.draw(lineArt, in: CGRect(x: feet.x - lineSize.width / 2 * z, y: cut - lineSize.height / 2 * z, width: lineSize.width * z, height: lineSize.height * z))
                ctx.restoreGState()
            }
            if flash > 0, let flashArt {
                let w = flashSize.width * z * flash, h = flashSize.height * z * flash
                ctx.draw(flashArt, in: CGRect(x: feet.x - w / 2, y: feet.y + span.upperBound * unit * z - h / 2, width: w, height: h))
            }
        }
        let titles = [("1", "Il se tasse", "la ligne s'allume"), ("2", "Elle monte", "et l'emporte, pieds d'abord"),
                      ("3", "Un éclat", "très court, et il n'est plus là"), ("4", "Dans l'encoche", "pareil, à l'envers")]
        for (n, t) in titles.enumerated() {
            let r = NSRect(x: gap + CGFloat(n % 2) * (panel.width + gap), y: gap / 2 + foot + CGFloat(1 - n / 2) * (panel.height + foot + gap), width: panel.width, height: panel.height)
            ctx.saveGState()
            NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12).addClip()
            wallpaper(r)
            let feet = NSPoint(x: r.midX, y: r.minY + 42)
            switch n {
            case 0: draw(him(0.02, prep: 1, .open, 0.8), feet: feet, 1, line: 0.02)
            case 1: draw(him(0.46, prep: 0, .happy, 0), feet: feet, 1, line: 0.46)
            case 2: draw(nil, feet: feet, 1, line: nil, flash: 1)
            default:
                // Twice as close: he is only 24 points high there.
                let bar = NSRect(x: r.minX, y: r.maxY - 64, width: r.width, height: 64)
                NSColor(white: 1, alpha: 0.22).setFill()
                bar.fill()
                let ear = NSRect(x: r.minX + 40, y: r.maxY - 64, width: r.width, height: 120)
                NSColor.black.setFill()
                NSBezierPath(roundedRect: ear, xRadius: 20, yRadius: 20).fill()
                NSColor(srgbRed: 0.07, green: 0.08, blue: 0.17, alpha: 1).setFill()
                NSBezierPath(ovalIn: NSRect(x: ear.minX + 188, y: bar.midY - 6, width: 12, height: 12)).fill()
                NSBezierPath(roundedRect: ear, xRadius: 20, yRadius: 20).addClip()
                draw(him(0.42, prep: 0, .happy, 0), feet: NSPoint(x: ear.minX + 52, y: bar.minY + 11), 0.58, line: 0.42)
            }
            ctx.restoreGState()
            let at = NSPoint(x: r.minX + 4, y: r.minY - 24)
            let s = NSMutableAttributedString(string: t.0 + "  ", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: Palette.body])
            s.append(NSAttributedString(string: t.1 + "  ", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white]))
            s.append(NSAttributedString(string: t.2, attributes: [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: NSColor(white: 1, alpha: 0.55)]))
            s.draw(at: at)
        }
        sheet.unlockFocus()
        if let tiff = sheet.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}
