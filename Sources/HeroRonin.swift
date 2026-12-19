import AppKit
import SceneKit

/// Ronin, the cyberpunk: a war helmet hanging in the air. The visor is the whole face, the katana does the talking.
final class Ronin: HeroRig {
    static let cyan = 0x05E8F5, pink = 0xFF2A7A, red = 0xFF1238, yellow = 0xFCEE0A
    private let y0: Float = 0.64
    private let head = SCNNode(), skirt = SCNNode(), horns = [SCNNode(), SCNNode()], cables = [SCNNode(), SCNNode()], streaks = SCNNode()
    /// What is on one side of him, away from his bubbles (see `HeroRig.side`): the swords, and the light they leave.
    private let aside = SCNNode(), cut = SCNNode()
    private var visor: Glass!, cold: Light!, hot: Light!, swords: [SCNNode] = [], glows: [(SCNNode, CGFloat)] = []
    private var hold = Place([0.38, 0.28, -0.45, 0, 0, 0.85]), second = Spring(), horn = Spring(), bow = Spring(), low = Spring(),
        flare = Spring(), flip = Spring(x: 1)
    private var swing = 0, swungAt: CGFloat = -9, code: CGFloat = 0, dim: CGFloat = 1
    // The whirl of the sword: the turns asked for, where it is, and the call it last answered.
    private var turns: CGFloat = 0, whirl = Spring(), answered = 0
    override var blinks: Bool { visor.blinks }
    override var wide: Bool { run > 0.02 || walk > 0.02 }     // the blade, held out behind him
    override func eyeCorners() -> [SCNVector3] { corners(head, 0.25, 0.54, 0.745, 0.2) }

    // MARK: His visor

