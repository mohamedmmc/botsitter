import AppKit
import SceneKit

/// Rivet, the little robot off a building site, stubborn: tracks, a telescreen for a head, two pincers that build for real.
final class Rivet: HeroRig {
    static let teal = 0x3DF5E0, amber = 0xFFB020, green = 0x55F07A
    private let neck = SCNNode(), bellows = SCNNode(), head = SCNNode(), aerial = SCNNode(), tray = SCNNode(), plan = SCNNode(),
        part = SCNNode(), sparks = SCNNode()
    private var crt: Glass!, lamp: Light!, gauge: [SCNNode] = [], gaugeM = sign(0x55F07A), gaugeC = 0x55F07A, shine = SCNNode(),
        tip = SCNNode(), flash = SCNNode(), waves: [SCNNode] = []
    /// Both tracks are drawn from six ready-made positions of their pads, one after the other: nothing to move by hand.
    private var pads: [SCNGeometry] = [], belts: [SCNNode] = [], wheels: [[SCNNode]] = [[], []], rolled: [CGFloat] = [0, 0],
        lastYaw: CGFloat = 0
    private struct Arm {
        let upper = SCNNode(), fore = SCNNode(), claws = [SCNNode(), SCNNode()]
        var hand = [Spring(), Spring(), Spring()], grip = Spring(x: 0.35)
    }
    private var arms = [Arm(), Arm()]
    private static let shoulder = F3(0.26, 0.45, 0.02), L1: Float = 0.25, L2: Float = 0.29
    private var rise = Spring(), nod = Spring(), turn = Spring(), tilt = Spring(), whip = Spring(), whipZ = Spring(), drawer = Spring(),
        unrolled = Spring(), tool = Spring(), scroll = Spring()
    private var typed: CGFloat = 0, lamps = 3, red = false, lit = true, hot = false, pings = false, spark: CGFloat = 0, ping: CGFloat = 0
    override var floats: Bool { false }
    override var middle: CGFloat { 0.66 }
    override var blinks: Bool { crt.blinks }
    override func eyeCorners() -> [SCNVector3] { corners(head, 0.22, 0.10, 0.33, 0.2) }

    // MARK: His screen

