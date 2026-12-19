import AppKit

enum EyeStyle: Hashable { case open, closed, happy, sleepy, wide, focused }

/// Everything needed to draw one frame of Bip.
struct Pose: Hashable {
    var legs = 0              // 0 standing · 1/2 walking steps · 3 dangling
    var crouch = false        // sitting (sleep, code)
    var eyes: EyeStyle = .open
    var lookX: CGFloat = 0    // -1 … 1
    var lookY: CGFloat = 0    // -1 … 1, positive = down
    var leftArm: CGFloat = 0  // vertical offset in grid units, negative = up
    var rightArm: CGFloat = 0
    var blush = false
    var laptop = false
}

enum Palette {
    static let body = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)   // #D97757
    static let eye = NSColor(srgbRed: 0.10, green: 0.08, blue: 0.08, alpha: 1)
    static let blush = NSColor(srgbRed: 0.97, green: 0.60, blue: 0.60, alpha: 1)
    static let ink = NSColor(srgbRed: 0.12, green: 0.11, blue: 0.10, alpha: 1)
    static let laptopEdge = NSColor(srgbRed: 0.42, green: 0.44, blue: 0.50, alpha: 1)
    static let laptopBack = NSColor(srgbRed: 0.80, green: 0.82, blue: 0.86, alpha: 1)
    static let heart = NSColor(srgbRed: 0.93, green: 0.29, blue: 0.40, alpha: 1)
    static let note = NSColor(srgbRed: 0.42, green: 0.36, blue: 0.90, alpha: 1)
    static let code = NSColor(srgbRed: 0.16, green: 0.62, blue: 0.38, alpha: 1)
}

/// Pixel-art drawing. Grid is 14 × 9 units, drawn in a flipped (y-down) context.
///
///     ..##########..   body  cols 2-11, rows 0-6
///     ..##E####E##..   eyes  cols 4 and 9, rows 1-2
///     ..##E####E##..
///     ##############   arms  cols 0-1 and 12-13, rows 3-4
///     ##############
///     ..##########..
///     ..##########..
///     ...#.#..#.#...   legs  cols 3, 5, 8, 10, rows 7-8
///     ...#.#..#.#...
enum Sprite {
    static func draw(_ p: Pose, at o: CGPoint, unit u: CGFloat, template: Bool = false, snap: Bool = true) {
        func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor, cutout: Bool = false) {
            var x0 = o.x + x * u, y0 = o.y + y * u
            var x1 = o.x + (x + w) * u, y1 = o.y + (y + h) * u
            if snap { x0.round(); y0.round(); x1.round(); y1.round() }
            let r = NSRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            if template {
                if cutout { r.fill(using: .clear) } else { NSColor.black.setFill(); r.fill() }
            } else {
                c.setFill(); r.fill()
            }
        }
        let body = Palette.body, eye = Palette.eye
        let by: CGFloat = p.crouch ? 1 : 0

        // Legs
        let legXs: [CGFloat] = [3, 5, 8, 10]
        for (i, lx) in legXs.enumerated() {
            if p.crouch { fill(lx, 8, 1, 1, body); continue }
            var h: CGFloat = 2, dx: CGFloat = 0
            switch p.legs {
            case 1: if i % 2 == 0 { h = 1 }
            case 2: if i % 2 == 1 { h = 1 }
            case 3: dx = i == 0 ? -0.5 : (i == 3 ? 0.5 : 0)
            default: break
            }
            fill(lx + dx, 7, 1, h, body)
        }

        // Arms + body
        fill(0, 3 + by + p.leftArm, 2, 2, body)
        fill(12, 3 + by + p.rightArm, 2, 2, body)
        // Raised arms get a little "hand" sticking up.
        if p.leftArm <= -2 { fill(0, 2 + by + p.leftArm, 1, 1, body) }
        if p.rightArm <= -2 { fill(13, 2 + by + p.rightArm, 1, 1, body) }
        fill(2, by, 10, 7, body)

        // Eyes
        let dx = max(-1, min(1, p.lookX)) * 0.5
        let dy = max(-1, min(1, p.lookY)) * 0.5
        for ex: CGFloat in [4, 9] {
            let x = ex + dx, y = 1 + by + dy
            switch p.eyes {
            case .open:   fill(x, y, 1, 2, eye, cutout: true)
            case .wide:   fill(x - 0.25, y - 0.25, 1.5, 2.5, eye, cutout: true)
            case .sleepy: fill(x, y + 1, 1, 1, eye, cutout: true)
            case .focused: fill(x - 0.25, y + 0.75, 1.5, 1, eye, cutout: true)     // narrowed: reading closely
            case .closed: fill(x - 0.25, y + 1.25, 1.5, 0.5, eye, cutout: true)
            case .happy:
                fill(x, y + 0.5, 1, 0.5, eye, cutout: true)
                fill(x - 0.5, y + 1, 0.5, 1, eye, cutout: true)
                fill(x + 1, y + 1, 0.5, 1, eye, cutout: true)
            }
        }
        if template { return }