    private static func pane(_ draw: @escaping (CGContext) -> Void) -> NSImage {
        picture(512, 128, 0.4) { g in
            g.setFillColor(rgb(0x020205).cgColor)
            g.fill(CGRect(x: 0, y: 0, width: 1280, height: 320))
            draw(g)
            g.setShadow(offset: .zero, blur: 0, color: nil)
            g.setFillColor(NSColor(white: 0, alpha: 0.4).cgColor)
            for y in stride(from: CGFloat(0), to: 320, by: 26) { g.fill(CGRect(x: 0, y: y, width: 1280, height: 7)) }
        }
    }
    private static func bar(_ g: CGContext, _ pts: [(CGFloat, CGFloat)], _ a: Int, _ b: Int? = nil) {
        g.saveGState()
        let p = CGMutablePath()
        p.addLines(between: pts.map { CGPoint(x: $0.0, y: $0.1) })
        p.closeSubpath()
        g.setShadow(offset: .zero, blur: 14, color: rgb(a).cgColor)
        g.addPath(p)
        g.setFillColor(rgb(a).cgColor)
        g.fillPath()
        g.setShadow(offset: .zero, blur: 0, color: nil)
        g.addPath(p)
        g.clip()
        let q = p.boundingBox
        g.drawLinearGradient(
            gradient([rgb(a), rgb(b ?? a)], [0, 1]), start: CGPoint(x: q.minX, y: 0), end: CGPoint(x: q.maxX, y: 0), options: [])
        g.restoreGState()
    }
    private static func rect(_ g: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: Int) {
        bar(g, [(x - w / 2, y - h / 2), (x + w / 2, y - h / 2), (x + w / 2, y + h / 2), (x - w / 2, y + h / 2)], c)
    }
    private static func eyes(_ g: CGContext, _ a: Int, _ a2: Int, _ b: Int, _ b2: Int, fat: CGFloat = 1) {
        bar(g, [(235, 225), (560, 108), (560, 108 + 70 * fat), (285, 225 + 37 * fat)], a, a2)
        bar(g, [(1045, 225), (720, 108), (720, 108 + 70 * fat), (995, 225 + 37 * fat)], b, b2)
    }
    private static func word(_ s: String, _ c: Int) -> NSImage {
        pane { g in
            g.setShadow(offset: .zero, blur: 14, color: rgb(c).cgColor)
            label(s, 640, -30, 235, rgb(c))
        }
    }
    private func pictures() {
        let C = Self.cyan, P = Self.pink, R = Self.red, Y = Self.yellow
        visor.add("eyes", Self.pane { Self.eyes($0, C, 0x8AF7FF, 0xFF8AC0, P) }, eyes: true)
        visor.add("squint", Self.pane { Self.eyes($0, C, 0x8AF7FF, 0xFF8AC0, P, fat: 0.5) }, eyes: true)
        visor.add("red", Self.pane { Self.eyes($0, R, 0xFF6070, 0xFF6070, R, fat: 1.25) }, eyes: true)
        visor.add("sulk", Self.pane { g in Self.eyes(g, P, P, P, P, fat: 0.42) }, eyes: true)
        visor.add(
            "flat",
            Self.pane { g in
                Self.rect(g, 370, 165, 330, 46, C)
                Self.rect(g, 910, 165, 330, 46, P)
            }, eyes: true)
        visor.add(
            "asleep",
            Self.pane { g in
                g.setFillColor(rgb(C, 0.5).cgColor)
                g.fill(CGRect(x: 500, y: 150, width: 280, height: 16))
            })
        visor.add(
            "alert",
            Self.pane { g in
                Self.rect(g, 320, 160, 400, 84, R)
                Self.rect(g, 960, 160, 400, 84, R)
                g.setShadow(offset: .zero, blur: 14, color: rgb(R).cgColor)
                label("!", 640, -30, 235, rgb(0xFFFFFF))
            })
        visor.add(
            "gg",
            Self.pane { g in
                g.setShadow(offset: .zero, blur: 14, color: rgb(Y).cgColor)
                label("GG", 640, -30, 240, rgb(Y))
                Self.rect(g, 300, 140, 250, 50, Y)
                Self.rect(g, 980, 140, 250, 50, Y)
            })
        visor.add("yo", Self.word("YO.", C))
        visor.add("sorry", Self.word("SRY", P))
        visor.add(
            "crosses",
            Self.pane { g in
                for (x, c) in [(CGFloat(370), C), (910, P)] {
                    for s in [CGFloat(-1), 1] {
                        Self.bar(
                            g, [(x - 110, 160 - s * 96), (x - 60, 160 - s * 118), (x + 110, 160 + s * 96), (x + 60, 160 + s * 118)], c)
                    }
                }
            })
        visor.add(
            "glad",
            Self.pane { g in
                for (x, c) in [(CGFloat(360), C), (920, P)] {
                    g.setShadow(offset: .zero, blur: 14, color: rgb(c).cgColor)
                    g.setStrokeColor(rgb(c).cgColor)
                    g.setLineWidth(52)
                    g.setLineCap(.butt)
                    g.setLineJoin(.miter)
                    g.addLines(between: [CGPoint(x: x - 150, y: 95), CGPoint(x: x, y: 225), CGPoint(x: x + 150, y: 95)])
                    g.strokePath()
                }
            })
        visor.add(
            "full",
            Self.pane { g in
                Self.bar(g, [(60, 40), (1220, 40), (1220, 270), (60, 270)], C, P)
                Self.bar(g, [(60, 130), (1220, 130), (1220, 180), (60, 180)], 0xE8FFFF, 0xFFE0EC)
            })
        visor.add(
            "hearts",
            Self.pane { g in
                for x in [CGFloat(370), 910] {
                    let px: CGFloat = 38
                    g.setShadow(offset: .zero, blur: 14, color: rgb(P).cgColor)
                    g.setFillColor(rgb(0xFF4D94).cgColor)
                    for (j, row) in ["0110110", "1111111", "1111111", "0111110", "0011100", "0001000"].enumerated() {
                        for (i, c) in row.enumerated() where c == "1" {
                            g.fill(CGRect(x: x + (CGFloat(i) - 3.5) * px, y: 160 + (2 - CGFloat(j)) * px, width: px + 1, height: px + 1))
                        }
                    }
                }
            })
        // Code runs by while he writes it; a spot of light goes to and fro while he searches.
        visor.add(
            "code",
            Self.pane { g in
                var s: UInt64 = 9
                func r() -> CGFloat {
                    s = s &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat((s >> 33) % 1000) / 1000
                }
                for row in 0..<3 {
                    var x: CGFloat = 20 + CGFloat(row) * 60
                    while x < 1180 {
                        let w = 70 + r() * 210
                        if x + w > 1260 { break }
                        Self.rect(g, x + w / 2, 262 - CGFloat(row) * 102, w, 56, [C, C, P, 0xE8FFFF][Int(r() * 3.99)])
                        x += w + 46
                    }
                }
            }, around: true)
        visor.add(
            "search",
            Self.pane { g in
                for (w, c) in [(CGFloat(620), 0x551030), (420, 0x9A1746), (240, P), (90, 0xFFC0DA)] { Self.rect(g, 640, 160, w, 120, c) }
            })
        visor.add(
            "read",
            Self.pane { g in
                for (x, w) in [(CGFloat(230), CGFloat(220)), (560, 300), (900, 180), (1120, 120)] { Self.rect(g, x, 228, w, 30, 0x0A5560) }
                for (x, w) in [(CGFloat(260), CGFloat(280)), (640, 200), (960, 320)] { Self.rect(g, x, 92, w, 30, 0x0A5560) }
                Self.rect(g, 640, 160, 34, 230, 0xFFFFFF)
                Self.rect(g, 640, 160, 170, 60, C)
            })
        for i in 0...7 {
            visor.add(
                "load\(i)", Self.pane { g in for j in 0..<8 { Self.rect(g, 238 + CGFloat(j) * 115, 160, 84, 130, j < i ? Y : 0x2A2808) } }
            )
        }
        var seed: UInt64 = 3
        for i in 0..<6 {
            let hs = (0..<13).map { j -> CGFloat in
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return 50 + 210 * CGFloat((seed >> 33) % 1000) / 1000 * (0.55 + 0.45 * sin(CGFloat(j) / 12 * .pi))
            }
            visor.add(
                "beat\(i)",
                Self.pane { g in for (j, h) in hs.enumerated() { Self.rect(g, 160 + CGFloat(j) * 80, 24 + h / 2, 50, h, j < 6 ? C : P) } })
        }
        visor.middle = 0.48
        visor.blink(like: "eyes")
    }

