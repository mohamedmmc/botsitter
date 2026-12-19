import AppKit
import SceneKit

/// Who lives on the desktop: Bip, the first one, or another character. The others exist in 3D only, each one a
/// `HeroRig` on Bip's own rig: what they do, when and why is the same for all.
enum Hero: String, CaseIterable {
    case bip, ronin, rivet, omega

    var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    var build: Build {
        switch self {
        case .bip: return Build()
        case .ronin:
            return Build(head: 12.2, headWorking: 12.2, headAsleep: 10.6, margin: 2, area: 13, reach: (0.75, 0.75), eyes: 7,
                         sides: (3.2, 0.9), bottom: (10, 4.4), top: (2, 7.6), skull: 4.7, flank: 4.8)
        case .rivet:
            return Build(head: 13, headWorking: 13, headAsleep: 11.2, half: 6.5, reach: (0.82, 0.82), eyes: 9,
                         sides: (4, 1.4), bottom: (9.6, 5.8), top: (2.8, 6.6), skull: 3.6, flank: 6.5)
        case .omega:
            return Build(head: 10.1, headWorking: 10.1, headAsleep: 8.4, half: 5.5, margin: 3.5, reach: (0.66, 0.66), eyes: 6,
                         sides: (3, 0.6), bottom: (8.4, 3.6), top: (3.2, 8), flank: 5.5)
        }
    }
}

/// How big he is, for all that goes around him: his window, his corner, his bubbles, the edge he hides behind. In grid
/// units, from his feet and his middle. As it is written here: Bip.
struct Build {
    /// The top of his head: standing, at work, asleep.
    var head: CGFloat = 9.4, headWorking: CGFloat = 8.4, headAsleep: CGFloat = 8.4
    /// Half his width.
    var half: CGFloat = 7
    /// What he holds away from his bubbles goes further than him: the room it takes between him and the edge of the
    /// screen, in his corner.
    var margin: CGFloat = 0
    /// Half the width of the area he is drawn in, at least.
    var area: CGFloat = Bip3D.reachRight * 9.6
    /// How far he draws from his middle towards his bubbles, when they are on his left and on his right, in 3D units
    /// (see `Bip3D.reach`). Bip keeps his things on the same side; the others turn around with their bubbles.
    var reach: (left: CGFloat, right: CGFloat) = (Bip3D.reachLeft, Bip3D.reachRight)
    /// Where he looks from.
    var eyes: CGFloat = 7
    /// Behind an edge of the screen: how far past it his middle is (`sides`) or his feet are (`bottom`, and `top`, hanging
    /// head down), waiting there (hardly anything shows) and peeking (his eyes show).
    var sides: (wait: CGFloat, peek: CGFloat) = (4.4, 2)
    var bottom: (wait: CGFloat, peek: CGFloat) = (7, 4.6)
    var top: (wait: CGFloat, peek: CGFloat) = (0.8, 3)
    /// There, what his bubbles gather around (`Perch`): half the width of his head, and how far his hand goes sideways.
    var skull: CGFloat = 5.2, flank: CGFloat = 7

    /// How much higher than Bip he goes.
    var up: CGFloat { head - 9.4 }
}

// MARK: - What moves them

/// The whole body: what Bip's rig works out for itself, and a character may change.
struct Motion { var yaw: CGFloat, pitch: CGFloat, roll: CGFloat, bob: CGFloat }

/// A value that goes where it is sent like a spring (`k` how hard, `d` how damped), then holds still for good.
struct Spring {
    var x: CGFloat = 0, v: CGFloat = 0
    mutating func to(_ goal: CGFloat, _ k: CGFloat, _ d: CGFloat, _ dt: CGFloat) {
        let n = max(1, Int((dt * 120).rounded(.up))), h = dt / CGFloat(n)
        for _ in 0..<n {
            v += ((goal - x) * k - v * d) * h
            x += v * h
        }
        if abs(goal - x) < 0.0008, abs(v) < 0.004 {
            x = goal
            v = 0
        }
    }
}

/// A place (x, y, z) and a turn (x, y, z) in space, each value on its own spring.
struct Place {
    var s: [Spring]
    init(_ v: [CGFloat]) { s = v.map { Spring(x: $0) } }
    mutating func to(_ goal: [CGFloat], _ k: CGFloat, _ d: CGFloat, _ dt: CGFloat) {
        for i in 0..<6 { s[i].to(goal[i], k, d, dt) }
    }
    func put(_ n: SCNNode) {
        n.position = v3(s[0].x, s[1].x, s[2].x)
        n.eulerAngles = v3(s[3].x, s[4].x, s[5].x)
    }
    /// For `HeroRig.own`: how far it has moved.
    var moved: [CGFloat] { [s[0].x, s[1].x, s[2].x, s[3].x * 0.9, s[4].x * 0.9, s[5].x * 0.9] }
}

// MARK: - A character

