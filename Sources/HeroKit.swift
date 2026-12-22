import AppKit
import SceneKit

// Tools to build the characters (see `HeroRig`): simple solids, bent sheets with a picture on them, lit signs, glows.
// Everything is sized for what is seen: a character is about 150 pixels wide.

typealias F3 = SIMD3<Float>
func v3(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNVector3 { SCNVector3(x, y, z) }
/// A colour from its code, 0xRRGGBB.
func rgb(_ h: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func clamp(_ x: Float, _ a: Float = 0, _ b: Float = 1) -> Float { min(max(x, a), b) }
func clamp(_ v: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { min(b, max(a, v)) }
/// 0 up to `a`, 1 from `b` on, and a soft slope in between.
func smooth(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
    let k = clamp((x - a) / (b - a), 0, 1)
    return k * k * (3 - 2 * k)
}
/// From colour `a` (`k` 0) to colour `b` (1).
func blend(_ a: Int, _ b: Int, _ k: CGFloat) -> Int {
    let q = clamp(k, 0, 1)
    func c(_ s: Int) -> Int {
        let x: CGFloat = CGFloat((a >> s) & 255)
        let y: CGFloat = CGFloat((b >> s) & 255)
        let v: CGFloat = x * (1 - q) + y * q
        return Int(v.rounded())
    }
    return c(16) << 16 | c(8) << 8 | c(0)
}
extension SCNNode {
    /// Its size, 0...1 and a little over; gone at 0.
    func size(_ k: CGFloat) {
        let q = max(k, 0.0001)
        scale = v3(q, q, q)
        isHidden = k < 0.02
    }
}

// MARK: - Shapes

func node(_ pts: [F3], _ nor: [F3], _ idx: [Int32], _ mat: SCNMaterial, uv: [CGPoint]? = nil) -> SCNNode {
    var src = [SCNGeometrySource(vertices: pts.map { SCNVector3($0) }), SCNGeometrySource(normals: nor.map { SCNVector3($0) })]
    // Every shape has texture coordinates, so that shapes of one material can be melted into one.
    src.append(SCNGeometrySource(textureCoordinates: uv ?? [CGPoint](repeating: .zero, count: pts.count)))
    let g = SCNGeometry(sources: src, elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    g.firstMaterial = mat
    return SCNNode(geometry: g)
}
/// Triangles with hard edges.
func facets(_ tris: [(F3, F3, F3)], _ mat: SCNMaterial, from c: F3? = nil) -> SCNNode {
    var p: [F3] = [], n: [F3] = [], idx: [Int32] = []
    for t in tris {
        var (a, b, d) = t
        var nn = simd_cross(b - a, d - a)
        if simd_length(nn) < 1e-9 { continue }
        nn = simd_normalize(nn)
        if let c, simd_dot(nn, (a + b + d) / 3 - c) < 0 {
            swap(&b, &d)
            nn = -nn
        }
        let o = Int32(p.count)
        p += [a, b, d]
        n += [nn, nn, nn]
        idx += [o, o + 1, o + 2]
    }
    return node(p, n, idx, mat)
}
/// Rings joined into a hard-edged body, closed at both ends.
func loft(_ rings: [[F3]], _ mat: SCNMaterial) -> SCNNode {
    var t: [(F3, F3, F3)] = []
    let all = rings.flatMap { $0 }, c = all.reduce(F3(repeating: 0), +) / Float(all.count), n = rings[0].count
    for r in 0..<(rings.count - 1) {
        for i in 0..<n {
            let j = (i + 1) % n
            t.append((rings[r][i], rings[r][j], rings[r + 1][j]))
            t.append((rings[r][i], rings[r + 1][j], rings[r + 1][i]))
        }
    }
    for r in [rings.first!, rings.last!] {
        let m = r.reduce(F3(repeating: 0), +) / Float(n)
        for i in 0..<n { t.append((m, r[i], r[(i + 1) % n])) }
    }
    return facets(t, mat, from: c)
}
/// A sheet bent in space with a picture on it: `f(u, v)`, u to the right, v down.
func sheet(_ mat: SCNMaterial, _ U: Int = 24, _ V: Int = 10, _ f: (Float, Float) -> F3) -> SCNNode {
    var p: [F3] = [], n: [F3] = [], uv: [CGPoint] = [], idx: [Int32] = []
    for j in 0...V {
        for i in 0...U {
            let u = Float(i) / Float(U), v = Float(j) / Float(V), e: Float = 0.003
            let c = simd_cross(f(u, v + e) - f(u, v - e), f(u + e, v) - f(u - e, v))
            p.append(f(u, v))
            n.append(simd_length(c) > 1e-12 ? simd_normalize(c) : F3(0, 0, 1))
            uv.append(CGPoint(x: CGFloat(u), y: CGFloat(v)))
        }
    }
    for j in 0..<V {
        for i in 0..<U {
            let a = Int32(j * (U + 1) + i), b = a + 1, c = a + Int32(U + 1), d = c + 1
            idx += [a, c, b, b, c, d]
        }
    }
    return node(p, n, idx, mat, uv: uv)
}
func at(_ n: SCNNode, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, rx: CGFloat = 0, ry: CGFloat = 0, rz: CGFloat = 0) -> SCNNode {
    n.position = v3(x, y, z)
    n.eulerAngles = v3(rx, ry, rz)
    return n
}
func solid(_ g: SCNGeometry, _ m: SCNMaterial) -> SCNNode {
    g.materials = [m]
    return SCNNode(geometry: g)
}
func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ c: CGFloat, _ m: SCNMaterial) -> SCNNode {
    let g = SCNBox(width: w, height: h, length: l, chamferRadius: c)
    g.chamferSegmentCount = c > 0.02 ? 3 : 1
    return solid(g, m)
}
func cyl(_ r: CGFloat, _ h: CGFloat, _ m: SCNMaterial, seg: Int = 24) -> SCNNode {
    let g = SCNCylinder(radius: r, height: h)
    g.radialSegmentCount = seg
    return solid(g, m)
}
func ring(_ R: CGFloat, _ r: CGFloat, _ m: SCNMaterial, seg: Int = 48) -> SCNNode {
    let g = SCNTorus(ringRadius: R, pipeRadius: r)
    g.ringSegmentCount = seg
    g.pipeSegmentCount = 8
    return solid(g, m)
}
func orb(_ r: CGFloat, _ m: SCNMaterial, seg: Int = 16) -> SCNNode {
    let g = SCNSphere(radius: r)
    g.segmentCount = seg
    return solid(g, m)
}
func shape(_ b: NSBezierPath, _ depth: CGFloat, _ ch: CGFloat, _ m: SCNMaterial) -> SCNNode {
    b.flatness = 0.004
    let g = SCNShape(path: b, extrusionDepth: depth)
    g.chamferRadius = ch
    return solid(g, m)
}
/// A soft tube through the points.
func tube(_ pts: [F3], _ r: Float, _ m: SCNMaterial, taper: Float = 1, ends: Bool = true) -> SCNNode {
    func q(_ t: Float) -> F3 {
        let x = clamp(t) * Float(pts.count - 1), i = min(Int(x), pts.count - 2), f = x - Float(i)
        let a = pts[max(0, i - 1)], b = pts[i], c = pts[i + 1], d = pts[min(pts.count - 1, i + 2)]
        let k1: F3 = c - a
        var k2: F3 = a * 2
        k2 -= b * 5
        k2 += c * 4
        k2 -= d
        var k3: F3 = (b - c) * 3
        k3 += d
        k3 -= a
        var o: F3 = b * 2
        o += k1 * f
        o += k2 * (f * f)
        o += k3 * (f * f * f)
        return o * 0.5
    }
    let N = 8 * (pts.count - 1), S = 8
    var p: [F3] = [], n: [F3] = [], idx: [Int32] = []
    for i in 0...N {
        let t = Float(i) / Float(N), c = q(t), d = simd_normalize(q(t + 0.01) - q(t - 0.01)),
            ref: F3 = abs(d.z) < 0.9 ? F3(0, 0, 1) : F3(0, 1, 0), a = simd_normalize(simd_cross(d, ref)), b = simd_cross(d, a),
            rr = r * (1 + (taper - 1) * t)
        for j in 0...S {
            let w = Float(j) / Float(S) * 2 * .pi, dir = a * cos(w) + b * sin(w)
            p.append(c + dir * rr)
            n.append(dir)
        }
    }
    for i in 0..<N {
        for j in 0..<S {
            let a = Int32(i * (S + 1) + j), b = a + 1, c = a + Int32(S + 1), d = c + 1
            idx += [a, c, b, b, c, d]
        }
    }
    let o = node(p, n, idx, m)
    if ends {
        for (k, e) in [pts.first!, pts.last!].enumerated() {
            let s = orb(CGFloat(k == 0 ? r : r * taper), m, seg: 10)
            s.simdPosition = e
            o.addChildNode(s)
        }
    }
    return o
}
func group(_ n: [SCNNode]) -> SCNNode {
    let g = SCNNode()
    n.forEach { g.addChildNode($0) }
    return g
}
/// What never moves apart, melted into one shape: one drawing per material.
func fuse(_ n: [SCNNode]) -> SCNNode { group(n).flattenedClone() }

// MARK: - Materials

/// The same material is made only once for a character, so `fuse` melts together what shares it.
private var made: [String: SCNMaterial] = [:]
func forgetMaterials() { made.removeAll() }
private func once(_ k: String, _ make: () -> SCNMaterial) -> SCNMaterial {
    if let m = made[k] { return m }
    let m = make()
    m.isDoubleSided = true
    made[k] = m
    return m
}
func pbr(_ c: Int, _ rough: CGFloat, metal: CGFloat = 0, coat: CGFloat = 0) -> SCNMaterial {
    once("\(c) \(rough) \(metal) \(coat)") { pbr(rgb(c), rough, metal: metal, coat: coat) }
}
func pbr(_ c: Any, _ rough: CGFloat, metal: CGFloat = 0, coat: CGFloat = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = c
    m.diffuse.mipFilter = .linear
    m.roughness.contents = rough
    m.metalness.contents = metal
    m.isDoubleSided = true
    if coat > 0 {
        m.clearCoat.contents = coat
        m.clearCoatRoughness.contents = 0.05
    }
    return m
}
func neon(_ c: Int) -> SCNMaterial { once("n\(c)") { sign(c) } }
/// A lit sign of its own: its colour may change.
func sign(_ c: Int) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .constant
    m.diffuse.contents = rgb(c)
    m.isDoubleSided = true
    return m
}

// MARK: - Pictures and light

func picture(_ w: Int, _ h: Int, _ scale: CGFloat = 1, _ draw: (CGContext) -> Void) -> NSImage {
    let r = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: r)!
    let old = NSGraphicsContext.current
    NSGraphicsContext.current = c
    c.cgContext.scaleBy(x: scale, y: scale)
    draw(c.cgContext)
    c.flushGraphics()
    NSGraphicsContext.current = old
    let i = NSImage(size: NSSize(width: w, height: h))
    i.addRepresentation(r)
    return i
}
func gradient(_ c: [NSColor], _ at: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: c.map(\.cgColor) as CFArray, locations: at)!
}
private let haloMask = picture(128, 128) { g in
    g.drawRadialGradient(
        gradient([0.85, 0.5, 0.24, 0.09, 0.02, 0].map { rgb(0xFFFFFF, $0) }, [0, 0.12, 0.28, 0.5, 0.75, 1]),
        startCenter: CGPoint(x: 64, y: 64), startRadius: 0, endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
}
/// Fading from one end to the other (u), and towards both edges (v).
private let trailMask = picture(128, 32) { g in
    for y in 0..<32 {
        let e = 1 - pow(abs(CGFloat(y) - 15.5) / 16, 2)
        g.drawLinearGradientRow(y, [0, 0.15 * e, 0.9 * e, 0])
    }
}
extension CGContext {
    func drawLinearGradientRow(_ y: Int, _ a: [CGFloat]) {
        saveGState()
        clip(to: CGRect(x: 0, y: y, width: 128, height: 1))
        drawLinearGradient(gradient(a.map { rgb(0xFFFFFF, $0) }, [0, 0.4, 0.94, 1]), start: .zero, end: CGPoint(x: 128, y: 0), options: [])
        restoreGState()
    }
}
/// Light with nothing behind it: a colour, given its shape by a mask. Darkened with its alpha, or an orange glow
/// turns olive over a transparent window.
func haze(_ c: Int, _ mask: NSImage) -> SCNMaterial {
    let m = sign(c)
    m.transparent.contents = mask
    m.transparencyMode = .aOne
    m.shaderModifiers = [.fragment: "_output.color.rgb *= pow(max(_output.color.a, 0.0001), 1.2);"]
    m.writesToDepthBuffer = false
    m.blendMode = .alpha
    return m
}
func trailHaze(_ c: Int) -> SCNMaterial { haze(c, trailMask) }
/// A round glow; `facing` the camera whatever he does, or lying in his own space.
func halo(_ c: Int, _ w: CGFloat, _ h: CGFloat? = nil, _ a: CGFloat = 1, facing: Bool = true) -> SCNNode {
    let g = SCNPlane(width: w, height: h ?? w)
    g.firstMaterial = haze(c, haloMask)
    let n = SCNNode(geometry: g)
    n.opacity = a
    n.renderingOrder = 50
    if facing { n.constraints = [SCNBillboardConstraint()] }
    return n
}
struct Soft { var u: CGFloat, v: CGFloat, w: CGFloat, h: CGFloat, c: Int, a: CGFloat = 1 }
/// What he is in the middle of, seen only in his reflections.
func studio(_ top: Int, _ mid: Int, _ low: Int, _ s: [Soft]) -> NSImage {
    let w: CGFloat = 512, h: CGFloat = 256
    return picture(512, 256) { g in
        g.drawLinearGradient(gradient([rgb(low), rgb(mid), rgb(top)], [0, 0.5, 1]), start: .zero, end: CGPoint(x: 0, y: h), options: [])
        for b in s {
            g.saveGState()
            g.setShadow(offset: .zero, blur: 13, color: rgb(b.c, b.a).cgColor)
            g.setFillColor(rgb(b.c, b.a).cgColor)
            g.addPath(
                CGPath(
                    roundedRect: CGRect(x: (b.u - b.w / 2) * w, y: (b.v - b.h / 2) * h, width: b.w * w, height: b.h * h), cornerWidth: 5,
                    cornerHeight: 5, transform: nil))
            g.fillPath()
            g.restoreGState()
        }
    }
}
func sun(_ c: Int, _ i: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNNode {
    let l = SCNLight()
    l.type = .directional
    l.color = rgb(c)
    l.intensity = i
    l.castsShadow = false
    let n = SCNNode()
    n.light = l
    n.position = v3(x, y, z)
    n.look(at: v3(0, 0.5, 0))
    return n
}
let mono = { (z: CGFloat) in NSFont.monospacedSystemFont(ofSize: z, weight: .black) }
func label(_ t: String, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ c: NSColor) {
    let a: [NSAttributedString.Key: Any] = [.font: mono(z), .foregroundColor: c]
    let s = t as NSString
    s.draw(at: NSPoint(x: x - s.size(withAttributes: a).width / 2, y: y), withAttributes: a)
}

/// Lit parts that change colour together (signs and glows).
final class Light {
    private let mats: [SCNMaterial]
    private(set) var c: Int
    init(_ c: Int, _ m: [SCNMaterial]) {
        self.c = c
        mats = m
    }
    func turn(_ n: Int) {
        guard n != c else { return }
        c = n
        let q = rgb(n)
        mats.forEach { $0.diffuse.contents = q }
    }
}

// MARK: - A lit glass

/// A bent glass showing one picture after another (a visor, a screen, an iris). Changing picture, it shuts to a line
/// and opens on the next one; a blink shuts it the same way. All its pictures are made beforehand: showing another
/// only changes which one is used.
final class Glass {
    let on: SCNNode, off: SCNNode  // `off`: as a blink shows it, seen only by the lid's camera
    private var looks: [String: SCNMaterial] = [:], eyes: Set<String> = []
    private let make: (NSImage) -> SCNMaterial, slot: (SCNMaterial) -> SCNMaterialProperty
    private(set) var shown = "", wanted = ""
    private var k: CGFloat = 1, shutting = false
    var x: CGFloat = 0, y: CGFloat = 0, zoom: CGFloat = 1  // where its picture is, how big
    var middle: CGFloat = 0.5  // the height it shuts at (0 top, 1 bottom)
    private var open: CGFloat = 1
    init(_ shape: SCNNode, make: @escaping (NSImage) -> SCNMaterial, slot: @escaping (SCNMaterial) -> SCNMaterialProperty) {
        on = SCNNode(geometry: shape.geometry)
        off = SCNNode(geometry: shape.geometry!.copy() as? SCNGeometry)
        self.make = make
        self.slot = slot
        on.categoryBitMask = Bip3D.openEyes
        off.categoryBitMask = Bip3D.shutEyes
    }
    /// `eyes`: it blinks. `around`: the picture goes round (it scrolls).
    func add(_ id: String, _ img: NSImage, eyes e: Bool = false, around: Bool = false) {
        let m = make(img), p = slot(m)
        p.mipFilter = .linear
        p.wrapS = around ? .repeat : .clamp
        p.wrapT = p.wrapS
        looks[id] = m
        if e { eyes.insert(id) }
    }
    /// The picture `id` as a blink shuts it.
    func blink(like id: String) {
        let m = looks[id]!.copy() as! SCNMaterial
        slot(m).contentsTransform = Self.move(0, 0, 1, 0.07, middle)
        off.geometry!.materials = [m]
    }
    var blinks: Bool { eyes.contains(shown) && k == 1 && shown == wanted }
    /// `cut`: shuts and opens on the new picture; without, it just changes (the steps of a same picture).
    func want(_ id: String, cut: Bool = true) {
        if shown.isEmpty || (!cut && k == 1 && shown == wanted) { shown = id }
        wanted = id
    }
    /// Every picture given to the graphics card now, not the first time it is needed.
    var all: [SCNMaterial] { Array(looks.values) }
    func step(_ dt: CGFloat, lid: CGFloat) -> CGFloat {
        if shown != wanted {
            k = max(0, k - dt / 0.05)
            if k == 0 { shown = wanted }
        } else if k < 1 {
            k = min(1, k + dt / 0.07)
        }
        open = max(0.05, k * (eyes.contains(shown) ? lid : 1))
        return open * 0.1 + CGFloat(shown.hashValue & 1023)
    }
    func write() {
        let m = looks[shown]!
        if on.geometry!.firstMaterial !== m { on.geometry!.materials = [m] }
        slot(m).contentsTransform = Self.move(x, y, zoom, open, middle)
    }
    private static func move(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ open: CGFloat, _ c: CGFloat) -> SCNMatrix4 {
        var t = SCNMatrix4Identity
        t.m11 = 1 / z
        t.m22 = 1 / (z * open)
        t.m41 = 0.5 - 0.5 / z - x
        t.m42 = c - c / (z * open) - y
        return t
    }
}