    // MARK: His body

    private static func blade(_ len: CGFloat, _ lit: SCNMaterial, _ glow: SCNMaterial) -> SCNNode {
        let steel = pbr(0xC9D2DD, 0.14, metal: 1), b = NSBezierPath(), bend: CGFloat = 0.07
        b.move(to: NSPoint(x: -0.024, y: 0))
        b.curve(to: NSPoint(x: bend, y: len), controlPoint1: NSPoint(x: -0.024, y: len * 0.4), controlPoint2: NSPoint(x: 0, y: len * 0.75))
        b.curve(
            to: NSPoint(x: 0.024, y: 0), controlPoint1: NSPoint(x: 0.052, y: len * 0.72), controlPoint2: NSPoint(x: 0.024, y: len * 0.4))
        b.close()
        let pink = pbr(0xE0195A, 0.5)
        let g = SCNNode()
        g.addChildNode(
            fuse(
                [
                    shape(b, 0.014, 0.005, steel),
                    tube(
                        [
                            F3(0.028, 0.02, 0), F3(0.034, Float(len) * 0.4, 0), F3(0.052, Float(len) * 0.72, 0),
                            F3(Float(bend), Float(len), 0),
                        ], 0.009, lit, ends: false),
                    cyl(0.062, 0.018, pbr(0xD9A441, 0.25, metal: 1), seg: 8), at(cyl(0.023, 0.3, pbr(0x15151B, 0.6), seg: 10), 0, -0.16, 0),
                ] + (0..<6).map { at(box(0.034, 0.034, 0.05, 0.004, pink), 0, -0.05 - CGFloat($0) * 0.044, 0, rz: .pi / 4) }))
        let h = halo(0, 0.28, len * 1.2, 0.5, facing: false)
        h.geometry!.materials = [glow]
        h.position = v3(0.035, len * 0.5, 0.012)
        g.addChildNode(h)
        return g
    }