    private static func pane(_ h: CGFloat = 760, _ draw: @escaping (CGContext) -> Void) -> NSImage {
        picture(384, Int(h * 0.375), 0.375) { g in
            g.setFillColor(rgb(0x04161A).cgColor)
            g.fill(CGRect(x: 0, y: 0, width: 1024, height: h))
            g.setLineCap(.round)
            g.setLineJoin(.round)
            draw(g)
            g.setShadow(offset: .zero, blur: 0, color: nil)
            g.setFillColor(NSColor(white: 0, alpha: 0.3).cgColor)
            for y in stride(from: CGFloat(0), to: h, by: 30) { g.fill(CGRect(x: 0, y: y, width: 1024, height: 9)) }
        }
    }
    private static func lit(_ g: CGContext, _ c: Int) {
        g.setShadow(offset: .zero, blur: 17, color: rgb(c).cgColor)
        g.setFillColor(rgb(c).cgColor)
        g.setStrokeColor(rgb(c).cgColor)
    }
    private static func rr(_ g: CGContext, _ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ r: CGFloat) {
        g.addPath(
            CGPath(
                roundedRect: CGRect(x: x - a / 2, y: y - b / 2, width: a, height: b), cornerWidth: min(r, a / 2, b / 2),
                cornerHeight: min(r, a / 2, b / 2), transform: nil))
        g.fillPath()
    }
    /// His two square eyes; `lid` cuts their top: level, or sloping down to the middle (stubborn).
    private static func eyes(_ g: CGContext, _ c: Int, w: CGFloat = 180, h: CGFloat = 270, y: CGFloat = 400, lid: CGFloat = 0, slope: CGFloat = 0) {
        lit(g, c)
        rr(g, 300, y, w, h, 54)
        rr(g, 724, y, w, h, 54)
        g.setShadow(offset: .zero, blur: 0, color: nil)
        if h > 150 {
            g.setFillColor(rgb(blend(c, 0xFFFFFF, 0.85)).cgColor)
            rr(g, 300 - w * 0.21, y + h * 0.18, w * 0.28, h * 0.22, 22)
            rr(g, 724 - w * 0.21, y + h * 0.18, w * 0.28, h * 0.22, 22)
        }
        guard lid > 0 || slope != 0 else { return }
        g.setFillColor(rgb(0x04161A).cgColor)
        let top = y + h / 2 + 60, l = y + h / 2 - lid * h
        for s in [CGFloat(-1), 1] {
            let i = 512 + s * (212 - w / 2 - 30), o = 512 + s * (212 + w / 2 + 30)
            g.addLines(between: [
                CGPoint(x: i, y: l - slope * h), CGPoint(x: o, y: l + slope * h), CGPoint(x: o, y: top), CGPoint(x: i, y: top),
            ])
            g.fillPath()
        }
    }
    private static func arcs(_ g: CGContext, _ c: Int) {
        lit(g, c)
        g.setLineWidth(62)
        for x in [CGFloat(300), 724] {
            g.addArc(center: CGPoint(x: x, y: 330), radius: 105, startAngle: 0.12 * .pi, endAngle: 0.88 * .pi, clockwise: false)
            g.strokePath()
        }
    }
    private func pictures() {
        let T = Self.teal, A = Self.amber
        crt.add("eyes", Self.pane { Self.eyes($0, T, lid: 0.16, slope: 0.12) }, eyes: true)
        crt.add("weld", Self.pane { Self.eyes($0, A, h: 120, y: 410, slope: 0) }, eyes: true)
        crt.add("search", Self.pane { Self.eyes($0, T, w: 200, h: 300) }, eyes: true)
        crt.add(
            "round",
            Self.pane { g in
                Self.lit(g, T)
                for x in [CGFloat(300), 724] {
                    g.setLineWidth(46)
                    g.strokeEllipse(in: CGRect(x: x - 120, y: 280, width: 240, height: 240))
                    Self.rr(g, x, 400, 70, 70, 35)
                }
            }, eyes: true)
        crt.add("sulk", Self.pane { Self.eyes($0, T, h: 200, y: 380, lid: 0.45, slope: 0.16) }, eyes: true)
        crt.add("sorry", Self.pane { Self.eyes($0, T, h: 230, y: 360, lid: 0.18, slope: -0.18) }, eyes: true)
        crt.add("glad", Self.pane { Self.arcs($0, T) })
        crt.add("done", Self.pane { Self.arcs($0, Self.green) })
        crt.add(
            "check",
            Self.pane { g in
                Self.lit(g, Self.green)
                g.setLineWidth(110)
                g.addLines(between: [CGPoint(x: 290, y: 380), CGPoint(x: 450, y: 220), CGPoint(x: 750, y: 560)])
                g.strokePath()
            })
        crt.add(
            "call",
            Self.pane { g in
                Self.eyes(g, A, h: 250, y: 360)
                Self.lit(g, A)
                g.setLineWidth(46)
                g.strokeLineSegments(between: [
                    CGPoint(x: 190, y: 580), CGPoint(x: 390, y: 650), CGPoint(x: 834, y: 580), CGPoint(x: 634, y: 650),
                ])
            })
        crt.add(
            "call2",
            Self.pane { g in
                Self.lit(g, A)
                Self.rr(g, 512, 440, 130, 350, 50)
                Self.rr(g, 512, 170, 130, 120, 50)
            })
        crt.add(
            "asleep",
            Self.pane { g in
                g.setFillColor(rgb(T, 0.45).cgColor)
                label("z", 450, 220, 260, rgb(T, 0.45))
                label("z", 620, 370, 170, rgb(T, 0.3))
            })
        crt.add(
            "hearts",
            Self.pane { g in
                Self.lit(g, 0xFF5C8A)
                for x in [CGFloat(300), 724] {
                    let px: CGFloat = 40
                    for (j, row) in ["0110110", "1111111", "1111111", "0111110", "0011100", "0001000"].enumerated() {
                        for (i, c) in row.enumerated() where c == "1" {
                            g.fill(CGRect(x: x + (CGFloat(i) - 3.5) * px, y: 400 + (2 - CGFloat(j)) * px, width: px + 1, height: px + 1))
                        }
                    }
                }
            })
        crt.add(
            "dizzy",
            Self.pane { g in
                Self.lit(g, T)
                g.setLineWidth(34)
                for x in [CGFloat(300), 724] {
                    let p = (0...60).map { i -> CGPoint in
                        let a = CGFloat(i) / 60 * 5 * .pi, r = CGFloat(i) / 60 * 140
                        return CGPoint(x: x + cos(a) * r, y: 400 + sin(a) * r)
                    }
                    g.addLines(between: p)
                    g.strokePath()
                }
            })
        crt.add(
            "wink",
            Self.pane { g in
                Self.eyes(g, T, lid: 0)
                g.setFillColor(rgb(0x04161A).cgColor)
                g.fill(CGRect(x: 560, y: 200, width: 330, height: 400))
                Self.lit(g, T)
                Self.rr(g, 724, 400, 190, 60, 30)
            })
        // Eight lines of code, going round: the screen follows what he types.
        crt.add(
            "code",
            Self.pane(768) { g in
                for (i, l) in [
                    (90, 420, T), (170, 300, A), (170, 520, T), (250, 380, 0xE8FFFC), (250, 260, T), (170, 190, A), (90, 360, T),
                    (90, 600, 0xFF6A5A),
                ].enumerated() {
                    Self.lit(g, l.2)
                    Self.rr(g, CGFloat(l.0) + CGFloat(l.1) / 2, 720 - CGFloat(i) * 96, CGFloat(l.1), 50, 24)
                }
            }, around: true)
        crt.middle = 0.47
        crt.blink(like: "eyes")
    }

    // MARK: His body

