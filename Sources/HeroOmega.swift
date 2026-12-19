import AppKit
import SceneKit

/// Omega, the sarcastic AI: one eye in a white shell. The lids give the mood, the shell opens, the colour tells the state.
final class Omega: HeroRig {
    static let red = 0xFF2A1A, amber = 0xFF9A1A, green = 0x1FE39A, pink = 0xFF4D94
    private let core = SCNNode(), shells = SCNNode(), hold = SCNNode(), top = SCNNode(), bottom = SCNNode(), gyro = SCNNode(),
        wheel = SCNNode(), holo = SCNNode(), streaks = SCNNode()
    private var iris: Glass!, tint: Light!, plates: [SCNNode] = [], aura = SCNNode(), spot = SCNNode(), lines: SCNMaterial!,
        scan = SCNNode()
    private var open = [Spring](repeating: Spring(x: 0.012), count: 6), upper = Spring(x: -0.16), lower = Spring(x: 0.95),
        slant = Spring(x: 0.2), gazeX = Spring(), gazeY = Spring(), pupil = Spring(x: 1), turbine = Spring(), ringX = Spring(x: 0.66),
        ringZ = Spring(x: -0.28), ringS = Spring(x: 1), low = Spring(), page = Spring(), scroll = Spring()
    private var spin: CGFloat = 0, shownSpin: CGFloat = 0, eyeSpin: CGFloat = 0, typed: CGFloat = 0, dim: CGFloat = 1, shut: CGFloat = 0
    override var wide: Bool { run > 0.02 }
    override var blinks: Bool { iris.shown == "red" && iris.shown == iris.wanted && sleep == 0 }
    override func eyeCorners() -> [SCNVector3] { corners(core, 0.265, -0.265, 0.265, 0.30) }

    // MARK: His eye