    override func dress() {
        light(
            studio(
                0x1A1030, 0x0A0A16, 0x040408,
                [
                    Soft(u: 0.2, v: 0.62, w: 0.05, h: 0.5, c: 0x05E8F5), Soft(u: 0.8, v: 0.6, w: 0.07, h: 0.55, c: 0xFF2A7A),
                    Soft(u: 0.5, v: 0.86, w: 0.3, h: 0.09, c: 0xFFFFFF), Soft(u: 0.33, v: 0.55, w: 0.02, h: 0.4, c: 0xFFFFFF, a: 0.7),
                    Soft(u: 0.02, v: 0.7, w: 0.06, h: 0.3, c: 0x8855FF),
                ]), 1.7,
            [sun(0xFFFFFF, 650, -2, 4, 4), sun(0xFF2A7A, 480, 4, 1.5, -1.5), sun(0x05E8F5, 800, -4, 1, -1)])
        let shell = pbr(0x16171F, 0.3, metal: 0.75, coat: 0.6), plate = pbr(0x22242F, 0.42, metal: 0.8), lace = pbr(0xE0195A, 0.5),
            weave = pbr(0x1A1B24, 0.55, metal: 0.5), gold = pbr(0xFCD00A, 0.35, metal: 0.1, coat: 0.6)
        let coldM = sign(Self.cyan), hotM = sign(Self.pink), edge = halo(Self.cyan, 1).geometry!.firstMaterial!,
            ember = halo(Self.pink, 1).geometry!.firstMaterial!
        let trail = trailHaze(Self.cyan), trailHot = trailHaze(Self.pink)
        cold = Light(Self.cyan, [coldM, edge, trail])
        hot = Light(Self.pink, [hotM, ember, trailHot])
        fig.addChildNode(head)
        fig.addChildNode(skirt)
        func R(_ y: Float, _ zf: Float, _ s: [(Float, Float)], _ zb: Float) -> [F3] {
            var o: [F3] = [F3(0, y + y0, zf)]
            for q in s { o.append(F3(q.0, y + y0, q.1)) }
            o.append(F3(0, y + y0, zb))
            for q in s.reversed() { o.append(F3(-q.0, y + y0, q.1)) }
            return o
        }
        var solids = [
            loft(
                [
                    R(0.44, 0.06, [(0.05, 0.05), (0.09, 0), (0.09, -0.08), (0.05, -0.15)], -0.17),
                    R(0.36, 0.25, [(0.13, 0.22), (0.22, 0.1), (0.24, -0.06), (0.15, -0.25)], -0.29),
                    R(0.2, 0.35, [(0.18, 0.31), (0.30, 0.16), (0.33, -0.04), (0.21, -0.32)], -0.37),
                    R(0.08, 0.31, [(0.17, 0.285), (0.31, 0.15), (0.35, -0.04), (0.23, -0.33)], -0.38),
                    R(-0.1, 0.30, [(0.17, 0.275), (0.30, 0.14), (0.34, -0.05), (0.22, -0.32)], -0.36),
                    R(-0.26, 0.3, [(0.12, 0.26), (0.21, 0.1), (0.25, -0.06), (0.17, -0.26)], -0.29),
                    R(-0.38, 0.22, [(0.05, 0.19), (0.1, 0.07), (0.13, -0.06), (0.09, -0.16)], -0.18),
                ], shell)
        ]
        let
            path: [(Float, Float)] = [
                (-0.345, -0.02), (-0.318, 0.155), (-0.18, 0.305), (0, 0.335), (0.18, 0.305), (0.318, 0.155), (0.345, -0.02),
            ],
            yy = y0
        visor = Glass(
            sheet(sign(0), 36, 3) { u, v in
                let t = clamp(u, -0.02, 1.02) * 6, i = max(0, min(5, Int(t))), f = t - Float(i), a = path[i], b = path[i + 1]
                return F3(a.0 + (b.0 - a.0) * f, yy + 0.115 - v * 0.225, a.1 + (b.1 - a.1) * f + 0.004)
            },
            make: {
                let m = sign(0)
                m.diffuse.contents = $0
                return m
            }, slot: { $0.diffuse })
        pictures()
        head.addChildNode(visor.on)
        head.addChildNode(visor.off)
        var cloth: [SCNNode] = []
        let o = y0, O = CGFloat(y0)
        for (n, s) in [Float(-1), 1].enumerated() {
            let S = CGFloat(s)
            // the brow, a hard V over the eyes
            let a = F3(0, o + 0.035, 0.405), b = F3(s * 0.2, o + 0.115, 0.335), c = F3(s * 0.36, o + 0.17, 0.13),
                d = F3(s * 0.385, o + 0.17, -0.08)
            let a2 = F3(0, o + 0.2, 0.385), b2 = F3(s * 0.19, o + 0.225, 0.325), c2 = F3(s * 0.325, o + 0.25, 0.14),
                d2 = F3(s * 0.35, o + 0.25, -0.08), z = F3(0, 0, -0.1), zz = F3(0, 0, -0.06)
            var t: [(F3, F3, F3)] = [(a, b, b2), (a, b2, a2), (b, c, c2), (b, c2, b2), (c, d, d2), (c, d2, c2)]
            t += [
                (a, b, b + z), (a, b + z, a + z), (b, c, c + zz), (b, c + zz, b + z), (a2, b2, b2 + z), (a2, b2 + z, a2 + z),
                (b2, c2, c2 + zz), (b2, c2 + zz, b2 + z),
            ]
            solids.append(facets(t, plate, from: F3(0, o + 0.14, 0.05)))
            solids.append(
                tube(
                    [
                        F3(0, o + 0.205, 0.39), F3(s * 0.19, o + 0.23, 0.33), F3(s * 0.325, o + 0.255, 0.145),
                        F3(s * 0.35, o + 0.255, -0.08),
                    ], 0.008, coldM, ends: false))
            // the war mask: cheek blades and lit gills
            let m0 = F3(0, o - 0.13, 0.4), m1 = F3(s * 0.19, o - 0.115, 0.315), m2 = F3(s * 0.33, o - 0.1, 0.12),
                m3 = F3(s * 0.25, o - 0.3, 0.13), m4 = F3(s * 0.11, o - 0.4, 0.24), m5 = F3(0, o - 0.37, 0.33), m6 = F3(0, o - 0.23, 0.43)
            solids.append(facets([(m0, m1, m6), (m1, m4, m6), (m1, m3, m4), (m1, m2, m3), (m6, m4, m5)], plate, from: F3(0, o - 0.2, 0)))
            for k in 0..<3 {
                let f = CGFloat(k)
                solids.append(
                    at(
                        box(0.085 - f * 0.014, 0.014, 0.02, 0.004, hotM), S * (0.152 - f * 0.012), O - 0.2 - f * 0.045, 0.318 - f * 0.018,
                        ry: S * 0.62, rz: S * 0.42))
            }
            let gl = halo(0, 0.34, 0.3, 0.45)
            gl.geometry!.materials = [ember]
            gl.position = v3(S * 0.15, O - 0.24, 0.4)
            head.addChildNode(gl)
            glows.append((gl, 0.45))
            solids.append(at(cyl(0.075, 0.05, plate, seg: 8), S * 0.365, O + 0.02, 0, rz: .pi / 2))
            solids.append(at(ring(0.05, 0.009, coldM, seg: 20), S * 0.392, O + 0.02, 0, rz: .pi / 2))
            // horns, which rise and drop with his mood
            let h = NSBezierPath()
            h.move(to: NSPoint(x: 0.02, y: 0))
            h.curve(to: NSPoint(x: 0.4, y: 0.47), controlPoint1: NSPoint(x: 0.22, y: 0.03), controlPoint2: NSPoint(x: 0.36, y: 0.2))
            h.line(to: NSPoint(x: 0.33, y: 0.31))
            h.line(to: NSPoint(x: 0.31, y: 0.35))
            h.curve(to: NSPoint(x: 0, y: 0.1), controlPoint1: NSPoint(x: 0.27, y: 0.2), controlPoint2: NSPoint(x: 0.16, y: 0.12))
            h.close()
            horns[n].addChildNode(shape(h, 0.03, 0.01, gold))
            horns[n].position = v3(S * 0.015, O + 0.2, 0.385)
            horns[n].scale = v3(S, 1, 1)
            head.addChildNode(horns[n])
            // the neck guard, laced in pink
            for k in 0..<3 {
                let f = Float(k), y = o - 0.02 - f * 0.115, r0: Float = 0.36 + f * 0.045, r1: Float = 0.42 + f * 0.05,
                    A: [Float] = [1.32, 1.75, 2.2, 2.65, .pi]
                func arc(_ q: Float, _ r: Float, _ y: Float) -> F3 { F3(s * sin(q) * r, y, cos(q) * r * 0.98 - 0.04) }
                var w: [(F3, F3, F3)] = []
                for i in 0..<4 {
                    let p = arc(A[i], r0, y + 0.09), q = arc(A[i + 1], r0, y + 0.09), u = arc(A[i + 1], r1, y - 0.035),
                        e = arc(A[i], r1, y - 0.035)
                    w += [(p, q, u), (p, u, e)]
                }
                cloth.append(facets(w, weave, from: F3(0, y, 0)))
                cloth.append(tube(A.map { arc($0, r1 + 0.004, y - 0.035) }, 0.008, k == 2 ? hotM : lace, ends: false))
            }
        }
        solids += [
            at(cyl(0.05, 0.03, plate, seg: 6), 0, O + 0.235, 0.4, rx: .pi / 2),
            at(cyl(0.028, 0.034, hotM, seg: 6), 0, O + 0.235, 0.402, rx: .pi / 2),
        ]
        let gem = halo(0, 0.28, 0.28, 0.7)
        gem.geometry!.materials = [ember]
        gem.position = v3(0, O + 0.235, 0.44)
        head.addChildNode(gem)
        glows.append((gem, 0.7))
        head.addChildNode(fuse(solids))
        let all = fuse(cloth)
        all.position = v3(0, -O, 0)
        skirt.position = v3(0, O, 0)
        skirt.addChildNode(all)
        // what hangs from the neck
        let cx: [Float] = [-0.1, -0.03, 0.05, 0.11], cl: [Float] = [0.2, 0.3, 0.24, 0.17], cz: [Float] = [0.03, -0.05, 0.02, -0.08],
            rub = pbr(0x0D0D12, 0.45)
        for g in 0..<2 {
            var w: [SCNNode] = []
            for i in [g, g + 2] {
                let x = cx[i], l = cl[i], z = cz[i]
                w.append(
                    tube(
                        [F3(x * 0.8, 0.02, z), F3(x, -0.02 - l * 0.4, z + 0.03), F3(x * 1.5, -l, z)], 0.015, rub, taper: 0.75, ends: false))
                w.append(at(orb(0.019, i % 2 == 0 ? hotM : coldM, seg: 10), CGFloat(x * 1.5), CGFloat(-l), CGFloat(z)))
            }
            cables[g].position = v3(0, 0.28, 0)
            cables[g].addChildNode(fuse(w))
            fig.addChildNode(cables[g])
        }
        for i in 0..<2 {
            let s = Self.blade(1.05, i == 0 ? coldM : hotM, i == 0 ? edge : ember)
            swords.append(s)
            aside.addChildNode(s)
        }
        swords[1].isHidden = true
        // the light his blade leaves, and the streaks behind him when he dashes
        let cr = sheet(trail, 28, 4) { u, v in
            let a = -1.11 + 2.22 * u, r = 1.09 - 0.40 * v * (0.05 + 0.95 * u)
            return F3(-sin(a) * r, cos(a) * r, 0)
        }
        cr.renderingOrder = 60
        cut.addChildNode(cr)
        cut.isHidden = true
        aside.addChildNode(cut)
        fig.addChildNode(aside)
        for (i, q) in [(CGFloat(0.93), CGFloat(0.10), CGFloat(0.9)), (0.62, 0.17, 1.35), (0.36, 0.08, 1.05)].enumerated() {
            for x in [CGFloat(-0.2), 0.2] {
                let s = sheet(i == 1 ? trailHot : trail, 2, 2) { u, v in
                    F3(Float(x), Float((0.5 - CGFloat(v)) * q.1), Float(-0.1 - q.2 * (1 - CGFloat(u))))
                }
                s.position.y = q.0
                s.renderingOrder = 55
                streaks.addChildNode(s)
            }
        }
        streaks.isHidden = true
        b.root.addChildNode(streaks)
        Bip3D.noShadow(streaks)
        // even his cup is black
        b.mugNode.enumerateHierarchy { n, _ in
            if let m = n.geometry?.firstMaterial, let c = (m.diffuse.contents as? NSColor)?.usingColorSpace(.sRGB),
                m.lightingModel == .physicallyBased, c.brightnessComponent > 0.8, c.saturationComponent < 0.2
            {
                n.geometry!.firstMaterial = pbr(0x1B1C25, 0.3, coat: 0.6)
            }
        }
        ready(visor)
    }