        if p.blush {
            fill(2.5, 3.5 + by, 1, 0.5, Palette.blush)
            fill(10.5, 3.5 + by, 1, 0.5, Palette.blush)
        }

        if p.laptop {
            fill(3.25, 4.5, 7.5, 3.75, Palette.laptopEdge)
            fill(3.5, 4.75, 7, 3.25, Palette.laptopBack)
            fill(6.5, 5.9, 1, 1, body)                 // little logo
            fill(2.5, 8.25, 9, 0.5, Palette.laptopEdge)
        }
    }

    static func shadow(centerX: CGFloat, y: CGFloat, unit u: CGFloat, lift: CGFloat) {
        let k = max(0.4, 1 - lift / (7 * u))
        let w = 11 * u * k, h = max(2, 1.1 * u * k)
        NSColor(white: 0, alpha: 0.18 * k).setFill()
        NSBezierPath(ovalIn: NSRect(x: centerX - w / 2, y: y - h / 2, width: w, height: h)).fill()
    }

    private static let heartMap = [
        ".XX.XX.",
        "XXXXXXX",
        "XXXXXXX",
        ".XXXXX.",
        "..XXX..",
        "...X...",
    ]

    static func heart(at c: CGPoint, pixel px: CGFloat, alpha: CGFloat) {
        Palette.heart.withAlphaComponent(alpha).setFill()
        for (j, row) in heartMap.enumerated() {
            for (i, ch) in row.enumerated() where ch == "X" {
                NSRect(x: (c.x + (CGFloat(i) - 3.5) * px).rounded(),
                       y: (c.y + (CGFloat(j) - 3) * px).rounded(),
                       width: px, height: px).fill()
            }
        }
    }

    /// A character with a white outline so it reads on any wallpaper.
    static func glyph(_ s: String, center c: CGPoint, size: CGFloat, color: NSColor, alpha: CGFloat) {
        guard alpha > 0.01, let cg = NSGraphicsContext.current?.cgContext else { return }
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .heavy)
        let outline = NSAttributedString(string: s, attributes: [.font: font, .strokeColor: NSColor.white, .strokeWidth: 22.0])
        let fill = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        let sz = fill.size()
        let o = NSPoint(x: c.x - sz.width / 2, y: c.y - sz.height / 2)
        cg.saveGState(); cg.setAlpha(alpha); cg.beginTransparencyLayer(auxiliaryInfo: nil)
        outline.draw(at: o)
        fill.draw(at: o)
        cg.endTransparencyLayer(); cg.restoreGState()
    }

    private static func bubbleLayout(_ text: String, maxTextWidth: CGFloat) -> (NSAttributedString, CGFloat, CGFloat) {
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byWordWrapping
        let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: Palette.ink, .paragraphStyle: para])
        let tr = s.boundingRect(with: NSSize(width: maxTextWidth, height: 400), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return (s, ceil(tr.width) + 1, ceil(tr.height))
    }

    /// Pixel-style speech bubble whose tail points down at (anchorX, bottom).
    static func bubble(_ text: String, anchorX: CGFloat, bottom: CGFloat, alpha: CGFloat, in bounds: NSRect, maxTextWidth: CGFloat) {
        guard alpha > 0.01, let cg = NSGraphicsContext.current?.cgContext else { return }
        let (s, tw, th) = bubbleLayout(text, maxTextWidth: maxTextWidth)
        let b: CGFloat = 2
        let bw = tw + 16, bh = th + 10
        let bx = min(max((anchorX - bw / 2).rounded(), bounds.minX), bounds.maxX - bw)
        let by = (bottom - 3 * b - bh).rounded()
        let ax = min(max(anchorX.rounded(), bx + 4 * b), bx + bw - 4 * b)

        cg.saveGState(); cg.setAlpha(alpha); cg.beginTransparencyLayer(auxiliaryInfo: nil)
        Palette.ink.setFill()
        NSRect(x: bx + b, y: by, width: bw - 2 * b, height: bh).fill()
        NSRect(x: bx, y: by + b, width: bw, height: bh - 2 * b).fill()
        NSRect(x: ax - 3 * b, y: by + bh, width: 6 * b, height: b).fill()
        NSRect(x: ax - 2 * b, y: by + bh + b, width: 4 * b, height: b).fill()
        NSRect(x: ax - b, y: by + bh + 2 * b, width: 2 * b, height: b).fill()
        NSColor.white.setFill()
        NSRect(x: bx + b, y: by + b, width: bw - 2 * b, height: bh - 2 * b).fill()
        NSRect(x: ax - 2 * b, y: by + bh - b, width: 4 * b, height: 2 * b).fill()
        NSRect(x: ax - b, y: by + bh + b, width: 2 * b, height: b).fill()
        s.draw(with: NSRect(x: bx + 8, y: by + 5, width: tw, height: th), options: [.usesLineFragmentOrigin, .usesFontLeading])
        cg.endTransparencyLayer(); cg.restoreGState()
    }

    // MARK: Cached images (drawn once, then reused by Core Animation layers)

    static func bubbleImage(_ text: String, maxTextWidth: CGFloat, scale: CGFloat) -> (CGImage, CGSize)? {
        let (_, tw, th) = bubbleLayout(text, maxTextWidth: maxTextWidth)
        let size = CGSize(width: tw + 16, height: th + 10 + 6)
        guard let img = Raster.image(size: size, scale: scale, { r in
            bubble(text, anchorX: r.midX, bottom: r.maxY, alpha: 1, in: r, maxTextWidth: maxTextWidth)
        }) else { return nil }
        return (img, size)
    }

    static func glyphImage(_ s: String, size: CGFloat, color: NSColor, scale: CGFloat) -> (CGImage, CGSize)? {
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .heavy)
        let sz = NSAttributedString(string: s, attributes: [.font: font]).size()
        let box = CGSize(width: ceil(sz.width) + 6, height: ceil(sz.height) + 6)
        guard let img = Raster.image(size: box, scale: scale, { r in
            glyph(s, center: CGPoint(x: r.midX, y: r.midY), size: size, color: color, alpha: 1)
        }) else { return nil }
        return (img, box)
    }

    static func heartImage(pixel px: CGFloat, scale: CGFloat) -> (CGImage, CGSize)? {
        let box = CGSize(width: 7 * px, height: 6 * px)
        guard let img = Raster.image(size: box, scale: scale, { _ in
            heart(at: CGPoint(x: 3.5 * px, y: 3 * px), pixel: px, alpha: 1)
        }) else { return nil }
        return (img, box)
    }

    /// Menu bar icon (template image: follows light/dark mode).
    static func statusIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 22, height: 16), flipped: true) { _ in
            Sprite.draw(Pose(), at: CGPoint(x: 0.5, y: 1.5), unit: 1.5, template: true, snap: false)
            return true
        }
        img.isTemplate = true
        return img
    }
}