    private static func eye(_ p: [Int], _ more: ((CGContext) -> Void)? = nil) -> NSImage {
        picture(256, 256, 0.25) { g in
            let c = CGPoint(x: 512, y: 512)
            g.setFillColor(rgb(0x050506).cgColor)
            g.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
            g.drawRadialGradient(
                gradient(p.map { rgb($0) }, [0, 0.1, 0.3, 0.62, 0.8]), startCenter: c, startRadius: 0, endCenter: c, endRadius: 512,
                options: [])
            func spokes(_ n: Int, _ a0: CGFloat, _ r0: CGFloat, _ r1: CGFloat) {
                for i in 0..<n {
                    let a = CGFloat(i) / CGFloat(n) * 2 * .pi + a0
                    g.strokeLineSegments(between: [
                        CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0), CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1),
                    ])
                }
            }
            g.setStrokeColor(rgb(0x000000, 0.3).cgColor)
            g.setLineWidth(9)
            spokes(36, 0, 130, 300)
            g.setStrokeColor(rgb(p[2]).cgColor)
            for (r, l) in [(335, 10), (410, 16)] as [(CGFloat, CGFloat)] {
                g.setLineWidth(l)
                g.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
            g.setStrokeColor(rgb(0x050506).cgColor)
            g.setLineWidth(22)
            spokes(4, 0.6, 320, 430)
            more?(g)
        }
    }
    private func pictures() {
        let dark = 0x050506
        iris.add("red", Self.eye([0xFFFFFF, 0xFFD0B0, Self.red, 0x7A0508, dark]))
        iris.add("amber", Self.eye([0xFFFFFF, 0xFFE9A8, Self.amber, 0x8A3A00, dark]))
        iris.add("green", Self.eye([0xFFFFFF, 0xB6FFE4, Self.green, 0x0B6B4C, dark]))
        iris.add(
            "heart",
            Self.eye([0x8A0B40, 0x7A0A38, 0x520526, 0x2A0314, dark]) { g in
                g.setShadow(offset: .zero, blur: 10, color: rgb(Self.pink).cgColor)
                g.setFillColor(rgb(0xFF6BA6).cgColor)
                let h = CGMutablePath()
                h.move(to: CGPoint(x: 512, y: 250))
                h.addCurve(to: CGPoint(x: 512, y: 640), control1: CGPoint(x: 120, y: 520), control2: CGPoint(x: 300, y: 860))
                h.addCurve(to: CGPoint(x: 512, y: 250), control1: CGPoint(x: 724, y: 860), control2: CGPoint(x: 904, y: 520))
                g.addPath(h)
                g.fillPath()
            })
        iris.add(
            "spiral",
            Self.eye([0x3A0604, 0x3A0604, 0x300504, 0x200303, dark]) { g in
                g.setStrokeColor(rgb(0xFF5A40).cgColor)
                g.setLineWidth(52)
                g.setLineCap(.round)
                g.addLines(
                    between: (0...80).map { i in
                        let a = CGFloat(i) / 80 * 5 * .pi, r = 20 + CGFloat(i) / 80 * 360
                        return CGPoint(x: 512 + cos(a) * r, y: 512 + sin(a) * r)
                    })
                g.strokePath()
            })
        iris.add(
            "radar",
            Self.eye([0x2A0403, 0x2A0403, 0x260403, 0x1A0202, dark]) { g in
                for i in 0..<30 {
                    g.setFillColor(rgb(Self.red, pow(1 - CGFloat(i) / 30, 2)).cgColor)
                    g.move(to: CGPoint(x: 512, y: 512))
                    g.addArc(
                        center: CGPoint(x: 512, y: 512), radius: 400, startAngle: CGFloat(i) * 0.085,
                        endAngle: CGFloat(i + 1) * 0.085 + 0.01, clockwise: false)
                    g.closePath()
                    g.fillPath()
                }
                g.setStrokeColor(rgb(0xFF6A50).cgColor)
                g.setLineWidth(12)
                for r in [CGFloat(130), 265, 400] { g.strokeEllipse(in: CGRect(x: 512 - r, y: 512 - r, width: 2 * r, height: 2 * r)) }
                g.setFillColor(rgb(0xFFFFFF).cgColor)
                g.fillEllipse(in: CGRect(x: 670, y: 570, width: 60, height: 60))
                g.fillEllipse(in: CGRect(x: 350, y: 660, width: 44, height: 44))
            })
    }

    override func dress() {
        light(
            studio(
                0xFFFFFF, 0xB9C0CA, 0x5E646E,
                [
                    Soft(u: 0.28, v: 0.72, w: 0.16, h: 0.22, c: 0xFFFFFF), Soft(u: 0.7, v: 0.6, w: 0.05, h: 0.6, c: 0xFFFFFF),
                    Soft(u: 0.5, v: 0.4, w: 0.02, h: 0.5, c: 0x20242A),
                ]), 0.95, [sun(0xFFFFFF, 380, -2, 4, 3), sun(0xBFD8FF, 300, 4, 1, -2)])
        let white = pbr(0xF3F5F7, 0.18, coat: 1), blk = pbr(0x0B0C0E, 0.08, coat: 1), met = pbr(0x8B929B, 0.25, metal: 1),
            lit = sign(Self.red)
        core.position = v3(0, 0.62, 0)
        fig.addChildNode(core)
        core.addChildNode(shells)
        core.addChildNode(
            fuse([
                orb(0.335, blk, seg: 32), at(cyl(0.16, 0.06, met), 0, 0, -0.36, rx: .pi / 2),
                at(ring(0.262, 0.022, met), 0, 0, 0.225, rx: .pi / 2), at(ring(0.222, 0.012, blk), 0, 0, 0.25, rx: .pi / 2),
            ]))
        // the shell: six plates cut round the eye
        func P(_ t: Float, _ f: Float, _ r: Float) -> F3 { F3(sin(t) * cos(f) * r, sin(t) * sin(f) * r, cos(t) * r) }
        for i in 0..<6 {
            let a = Float(i) / 6 * 2 * .pi, f0 = a + 0.03, f1 = a + .pi / 3 - 0.03, t0: Float = 0.86, t1: Float = 2.5, r0: Float = 0.35,
                r1: Float = 0.385
            var w = [sheet(white, 10, 14) { u, v in P(t0 + (t1 - t0) * v, f0 + (f1 - f0) * u, r1) }]
            for e in [Float(0), 1] {
                w.append(sheet(white, 1, 14) { u, v in P(t0 + (t1 - t0) * v, f0 + (f1 - f0) * e, r0 + (r1 - r0) * u) })
                w.append(sheet(white, 10, 1) { u, v in P(t0 + (t1 - t0) * e, f0 + (f1 - f0) * u, r0 + (r1 - r0) * v) })
            }
            let n = fuse(w)
            plates.append(n)
            shells.addChildNode(n)
        }
        iris = Glass(
            sheet(sign(0), 18, 18) { u, v in
                let x = (u - 0.5) * 2, y = (0.5 - v) * 2, qx = x * 0.212, qy = y * 0.212
                return F3(qx, qy, 0.262 + 0.085 * (1 - (qx * qx + qy * qy) / 0.045))
            },
            make: {
                let m = sign(0)
                m.diffuse.contents = $0
                return m
            }, slot: { $0.diffuse })
        pictures()
        core.addChildNode(iris.on)
        aura = halo(Self.red, 1.0, 1.0, 0.4)
        aura.position = v3(0, 0, 0.42)
        core.addChildNode(aura)
        // the lids, and the same ones shut, for a blink
        let lid = pbr(0x3A3F48, 0.3, metal: 0.6, coat: 0.6), chrome = pbr(0xD5DAE0, 0.2, metal: 1)
        func half(_ k: Float, _ seen: Int) -> SCNNode {
            let n = fuse([
                sheet(lid, 22, 10) { u, v in
                    let a = u * .pi, t = v * 1.5
                    return F3(cos(a) * 0.262, k * sin(a) * sin(t) * 0.262, sin(a) * cos(t) * 0.285)
                },
                tube(
                    (0...8).map {
                        let a = Float($0) / 8 * .pi
                        return F3(cos(a) * 0.262, 0, sin(a) * 0.287)
                    }, 0.011, chrome, ends: false),
            ])
            n.categoryBitMask = seen
            return n
        }
        hold.position = v3(0, 0, 0.1)
        core.addChildNode(hold)
        hold.addChildNode(top)
        hold.addChildNode(bottom)
        top.addChildNode(half(1, Bip3D.openEyes))
        bottom.addChildNode(half(-1, Bip3D.openEyes))
        hold.addChildNode(at(half(1, Bip3D.shutEyes), 0, 0, 0, rx: 0.25))
        hold.addChildNode(at(half(-1, Bip3D.shutEyes), 0, 0, 0, rx: 0.25))
        // the ring with its ticks, round him
        gyro.position = v3(0, 0.62, 0)
        fig.addChildNode(gyro)
        gyro.addChildNode(wheel)
        wheel.addChildNode(
            fuse(
                [ring(0.53, 0.009, met, seg: 64), at(orb(0.032, blk), 0.424, 0, 0.318)]
                    + (0..<36).map {
                        let a = CGFloat($0) / 36 * 2 * .pi
                        return at(
                            box(0.007, $0 % 3 == 0 ? 0.05 : 0.024, 0.007, 0, $0 % 9 == 0 ? lit : met), cos(a) * 0.53, 0, sin(a) * 0.53)
                    }))
        let ember = aura.geometry!.firstMaterial!
        let sat = halo(0, 0.2)
        sat.geometry!.materials = [ember]
        sat.position = v3(0.424, 0, 0.334)
        wheel.addChildNode(sat)
        spot = halo(0, 0.8, 0.14, 0.4)
        spot.geometry!.materials = [ember]
        spot.position = v3(0, 0.02, 0)
        b.scene.rootNode.addChildNode(spot)
        Bip3D.noShadow(spot)
        // what he works on, thrown by his eye: a page of light
        let frame = haze(
            Self.red,
            picture(256, 192) { g in
                g.setFillColor(rgb(0xFFFFFF, 0.20).cgColor)
                g.fill(CGRect(x: 0, y: 0, width: 256, height: 192))
                g.setStrokeColor(rgb(0xFFFFFF, 0.95).cgColor)
                g.setLineWidth(8)
                g.stroke(CGRect(x: 4, y: 4, width: 248, height: 184))
            })
        lines = haze(
            0xFFFFFF,
            picture(256, 256) { g in
                var s: UInt64 = 5
                func r() -> CGFloat {
                    s = s &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat((s >> 33) % 1000) / 1000
                }
                for i in 0..<8 {
                    let x = [26, 46, 46, 66, 66, 46, 26, 26][i] as CGFloat, w = 60 + r() * 90
                    g.setFillColor(rgb(0xFFFFFF, 0.95).cgColor)
                    g.fill(CGRect(x: x, y: 256 - CGFloat(i) * 32 - 22, width: w, height: 13))
                    if r() > 0.4, x + w < 190 { g.fill(CGRect(x: x + w + 12, y: 256 - CGFloat(i) * 32 - 22, width: 34, height: 13)) }
                }
            })
        lines.transparent.wrapT = .repeat
        lines.transparent.wrapS = .repeat
        let W: Float = 0.56, H: Float = 0.42, pos = F3(0.74, 0.46, 0.42), tilted = simd_quatf(angle: -0.18, axis: F3(1, 0, 0)),
            apex = F3(0.10, 0.60, 0.33)
        func on(_ x: Float, _ y: Float, _ z: Float = 0) -> F3 { pos + tilted.act(F3(x, y, z)) }
        let fr = sheet(frame, 1, 1) { u, v in on((u - 0.5) * W, (0.5 - v) * H) },
            li = sheet(lines, 1, 1) { u, v in on((u - 0.5) * W * 0.9, (0.5 - v) * H * 0.84, 0.004) }
        let ray = sign(Self.red)
        ray.transparency = 0.2
        ray.blendMode = .alpha
        ray.writesToDepthBuffer = false
        let c = [on(-W / 2, H / 2), on(W / 2, H / 2), on(W / 2, -H / 2), on(-W / 2, -H / 2)],
            beam = facets((0..<4).map { (apex, c[$0], c[($0 + 1) % 4]) }, ray)
        scan = sheet(frame, 1, 1) { u, v in on((u - 0.5) * W * 0.96, (0.5 - v) * 0.035, 0.008) }
        for (i, n) in [beam, fr, li, scan].enumerated() {
            n.renderingOrder = 60 + i
            holo.addChildNode(n)
        }
        holo.isHidden = true
        fig.addChildNode(holo)
        let trail = trailHaze(Self.red)
        for (y, h, l) in [(CGFloat(0.86), CGFloat(0.07), CGFloat(0.85)), (0.62, 0.22, 1.3), (0.38, 0.07, 1.0)] {
            for x in [CGFloat(-0.15), 0.15] {
                let s = sheet(trail, 2, 1) { u, v in F3(Float(x), Float((0.5 - CGFloat(v)) * h), Float(-0.2 - l * (1 - CGFloat(u)))) }
                s.position.y = y
                s.renderingOrder = 55
                streaks.addChildNode(s)
            }
        }
        streaks.isHidden = true
        b.root.addChildNode(streaks)
        Bip3D.noShadow(streaks)
        tint = Light(Self.red, [lit, ember, frame, ray, trail])
        ready(iris)
    }

    // MARK: How he moves

    override func body(_ m: inout Motion, _ f: Bip3DFrame, _ t: CGFloat) {
        let rest = -0.30 * side
        if walk < 0.5 {
            m.yaw = rest + f.mood.turn + (f.mood.dizzy ? 0.14 * sin(t * 2.1) : 0)
            m.pitch = 0
        }
        m.bob = 0
        switch f.act {
        case .walk:
            m.pitch = f.running ? 0.20 : 0.08
            m.roll = 0
        case .dance:
            m.yaw = rest
            m.roll = 0
        case .code: m.yaw = -0.14 * side
        case .alert:
            m.yaw = -0.16 * side
            m.roll = 0
        case .oops: m.pitch = 0.34 * smooth(0.2, 0.35, since) * (1 - smooth(1.1, 1.4, since))
        case .sleep: m.roll = 0
        default: break
        }
        if f.run > 0.005 {
            m.pitch += (0.22 - m.pitch) * f.run
            m.roll *= 1 - f.run
        }
    }

    override func stroke(_ hand: Int, _ t: CGFloat) { typed += 0.032 }

    /// What he does with Claude's tool: writes or reads a page of light, grinds while a command runs, searches.
    private enum Job { case none, writes, reads, grinds, searches }
    private func job(_ f: Bip3DFrame) -> Job {
        guard f.act == .code, !f.cheer, f.run < 0.3 else { return .none }
        switch f.work {
        case .run: return .grinds
        case .read: return .reads
        case .web: return .searches
        case .edit, .other: return .writes
        }
    }

    /// What his eye shows.
    private func face(_ f: Bip3DFrame, _ job: Job) -> String {
        if f.mood.dizzy { return "spiral" }
        if f.mood.hearts { return "heart" }
        if party { return "green" }
        if wait > 0.5 || f.act == .alert { return "amber" }
        return job == .searches ? "radar" : "red"
    }

    /// The look in his eye: the lids (how far down the upper one, how far down the lower one, slanted), where the eye
    /// turns, how big the pupil, how quick it all is.
    private struct Look {
        var upper: CGFloat = -0.16, lower: CGFloat = 0.95, slant: CGFloat = 0.20
        var x: CGFloat, y: CGFloat, pupil: CGFloat = 1, k: CGFloat = 190
        mutating func lids(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat) { (upper, lower, slant) = (a, b, c) }
    }
    /// `call`: seconds into the burst that calls you, or -1; `sighs`: a command that takes its time.
    private func look(_ f: Bip3DFrame, _ job: Job, _ t: CGFloat, call: CGFloat, sighs: Bool) -> Look {
        var l = Look(x: b.lookX * 0.52, y: b.lookY * 0.17)
        let beatWay: CGFloat = bar % 2 == 0 ? 1 : -1
        switch f.act {
        case .look: l.lids(-0.10, 0.70, (0.20 + 0.12 * b.lookX))                    // a look askance
        case .alert:                                                                // wide, then he rolls his eye
            if call >= 0.75, call < 1.5, since > 2 {
                l.lids(-0.10, 0.6, 0.22 * side)
                (l.x, l.y, l.pupil) = (-0.35 * side, -0.30, 0.85)
            } else {
                l.lids(-0.95, 0.95, -0.08 * side)
                (l.x, l.y, l.pupil) = (b.lookX * 0.55, 0.02, call >= 0 && call < 0.4 ? 1.24 : 1.12)
            }
        case .dance:
            if party { l.lids(-0.36, 0.45, 0.12) } else { l.lids(-0.03, 0.72, 0.16 * beatWay) }
            (l.x, l.y) = (-0.18 * beatWay, 0)
        case .wave:
            l.lids(-0.30, 0.55, 0.22 * side)
            (l.x, l.y) = (0.30 * side, -0.06)
        case .dragged:
            l.lids(-0.98, 0.98, sway.x * 0.5)
            (l.x, l.y, l.pupil) = (sway.x * 0.5, 0.15, 0.72)
        case .stretch:
            if since < 1.7 { l.lids(0.18, 0.40, 0) } else { l.lids(-0.5, 0.9, 0.1) }
            (l.x, l.y, l.k) = (0, -0.28, 60)
        case .oops:
            if since < 0.25 { l.lids(-0.98, 0.98, 0) } else { l.lids(0.06, 0.42, -0.14 * side) }
            (l.x, l.y, l.pupil) = since < 0.25 ? (0, 0, 0.7) : (0, 0.2, 1)
        case .sleep:
            l.lids(0.25, 0.25, 0)
            (l.x, l.y, l.k) = (0, 0.14, 50)
        case .code where f.cheer: l.lids(-0.36, 0.45, 0.12)
        default: break
        }
        switch job {
        case .writes:
            l.lids(-0.30, 0.72, 0.10 * side)
            (l.x, l.y) = (0.56 * side + b.lookX * 0.05, 0.22 + 0.04 * b.lookY)
        case .reads:
            l.lids(-0.26, 0.60, 0)
            (l.x, l.y) = (0.56 * side, 0.18)
        case .searches:
            l.lids(-0.80, 0.95, 0)
            (l.x, l.y) = (b.lookX * 0.35, -0.1)
        case .grinds:
            l.lids(-0.06, 0.60, 0.16 * side)
            (l.x, l.y) = sighs ? (-0.4 * side, -0.2) : (0.1 * side, 0.05)
        case .none: break
        }
        if f.mood.hearts {
            l.lids(-0.55, 0.42, 0)
            l.pupil = 1.06 + 0.08 * sin(at15(t) * 8)
        }
        if sulk > 0.3 { l.lids(-0.02, 0.46, 0.26 * side) }
        if f.mood.dizzy {
            l.lids(-0.75, 0.95, 0.2 * sin(t * 4.2))
            l.pupil = 1.1
        }
        if f.mood.mug {
            l.lids(0.02, 0.62, 0.16 * side)
            (l.x, l.y) = (0.5 * side, 0.15)
        }
        if up > 0.5 {
            l.lids(-0.98, 0.98, 0)
            (l.x, l.y, l.pupil) = (0, -0.42, 0.85)
        }
        if walk > 0.5 {
            if run > 0.5 { l.lids(-0.24, 0.48, 0) } else { l.lids(-0.2, 0.9, 0.12) }
            (l.x, l.y) = (b.yaw > 0 ? -0.25 : 0.25, 0)
        }
        return l
    }

    /// How far one plate of his shell is open. `hat`: the one on top, which he raises to say hello.
    private func gap(_ i: Int, _ f: Bip3DFrame, _ job: Job, _ t: CGFloat, hat: Int) -> CGFloat {
        if party { return (since / 0.63).truncatingRemainder(dividingBy: 1) < 0.5 && !f.calm ? 0.17 : 0 }       // a slow clap
        switch f.act {
        case .alert: return 0.075
        case .dance:
            let right = i == 0 || i == 5 || i == 1
            return 0.012 + (right == (bar % 2 == 0) ? 0.10 * (1 - beat) : 0)
        case .wave: return i == hat ? 0.16 + 0.05 * sin(since * 11) : 0.012
        case .dragged: return 0.06 + 0.03 * sin(t * 14 + CGFloat(i) * 2)
        case .stretch: return since < 1.8 ? 0.19 : 0.012
        case .oops: return since < 0.2 ? 0.14 : 0
        case .sleep: return 0
        default: break
        }
        if up > 0.5 || f.mood.hearts { return 0.05 }
        if job == .searches { return 0.045 }
        if job == .grinds { return 0.028 }
        if run > 0.5 { return i == 0 || i == 5 ? 0.03 : 0.045 }
        return 0.012
    }

    /// His ring: bent, leaning, how wide, how fast its ticks go round.
    private func ringPose(_ f: Bip3DFrame, _ job: Job, _ t: CGFloat, call: CGFloat) -> (x: CGFloat, z: CGFloat, size: CGFloat, spin: CGFloat) {
        if run > 0.5 { return (0.06, 0, 1, 6) }
        if party { return (0.5, 0.35, 1.1, f.act == .dance && !f.calm ? 2 : 0) }
        switch f.act {
        case .alert: return (0.30, 0.30 * side, call >= 0 && call < 0.4 ? 1.16 : 1.06, call >= 0 ? 1.6 : 0)
        case .dance: return (0.45, bar % 2 == 0 ? 0.42 : -0.42, 1, 2)
        case .sleep: return (0.12, -0.08, 0.88, 0)
        case .stretch: return (1.2, -0.28 + lag.x * 0.5, 1.22, 0)
        case .dragged: return (0.66, sway.x * 2, 1, 0)
        default: break
        }
        if f.mood.dizzy { return (0.66, 0.5 * sin(t * 3), 1, 3) }
        let lean = -0.28 * side + lag.x * 0.5
        if job == .searches { return (1.15, lean, 1, 2.4) }
        return (job == .grinds ? 0.9 : 0.66, lean, 1, walk > 0.5 ? 2 : 0)
    }

    override func own(_ f: Bip3DFrame, _ dt: CGFloat, _ t: CGFloat) -> [CGFloat] {
        let job = job(f), call = f.act == .alert ? burst(1.5, every: 3.4, then: 8) : -1
        let sighs = job == .grinds && since > 2 && burst(0.9, every: 3.4, then: 8) >= 0
        iris.want(face(f, job))
        let l = look(f, job, t, call: call, sighs: sighs)
        upper.to(l.upper, l.k, 20, dt)
        lower.to(l.lower, l.k, 20, dt)
        slant.to(l.slant, 130, 15, dt)
        gazeX.to(l.x, 150, 18, dt)
        gazeY.to(l.y, 150, 18, dt)
        pupil.to(l.pupil, 200, 18, dt)
        let ownLids = f.act == .sleep || f.act == .dance || party || f.mood.dizzy || f.mood.hearts || f.mood.mug
        shut = ownLids ? 0 : clamp((1 - b.eyeOpen) / 0.9, 0, 1)
        let reads = job == .reads
        iris.x = gazeX.x * 0.16 + (reads ? b.lookX * 0.07 : 0)
        iris.y = gazeY.x * 0.2 + (reads ? b.lookY * 0.05 - 0.05 : 0)
        iris.zoom = pupil.x

        // The shell opens and flaps; it turns like a lock while a command runs, and comes to rest on a notch.
        let notch = CGFloat.pi / 3
        let hat = ((1 - Int((turbine.x / notch).rounded())) % 6 + 6) % 6
        for i in 0..<6 {
            let slow = f.act == .stretch
            open[i].to(gap(i, f, job, t, hat: hat), slow ? 60 : 340, slow ? 9 : 17, dt)
        }
        if job == .grinds, !f.calm {
            let n = since < 20 ? Int(since / 1.35) : 14 + Int((since - 20) / 3)
            turbine.to(CGFloat(n) * notch, 420, 27, dt)
        } else {
            turbine.to((turbine.x / notch).rounded() * notch, 200, 18, dt)
        }
        let r = ringPose(f, job, t, call: call)
        ringX.to(r.x, 70, 11, dt)
        ringZ.to(r.z, 90, 9, dt)
        ringS.to(r.size, 90, 12, dt)
        if !f.calm || walk > 0.5 { spin += dt * r.spin }
        // What may last turns in steps, fewer frames.
        shownSpin = job == .searches || f.act == .alert ? (spin * 7.5).rounded(.down) / 7.5 : spin

        low.to(f.act == .sleep ? -0.17 : f.act == .stretch ? 0.06 : f.act == .alert ? 0.05 : 0, 60, 13, dt)
        page.to(job == .writes || reads ? 1 : 0, 170, 17, dt)
        scroll.to(typed, 170, 22, dt)
        eyeSpin = job == .searches && !f.calm ? at15(t) * 3 : f.mood.dizzy ? -t * 5 : 0
        let lit: CGFloat = f.act == .sleep ? 0.12 : 1
        dim += (lit - dim) * min(1, dt * 5)
        if abs(dim - lit) < 0.01 { dim = lit }
        let glass = iris.step(dt, lid: 1)
        return open.map(\.x) + [
            glass, upper.x * 0.28, lower.x * 0.28, slant.x * 0.26, gazeX.x * 0.35, gazeY.x * 0.35, pupil.x * 0.08, shut * 0.2,
            turbine.x * 0.35, shownSpin * 0.4, ringX.x * 0.5, ringZ.x * 0.5, ringS.x * 0.5, low.x, page.x * 0.3,
            page.x > 0.02 ? scroll.x * 0.36 : 0, reads ? iris.x * 0.4 : 0, reads ? b.lookY * 0.16 : 0, eyeSpin * 0.2, dim * 0.2, run * 0.3,
        ]
    }

    override func write(_ f: Bip3DFrame, _ t: CGFloat) {
        iris.write()
        iris.on.eulerAngles.z = eyeSpin.truncatingRemainder(dividingBy: 2 * .pi)
        var c = blend(Self.red, Self.amber, wait)
        c = blend(c, Self.green, done)
        c = blend(c, Self.pink, hearts)
        tint.turn(blend(0x080202, c, dim))
        aura.opacity = 0.4 * dim
        spot.opacity = 0.4 * dim * max(0, 1 - b.flipK * 4) * max(0.2, 1 - b.lastLift * 1.5)
        fig.position.y = low.x
        core.eulerAngles = v3(gazeY.x, gazeX.x, f.act == .dragged ? sway.x * 0.4 : 0)
        shells.eulerAngles.z = turbine.x
        for (i, p) in plates.enumerated() {
            let q = CGFloat(i) / 6 * 2 * .pi + .pi / 6, o = open[i].x
            p.position = v3(cos(q) * o, sin(q) * o, -o * 0.4)
        }
        hold.eulerAngles.z = slant.x * (1 - shut)
        top.eulerAngles.x = upper.x + (0.25 - upper.x) * shut
        bottom.eulerAngles.x = lower.x + (0.25 - lower.x) * shut
        gyro.eulerAngles = v3(ringX.x, 0, ringZ.x)
        gyro.size(ringS.x)
        wheel.eulerAngles.y = -shownSpin
        holo.isHidden = page.x < 0.03
        if !holo.isHidden {
            holo.opacity = min(1, page.x)
            holo.scale = v3(side, 1, 1)                             // (its lines still start on the left)
            var along = SCNMatrix4MakeScale(side, 1, 1)
            along.m42 = read > 0.5 ? 0 : scroll.x.truncatingRemainder(dividingBy: 1)
            lines.transparent.contentsTransform = along
            scan.isHidden = read < 0.5
            scan.position = v3(0, -b.lookY * 0.16 + 0.10, 0)
        }
        streaks.isHidden = run < 0.03
        if run >= 0.03 {
            let p = b.walkPhase / (2 * .pi)
            for (i, n) in streaks.childNodes.enumerated() {
                let q = (p * 0.8 + CGFloat(i / 2) * 0.37) * 2 * .pi
                n.scale.z = run * (0.75 + 0.3 * sin(q))
                n.opacity = run * (0.5 + 0.35 * cos(q))
            }
        }
        b.mugNode.position = v3(0.62 * side, 0.44, 0.34)
    }
}