    // MARK: How he moves

    override func body(_ m: inout Motion, _ f: Bip3DFrame, _ t: CGFloat) {
        let rest = -0.32 * side * (1 - walk)
        if walk < 0.5 { m.yaw = f.mood.turn + rest + b.lookX * 0.34 + (f.mood.dizzy ? 0.14 * sin(t * 2.1) : 0) }
        m.bob = 0
        switch f.act {
        case .walk:
            m.pitch = f.running ? 0.34 : 0.17
            m.roll = 0
        case .dance:                                                // he nods to the beat
            m.yaw = rest * 0.6
            m.pitch = 0.30 * (1 - smooth(0, 0.75, beat)) - 0.05
            m.roll = 0
        case .code:
            m.yaw = rest * 0.8 + b.lookX * (f.work == .read ? 0.05 : 0.12)
            m.pitch = f.work == .run ? 0.02 : f.work == .web ? -0.08 : 0.06
            m.roll = 0
        case .alert:
            m.yaw = -0.12 * side + b.lookX * 0.3
            m.pitch = 0.05
        case .sleep:
            m.pitch = 0.16
            m.roll = 0
        case .stretch: m.pitch = -0.16
        case .wave: m.pitch = 0.22 * smooth(0.1, 0.3, since) * (1 - smooth(0.6, 0.9, since))
        default: break
        }
        if f.run > 0.005 {
            m.pitch += (0.36 - m.pitch) * f.run
            m.roll *= 1 - f.run
        }
    }