    private static func paint(_ base: Int, _ chip: Int, _ seed: UInt64, stripes: Bool = false) -> NSImage {
        picture(256, 256, 0.25) { g in
            let w: CGFloat = 1024
            g.setFillColor(rgb(base).cgColor)
            g.fill(CGRect(x: 0, y: 0, width: w, height: w))
            var s = seed
            func r() -> CGFloat {
                s = s &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((s >> 33) % 10000) / 10000
            }
            if stripes {
                g.setFillColor(rgb(0x17171A).cgColor)
                for i in -3..<8 {
                    let x = CGFloat(i) * 256
                    g.addLines(between: [
                        CGPoint(x: x, y: 0), CGPoint(x: x + 128, y: 0), CGPoint(x: x + 628, y: w), CGPoint(x: x + 500, y: w),
                    ])
                    g.fillPath()
                }
            }
            for _ in 0..<500 {
                let x = r() * w, y = r() * w, a = r() * r() * 26 + 2
                g.setFillColor(rgb(0x000000, 0.05).cgColor)
                g.fillEllipse(in: CGRect(x: x, y: y, width: a * 3, height: a))
            }
            for _ in 0..<70 {
                let edge = r() < 0.75, t = r(), side = r() < 0.5, near = r() * 60, z = r() * 26 + 6
                let x = edge ? (side ? near : w - near) : t * w, y = edge ? t * w : (side ? near : w - near)
                g.setFillColor(rgb(chip).cgColor)
                let p = CGMutablePath()
                for k in 0..<9 {
                    let q = CGFloat(k) / 9 * 2 * .pi, d = z * (0.5 + r() * 0.8), pt = CGPoint(x: x + cos(q) * d, y: y + sin(q) * d)
                    if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                p.closeSubpath()
                g.addPath(p)
                g.fillPath()
            }
            g.setStrokeColor(rgb(chip, 0.6).cgColor)
            for _ in 0..<26 {
                g.setLineWidth(2 + r() * 3)
                let x = r() * w, y = r() * w
                g.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: x + r() * 160 - 80, y: y + r() * 70 - 35)])
            }
        }
    }
    private static let trackL: CGFloat = 0.2, trackR: CGFloat = 0.135, trackN = 26, trackSteps = 6
    private static var pitch: CGFloat { (4 * trackL + 2 * .pi * trackR) / CGFloat(trackN) }
    private static func padsAt(_ shift: CGFloat, _ rub: SCNMaterial) -> SCNGeometry {
        let L = trackL, r = trackR, per = 4 * L + 2 * .pi * r
        return fuse(
            (0..<trackN).map { i in
                var d = (per * CGFloat(i) / CGFloat(trackN) + shift * pitch).truncatingRemainder(dividingBy: per), p = CGPoint.zero,
                    a: CGFloat = 0
                if d < 2 * L {
                    p = CGPoint(x: -L + d, y: r)
                } else if d < 2 * L + .pi * r {
                    d -= 2 * L
                    a = -d / r
                    p = CGPoint(x: L + sin(d / r) * r, y: cos(d / r) * r)
                } else if d < 4 * L + .pi * r {
                    d -= 2 * L + .pi * r
                    p = CGPoint(x: L - d, y: -r)
                    a = .pi
                } else {
                    d -= 4 * L + .pi * r
                    a = .pi - d / r
                    p = CGPoint(x: -L - sin(d / r) * r, y: -cos(d / r) * r)
                }
                return at(box(0.036, 0.026, 0.17, 0.004, rub), p.x, p.y, 0, rz: a)
            }
        ).geometry!
    }

    override func dress() {
        light(
            studio(
                0xFFF1DC, 0x8C8578, 0x3A342E,
                [Soft(u: 0.3, v: 0.75, w: 0.14, h: 0.28, c: 0xFFFFFF), Soft(u: 0.72, v: 0.65, w: 0.08, h: 0.4, c: 0xFFE2B8)]), 1.2,
            [sun(0xFFF4E4, 900, -2.5, 4, 3.5), sun(0x9CC8FF, 350, 4, 2, -2)])
        let yel = pbr(Self.paint(0xF2B01E, 0x5A4A3C, 7), 0.45, metal: 0.1, coat: 0.25),
            haz = pbr(Self.paint(0xF2B01E, 0x5A4A3C, 11, stripes: true), 0.5), dark = pbr(0x2B2C30, 0.55, metal: 0.6),
            steel = pbr(Self.paint(0x8E9298, 0x4A4038, 5), 0.38, metal: 0.9), rub = pbr(0x18181A, 0.85)
        // tracks
        let L = Self.trackL, r = Self.trackR
        pads = (0..<Self.trackSteps).map { Self.padsAt(CGFloat($0) / CGFloat(Self.trackSteps), rub) }
        for (n, s) in [CGFloat(-1), 1].enumerated() {
            let tr = at(SCNNode(), s * 0.315, 0.148, 0, ry: .pi / 2), t = NSBezierPath()
            t.append(NSBezierPath(roundedRect: NSRect(x: -L - r, y: -r, width: 2 * (L + r), height: 2 * r), xRadius: r, yRadius: r))
            t.append(
                NSBezierPath(
                    roundedRect: NSRect(x: -L - r + 0.03, y: -r + 0.03, width: 2 * (L + r) - 0.06, height: 2 * r - 0.06), xRadius: r - 0.03,
                    yRadius: r - 0.03))
            t.windingRule = .evenOdd
            tr.addChildNode(fuse([shape(t, 0.16, 0.004, rub), at(cyl(0.06, 0.13, rub), 0, -0.04, 0, rx: .pi / 2)]))
            let pad = SCNNode(geometry: pads[0])
            belts.append(pad)
            tr.addChildNode(pad)
            for x in [-L, L] {
                let w = at(SCNNode(), x, 0, 0)
                var hub = [at(cyl(0.088, 0.13, steel), 0, 0, 0, rx: .pi / 2), at(cyl(0.04, 0.15, yel, seg: 12), 0, 0, 0, rx: .pi / 2)]
                for k in 0..<5 {
                    let q = CGFloat(k) / 5 * 2 * .pi
                    hub.append(at(cyl(0.010, 0.145, yel, seg: 6), cos(q) * 0.062, sin(q) * 0.062, 0, rx: .pi / 2))
                }
                w.addChildNode(fuse(hub))
                wheels[n].append(w)
                tr.addChildNode(w)
            }
            fig.addChildNode(tr)
            cast(0.17, 0.26, 0.64, s * 0.315, 0.148, 0)
        }
        // body: vents, gauge, bolts, mudguards
        var w: [SCNNode] = [
            at(box(0.48, 0.34, 0.46, 0.045, yel), 0, 0.36, 0), at(box(0.44, 0.1, 0.5, 0.02, dark), 0, 0.2, 0),
            at(box(0.3, 0.17, 0.02, 0.008, dark), -0.04, 0.38, 0.232), at(box(0.07, 0.09, 0.012, 0.005, haz), 0.17, 0.38, 0.23),
            at(cyl(0.05, 0.16, steel), 0, 0.55, -0.02),
        ]
        w +=
            [CGFloat(-1), 1].map { at(box(0.17, 0.022, 0.6, 0.008, haz), $0 * 0.315, 0.31, 0) }
            + (0..<4).map { at(box(0.11, 0.013, 0.012, 0.003, steel), -0.11, 0.34 + CGFloat($0) * 0.028, 0.243) }
        for x in [CGFloat(-0.205), 0.205] {
            for y in [CGFloat(0.235), 0.49] { w.append(at(cyl(0.015, 0.014, steel, seg: 6), x, y, 0.232, rx: .pi / 2)) }
        }
        for s in [CGFloat(-1), 1] { w.append(at(orb(0.055, dark), s * 0.26, 0.45, 0.02)) }
        fig.addChildNode(fuse(w))
        cast(0.47, 0.33, 0.45, 0, 0.36, 0)
        for n in 0...4 {
            let g = fuse(
                (0..<4).map { at(box(0.024, 0.075, 0.012, 0.002, $0 < n ? gaugeM : neon(0x122016)), CGFloat($0) * 0.032, 0.38, 0.244) })
            g.isHidden = true
            gauge.append(g)
            fig.addChildNode(g)
        }
        // neck: a bellows, which stretches
        bellows.position = v3(0, 0.54, -0.02)
        bellows.addChildNode(
            fuse(
                (0..<4).map { at(ring(0.056, 0.014, rub, seg: 20), 0, 0.01 + CGFloat($0) * 0.027, 0) } + [
                    at(cyl(0.05, 0.11, rub), 0, 0.055, 0)
                ]))
        fig.addChildNode(bellows)
        // the telescreen he has for a head
        neck.position = v3(0, 0.63, 0)
        fig.addChildNode(neck)
        neck.addChildNode(head)
        var h: [SCNNode] = [
            at(box(0.66, 0.44, 0.36, 0.06, yel), 0, 0.22, -0.02), at(box(0.46, 0.3, 0.16, 0.05, dark), 0, 0.22, -0.2),
            at(box(0.585, 0.375, 0.05, 0.024, dark), 0, 0.225, 0.155), at(box(0.62, 0.035, 0.07, 0.012, haz), 0, 0.447, 0.13),
            at(cyl(0.075, 0.05, steel), -0.19, 0.46, -0.08), at(cyl(0.055, 0.07, dark), -0.19, 0.47, -0.08),
        ]
        for s in [CGFloat(-1), 1] {
            h.append(at(cyl(0.085, 0.06, dark), s * 0.345, 0.22, 0, rz: .pi / 2))
            h.append(at(cyl(0.05, 0.075, steel, seg: 6), s * 0.35, 0.22, 0, rz: .pi / 2))
        }
        head.addChildNode(fuse(h))
        cast(0.64, 0.42, 0.36, 0, 0.22, -0.02, in: head)
        crt = Glass(
            sheet(sign(0), 14, 10) { u, v in
                let x = (u - 0.5) * 2, y = (0.5 - v) * 2, k: Float = 1 - 0.06 * (y * y), q: Float = 1 - 0.06 * (x * x)
                return F3(x * 0.262 * k, 0.225 + y * 0.16 * q, 0.184 + 0.034 * (1 - x * x) * (1 - y * y))
            },
            make: {
                let m = pbr(0x030406 as Any, 0.2, coat: 0.55)
                m.diffuse.contents = rgb(0x030406)
                m.emission.contents = $0
                return m
            }, slot: { $0.emission })
        pictures()
        head.addChildNode(crt.on)
        head.addChildNode(crt.off)
        shine = halo(Self.teal, 0.9, 0.62, 0.28)
        shine.position = v3(0, 0.22, 0.3)
        head.addChildNode(shine)
        // the aerial: a whip
        aerial.position = v3(0.2, 0.43, -0.08)
        head.addChildNode(aerial)
        let bulb = sign(0xFF3B2A)
        aerial.addChildNode(
            fuse([
                tube([F3(0, 0, 0), F3(0.01, 0.12, -0.01), F3(0.05, 0.23, -0.02)], 0.009, steel, ends: false),
                at(orb(0.031, bulb), 0.05, 0.24, -0.02),
            ]))
        tip = halo(0xFF3B2A, 0.3)
        tip.position = v3(0.05, 0.24, 0.03)
        aerial.addChildNode(tip)
        lamp = Light(0xFF3B2A, [bulb, tip.geometry!.firstMaterial!])
        for _ in 0..<2 {
            let m = neon(0x8FFFF2).copy() as! SCNMaterial
            m.blendMode = .alpha
            let n = ring(0.10, 0.006, m, seg: 32)
            n.position = v3(0.05, 0.24, -0.02)
            n.eulerAngles.x = .pi / 2
            n.isHidden = true
            waves.append(n)
            aerial.addChildNode(n)
        }
        // arms: jointed steel, pincers
        for i in 0..<2 {
            let a = arms[i], s: CGFloat = i == 0 ? -1 : 1
            a.upper.addChildNode(
                fuse([
                    at(cyl(0.032, CGFloat(Self.L1), steel, seg: 10), 0, CGFloat(Self.L1) / 2, 0),
                    at(orb(0.048, dark), 0, CGFloat(Self.L1), 0),
                ]))
            a.fore.addChildNode(
                fuse([
                    at(cyl(0.027, CGFloat(Self.L2), steel, seg: 10), 0, CGFloat(Self.L2) / 2, 0),
                    at(orb(0.042, dark), 0, CGFloat(Self.L2), 0),
                ]))
            for (k, c) in a.claws.enumerated() {
                let q: Float = k == 0 ? -1 : 1
                c.position = v3(0, CGFloat(Self.L2), 0)
                c.addChildNode(tube([F3(0, 0.02, 0), F3(q * 0.055, 0.065, 0), F3(q * 0.02, 0.145, 0)], 0.018, yel))
                a.fore.addChildNode(c)
            }
            fig.addChildNode(a.upper)
            fig.addChildNode(a.fore)
            for (k, v) in [s * 0.46, 0.30, 0.34].enumerated() { arms[i].hand[k].x = v }
        }
        // what he takes out to work: a keyboard in his belly, a blueprint, a piece of steel to weld
        let keys = sign(0x9FFBEF)
        var board = [box(0.40, 0.022, 0.20, 0.006, dark)]
        for r in 0..<3 {
            for c in 0..<7 {
                let m: SCNMaterial = r == 1 && c == 4 ? neon(Self.amber) : keys, kx = -0.15 + CGFloat(c) * 0.05,
                    kz = -0.05 + CGFloat(r) * 0.05
                board.append(at(box(0.036, 0.012, 0.036, 0.003, m), kx, 0.015, kz))
            }
        }
        tray.addChildNode(fuse(board))
        tray.isHidden = true
        fig.addChildNode(tray)
        let blue = sign(0xFFFFFF)
        blue.diffuse.contents = picture(192, 128, 0.5) { g in
            g.setFillColor(rgb(0x1F5FBF).cgColor)
            g.fill(CGRect(x: 0, y: 0, width: 384, height: 256))
            g.setStrokeColor(rgb(0xFFFFFF, 0.22).cgColor)
            g.setLineWidth(2)
            for i in 1..<12 {
                g.strokeLineSegments(between: [
                    CGPoint(x: i * 32, y: 0), CGPoint(x: i * 32, y: 256), CGPoint(x: 0, y: i * 32), CGPoint(x: 384, y: i * 32),
                ])
            }
            g.setStrokeColor(rgb(0xFFFFFF).cgColor)
            g.setLineWidth(9)
            g.stroke(CGRect(x: 60, y: 60, width: 130, height: 120))
            g.strokeEllipse(in: CGRect(x: 220, y: 110, width: 90, height: 90))
            g.strokeLineSegments(between: [
                CGPoint(x: 190, y: 120), CGPoint(x: 235, y: 135), CGPoint(x: 230, y: 60), CGPoint(x: 340, y: 60), CGPoint(x: 230, y: 84),
                CGPoint(x: 310, y: 84),
            ])
        }
        blue.diffuse.mipFilter = .linear
        plan.addChildNode(sheet(blue, 8, 2) { u, v in F3((u - 0.5) * 0.50, (0.5 - v) * 0.32, 0.03 * cos(u * 2 * .pi)) })
        plan.isHidden = true
        fig.addChildNode(plan)
        part.addChildNode(
            fuse([
                box(0.15, 0.15, 0.02, 0.004, steel), at(box(0.15, 0.03, 0.026, 0.003, haz), 0, -0.05, 0),
                at(cyl(0.02, 0.03, dark, seg: 6), 0.03, 0.03, 0, rx: .pi / 2),
            ]))
        part.isHidden = true
        fig.addChildNode(part)
        flash = halo(0x55CFFF, 0.62)
        flash.geometry!.firstMaterial!.readsFromDepthBuffer = false
        let core = orb(0.034, neon(0xF4FDFF), seg: 10)
        core.position = v3(0, 0, 0.02)
        flash.addChildNode(core)
        flash.isHidden = true
        fig.addChildNode(flash)
        for i in 0..<8 { sparks.addChildNode(box(0.018, 0.050, 0.018, 0, neon(i % 2 == 0 ? 0xFFB020 : 0xFF7A1A))) }
        sparks.isHidden = true
        fig.addChildNode(sparks)
        ready(crt)
    }

    // MARK: How he moves

    override func body(_ m: inout Motion, _ f: Bip3DFrame, _ t: CGFloat) {
        let rest = -0.34 * side
        if walk < 0.5 {                                             // the body stays, the head turns
            m.yaw = rest + f.mood.turn + (f.mood.dizzy ? 0.14 * sin(t * 2.1) : 0)
            m.pitch = 0
            if f.act != .dragged, !f.mood.dizzy { m.roll = 0 }
        }
        m.bob = 0
        switch f.act {
        case .walk:
            m.pitch = f.running ? -0.10 : -0.03
            m.roll = 0
        case .dance:
            let s: CGFloat = bar % 2 == 0 ? 1 : -1
            m.yaw = rest * 0.3 + s * 0.42
            m.roll = s * 0.05
            m.pitch = 0
        case .alert:
            m.yaw = -0.22 * side + b.lookX * 0.12
            m.pitch = -0.05
            m.roll = 0
        case .oops: m.pitch = 0.10 * smooth(0.2, 0.35, since)
        case .stretch: m.pitch = -0.05
        default: break
        }
        if f.run > 0.005 {
            m.pitch += (-0.13 - m.pitch) * f.run
            m.roll *= 1 - f.run
        }
    }

    override func stroke(_ hand: Int, _ t: CGFloat) {
        arms[hand].hand[1].v -= 1.5
        scroll.v += 0.3
        typed += 0.034
    }

    /// What he does with Claude's tool: types, welds while a command runs, reads a plan, searches.
    private enum Job { case none, types, welds, reads, searches }
    private func job(_ f: Bip3DFrame) -> Job {
        guard f.act == .code, !f.cheer, f.run < 0.3 else { return .none }
        switch f.work {
        case .run: return .welds
        case .read: return .reads
        case .web: return .searches
        case .edit, .other: return .types
        }
    }

    /// What his screen shows. `call`: seconds into the burst that calls you, or -1.
    private func face(_ f: Bip3DFrame, _ job: Job, call: CGFloat) -> String {
        if run > 0.5 { return "eyes" }
        if up > 0.5 { return "round" }
        if party { return f.cheer ? "glad" : Int(since / 0.84) % 3 == 2 ? "check" : "done" }
        if f.mood.dizzy { return "dizzy" }
        if f.mood.hearts { return "hearts" }
        if f.mood.mug { return "glad" }
        if sulk > 0.3 { return "sulk" }
        switch f.act {
        case .sleep: return "asleep"
        case .alert: return call >= 0.7 && call < 1.6 ? "call2" : "call"
        case .dance, .stretch: return "glad"
        case .wave: return since > 0.5 && since < 1.5 ? "wink" : "eyes"
        case .dragged: return "round"
        case .oops: return since < 0.3 ? "round" : "sorry"
        case .code:
            switch job {
            case .welds: return hot || since < 0.2 ? "weld" : "eyes"
            case .searches: return "search"
            case .reads: return "eyes"
            case .types, .none: return "code"
            }
        default: return "eyes"
        }
    }

    /// Head and neck: the neck stretches to see better, the head sinks in to sleep. (How high, turned, bent, tilted.)
    private func pose(_ f: Bip3DFrame, _ job: Job, call: CGFloat) -> (rise: CGFloat, turn: CGFloat, nod: CGFloat, tilt: CGFloat) {
        var p = (rise: CGFloat(0), turn: 0.14 * side + b.lookX * 0.62, nod: b.lookY * 0.12 - 0.02, tilt: 0.05 * side)
        switch f.act {
        case .sleep: p = (-0.085, 0.10 * side, 0.20, p.tilt)
        case .stretch: p.rise = 0.17
        case .oops: p.rise = since < 0.25 ? 0.05 : -0.085
        case .alert:
            p.rise = 0.07
            p.tilt = (call >= 0 && call < 0.8 ? -0.14 : 0.12) * side
        case .dragged: p.rise = 0.07
        case .dance:
            let way: CGFloat = bar % 2 == 0 ? 1 : -1
            p = (0.07 * (1 - beat), -0.5 * way, p.nod, 0.14 * way)
        case .wave: p.tilt = 0.12 * side
        case .look: p.tilt = b.lookX * 0.12
        default: break
        }
        switch job {
        case .types: (p.turn, p.nod) = (0.12 * side + b.lookX * 0.15, 0.12)
        case .reads: (p.turn, p.nod) = (0.12 * side, 0.16)
        case .welds: (p.turn, p.nod, p.tilt) = (0.26 * side, 0.18, -0.08 * side)
        case .searches: (p.rise, p.turn, p.nod) = (0.08, b.lookX * 0.95, -0.12)
        case .none: break
        }
        if party { p.rise = 0.08 }
        if sulk > 0.3 { (p.turn, p.nod) = (0.35 * side, 0.10) }
        if up > 0.5 { (p.rise, p.nod) = (0.14, -0.32) }
        if walk > 0.5 { p.turn = 0 }
        if run > 0.5 { p.nod = 0.10 }
        return p
    }

    private struct Reach { var to: [CGFloat], grip: CGFloat = 0.30, k: CGFloat = 150, d: CGFloat = 15 }
    /// Where the hand of one arm goes (`i` 0 on his left as seen, 1 on his right), and how far its pincer opens.
    private func reach(_ i: Int, _ f: Bip3DFrame, _ job: Job, _ t: CGFloat, call: CGFloat) -> Reach {
        let s: CGFloat = i == 0 ? -1 : 1, near = s != side          // `near`: on the side of his bubbles
        if run > 0.5 { return Reach(to: [s * 0.44, 0.40, -0.20]) }
        if party { return Reach(to: [s * 0.50, 0.93 + (f.cheer ? 0 : 0.05 * sin(since * 2 * .pi / 0.42)), 0.12], grip: 0.55) }
        if up > 0.5 { return Reach(to: [s * 0.48, 0.34, 0.26]) }
        if f.mood.mug, !near { return Reach(to: [s * 0.34, 0.46, 0.42], grip: 0.5) }
        if f.mood.hearts { return Reach(to: [s * 0.24, 0.42, 0.40], grip: 0.1) }
        if sulk > 0.3 { return Reach(to: [s * -0.04, 0.40 + s * 0.04, 0.37], grip: 0.05) }
        switch job {
        case .types: return Reach(to: [s * 0.11, 0.335, 0.44], grip: 0.10, k: 420, d: 24)
        case .reads: return Reach(to: [s * 0.25, 0.40, 0.42], grip: 0.1)
        case .welds: return i == 0 ? Reach(to: [-0.16, 0.33, 0.43], grip: 0.12) : Reach(to: [0.14, 0.42, 0.40], grip: 0.06)
        case .searches: return Reach(to: [s * 0.42, 0.28, 0.24])
        case .none: break
        }
        switch f.act {
        case .sleep: return Reach(to: [s * 0.44, 0.17, 0.20], grip: 0.12, k: 60)
        case .walk:
            let q = b.walkPhase + (i == 0 ? 0 : .pi)
            return Reach(to: [s * 0.45, 0.32 + 0.03 * cos(q), 0.16 + 0.13 * sin(q)])
        case .alert:                                                // the hand by the bubble goes up, and snaps
            guard near else { return Reach(to: [s * 0.40, 0.36, 0.16]) }
            let wide = call < 0 || (call * 2.5).truncatingRemainder(dividingBy: 1) < 0.5
            return Reach(to: [s * 0.54, 0.96 + (call >= 0 ? 0.06 * sin(call * 2.5 * .pi) : 0), 0.20], grip: wide ? 0.62 : 0.04, k: 200)
        case .dance:
            let high = (i == 0) == (bar % 2 == 0)
            return Reach(to: high ? [s * 0.50, 0.86, 0.16] : [s * 0.48, 0.28, 0.24], grip: 0.45, k: 260, d: 17)
        case .wave where near: return Reach(to: [s * 0.56 + 0.10 * sin(since * 11), 0.92, 0.18], grip: 0.5)
        case .dragged:
            return Reach(to: [s * (0.46 + 0.04 * sin(t * 9 + s)) - sway.x * 0.2, 0.62 + 0.06 * sin(t * 8 + s * 1.5), 0.16], grip: 0.6)
        case .stretch: return Reach(to: [s * 0.62, 0.80, 0.04], grip: 0.6, k: 50, d: 11)
        case .oops: return Reach(to: since < 0.22 ? [s * 0.52, 0.72, 0.2] : [s * 0.15, 0.62, 0.40], grip: 0.15, k: 260)
        default: return Reach(to: [s * 0.46, 0.29, 0.31])
        }
    }

    override func own(_ f: Bip3DFrame, _ dt: CGFloat, _ t: CGFloat) -> [CGFloat] {
        let job = job(f), call = f.act == .alert ? burst(1.6, every: 3.4, then: 8) : -1
        let welds = job == .welds ? burst(since < 20 ? 1.7 : 1.1, every: 2.7, then: 4.5) : -1
        let seeks = job == .searches ? burst(since < 20 ? 2.4 : 1.2, every: 3.2, then: 4.5) : -1
        crt.want(face(f, job, call: call))
        scroll.to(typed, 160, 22, dt)
        let code = crt.shown == "code"
        crt.x = code ? 0 : b.lookX * 0.07
        crt.y = code ? scroll.x.truncatingRemainder(dividingBy: 1) : b.lookY * 0.06
        let glass = crt.step(dt, lid: b.eyeOpen)

        let p = pose(f, job, call: call), slow = f.act == .stretch
        rise.to(p.rise, slow ? 60 : 220, slow ? 9 : 14, dt)
        turn.to(p.turn, 120, 17, dt)
        nod.to(p.nod, 130, 16, dt)
        tilt.to(p.tilt, 110, 14, dt)
        // The aerial whips behind every move.
        whip.to(clamp(lag.x * 1.2 - turn.v * 0.10, -0.8, 0.8), 240, 7, dt)
        whipZ.to(clamp(sway.x - tilt.v * 0.12, -0.8, 0.8) + (f.act == .sleep ? -0.7 : 0), 220, f.act == .sleep ? 14 : 7, dt)

        // The tracks roll with him, spin in the air when he is carried, and turn against each other when he turns.
        var speed: CGFloat = 0
        if run > 0.5 {
            speed = 1.75
        } else if f.act == .walk {
            speed = (f.running ? 1.6 : 0.62) * max(0.3, min(1, f.stride))
        } else if f.act == .dragged {
            speed = 0.9 * (0.5 + 0.5 * sin(t * 3))
        }
        let pivot = f.act == .dance || sulk > 0.02 || party ? (b.yaw - lastYaw) / dt * 0.315 : 0
        lastYaw = b.yaw
        rolled[0] += (speed + pivot) * dt
        rolled[1] += (speed - pivot) * dt

        drawer.to(job == .types ? 1 : 0, 150, 16, dt)
        unrolled.to(job == .reads ? 1 : 0, 140, 14, dt)
        tool.to(job == .welds ? 1 : 0, 140, 15, dt)
        for i in 0..<2 {
            let r = reach(i, f, job, t, call: call)
            for q in 0..<3 { arms[i].hand[q].to(r.to[q], r.k, r.d, dt) }
            arms[i].grip.to(r.grip, 420, 24, dt)
        }

        // The gauge fills as he types, sparks fly while he welds, waves leave the aerial while he searches.
        red = wait > 0.5
        lamps = red || f.act == .sleep ? 1 : party ? 4 : job == .types ? 1 + Int(scroll.x * 3) % 4 : 3
        lit = f.act == .alert && !f.calm ? Int(since / (call >= 0 ? 0.25 : 0.9)) % 2 == 0 : f.act != .sleep
        hot = welds >= 0.15
        spark = hot ? at15(t) : 0
        pings = call >= 0 || seeks >= 0
        ping = pings ? at15(max(call, seeks)) : 0
        let hands = arms.flatMap { a in a.hand.map(\.x) + [a.grip.x * 0.2] }
        let belt = rolled.map { ($0 / Self.pitch * CGFloat(Self.trackSteps)).rounded(.down) * 0.0105 }
        return hands + belt + [
            glass, (crt.x + crt.y) * 0.4, rise.x, turn.x * 0.4, nod.x * 0.4, tilt.x * 0.4, whip.x * 0.2, whipZ.x * 0.2, drawer.x * 0.2,
            unrolled.x * 0.3, tool.x * 0.2, CGFloat(lamps), red ? 1 : 0, lit ? 1 : 0, spark, ping, hot ? 1 : 0, pings ? 1 : 0,
        ]
    }

    /// Both bones of an arm, the elbow out and down, so that the pincer is where the hand wants to be.
    private func place(_ i: Int) {
        let s: Float = i == 0 ? -1 : 1, a = arms[i], A = F3(s * Self.shoulder.x, Self.shoulder.y, Self.shoulder.z), l1 = Self.L1,
            l2 = Self.L2
        var T = F3(Float(a.hand[0].x), Float(a.hand[1].x), Float(a.hand[2].x))
        var d = T - A, l = simd_length(d)
        l = clamp(l, 0.08, l1 + l2 - 0.004)
        d = simd_normalize(d)
        T = A + d * l
        let c = (l1 * l1 + l * l - l2 * l2) / (2 * l), h = max(0, l1 * l1 - c * c).squareRoot()
        var p = F3(s * 0.9, -0.75, -0.2)
        p = simd_normalize(p - d * simd_dot(p, d))
        let E = A + d * c + p * h
        a.upper.simdPosition = A
        a.upper.simdOrientation = simd_quatf(from: F3(0, 1, 0), to: simd_normalize(E - A))
        a.fore.simdPosition = E
        a.fore.simdOrientation = simd_quatf(from: F3(0, 1, 0), to: simd_normalize(T - E))
        for (k, n) in a.claws.enumerated() { n.eulerAngles.z = (k == 0 ? 1 : -1) * a.grip.x }
    }

    override func write(_ f: Bip3DFrame, _ t: CGFloat) {
        crt.write()
        place(0)
        place(1)
        neck.position.y = 0.63 + rise.x
        bellows.scale.y = max(0.1, (0.10 + rise.x) / 0.10)
        head.eulerAngles = v3(nod.x, turn.x, tilt.x)
        aerial.eulerAngles = v3(whip.x * 0.6, 0, whipZ.x)
        for i in 0..<2 {
            let n = Int((rolled[i] / Self.pitch * CGFloat(Self.trackSteps)).rounded(.down)) % Self.trackSteps
            belts[i].geometry = pads[(n + Self.trackSteps) % Self.trackSteps]
            for w in wheels[i] { w.eulerAngles.z = -rolled[i] / 0.135 }
        }
        for (i, g) in gauge.enumerated() { g.isHidden = i != lamps }
        let level = red ? 0xFF4A2A : Self.green
        if level != gaugeC {
            gaugeC = level
            gaugeM.diffuse.contents = rgb(level)
        }
        lamp.turn(lit ? (web > 0.5 ? 0x8FFFF2 : done > 0.5 ? Self.green : 0xFF3B2A) : 0x3A0E0A)
        tip.opacity = lit ? 1 : 0
        tip.size(1 + 0.9 * wait)
        shine.geometry!.firstMaterial!.diffuse.contents = rgb(
            red ? Self.amber : done > 0.5 ? Self.green : hearts > 0.5 ? 0xFF5C8A : shell > 0.5 ? Self.amber : Self.teal)
        shine.opacity = 0.28 * (1 - 0.8 * sleep) * max(0, cos(clamp((b.yaw + turn.x) * 1.3, -1.57, 1.57)))
        tray.isHidden = drawer.x < 0.02
        tray.position = v3(0, 0.285, 0.20 + 0.20 * drawer.x)
        tray.eulerAngles.x = 0.10
        plan.size(unrolled.x)
        plan.position = v3(0, 0.42, 0.46)
        plan.eulerAngles = v3(-0.35, 0, 0)
        part.size(tool.x)
        part.position = v3(-0.05, 0.40, 0.52)
        part.eulerAngles = v3(-0.15, 0.2, 0.1)
        flash.isHidden = !hot
        sparks.isHidden = !hot
        if hot { weld() }
        for (i, w) in waves.enumerated() {
            w.isHidden = !pings
            guard pings else { continue }
            let a = (ping * (wait > 0.5 ? 1.3 : 0.8) + CGFloat(i) * 0.5).truncatingRemainder(dividingBy: 1)
            w.size(0.3 + 1.5 * a)
            w.opacity = (1 - a) * 0.9
            w.geometry!.firstMaterial!.diffuse.contents = rgb(wait > 0.5 ? Self.amber : 0x8FFFF2)
        }
        b.mugNode.position = v3(0.30 * side, 0.47, 0.53)
    }

    /// The flash flickers, eight sparks fly and fall.
    private func weld() {
        let q = [1.0, 0.55, 0.9, 0.3, 1.1, 0.7, 0.15, 0.95][Int(spark * 15) % 8] as CGFloat
        flash.position = v3(0.05, 0.44, 0.56)
        flash.scale = v3(0.6 + 0.5 * q, 0.6 + 0.5 * q, 1)
        flash.opacity = 0.35 + 0.6 * q
        for (i, s) in sparks.childNodes.enumerated() {
            let n = spark * 1.9 + CGFloat(i) * 0.377, a = n.truncatingRemainder(dividingBy: 1), way = CGFloat(i) * 0.785 + floor(n) * 1.3
            let vx = cos(way) * 0.8, vy = 0.8 + 0.35 * sin(way * 2)
            s.position = v3(0.05 + vx * a * 0.7, max(0.02, 0.44 + vy * a * 0.55 - a * a), 0.57 + 0.12 * a)
            s.eulerAngles.z = atan2(-vx, vy - 3.4 * a)
            s.size(1.1 - 0.7 * a)
        }
    }
}