enum Raster {
    /// Draws with a flipped (y-down) AppKit context and returns an upright image.
    static func image(size: CGSize, scale: CGFloat, _ draw: (NSRect) -> Void) -> CGImage? {
        let pw = max(1, Int((size.width * scale).rounded(.up))), ph = max(1, Int((size.height * scale).rounded(.up)))
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw(NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}

/// The last images drawn, by key, up to `capacity`: a hit marks the image as just used, a new one past
/// `capacity` drops the one unused for longest. Looked up only when what is shown changes, filled only after a
/// drawing: the scan for the oldest (a few dozen entries) costs nothing next to the drawing it follows.
struct RecentImages<Key: Hashable> {
    let capacity: Int
    private var items: [Key: (image: CGImage, used: Int)] = [:]
    private var clock = 0

    init(capacity: Int) { self.capacity = capacity }

    var count: Int { items.count }

    mutating func image(_ k: Key) -> CGImage? {
        guard let i = items[k] else { return nil }
        clock += 1
        items[k] = (i.image, clock)
        return i.image
    }

    mutating func keep(_ img: CGImage, for k: Key) {
        if items[k] == nil, items.count >= capacity, let oldest = items.min(by: { $0.value.used < $1.value.used })?.key {
            items[oldest] = nil
        }
        clock += 1
        items[k] = (img, clock)
    }

    mutating func removeAll() { items.removeAll() }
}

extension Pose {
    /// Pixel style at the laptop, by Claude's tool (see `Bot.pixelVersion`; `Bot.updatePose` sets the gaze). The
    /// grid has no head to tilt and no depth to lean in: each tool gets its own outline instead. Typing
    /// (`edit`) stays as it is: hunched over the keys, hands tapping.
    /// - read: hunched over the screen, chin in one hand, eyes narrowed, jumping along the lines;
    /// - run: sat back, hands behind his head, watching the command run;
    /// - web: sat up, eyes wide, looking over the page, a hand up as if he had found something.
    mutating func pixelWork(_ work: Bot.ClaudeTool) {
        let plain = eyes == .open || eyes == .wide          // not mid-blink, not happy (petted)
        switch work {
        case .read:
            crouch = true
            if plain { eyes = .focused }
            leftArm = 0.3; rightArm = -1.2
        case .run:
            crouch = false
            leftArm = -1.8; rightArm = -1.8
        case .web:
            crouch = false
            if plain { eyes = .wide }
            leftArm = 0.2; rightArm = -2
        case .edit, .other:
            break
        }
    }
}