/// A character on Bip's rig: hides Bip's body, puts his own there, and lives on the very same values (what he does, his
/// jumps, his stride, where he looks, what he feels). Like Bip, he only asks for a frame when something has moved: at
/// rest nothing of his own does.
class HeroRig {
    unowned let b: Bip3D
    let fig = SCNNode()
    /// 1, or -1 when all of him is turned the other way: he faces his bubbles, and what he holds (a sword, a page of
    /// light) is on the other side, never over them.
    private(set) var side: CGFloat = 1
    // How much he is doing each thing, 0...1.
    var work: CGFloat = 0, wait: CGFloat = 0, done: CGFloat = 0, sleep: CGFloat = 0, run: CGFloat = 0, walk: CGFloat = 0
    var edit: CGFloat = 0, read: CGFloat = 0, web: CGFloat = 0, shell: CGFloat = 0
    var stretch: CGFloat = 0, hearts: CGFloat = 0, sulk: CGFloat = 0, dizzy: CGFloat = 0, up: CGFloat = 0
    /// A session has just finished.
    var party = false
    /// What he is doing, for how long, and whether it has begun at this very step.
    var doing = Bot.Act.idle, since: CGFloat = 0, began = false
    // What hangs from him, a little late: behind his turns, left and right, up and down.
    var lag = Spring(), sway = Spring(), heave = Spring()
    private var pressed = [false, false], wasYaw: CGFloat = 0, wasLift: CGFloat = 0, dragged: CGFloat = 0
    private var calm = false

    // What each one is.

    /// He hangs in the air (and drifts up and down); on the ground, he breathes as Bip does.
    var floats: Bool { true }
    /// Half his height, in 3D units: what he turns about to hang head down.
    var middle: CGFloat { 0.62 }
    /// He draws past `Build.reach` on both sides (the streaks of a run): his layer takes the whole width.
    var wide: Bool { false }
    /// His eyes as they are now can blink: he has a shut version of them (`Bip3D.shutEyes`).
    var blinks: Bool { false }
    /// The corners of his eyes, in the scene: what a blink redraws.
    func eyeCorners() -> [SCNVector3] { [] }
    /// Builds him, in `fig`.
    func dress() {}
    /// How he stands and turns.
    func body(_ m: inout Motion, _ f: Bip3DFrame, _ t: CGFloat) {}
    /// He types: a key pressed, by his left hand (0) or his right one (1).
    func stroke(_ hand: Int, _ t: CGFloat) {}
    /// All that moves of his own at each step, in 3D units: a frame is drawn when one of them has moved enough.
    func own(_ f: Bip3DFrame, _ dt: CGFloat, _ t: CGFloat) -> [CGFloat] { [] }
    /// Puts it in the scene, for a frame.
    func write(_ f: Bip3DFrame, _ t: CGFloat) {}

    init(_ b: Bip3D) { self.b = b }

    static func make(_ b: Bip3D) -> HeroRig? {
        switch b.hero {
        case .bip: return nil
        case .ronin: return Ronin(b)
        case .rivet: return Rivet(b)
        case .omega: return Omega(b)
        }
    }

    // MARK: Building him

    private let stars = SCNNode()
    private var casters: [SCNNode] = []

    func build() {
        b.torso.isHidden = true
        b.legs.forEach { $0.isHidden = true }
        b.squashNode.addChildNode(fig)
        dress()
        bare(fig)
        b.mugNode.removeFromParentNode()
        fig.addChildNode(b.mugNode)
        if floats { Bip3D.noShadow(b.mugNode) }
        stars.position = v3(0, 0.16, 0)
        for n in b.stars {
            n.removeFromParentNode()
            stars.addChildNode(n)
        }
        b.squashNode.addChildNode(stars)
        forgetMaterials()
    }

    /// Only the boxes given to `cast` throw a shadow.
    private func bare(_ n: SCNNode) {
        if !casters.contains(where: { $0 === n }) { n.castsShadow = false }
        n.childNodes.forEach(bare)
    }

    /// A box for nothing but its shadow on the ground.
    func cast(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, in p: SCNNode? = nil) {
        let n = at(box(w, h, l, 0.04, neon(0)), x, y, z)
        n.opacity = 0
        n.castsShadow = true
        casters.append(n)
        (p ?? fig).addChildNode(n)
    }

    /// His own light, in place of Bip's.
    func light(_ around: NSImage, _ k: CGFloat, _ suns: [SCNNode]) {
        for n in b.scene.rootNode.childNodes where n.light != nil && n !== b.keyNode { n.removeFromParentNode() }
        b.keyNode.light = nil
        suns.forEach { b.scene.rootNode.addChildNode($0) }
        b.scene.lightingEnvironment.contents = around
        b.scene.lightingEnvironment.intensity = k
    }

    /// Every picture he may show, on the graphics card before he needs it.
    func ready(_ g: Glass) { b.renderer.prepare(g.all, completionHandler: nil) }

    func corners(_ n: SCNNode, _ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat, _ z: CGFloat) -> [SCNVector3] {
        [(-x, y0), (x, y0), (-x, y1), (x, y1)].map { n.convertPosition(v3($0.0, $0.1, z), to: nil) }
    }