    override func stroke(_ hand: Int, _ t: CGFloat) {
        code += 0.035
        if t - swungAt > 0.52 {
            swungAt = t
            swing = 1 - swing
        }
    }

    /// What the visor shows. `call`: seconds into the burst that calls you, or -1.
    private func face(_ f: Bip3DFrame, _ t: CGFloat, call: CGFloat) -> String {
        if run > 0.5 { return "squint" }
        if up > 0.5 { return "eyes" }
        if party { return "gg" }
        if f.mood.dizzy { return "crosses" }
        if f.mood.hearts { return "hearts" }
        if f.mood.mug { return "glad" }
        if sulk > 0.3 { return "sulk" }
        switch f.act {
        case .sleep: return "asleep"
        case .alert: return call >= 0.4 && call < 0.8 ? "red" : "alert"
        case .dance: return "beat\(Int(t * 7.5) % 6)"
        case .wave: return "yo"
        case .dragged: return "flat"
        case .stretch: return since > 0.5 && since < 2 ? "full" : "flat"
        case .oops: return "sorry"
        case .code:
            switch f.work {
            case .run: return "load\(min(7, Int(since / 0.35) % 10))"
            case .web: return "search"
            case .read: return "read"
            case .edit, .other: return t - swungAt < 0.75 ? "code" : "squint"
            }
        default: return "eyes"
        }
    }

    /// Where he holds his sword, and how hard he takes it there: on his back, in front of him when Claude waits, cutting
    /// while he writes.
    private func grip(_ f: Bip3DFrame) -> (place: [CGFloat], k: CGFloat, d: CGFloat) {
        if walk > 0.5 { return ([0.36, 0.44, -0.28, -1.85, 0, -0.12], 130, 15) }
        if party { return ([-0.10, 0.52, -0.45, 0, 0, 0.78], 130, 15) }
        switch f.act {
        case .alert: return ([0.60, 1.10, 0.22, 0, 0.3, 3.05], 90, 13)
        case .wave: return ([0.52, 0.50, 0.30, 0, 0.2, -0.10], 130, 15)
        case .stretch: return ([0.48, 1.16, -0.20, 0, 0, 1.50], 60, 15)
        case .dragged: return ([0.40, 0.30, -0.42, 0, 0, 0.6 + sway.x * side * 1.6], 130, 15)
        case .code where f.work == .run: return ([0.56, 1.08, 0.30, 0, 0.25, .pi], 130, 17)
        case .code where f.work == .edit || f.work == .other:
            return (swing == 0 ? [0.50, 0.24, 0.46, -0.12, 0, -0.80] : [0.42, 0.20, 0.50, -0.12, 0, 1.42], 420, 30)
        default: return ([0.38, 0.28, -0.45, 0, 0, 0.85], 130, 15)
        }
    }

    override func own(_ f: Bip3DFrame, _ dt: CGFloat, _ t: CGFloat) -> [CGFloat] {
        let w = face(f, t, call: burst(1.5, every: 3.4, then: 8))
        // The steps of a same picture (the gauge, the music) just change: nothing shuts.
        func steps(_ s: String) -> Bool { s.hasPrefix("load") || s.hasPrefix("beat") }
        visor.want(w, cut: !(steps(w) && steps(visor.shown)))
        visor.zoom = up > 0.02 ? 1 + 0.12 * up : 1
        visor.y = b.lookY * 0.05
        switch visor.shown {
        case "search": (visor.x, visor.y) = (0.34 * sin(at15(t) * 2.6), 0)
        case "read": (visor.x, visor.y) = (b.lookX * 0.34, 0)
        case "code": (visor.x, visor.y) = ((-code).truncatingRemainder(dividingBy: 1), 0)
        default: visor.x = b.lookX * 0.035
        }
        let glass = visor.step(dt, lid: b.eyeOpen + 0.2 * b.eyeWide)

        // He whirls his sword to say hello, and at each call when Claude waits.
        if f.act == .alert, !f.calm {
            let call = since < 20 ? Int(since / 3.4) : 100 + Int((since - 20) / 8)
            if began { answered = call }
            if call != answered {
                answered = call
                turns += 1
            }
        } else if f.act == .wave, began, !f.calm {
            turns += 1
        }
        if turns != 0 {
            whirl.to(turns * 2 * .pi, 90, 13, dt)
            if whirl.x == turns * 2 * .pi {         // the same place, without the turns
                turns = 0
                whirl.x = 0
            }
        }
        let g = grip(f)
        hold.to(g.place, g.k, g.d, dt)
        flip.to(side, 170, 22, dt)
        second.to(party ? 1 : 0, 170, 13, dt)

        // His horns say his mood.
        var horns: CGFloat = 0
        if f.act == .alert || stretch > 0.5 {
            horns = 0.20
        } else if party {
            horns = 0.26
        } else if f.act == .sleep || f.act == .oops || sulk > 0.3 {
            horns = -0.32
        } else if f.act == .dance {
            horns = 0.16 * (1 - beat)
        } else if up > 0.5 {
            horns = 0.14
        }
        horn.to(horns, 200, 13, dt)
        low.to(f.act == .sleep ? -0.13 : f.act == .stretch ? 0.05 : 0, 60, 13, dt)
        flare.to(f.act == .stretch ? 1 : f.act == .alert ? 0.45 : party ? 0.6 : 0, 120, 11, dt)
        bow.to(f.act == .dragged ? sway.x * 0.6 : 0, 100, 10, dt)
        let lit: CGFloat = f.act == .sleep ? 0.2 : 1
        dim += (lit - dim) * min(1, dt * 5)
        if abs(dim - lit) < 0.01 { dim = lit }
        let slash = t - swungAt < 0.2 && edit > 0.2 ? (t - swungAt) * 4 : 0
        return hold.moved + [
            glass, (visor.x + visor.y) * 0.6, whirl.x * 0.9, flip.x * 0.5, second.x * 0.6, horn.x * 0.5, low.x, flare.x * 0.12, dim * 0.2,
            slash, lag.x * 0.3, sway.x * 0.25, heave.x * 0.3, run * 0.3, run > 0.02 ? b.walkPhase * 0.1 : 0, bow.x * 0.5,
        ]
    }