    // MARK: Moving him

    func frame(_ given: Bip3DFrame) -> Bip3DFrame {
        var f = given
        party = f.party || f.mood.confetti || f.cheer
        calm = f.calm
        side = (b.tightSide > 0 ? -1 : 1) * (f.hang > 0.5 ? -1 : 1)
        f.pose.laptop = false                       // each works in his own way
        if f.act == .code { f.maxFps = min(f.maxFps, 30) }
        return f
    }

    /// One step of his life. Gives back all that moves, in 3D units.
    func step(_ f: Bip3DFrame, _ dt: CGFloat, _ t: CGFloat) -> [CGFloat] {
        func go(_ v: inout CGFloat, _ on: Bool, _ rate: CGFloat) {
            let goal: CGFloat = on ? 1 : 0
            v += (goal - v) * min(1, dt * rate)
            if abs(goal - v) < 0.004 { v = goal }
        }
        began = f.act != doing
        doing = f.act
        since = began ? 0 : since + dt
        let works = f.act == .code && !f.cheer && f.run < 0.3, types = works && (f.work == .edit || f.work == .other)
        // Hiding past an edge, Claude waits: it only shows on his face (see `Bot.face3D`).
        go(&wait, f.act == .alert || (f.act == .peek && f.mood.mouth == .wavy), 8)
        go(&work, works, 6)
        go(&edit, types, 6)
        go(&read, works && f.work == .read, 6)
        go(&web, works && f.work == .web, 6)
        go(&shell, works && f.work == .run, 6)
        go(&done, party, 7)
        go(&sleep, f.act == .sleep && f.run < 0.3, 4)
        go(&run, f.run > 0.3 || (f.act == .walk && f.running), 8)
        go(&walk, f.act == .walk || f.run > 0.3, 8)
        go(&dragged, f.act == .dragged, 10)
        go(&stretch, f.act == .stretch, 5)
        go(&hearts, f.mood.hearts, 8)
        go(&sulk, f.mood.turn != 0, 6)
        go(&dizzy, f.mood.dizzy, 8)
        go(&up, f.lookUp > 0.5, 8)
        for (i, arm) in [f.pose.leftArm, f.pose.rightArm].enumerated() {
            if types, arm > 0.4, !pressed[i] { stroke(i, t) }
            pressed[i] = arm > 0.4
        }
        let turned = (b.yaw - wasYaw) / dt, rose = (b.lastLift - wasLift) / dt
        wasYaw = b.yaw
        wasLift = b.lastLift
        lag.to(clamp(-turned * 0.10, -0.6, 0.6), 120, 9, dt)
        sway.to(-b.roll * 1.3, 110, 8, dt)
        heave.to(clamp(-rose * 0.10, -0.5, 0.6), 160, 11, dt)
        return own(f, dt, t) + [
            (work + wait * 2 + done * 3 + sleep * 4) * 0.1, (walk + dragged * 2 + stretch * 3) * 0.1, dizzy > 0 ? sin(t * 3) * 0.3 : 0,
        ]
    }

    /// Lights that go round and round: 15 steps a second are enough, and cheap.
    func at15(_ t: CGFloat) -> CGFloat { (t * 15).rounded(.down) / 15 }

    /// What may last for minutes (Claude waits for you, a command runs) comes in short bursts with nothing moving in
    /// between, rarer after 20 s: the seconds into the current one, or -1 between two. None with "Reduce motion".
    func burst(_ long: CGFloat, every early: CGFloat, then later: CGFloat) -> CGFloat {
        guard !calm else { return -1 }
        let u = since < 20 ? since.truncatingRemainder(dividingBy: early) : (since - 20).truncatingRemainder(dividingBy: later)
        return u < long ? u : -1
    }

    /// The music he dances to: the bar, and where in it (0 on the beat, 1 just before the next).
    var bar: Int { Int(since / 0.42) }
    var beat: CGFloat { (since / 0.42).truncatingRemainder(dividingBy: 1) }

    /// Hanging in the air, he drifts up and down: the window server moves his layer, nothing is drawn (like Bip's
    /// breathing, see `Bip3D.breathe`).
    func hover(_ clock: CGFloat, asleep: Bool) {
        let up = (asleep ? 1.2 : 1.7) * sin(clock * 2 * .pi / (asleep ? 4.6 : 3.4)) * b.pointsPerUnit / 77
        if !hung.isNaN, abs(up - hung) * b.pixelScale < 0.5 { return }
        hung = up
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        b.metal.transform = CATransform3DMakeTranslation(0, b.metal.contentsAreFlipped() ? -up : up, 0)
        CATransaction.commit()
    }
    /// Set again at the next step (his layer has been laid out anew).
    func dropHover() { hung = .nan }
    private var hung: CGFloat = .nan
    /// The highest it lifts him, in points.
    var hoverTop: CGFloat { floats ? 1.7 * b.pointsPerUnit / 77 : 0 }
}