    /// The sword where he holds it; whirled, it turns about its middle, not about his hand: it stays close to him.
    private func wield(_ n: SCNNode) {
        hold.put(n)
        guard whirl.x != 0 else { return }
        let a = hold.s[5].x, c = a + whirl.x, yaw = hold.s[4].x, mx: CGFloat = 0.02, my: CGFloat = 0.40
        let dx = cos(a) * mx - sin(a) * my - (cos(c) * mx - sin(c) * my), dy = sin(a) * mx + cos(a) * my - (sin(c) * mx + cos(c) * my)
        n.position = v3(hold.s[0].x + dx * cos(yaw), hold.s[1].x + dy, hold.s[2].x - dx * sin(yaw))
        n.eulerAngles.z = c
    }

    override func write(_ f: Bip3DFrame, _ t: CGFloat) {
        visor.write()
        var c = blend(Self.cyan, Self.red, wait), h = blend(Self.pink, Self.red, wait)
        c = blend(c, Self.yellow, done)
        h = blend(h, Self.yellow, done * 0.3)
        c = blend(c, Self.pink, hearts)
        c = blend(c, Self.pink, sulk)
        if f.act == .dance, !party, bar % 2 == 1 { swap(&c, &h) }
        cold.turn(blend(0x020304, c, dim))
        hot.turn(blend(0x040203, h, dim))
        for (n, a) in glows { n.opacity = a * dim }
        aside.scale = v3(abs(flip.x) < 0.05 ? 0.05 : flip.x, 1, 1)
        wield(swords[0])
        let s = second.x
        swords[1].isHidden = s < 0.03
        if s >= 0.03 {
            swords[1].position = v3(0.10, 0.52 - 0.2 * (1 - s), -0.5)
            swords[1].eulerAngles = v3(0, 0, -0.78 * s)
            let q = clamp(s, 0.01, 1.1)
            swords[1].scale = v3(q, q, q)
        }
        fig.position.y = low.x
        head.eulerAngles.z = bow.x * 0.3
        let w = 1 + 0.10 * flare.x + 0.10 * heave.x
        skirt.eulerAngles = v3(-0.18 * run, lag.x * 0.45, sway.x * 0.4)
        skirt.scale = v3(w, 1 - 0.22 * heave.x, w)
        for i in 0..<2 {
            let e: CGFloat = i == 0 ? 1 : 1.45, out: CGFloat = i == 0 ? -1 : 1
            cables[i].eulerAngles = v3(1.1 * run + 0.35 * walk * (1 - run), lag.x * 0.3 * e, sway.x * 0.9 * e + lag.x * 0.3 * e)
            cables[i].scale.y = 1 + 0.3 * heave.x
            horns[i].eulerAngles = v3(-0.2, out * 0.22, out * horn.x)
        }
        let a = (t - swungAt) / 0.2, cuts = a >= 0 && a < 1 && edit > 0.2
        cut.isHidden = !cuts
        if cuts {
            let way: CGFloat = swing == 1 ? 1 : -1
            cut.position = v3(0.44, 0.26, 0.52)
            cut.childNodes[0].scale = v3(way, 1, 1)
            cut.opacity = 1 - a * a
            cut.eulerAngles = v3(-0.12, 0, hold.s[5].x - way * 1.05)
        }
        streaks.isHidden = run < 0.03
        if run >= 0.03 {
            let p = b.walkPhase / (2 * .pi)
            for (i, n) in streaks.childNodes.enumerated() {
                let q = (p * 0.8 + CGFloat(i / 2) * 0.37).truncatingRemainder(dividingBy: 1) * 2 * .pi
                n.scale.z = run * (0.75 + 0.35 * sin(q))
                n.opacity = run * (0.55 + 0.4 * cos(q))
            }
        }
        b.mugNode.position = v3(0.52 * side, 0.42, 0.34)
    }
}
