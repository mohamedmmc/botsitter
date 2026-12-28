import AppKit
import Metal
import SceneKit

/// What the 3D Bip needs from the brain for one frame.
struct Bip3DFrame {
    var pose: Pose
    var act: Bot.Act
    var lift: CGFloat         // jump height, in points
    var walkDirX: CGFloat
    var running: Bool
    var now: Double
    var dt: CGFloat
    var maxFps: Double = 60   // ceiling; frames are only drawn when Bip visibly moves
    /// Running along with a desktop swipe: how much of the run pose (0 none, 1 full), which way he faces
    /// (-1 left, 1 right, 0 towards you) and the stride rate in cycles per second (0: standing ready).
    var run: CGFloat = 0
    var runDir: CGFloat = 0
    var runRate: CGFloat = 0
    /// Looking up at Mission Control, 0...1.
    var lookUp: CGFloat = 0
    /// Seconds since the current activity began (the "oops" bow is timed on it).
    var actTime: CGFloat = 0
    /// Hanging head down from the top edge of the screen (1), or standing (0): he flips over in between.
    var hang: CGFloat = 0
    /// What his face shows beyond the eyes.
    var mood = Mood3D()
    /// A wanted jump (a click, a wave): squashed a moment first, 0...1, the push-off.
    var prep: CGFloat = 0
    /// Landing hard (thrown into his corner): an extra squash, given for one frame.
    var impact: CGFloat = 0
    /// Walking: how much of a full stride, 0 (standing) to 1 (full speed). The legs follow the run cycle.
    var stride: CGFloat = 1
    /// At his laptop: what he does there, from Claude's current tool (read, type, wait for a command, search).
    var work: Bot.ClaudeTool = .edit
    /// At his laptop, another session just finished: hands off the keys, turned a moment to its bubble.
    var cheer = false
    /// The pointer is near him: his arms sway a little at rest. Away from him, only his breathing (on the layer)
    /// and his blinks move him, so the 3D draws about one frame every two seconds and the graphics driver,
    /// asleep between them, gives its memory back.
    var sway = true
    /// A blink: the eyes it closes for a moment (`pose.eyes` is then `.closed`), nil otherwise. When nothing else
    /// moves, the blink is shown without drawing (see `lid`).
    var blinkOf: EyeStyle? = nil
    /// Asleep with nobody at the Mac, or over a full screen app (`Bot.holdsStill`): his breathing holds still, then
    /// goes on from where it stopped.
    var still = false
    /// A session has just finished: the party (with "Reduce motion", there is no confetti to tell it).
    var party = false
    /// "Reduce motion": the other characters keep their flourishes to themselves (see `HeroRig.burst`).
    var calm = false
}

/// Feelings beyond the eyes: brows, a mouth, and a few extras. (Prototype: only on the `--emotions3d`
/// comparison sheets for now, the brain does not set it yet.)
struct Mood3D: Equatable {
    enum Brows { case none, flat, soft, up, worried, angry, focused }
    enum Mouth { case none, smile, grin, o, flat, tongue, wavy, yawn, pout }
    var brows: Brows = .none
    var mouth: Mouth = .none
    var sweat = false       // a drop of sweat on his forehead
    var hearts = false      // heart eyes
    var dizzy = false       // spiral eyes, stars around his head
    var confetti = false
    var mug = false         // morning coffee in hand
    var turn: CGFloat = 0   // turned away (sulking), radians
}

/// Bip in real-time 3D (SceneKit), the same model as the Blender render.
/// Scene axes: x right, y up, Bip's face looks at +z (towards the camera). One unit = Bip's body width.
///
/// Rendering is driven by hand: one frame per `update`, drawn by the GPU and presented through a
/// CAMetalLayer. (An SCNView keeps redrawing on its own and costs far more CPU; handing a fresh
/// IOSurface to a plain layer each frame made the window server wrap it again every time.)
///
/// At rest nothing is drawn: his breathing is a scale of that layer, around his feet, which the window server
/// applies to the last frame (see `breathe`). The GPU only draws what really changes (a blink, a glance, a
/// pose), and a second after the last one the Metal driver gives back about 100 MB. SceneKit's nodes are only
/// written for a frame: at every update his pose is worked out, but the rig is left alone until it is drawn.
final class Bip3D {
    /// What to put on screen: holds the Metal layer, which breathes inside it.
    let layer = CALayer()
    /// Between the two: cuts the Metal layer under his speech bubble's glass (see `ceiling`).
    private let clip = CALayer()
    let metal = CAMetalLayer()
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    let renderer: SCNRenderer
    private var msaaColor: MTLTexture?, msaaDepth: MTLTexture?
    private var pixelSize = CGSize.zero
    /// The last frame sent to the GPU: one at a time. Its status is read when the next one is due, instead
    /// of a completion handler hopping back onto the main thread after every frame.
    private var lastFrame: MTLCommandBuffer?
    private var inFlight: Bool {
        guard let s = lastFrame?.status else { return false }
        return s != .completed && s != .error
    }
    /// Frames sent to the screen so far (for the /state stats).
    private(set) var framesPresented = 0
    // Adaptive rendering: a frame is drawn only when something moved by more than ~half a pixel.
    private var lastShown: [CGFloat] = []
    private var lastShownTime: Double = 0
    private var forceRender = true
    private(set) var pixelScale: CGFloat = 2
    private var feetPad: CGFloat = 0
    /// The breathing shown by the layer (see `breathe`), and where it scales from (0: his feet on the ground,
    /// 1: upside down, his feet at the top).
    private var shownBreath: CGFloat = .nan, shownBreathFlip: CGFloat = 0
    /// His breathing's own clock: it stops while he holds still (`Bip3DFrame.still`), so his breath goes on from
    /// where it stopped, without a jump.
    private var breathClock: CGFloat = 0
    static let motionThreshold: CGFloat = 0.6   // pixels
    private let startTime = CACurrentMediaTime()

    let scene = SCNScene()              // read by the off-screen renders (sheets, setup pictures)
    let cameraNode = SCNNode()
    private(set) var pointsPerUnit: CGFloat = 77
    /// Which side his session bubbles are on (-1 left, +1 right, 0 none). On that side the Metal layer stops just
    /// past what he draws: the bubbles' glass beside him then has nothing under it that changes when he moves
    /// (with the layer under it, every frame made the window server blur that glass again, about a point of its
    /// CPU while he codes). Only a shower of confetti, which falls a little wider, gets the whole width back while
    /// it lasts (and, for another character, the streaks behind him as he runs: `HeroRig.wide`).
    var tightSide: CGFloat = 0 { didSet { if tightSide != oldValue { fit() } } }
    /// How far he draws from his middle, in units, confetti aside: measured on every pose, feeling and tool
    /// (raised arms, the key light's shadow on his right, the laptop), with half a grid step to spare.
    static let reachLeft: CGFloat = 0.8, reachRight: CGFloat = 1.1
    /// Points from his middle to the edge of what he draws on one side (-1 left, +1 right).
    func reach(_ side: CGFloat) -> CGFloat { ((side < 0 ? build.reach.left : build.reach.right) * pointsPerUnit).rounded(.up) }
    /// His session bubbles, or his speech bubble, are over his head: their bottom, less a hair, in points above the
    /// bottom of his area (infinite: nothing there). The Metal layer goes far above his head (he jumps, throws his arms
    /// up), so under that glass too, and each frame, each step of his breathing made the window server blur it again.
    /// While all he draws stays below (see `keepBelowSpeech`), the layer is cut there.
    var ceiling: CGFloat = .infinity
    private var cutAt: CGFloat = .infinity
    private var areaSize = CGSize.zero
    private var wideShown = true
    /// For `GET /state`: how wide the Metal layer is, and whether it stops short beside the bubbles.
    var layerState: String {
        let w = Int(metal.bounds.width.rounded())
        return (wideShown ? "\(w) pt, toute la zone" : "\(w) pt, arrêtée avant les bulles à \(tightSide < 0 ? "gauche" : "droite")")
            + (cutAt.isFinite ? ", coupée à \(Int(cutAt)) pt, sous le verre au-dessus de sa tête" : "")
    }
    /// His middle, from the Metal layer's centre (not 0 when the layer stops short on one side).
    private var bipX: CGFloat = 0
    /// The layer's next place, given to it along with the first frame drawn for it (see `render`).
    private var newPlace: (frame: CGRect, gravity: CALayerContentsGravity, bipX: CGFloat)?
    /// Until then, frames go to the screen with what else changes there (see `render`).
    private var withMovesUntil: Double = 0

    // Blinking without drawing. Every frame wakes the graphics driver, which then holds about 40 MB more for a
    // second; at rest his blinks were most of his frames. Once he has been still for a moment, the closed eyes
    // of the frame on screen are drawn once, off screen, and kept as a small picture (the lid) over his eyes:
    // a blink then only shows it for a moment, and the 3D draws nothing.
    private let lid = CALayer()
    /// `framesPresented` when the lid was made, so only for that frame; -1: none.
    private var lidFor = -1
    private var lidPending = false
    private var lidTexture: MTLTexture?
    /// The closed eyes, given to the lid only while it shows them (a hidden sublayer of the Metal layer still
    /// showed its picture).
    private var lidImage: CGImage?
    /// The lid is drawn by its own renderer and camera, which sees the shut eyes (`shutEyes`) where his frames
    /// show the open ones (`openEyes`): nothing in the scene changes for it. (Shutting the eyes for that drawing
    /// and opening them again after it left SceneKit drawing his next frames with them shut.)
    private let lidCameraNode = SCNNode()
    static let openEyes = 4, shutEyes = 2
    /// His shadows on the ground, which his picture leaves out (see `still`).
    static let ground = 8
    private lazy var lidRenderer: SCNRenderer = {
        let r = SCNRenderer(device: device, options: nil)
        r.scene = scene
        r.autoenablesDefaultLighting = false
        r.pointOfView = lidCameraNode
        return r
    }()
    /// This frame's blink is shown by the lid (the rig keeps his eyes open).
    private var lidBlink = false
    /// Blinks shown without drawing, since launch (for `GET /state`).
    private(set) var lidBlinks = 0
    /// The eyes are plainly open, as a blink finds them (not happy arcs, hearts or spirals, not half shut): only
    /// then is a lid made. Set at each update.
    private var eyesPlain = false

    // Rig: flip (head down) › root (lift, yaw) › tilt (pitch, roll) › squash (scale at the feet) › legs + torso (crouch).
    let root = SCNNode(), squashNode = SCNNode(), torso = SCNNode()
    private let flipNode = SCNNode(), tilt = SCNNode()
    private(set) var flipK: CGFloat = 0
    private var arms: [SCNNode] = []          // 0 = screen left (x < 0), 1 = screen right
    private(set) var legs: [SCNNode] = []
    private let face = SCNNode()
    private var eyes: [SCNNode] = [], shines: [SCNNode] = [], happy: [SCNNode] = [], blush: [SCNNode] = []
    private let laptopPivot = SCNNode(), laptop = SCNNode()
    private let blob = SCNNode()
    let keyNode = SCNNode()
    /// His two shadows on the ground.
    var groundNodes: [SCNNode] { [floorNode, blob] }
    // The key light's shadow on the ground, projected by hand: one mesh, rewritten when Bip moves.
    private var shadowCasters: [(node: SCNNode, half: SIMD3<Float>)] = []
    private var shadowBuffer: MTLBuffer?
    private var shadowShown: [CGFloat] = []      // the rig's motion values when the shadow was last projected
    // Matched to the shadow map's renders (all the `--snapshot3d` poses): same darkness, a soft edge as wide
    // as its blur, boxes a quarter of their rounding smaller.
    static let shadowAlpha: Float = 0.22
    static let shadowSoftness: Float = 0.08     // width of the soft edge, in units
    static let shadowChamfer: Float = 0.25
    static let shadowCorners = 8                // per caster: a box seen along the light has at most 6
    static let shadowSlots = 16                 // casters: room for all of Bip's boxes and what he holds
    private var laptopScreen = SCNNode(), laptopKeys = SCNNode(), laptopSticker = SCNNode(), floorNode = SCNNode()
    // Expressions (see Mood3D).
    private var brows: [SCNNode] = [], mouths: [Mood3D.Mouth: SCNNode] = [:]
    private var heartEyes: [SCNNode] = [], spirals: [SCNNode] = []
    private(set) var stars: [SCNNode] = []
    private let sweatNode = SCNNode(), confettiNode = SCNNode()
    let mugNode = SCNNode()
    private var shownMood = Mood3D()
    private var browY: CGFloat = 0.84, browT: CGFloat = 0
    // Expression parts grow in and shrink away (`popTime`) instead of showing up from one frame to the next:
    // 0 gone ... 1 there.
    private var mouthK: [Mood3D.Mouth: CGFloat] = [:]
    /// Parts that popped in or out since the rig was last written (`update` writes it only for a frame).
    private var poppedMouths: Set<Mood3D.Mouth> = []
    private var poppedHearts = false, poppedSpirals = false, poppedSweat = false, poppedMug = false, movedBrows = false
    private var browK: CGFloat = 0, heartsK: CGFloat = 0, spiralK: CGFloat = 0, sweatK: CGFloat = 0, mugK: CGFloat = 0
    static let popTime: CGFloat = 0.12
    // Confetti: a shower of its own, started by the party but not ended with it: they all reach the floor,
    // lie there a moment, then shrink away. One node, one draw call per colour, one geometry built once and
    // moved by the graphics card (`confettiMotion`): while they move, each frame only sets the node's x to the
    // shower's age.
    private typealias Confetto = (p: SCNVector3, spin: SCNVector3, fall: CGFloat)
    private var confettiShower = SCNGeometry()
    private var confettiLanded: CGFloat = 0       // seconds: all on the floor by then
    private var showerStart: CGFloat = -1, confettiWas = false, showerShown: CGFloat = 0, showerClock: CGFloat = 0
    static let showerFade: CGFloat = 4.0, showerEnd: CGFloat = 4.5

    // Smoothed animation state.
    private(set) var yaw: CGFloat = 0, pitch: CGFloat = 0, roll: CGFloat = 0
    private(set) var lookX: CGFloat = 0, lookY: CGFloat = 0
    private var armAngle: [CGFloat] = [0, 0], swingAmp: CGFloat = 0, swayK: CGFloat = 1
    private var reach: CGFloat = 0, tap: [CGFloat] = [0, 0]   // typing pose: arms on the keyboard
    private var legLift: [CGFloat] = [0, 0, 0, 0]
    private var crouch: CGFloat = 0
    private(set) var eyeOpen: CGFloat = 1, eyeWide: CGFloat = 0
    private var happyK: CGFloat = 0, blushK: CGFloat = 0
    private var laptopK: CGFloat = 0, laptopV: CGFloat = 0
    private(set) var lastLift: CGFloat = 0
    private var squash: CGFloat = 0, squashV: CGFloat = 0
    private(set) var walkPhase: CGFloat = 0
    private var backK: CGFloat = 0              // stepped back from the laptop, a command running

    static let elevation: CGFloat = 13 * .pi / 180

    /// Who is on this rig: Bip himself, or another character in his place (`rig`).
    let hero: Hero
    private let build: Build
    private var rig: HeroRig?

    init?(_ who: Hero = .bip) {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        hero = who
        build = who.build
        device = d
        queue = q
        renderer = SCNRenderer(device: d, options: nil)
        renderer.scene = scene
        renderer.autoenablesDefaultLighting = false
        metal.device = d
        metal.pixelFormat = .bgra8Unorm_srgb
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = false
        metal.framebufferOnly = true
        metal.maximumDrawableCount = 3
        metal.allowsNextDrawableTimeout = true
        metal.presentsWithTransaction = false
        metal.contentsGravity = .resize
        clip.addSublayer(metal)
        layer.addSublayer(clip)
        lid.isHidden = true
        lid.actions = ["hidden": NSNull(), "contents": NSNull(), "frame": NSNull(), "bounds": NSNull(), "position": NSNull()]
        metal.addSublayer(lid)
        scene.background.contents = nil
        buildCamera()
        buildLights()
        buildBip()
        buildMood()
        buildLaptop()
        buildGround()
        renderer.pointOfView = cameraNode
        rig = HeroRig.make(self)
        rig?.build()
        // Only the big shapes cast the key light's shadow (see `updateGroundShadow`): not the face details,
        // cheeks, laptop screen or confetti.
        for n in [face, laptopScreen, laptopKeys, laptopSticker, blob, floorNode, sweatNode, confettiNode] + blush + stars {
            Self.noShadow(n)
        }
        collectShadowCasters(scene.rootNode)
        updateGroundShadow()
        // The confetti's shader is compiled now, off the main thread, rather than at the first party.
        renderer.prepare([confettiShower], completionHandler: nil)
    }

    static func noShadow(_ n: SCNNode) {
        n.castsShadow = false
        for c in n.childNodes { noShadow(c) }
    }

    // MARK: - Layout

    /// Window size in points, Bip's grid unit, where the feet sit above the window bottom, and the screen scale.
    func layout(size: NSSize, unit: CGFloat, feetPad: CGFloat, scale: CGFloat) {
        areaSize = size
        self.feetPad = feetPad
        pixelScale = scale
        pointsPerUnit = 9.6 * unit
        cameraNode.camera!.orthographicScale = Double(size.height / (2 * pointsPerUnit))
        lidCameraNode.camera?.orthographicScale = Double(size.height / (2 * pointsPerUnit))
        fit()
    }

    private var wantsWide: Bool { tightSide == 0 || showerStart >= 0 || rig?.wide == true }

    /// The Metal layer over the whole area, or (bubbles beside him) only up to his reach on their side, and the
    /// camera moved so that he stays exactly where he was.
    private func fit() {
        guard areaSize.width > 0 else { return }
        let half = areaSize.width / 2
        wideShown = wantsWide
        let left = wideShown || tightSide > 0 ? half : min(half, reach(-1))
        let right = wideShown || tightSide < 0 ? half : min(half, reach(1))
        let size = CGSize(width: left + right, height: areaSize.height)
        let px = CGSize(width: (size.width * pixelScale).rounded(), height: (size.height * pixelScale).rounded())
        if px != pixelSize { makeTargets(px) }
        // The layer moves only with the frame drawn for its new place, in the same screen refresh: moved at once, it
        // kept the last frame a refresh longer, the wrong way round when his bubbles changed sides as he passed the
        // middle of the screen (he jumped a reach aside and back).
        newPlace = (CGRect(x: half - left, y: 0, width: size.width, height: size.height),
                    tightSide < 0 ? .right : tightSide > 0 ? .left : .resize, (left - right) / 2)
        cut(at: cutAt, always: true)
        forceRender = true
        // Put the feet (scene origin) exactly `feetPad` above the bottom edge, `left` points from the left one.
        let e = Self.elevation
        let ty = (areaSize.height / 2 - feetPad) / (pointsPerUnit * cos(e))
        cameraNode.position = SCNVector3((right - left) / 2 / pointsPerUnit, ty + 12 * sin(e), 12 * cos(e))
        cameraNode.eulerAngles = SCNVector3(-e, 0, 0)
    }

    /// How high he draws, in grid units above his feet, standing calmly (turning his head, sulking, a hand up to
    /// wave) and sitting: measured on every pose, with a little to spare. Raising a hand for Claude, hanging,
    /// jumping, dancing, dizzy (the stars) or at a party, he goes higher.
    static let headTop: CGFloat = 9.45, headTopSitting: CGFloat = 8.3

    /// Cuts the layer under his speech bubble, as long as nothing he draws reaches that high.
    private func keepBelowSpeech(_ f: Bip3DFrame, lift: CGFloat, stretch: CGFloat, breath: CGFloat) {
        guard ceiling.isFinite else { return cut(at: .infinity) }
        var calm = lift < 0.001 && abs(stretch - 1) < 0.02 && flipK < 0.001
            && spiralK == 0 && showerStart < 0 && f.run < 0.005 && f.lookUp < 0.005 && abs(roll) < 0.08
            && f.act != .walk && f.act != .dance && f.act != .dragged && f.act != .stretch
        let unit = pointsPerUnit / 9.6
        var top = (Self.headTop + (Self.headTopSitting - Self.headTop) * min(1, max(0, crouch))) * unit
        if let rig {                    // the others wave swords and pincers about: only when they do nothing
            calm = calm && [.idle, .look, .think, .sleep].contains(f.act) && f.mood.turn == 0
            top = build.head * unit + rig.hoverTop
        } else {
            calm = calm && max(armAngle[0], armAngle[1]) < 1.3
        }
        cut(at: calm && feetPad + top * stretch * (1 + max(0, breath)) + 0.5 <= ceiling ? ceiling : .infinity)
    }

    private func cut(at y: CGFloat, always: Bool = false) {
        guard always || y != cutAt else { return }
        cutAt = y
        // The same coordinates as `layer`: cutting moves nothing. (Its y runs down if the views above are flipped.)
        let h = min(y, areaSize.height)
        let r = CGRect(x: 0, y: clip.contentsAreFlipped() ? areaSize.height - h : 0, width: areaSize.width, height: h)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clip.masksToBounds = y.isFinite
        clip.frame = r
        clip.bounds = r
        CATransaction.commit()
    }

    // MARK: - Rendering

    /// The 4-sample color and depth only live while a frame is drawn (color is resolved into the drawable, depth
    /// dropped: see `pass`): `.memoryless`, they stay in the graphics chip's own tiles and take no memory. Same
    /// image to the pixel as `.private`, which kept 7 MB for them at the default size, 15 at the largest.
    private func makeTargets(_ px: CGSize) {
        pixelSize = px
        let w = max(1, Int(px.width)), h = max(1, Int(px.height))
        metal.drawableSize = CGSize(width: w, height: h)
        // Memoryless needs a tile-based GPU (Apple silicon). Intel and AMD GPUs reject it: use .private there.
        let storage: MTLStorageMode = device.supportsFamily(.apple1) ? .memoryless : .private
        let cd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
        cd.textureType = .type2DMultisample
        cd.sampleCount = 4
        cd.usage = .renderTarget
        cd.storageMode = storage
        msaaColor = device.makeTexture(descriptor: cd)
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        dd.textureType = .type2DMultisample
        dd.sampleCount = 4
        dd.usage = .renderTarget
        dd.storageMode = storage
        msaaDepth = device.makeTexture(descriptor: dd)
        lidTexture = nil
    }

    /// Draws one frame on the GPU and presents it. Skipped (false) if the last one is still drawing.
    @discardableResult
    private func render(now: Bool = false) -> Bool {
        guard !inFlight, let drawable = metal.nextDrawable(), let cb = queue.makeCommandBuffer(),
              let pd = pass(into: drawable.texture) else { return false }
        // SceneKit draws what was committed, not the nodes as just written: the rig is only written for a frame
        // (see `update`), so without this each frame showed the one before it (a blink's closed eyes stayed on
        // screen once he held still).
        SCNTransaction.flush()
        renderer.render(atTime: CACurrentMediaTime() - startTime, viewport: CGRect(origin: .zero, size: pixelSize),
                        commandBuffer: cb, passDescriptor: pd)
        framesPresented += 1
        lastFrame = cb
        // In the same screen refresh as the layer's new place, or as the window's new size (`presentNow`), and so are
        // the frames just after: set back while the change still waited to be shown, it showed a refresh without them.
        let t = CACurrentMediaTime()
        if now || newPlace != nil { withMovesUntil = t + 0.05 }
        guard t < withMovesUntil else {
            if metal.presentsWithTransaction { metal.presentsWithTransaction = false }
            cb.present(drawable)
            cb.commit()
            return true
        }
        metal.presentsWithTransaction = true
        if let p = newPlace {
            newPlace = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            metal.bounds = CGRect(origin: .zero, size: p.frame.size)        // (its breathing transform stays on)
            metal.position = CGPoint(x: p.frame.midX, y: p.frame.midY)
            metal.contentsScale = pixelScale
            metal.contentsGravity = p.gravity
            CATransaction.commit()
            bipX = p.bipX
            shownBreath = .nan                       // set again at the next update
            rig?.dropHover()
        }
        cb.commit()
        cb.waitUntilScheduled()
        drawable.present()
        return true
    }

    /// One frame at once, shown along with what changes on screen in the same go (his size, his place). Otherwise the
    /// last frame, drawn at his size before, stays one or two frames longer: he flashed big as he landed in the notch.
    func presentNow() {
        if inFlight { lastFrame?.waitUntilCompleted() }
        if pixelSize.width > 0, render(now: true) { forceRender = false }
    }

    /// One frame's pass: drawn with 4 samples, resolved into `target`.
    private func pass(into target: MTLTexture) -> MTLRenderPassDescriptor? {
        guard let color = msaaColor, let depth = msaaDepth else { return nil }
        let pd = MTLRenderPassDescriptor()
        pd.colorAttachments[0].texture = color
        pd.colorAttachments[0].resolveTexture = target
        pd.colorAttachments[0].loadAction = .clear
        pd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pd.colorAttachments[0].storeAction = .multisampleResolve
        pd.depthAttachment.texture = depth
        pd.depthAttachment.loadAction = .clear
        pd.depthAttachment.clearDepth = 1
        pd.depthAttachment.storeAction = .dontCare
        return pd
    }

    // MARK: - Blinking without drawing

    /// Draws the frame on screen again with the eyes shut as a blink shuts them, off screen, and keeps the part
    /// around the eyes as the lid. Only that part (inside his opaque body) is kept: the rest is the frame on
    /// screen, which the lid covers exactly.
    private func makeLid() {
        guard !inFlight, pixelSize.width > 0, let cb = queue.makeCommandBuffer(), let region = eyeRegion() else { return }
        if lidTexture == nil {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: Int(pixelSize.width),
                                                             height: Int(pixelSize.height), mipmapped: false)
            d.usage = .renderTarget
            d.storageMode = .shared
            lidTexture = device.makeTexture(descriptor: d)
        }
        guard let tex = lidTexture, let pd = pass(into: tex) else { return }
        lidRenderer.render(atTime: CACurrentMediaTime() - startTime, viewport: CGRect(origin: .zero, size: pixelSize),
                           commandBuffer: cb, passDescriptor: pd)
        let made = framesPresented, scale = pixelScale
        lidPending = true
        cb.addCompletedHandler { [weak self] _ in
            DispatchQueue.main.async { self?.lidDrawn(tex, region, for: made, scale: scale) }
        }
        cb.commit()
        lastFrame = cb                   // they share the multisample targets: one at a time
    }

    private func lidDrawn(_ tex: MTLTexture, _ r: MTLRegion, for made: Int, scale: CGFloat) {
        lidPending = false
        // A frame shown since, or another size: that lid is for nothing on screen.
        guard made == framesPresented, tex === lidTexture, scale == pixelScale else { return }
        let w = r.size.width, h = r.size.height, row = w * 4
        var bytes = [UInt8](repeating: 0, count: row * h)
        tex.getBytes(&bytes, bytesPerRow: row, from: r, mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue
                                                         | CGImageAlphaInfo.premultipliedFirst.rawValue),
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return }
        // Texture rows run from the top; the layer's y from the bottom unless its contents are flipped.
        let x = CGFloat(r.origin.x) / scale, top = CGFloat(r.origin.y) / scale
        let fw = CGFloat(w) / scale, fh = CGFloat(h) / scale
        let y = metal.contentsAreFlipped() ? top : metal.bounds.height - top - fh
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lidImage = img
        lid.contentsScale = scale
        lid.frame = CGRect(x: x, y: y, width: fw, height: fh)
        CATransaction.commit()
        lidFor = made
    }

    /// The pixels his open eyes cover (with their shine), from the camera: it is orthographic, so a point's
    /// place on screen is its camera-space x and y at `pointsPerUnit` points a unit.
    private func eyeRegion() -> MTLRegion? {
        let k = pointsPerUnit * pixelScale
        var minX = CGFloat.infinity, maxX = -CGFloat.infinity, minY = CGFloat.infinity, maxY = -CGFloat.infinity
        for p in rig?.eyeCorners() ?? [] {
            let c = cameraNode.convertPosition(p, from: nil)
            minX = min(minX, c.x); maxX = max(maxX, c.x); minY = min(minY, c.y); maxY = max(maxY, c.y)
        }
        for eye in eyes where rig == nil {
            for x: CGFloat in [-0.06, 0.06] { for y: CGFloat in [-0.11, 0.11] { for z: CGFloat in [-0.04, 0.06] {
                let c = eye.convertPosition(SCNVector3(x, y, z), to: cameraNode)
                minX = min(minX, c.x); maxX = max(maxX, c.x); minY = min(minY, c.y); maxY = max(maxY, c.y)
            } } }
        }
        guard minX.isFinite else { return nil }
        let W = pixelSize.width, H = pixelSize.height
        let x0 = max(0, (W / 2 + minX * k).rounded(.down) - 2), x1 = min(W, (W / 2 + maxX * k).rounded(.up) + 2)
        let y0 = max(0, (H / 2 - maxY * k).rounded(.down) - 2), y1 = min(H, (H / 2 - minY * k).rounded(.up) + 2)
        guard x1 > x0, y1 > y0 else { return nil }
        return MTLRegionMake2D(Int(x0), Int(y0), Int(x1 - x0), Int(y1 - y0))
    }

    private func showLid(_ on: Bool) {
        guard lid.isHidden == on else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lid.contents = on ? lidImage : nil
        lid.isHidden = !on
        CATransaction.commit()
        if on { lidBlinks += 1 }
    }

    // MARK: - His picture

    /// Him as the last update left him, drawn once off screen without his shadows, or them alone: what his teleport carries
    /// away (see `Teleport`). By the renderer of his frames, whose shaders are ready. Waits for the graphics card: a few ms.
    func still(shadows: Bool = false) -> (pixels: [UInt8], width: Int, height: Int, frame: CGRect)? {
        guard pixelSize.width > 0, let cam = cameraNode.camera else { return nil }
        let w = Int(pixelSize.width), h = Int(pixelSize.height)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = .shared
        lastFrame?.waitUntilCompleted()
        guard let tex = device.makeTexture(descriptor: d), let pd = pass(into: tex), let cb = queue.makeCommandBuffer() else { return nil }
        let seen = cam.categoryBitMask
        cam.categoryBitMask = shadows ? Self.ground : seen & ~Self.ground
        SCNTransaction.flush()
        renderer.render(atTime: CACurrentMediaTime() - startTime, viewport: CGRect(origin: .zero, size: pixelSize), commandBuffer: cb, passDescriptor: pd)
        cb.commit()
        cb.waitUntilCompleted()
        cam.categoryBitMask = seen
        SCNTransaction.flush()
        lastFrame = cb
        forceRender = true
        var px = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let half = areaSize.width / 2, size = CGSize(width: pixelSize.width / pixelScale, height: pixelSize.height / pixelScale)
        return (px, w, h, CGRect(x: half - bipX - size.width / 2, y: 0, width: size.width, height: size.height))
    }

    // MARK: - Scene

    private func buildCamera() {
        let cam = SCNCamera()
        cam.usesOrthographicProjection = true
        cam.zNear = 0.5
        cam.zFar = 40
        cam.categoryBitMask = ~Self.shutEyes
        cameraNode.camera = cam
        // The lid's camera: the same view, with the shut eyes instead of the open ones.
        let lidCam = cam.copy() as! SCNCamera
        lidCam.categoryBitMask = ~Self.openEyes
        lidCameraNode.camera = lidCam
        cameraNode.addChildNode(lidCameraNode)
        scene.rootNode.addChildNode(cameraNode)
    }

    private func buildLights() {
        let key = SCNLight()
        key.type = .directional
        key.intensity = 1000
        key.color = NSColor(srgbRed: 1.0, green: 0.96, blue: 0.91, alpha: 1)
        // Its shadow on the ground is drawn by hand (`updateGroundShadow`): a shadow map would cost a second
        // pass over Bip every frame and about 30 MB.
        key.castsShadow = false
        keyNode.light = key
        keyNode.position = SCNVector3(-2.2, 7, 3.2)
        keyNode.look(at: SCNVector3(0, 0.4, 0))
        scene.rootNode.addChildNode(keyNode)

        let rim = SCNLight()
        rim.type = .directional
        rim.intensity = 900
        rim.color = NSColor(srgbRed: 0.92, green: 0.95, blue: 1.0, alpha: 1)
        let rimNode = SCNNode()
        rimNode.light = rim
        rimNode.position = SCNVector3(3, 3, -4)
        rimNode.look(at: SCNVector3(0, 0.4, 0))
        scene.rootNode.addChildNode(rimNode)

        scene.lightingEnvironment.contents = Self.studioEnvironment()
        scene.lightingEnvironment.intensity = 0.85
    }

    private func buildBip() {
        let orange = Self.pbr(Palette.body, rough: 0.36, coat: 0.35)
        let black = Self.pbr(NSColor(srgbRed: 0.06, green: 0.05, blue: 0.05, alpha: 1), rough: 0.18, coat: 1)
        let shine = SCNMaterial()
        shine.lightingModel = .constant
        shine.diffuse.contents = NSColor.white
        let pink = Self.pbr(NSColor(srgbRed: 0.95, green: 0.60, blue: 0.60, alpha: 1), rough: 0.6)

        scene.rootNode.addChildNode(flipNode)
        flipNode.addChildNode(root)
        root.addChildNode(tilt)
        tilt.addChildNode(squashNode)
        squashNode.addChildNode(torso)

        torso.addChildNode(Self.box(1.0, 0.7, 0.7, chamfer: 0.11, orange, at: SCNVector3(0, 0.55, 0)))

        for side: CGFloat in [-1, 1] {
            let pivot = SCNNode()
            pivot.position = SCNVector3(side * 0.50, 0.50, 0)
            pivot.addChildNode(Self.box(0.30, 0.20, 0.30, chamfer: 0.07, orange, at: SCNVector3(side * 0.07, 0, 0)))
            torso.addChildNode(pivot)
            arms.append(pivot)
        }

        // Diagonal pairs (0, 2) and (1, 3) step together.
        for (x, z) in [(-0.35, -0.12), (-0.15, 0.12), (0.15, 0.12), (0.35, -0.12)] as [(CGFloat, CGFloat)] {
            let pivot = SCNNode()   // at the top of the leg, so it shortens downwards when sitting
            pivot.position = SCNVector3(x, 0.26, z)
            pivot.addChildNode(Self.box(0.12, 0.26, 0.12, chamfer: 0.045, orange, at: SCNVector3(0, -0.13, 0)))
            squashNode.addChildNode(pivot)
            legs.append(pivot)
        }

        torso.addChildNode(face)
        for side: CGFloat in [-1, 1] {
            let x = side * 0.25
            let eye = SCNNode()
            eye.position = SCNVector3(x, 0.70, 0.355)
            let box = Self.box(0.10, 0.20, 0.06, chamfer: 0.045, black, at: SCNVector3(0, 0, 0))
            box.categoryBitMask = Self.openEyes
            eye.addChildNode(box)
            // The same eye shut, as a blink shuts it (a tenth of its height, no shine): only the lid's camera
            // sees it (see `makeLid`).
            let shut = Self.box(0.10, 0.20, 0.06, chamfer: 0.045, black, at: SCNVector3(0, 0, 0))
            shut.scale = SCNVector3(1, 0.1, 1)
            shut.categoryBitMask = Self.shutEyes
            eye.addChildNode(shut)
            let s = SCNNode(geometry: SCNSphere(radius: 0.018))
            s.categoryBitMask = Self.openEyes
            s.geometry?.firstMaterial = shine
            s.position = SCNVector3(-0.02, 0.055, 0.031)
            eye.addChildNode(s)
            face.addChildNode(eye)
            eyes.append(eye)
            shines.append(s)

            let arch = SCNNode(geometry: Self.archGeometry(ring: 0.055, pipe: 0.018))
            arch.geometry?.firstMaterial = black
            for end: CGFloat in [-1, 1] {
                let cap = SCNNode(geometry: SCNSphere(radius: 0.018))
                cap.geometry?.firstMaterial = black
                cap.position = SCNVector3(end * 0.055, 0, 0)
                arch.addChildNode(cap)
            }
            arch.position = SCNVector3(x, 0.67, 0.37)
            arch.scale = SCNVector3(0, 0, 0)
            face.addChildNode(arch)
            happy.append(arch)

            let cheek = SCNNode(geometry: SCNSphere(radius: 0.07))
            cheek.geometry?.firstMaterial = pink
            cheek.position = SCNVector3(side * 0.375, 0.54, 0.352)
            cheek.scale = SCNVector3(0, 0, 0)
            torso.addChildNode(cheek)
            blush.append(cheek)
        }
    }

    /// Brows, mouths and extras, all hidden until a mood asks for them.
    private func buildMood() {
        let ink = Self.pbr(NSColor(srgbRed: 0.06, green: 0.05, blue: 0.05, alpha: 1), rough: 0.18, coat: 1)
        let inside = Self.pbr(NSColor(srgbRed: 0.32, green: 0.07, blue: 0.08, alpha: 1), rough: 0.4, coat: 0.6)
        let tongue = Self.pbr(NSColor(srgbRed: 0.97, green: 0.50, blue: 0.56, alpha: 1), rough: 0.45)
        let red = Self.pbr(NSColor(srgbRed: 0.94, green: 0.20, blue: 0.36, alpha: 1), rough: 0.22, coat: 1)
        let gold = Self.pbr(NSColor(srgbRed: 1.0, green: 0.80, blue: 0.22, alpha: 1), rough: 0.3, coat: 0.8)
        gold.emission.contents = NSColor(srgbRed: 0.30, green: 0.22, blue: 0, alpha: 1)
        let water = Self.pbr(NSColor(srgbRed: 0.55, green: 0.82, blue: 1.0, alpha: 1), rough: 0.08, coat: 1)
        water.transparency = 0.88
        let shine = SCNMaterial()
        shine.lightingModel = .constant
        shine.diffuse.contents = NSColor.white
        func dot(_ r: CGFloat, _ at: SCNVector3) -> SCNNode {
            let n = SCNNode(geometry: SCNSphere(radius: r))
            n.geometry?.firstMaterial = shine
            n.position = at
            return n
        }
        func arch(_ R: CGFloat, _ r: CGFloat) -> SCNNode {
            let a = SCNNode(geometry: Self.archGeometry(ring: R, pipe: r))
            a.geometry?.firstMaterial = ink
            for end: CGFloat in [-1, 1] {
                let c = SCNNode(geometry: SCNSphere(radius: r))
                c.geometry?.firstMaterial = ink
                c.position = SCNVector3(end * R, 0, 0)
                a.addChildNode(c)
            }
            return a
        }
        func at(_ n: SCNNode, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNNode { n.position = SCNVector3(x, y, z); return n }

        // Brows: little pills above the eyes, on the face so they follow his gaze (placed in `update`).
        for _ in 0..<2 {
            let n = Self.box(0.13, 0.034, 0.035, chamfer: 0.017, ink, at: SCNVector3(0, 0, 0))
            n.isHidden = true
            face.addChildNode(n)
            brows.append(n)
        }
        // Mouths, one at a time, just under the eyes.
        func mouth(_ kind: Mood3D.Mouth, _ parts: [SCNNode]) {
            let m = SCNNode()
            m.position = SCNVector3(0, 0.53, 0.35)
            for n in parts { m.addChildNode(n) }
            m.isHidden = true
            face.addChildNode(m)
            mouths[kind] = m
        }
        let smile = arch(0.062, 0.019)
        smile.eulerAngles.z = .pi
        mouth(.smile, [at(smile, 0, 0.04, 0.02)])
        mouth(.grin, [at(Self.shape(Self.grinPath(), size: 0.21, depth: 0.02, inside), 0, 0.01, 0.006),
                      at(Self.shape(Self.oval(0.5, 0.24), size: 0.2, depth: 0.02, tongue), 0, -0.04, 0.012)])
        mouth(.o, [at(Self.shape(Self.oval(0.8, 1), size: 0.105, depth: 0.02, inside), 0, -0.005, 0.008)])
        mouth(.flat, [Self.box(0.11, 0.024, 0.02, chamfer: 0.012, ink, at: SCNVector3(0, 0.005, 0.01))])
        let lick = SCNNode(geometry: SCNSphere(radius: 0.034))
        lick.geometry?.firstMaterial = tongue
        lick.scale = SCNVector3(1, 1.15, 0.45)
        mouth(.tongue, [Self.box(0.11, 0.024, 0.02, chamfer: 0.012, ink, at: SCNVector3(0, 0.005, 0.012)), at(lick, 0.032, -0.02, 0.01)])
        let wave = (0...28).map { i -> CGPoint in
            let x = CGFloat(i) / 28 * 0.17 - 0.085
            return CGPoint(x: x, y: 0.015 * sin(x / 0.17 * 3 * .pi))
        }
        mouth(.wavy, [at(Self.tube(wave, r: 0.0125, ink), 0, 0.005, 0.012)])
        mouth(.yawn, [at(Self.shape(Self.oval(1, 1.3), size: 0.13, depth: 0.02, inside), 0, -0.02, 0.006),
                      at(Self.shape(Self.oval(1, 0.5), size: 0.08, depth: 0.02, tongue), 0, -0.072, 0.012)])
        mouth(.pout, [at(arch(0.04, 0.017), 0, -0.015, 0.02)])

        // Heart eyes and spiral eyes, where the eyes are.
        for side: CGFloat in [-1, 1] {
            let h = Self.shape(Self.heartPath(), size: 0.2, depth: 0.04, red)
            h.addChildNode(dot(0.018, SCNVector3(-0.045, 0.035, 0.022)))
            h.position = SCNVector3(side * 0.25, 0.70, 0.37)
            h.isHidden = true
            face.addChildNode(h)
            heartEyes.append(h)
            let spiral = (0...90).map { i -> CGPoint in
                let k = CGFloat(i) / 90, a = k * 2.25 * 2 * .pi
                return CGPoint(x: side * 0.092 * k * cos(a), y: 0.092 * k * sin(a))
            }
            let sp = at(Self.tube(spiral, r: 0.011, ink), side * 0.25, 0.70, 0.37)
            sp.isHidden = true
            face.addChildNode(sp)
            spirals.append(sp)
        }
        // Stars going round his head (placed in `update`).
        for _ in 0..<3 {
            let st = Self.shape(Self.starPath(), size: 0.14, depth: 0.035, gold)
            st.isHidden = true
            torso.addChildNode(st)
            stars.append(st)
        }
        // A drop of sweat on his forehead.
        let drop = Self.shape(Self.dropPath(), size: 0.2, depth: 0.05, water)
        drop.addChildNode(dot(0.016, SCNVector3(-0.02, -0.012, 0.028)))
        sweatNode.addChildNode(drop)
        sweatNode.position = SCNVector3(0.41, 0.80, 0.39)
        sweatNode.eulerAngles.z = -0.3
        sweatNode.isHidden = true
        torso.addChildNode(sweatNode)

        // Confetti in the air around him (fixed in the scene: they do not jump with him). Slips of paper,
        // both faces drawn, grouped by colour: 5 draw calls for the 30 of them.
        let colors = [NSColor(srgbRed: 0.94, green: 0.30, blue: 0.40, alpha: 1), NSColor(srgbRed: 1.0, green: 0.80, blue: 0.25, alpha: 1),
                      NSColor(srgbRed: 0.35, green: 0.62, blue: 1.0, alpha: 1), NSColor(srgbRed: 0.30, green: 0.80, blue: 0.52, alpha: 1),
                      NSColor(srgbRed: 0.62, green: 0.46, blue: 0.96, alpha: 1)]
        var seed: UInt32 = 7
        func rnd() -> CGFloat { seed = seed &* 1_664_525 &+ 1_013_904_223; return CGFloat(seed >> 8) / CGFloat(1 << 24) }
        var slips: [Confetto] = []
        for _ in 0..<30 {
            let p = SCNVector3(-0.85 + 1.7 * rnd(), 0.85 + 0.75 * rnd(), -0.3 + 0.7 * rnd())
            _ = (rnd(), rnd(), rnd())               // (their first tumble: the same confetti as before)
            // All on the floor within about 3.9 s, wherever they start from.
            let b = Confetto(p: p, spin: SCNVector3(4 + 6 * rnd(), 2 + 4 * rnd(), 3 + 5 * rnd()), fall: 0.62 + 0.35 * rnd())
            slips.append(b)
            confettiLanded = max(confettiLanded, (b.p.y + 0.8) / b.fall)
        }
        confettiShower = Self.confettiGeometry(slips, colors.map { Self.pbr($0, rough: 0.5) })
        confettiNode.isHidden = true
        scene.rootNode.addChildNode(confettiNode)

        // A mug of coffee by his right hand, steaming.
        let porcelain = Self.pbr(NSColor(white: 0.97, alpha: 1), rough: 0.25, coat: 0.6)
        let coffee = Self.pbr(NSColor(srgbRed: 0.36, green: 0.22, blue: 0.14, alpha: 1), rough: 0.2, coat: 0.8)
        let steam = SCNMaterial()
        steam.lightingModel = .constant
        steam.diffuse.contents = NSColor(white: 1, alpha: 1)
        steam.transparency = 0.75
        let cup = SCNNode(geometry: SCNCylinder(radius: 0.072, height: 0.14))
        cup.geometry?.firstMaterial = porcelain
        mugNode.addChildNode(cup)
        let top = SCNNode(geometry: SCNCylinder(radius: 0.062, height: 0.006))
        top.geometry?.firstMaterial = coffee
        mugNode.addChildNode(at(top, 0, 0.068, 0))
        let handle = SCNNode(geometry: SCNTorus(ringRadius: 0.038, pipeRadius: 0.013))
        handle.geometry?.firstMaterial = porcelain
        handle.eulerAngles.x = .pi / 2
        mugNode.addChildNode(at(handle, 0.074, 0, 0))
        let heart = Self.shape(Self.heartPath(), size: 0.06, depth: 0.006, Self.pbr(Palette.body, rough: 0.4))
        mugNode.addChildNode(at(heart, 0, 0.005, 0.072))
        for (x, ph) in [(-0.022, 0.0), (0.024, 1.6)] as [(CGFloat, CGFloat)] {
            let pts = (0...20).map { i -> CGPoint in
                let y = 0.1 + CGFloat(i) / 20 * 0.17
                return CGPoint(x: x + 0.013 * sin(y * 38 + ph), y: y)
            }
            let w = Self.tube(pts, r: 0.009, steam)
            mugNode.addChildNode(w)
        }
        mugNode.position = SCNVector3(0.47, 0.40, 0.36)
        mugNode.scale = SCNVector3(1.35, 1.35, 1.35)
        mugNode.isHidden = true
        torso.addChildNode(mugNode)
    }

    /// Brows sit on the front face, or on its rounded top edge (radius 0.11) once raised that high.
    private static func browSpot(_ y: CGFloat) -> (y: CGFloat, z: CGFloat, rx: CGFloat) {
        let r: CGFloat = 0.11 + 0.016
        if y <= 0.79 { return (y, 0.366, 0) }
        let phi = asin(min(1, (y - 0.79) / r))
        return (0.79 + r * sin(phi), 0.24 + r * cos(phi), -phi)
    }

    private func buildLaptop() {
        let alu = Self.pbr(NSColor(srgbRed: 0.80, green: 0.81, blue: 0.85, alpha: 1), rough: 0.3, metal: 0.2, coat: 0.3)
        let glass = SCNMaterial()
        glass.lightingModel = .constant
        glass.diffuse.contents = NSColor(srgbRed: 0.45, green: 0.66, blue: 1.0, alpha: 1)
        let sticker = Self.pbr(Palette.body, rough: 0.5)

        scene.rootNode.addChildNode(laptopPivot)
        laptopPivot.addChildNode(laptop)
        laptop.position = SCNVector3(0, 0, 0.52)
        laptop.addChildNode(Self.box(0.62, 0.035, 0.40, chamfer: 0.014, alu, at: SCNVector3(0, 0.018, 0)))
        let keys = Self.pbr(NSColor(srgbRed: 0.16, green: 0.17, blue: 0.20, alpha: 1), rough: 0.5)
        laptopKeys = Self.box(0.54, 0.006, 0.22, chamfer: 0.003, keys, at: SCNVector3(0, 0.036, 0.0))
        laptop.addChildNode(laptopKeys)
        let hinge = SCNNode()
        hinge.position = SCNVector3(0, 0.03, 0.19)
        hinge.eulerAngles = SCNVector3(0.36, 0, 0)          // lid leans away from Bip
        hinge.addChildNode(Self.box(0.62, 0.36, 0.03, chamfer: 0.014, alu, at: SCNVector3(0, 0.18, 0)))
        laptopScreen = Self.box(0.56, 0.30, 0.004, chamfer: 0.002, glass, at: SCNVector3(0, 0.18, -0.017))
        hinge.addChildNode(laptopScreen)
        let dot = SCNNode(geometry: SCNSphere(radius: 0.055))
        dot.geometry?.firstMaterial = sticker
        dot.scale = SCNVector3(1, 1, 0.15)
        dot.position = SCNVector3(0, 0.19, 0.017)
        hinge.addChildNode(dot)
        laptopSticker = dot
        laptop.addChildNode(hinge)
        laptop.scale = SCNVector3(0, 0, 0)
        laptop.isHidden = true
    }

    private func buildGround() {
        // The key light's shadow on the ground (see `updateGroundShadow`).
        if let g = makeShadowMesh() {
            floorNode.geometry = g
            floorNode.renderingOrder = -10
            floorNode.categoryBitMask = Self.ground
            scene.rootNode.addChildNode(floorNode)
        }
        // Under him the key light's shadow used to darken his legs a little: the same, in their color.
        let legs = Self.pbr(Self.shaded(Palette.body, 0.93), rough: 0.36, coat: 0.35)
        for leg in self.legs { leg.childNodes.first?.geometry?.firstMaterial = legs }

        // Soft contact shadow right under the feet.
        let plane = SCNPlane(width: 1.55, height: 1.0)
        let bm = SCNMaterial()
        bm.lightingModel = .constant
        bm.diffuse.contents = Self.blobImage()
        bm.writesToDepthBuffer = false
        bm.blendMode = .alpha
        plane.firstMaterial = bm
        blob.geometry = plane
        blob.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
        blob.position = SCNVector3(0, 0.003, 0.02)
        blob.renderingOrder = -5
        blob.categoryBitMask = Self.ground
        scene.rootNode.addChildNode(blob)
    }

    // MARK: - Animation

    func update(_ given: Bip3DFrame) {
        let f = rig?.frame(given) ?? given
        let dt = max(0.001, f.dt), t = CGFloat(f.now)
        lidBlink = f.blinkOf != nil && f.pose.eyes == .closed && lidFor >= 0 && lidFor == framesPresented
            && layer.superlayer != nil
        var p = f.pose
        if lidBlink, let open = f.blinkOf { p.eyes = open }
        func approach(_ v: inout CGFloat, _ target: CGFloat, _ rate: CGFloat) {
            v += (target - v) * min(1, dt * rate)
        }

        // Desktop swipe: Bip runs on the spot towards the desktop coming in, blended over his own pose
        // (R), legs and arms as wide as the stride is fast (stride).
        let R = min(1, max(0, f.run)), rd = f.runDir
        let deskRun = R > 0.005
        let stride = deskRun ? min(1, f.runRate / 2.5) * R : 0
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * R }

        // Three fingers up: he looks up at Mission Control (U), head tipped back, eyes up and a bit wide.
        let U = min(1, max(0, f.lookUp))

        // Where Bip faces: towards the pointer, sideways when walking.
        let lookXT = deskRun ? mix(p.lookX, rd * 0.7) : p.lookX
        let lookYT = deskRun ? mix(p.lookY, 0) : p.lookY
        // At the laptop, reading or typing: the eyes jump from word to word (saccades), they do not drift. One
        // frame for each jump, instead of four or five to glide there.
        let jumps = f.act == .code && (f.work == .read || f.work == .edit || f.work == .other)
        approach(&lookX, lookXT * (1 - 0.6 * U), jumps ? 30 : 12)
        approach(&lookY, lookYT + (-1.5 - lookYT) * U, jumps ? 30 : 12)
        var yawT = lookX * 0.32 + f.mood.turn, pitchT = lookY * 0.09, rollT: CGFloat = 0
        if f.mood.dizzy { yawT += 0.14 * sin(t * 2.1) }
        var bob: CGFloat = 0
        let walking = f.act == .walk
        // Walking or dashing aside: the same stride as the run on the spot, as wide and as quick as he goes.
        let gait = walking ? min(1, max(0, f.stride)) : 0
        if walking {
            walkPhase += dt * 2 * .pi / (f.running ? 0.13 : 0.32) * (0.45 + 0.55 * gait)
            yawT = f.walkDirX * 1.05
            pitchT = (f.running ? 0.12 : 0.04) * (0.4 + 0.6 * gait)
            bob = 0.022 * abs(sin(walkPhase)) * gait
            rollT = 0.03 * sin(walkPhase) * gait
        }
        switch f.act {
        case .dance: yawT += 0.26 * sin(t * .pi / 0.42); rollT = 0.10 * sin(t * 2 * .pi / 0.42)
        case .dragged: rollT = 0.14 * sin(t * 5.5); pitchT = 0.05
        case .alert: yawT = lookX * 0.42
        case .sleep: pitchT = 0.07; rollT = 0.05
        case .code:
            // At the laptop, by Claude's tool: leaning in to type or read (the head follows the lines a
            // little), leaning back while a command runs, head up while searching the web.
            switch f.work {
            case .read:
                // The eyes go from word to word; the head only turns twice a line, as one reads. Following each
                // jump of the eyes, it never stopped gliding: the costliest thing he did.
                yawT = 0.85 + (lookX < 0 ? -0.06 : 0.06); pitchT = 0.12
            case .run: yawT = 0.85 + lookX * 0.06; pitchT = -0.08
            case .web: yawT = 0.85 + lookX * 0.1; pitchT = -0.16
            case .edit, .other: yawT = 0.85 + lookX * 0.06; pitchT = 0.08
            }
            if f.cheer { yawT = lookX * 0.42; pitchT = -0.06 }      // a look up at the bubble of the one that finished
        case .oops:
            // A startled shiver, then a little bow to say sorry (positive pitch leans towards you).
            let k = f.actTime
            func ease(_ a: CGFloat, _ b: CGFloat) -> CGFloat { let x = min(1, max(0, (k - a) / (b - a))); return x * x * (3 - 2 * x) }
            pitchT = 0.06 + 0.38 * ease(0.2, 0.32) * (1 - ease(0.46, 0.6))
            rollT = 0.07 * sin(k * 40) * max(0, 1 - k / 0.22)
        default: break
        }
        if f.mood.dizzy { rollT += 0.09 * sin(t * 4.2) }     // wobbling, the world still turning
        if deskRun {
            if !walking { walkPhase += dt * 2 * .pi * f.runRate }
            yawT = mix(yawT, rd * 1.2)
            pitchT = mix(pitchT, 0.04 + 0.10 * stride)
            rollT = mix(rollT, 0) + 0.035 * sin(walkPhase) * stride
            bob = max(bob, 0.03 * abs(sin(walkPhase)) * stride)
        }
        if let rig {
            var m = Motion(yaw: yawT, pitch: pitchT, roll: rollT, bob: bob)
            rig.body(&m, f, t)
            (yawT, pitchT, rollT, bob) = (m.yaw, m.pitch, m.roll, m.bob)
            if deskRun { yawT = mix(yawT, rd * 1.2) }       // whatever he was doing
        }
        if U > 0.002 {
            pitchT += (-0.30 - pitchT) * U
            yawT *= 1 - 0.6 * U
        }
        approach(&yaw, yawT, deskRun ? 14 : f.act == .code && f.work == .read ? 10 : 7)
        approach(&pitch, pitchT, U > 0.002 ? 12 : f.act == .oops ? 22 : 7)
        approach(&roll, rollT, 9)

        // Arms: the 2D pose gives a vertical offset (negative = up); about 36° per grid unit.
        // Claude needs you: the hand towards the bubble goes right up (higher than the 2D pose).
        let reachUp: CGFloat = f.act == .alert ? 1.65 : 1
        var armT = [-p.leftArm * 0.63 * (p.leftArm < -1 ? reachUp : 1), -p.rightArm * 0.63 * (p.rightArm < -1 ? reachUp : 1)]
        if walking {        // arms a little out, swinging with the stride (unless raised: a jump)
            if p.leftArm > -1 { armT[0] = 0.2 }
            if p.rightArm > -1 { armT[1] = 0.2 }
        }
        approach(&armAngle[0], deskRun ? mix(armT[0], 0.22) : armT[0], 22)
        approach(&armAngle[1], deskRun ? mix(armT[1], 0.22) : armT[1], 22)
        approach(&swingAmp, walking ? 0.6 * max(0.25, gait) : deskRun ? 0.8 * stride : 0, deskRun || walking ? 16 : 10)
        // Hands on the keyboard to type or read, resting on its edge while searching, off it while a command runs.
        let atKeys: CGFloat = f.work == .run ? 0 : f.work == .web ? 0.8 : 1
        approach(&reach, f.act == .code && !f.cheer && p.laptop && R < 0.3 && U < 0.5 ? atKeys : 0, 8)
        approach(&swayK, f.sway ? 1 : 0, 1.5)         // eases in and out over a second or so: no jolt
        let idleSway = (f.act == .idle || f.act == .look) && !deskRun ? 0.05 * swayK * sin(t * 2.1) : 0
        var shownArm: [CGFloat] = [0, 0]
        for i in arms.indices {
            let side: CGFloat = i == 0 ? -1 : 1
            shownArm[i] = armAngle[i] + idleSway * side
            // Typing: the 2D pose alternates each arm between 0 and 0.5 (down) — that is the key press.
            approach(&tap[i], min(1, max(0, (i == 0 ? p.leftArm : p.rightArm) * 2)), 38)
        }

        // Legs.
        var lt: [CGFloat] = [0, 0, 0, 0]
        switch p.legs {
        case 1: lt = [0.07, 0, 0.07, 0]
        case 2: lt = [0, 0.07, 0, 0.07]
        case 3: lt = [-0.05, -0.035, -0.05, -0.035]
        default: break
        }
        // Running: diagonal pairs (0, 2) and (1, 3) take turns, each lifted leg swinging forwards.
        var legSwing: [CGFloat] = [0, 0, 0, 0]
        if walking {
            let s = sin(walkPhase), c = cos(walkPhase), g = gait * (f.running ? 1 : 0.7)
            let a = max(0, s) * 0.09 * g, b = max(0, -s) * 0.09 * g
            lt = [a, b, a, b]
            let w = 0.35 * c * g
            legSwing = [w, -w, w, -w]
        }
        if deskRun {
            let s = sin(walkPhase), c = cos(walkPhase)
            let a = max(0, s) * 0.09 * stride, b = max(0, -s) * 0.09 * stride
            lt = [mix(lt[0], a), mix(lt[1], b), mix(lt[2], a), mix(lt[3], b)]
            let w = 0.35 * c * stride
            legSwing = [w, -w, w, -w]
        }
        approach(&crouch, p.crouch && R < 0.5 ? 1 : 0, 10)
        let legScale = 1 - 0.55 * crouch
        var legX: [CGFloat] = [0, 0, 0, 0], dangle: CGFloat = 0
        for i in legs.indices {
            approach(&legLift[i], lt[i], deskRun || walking ? 45 : 30)
            legX[i] = (p.legs == 3 && !deskRun ? 0.18 * sin(t * 6 + CGFloat(i)) : 0) + legSwing[i]
            dangle += abs(CGFloat(Float(legX[i])))      // as the node gives it back: it keeps a Float
        }

        // Expressions (see Mood3D): each part grows in and shrinks away over `popTime` rather than showing up
        // from one frame to the next. Only parts on their way in or out are touched (marked here, written with
        // the rest of the rig below, for the next frame).
        let m = f.mood
        if m != shownMood { shownMood = m; forceRender = true }
        let popStep = dt / Self.popTime
        func pop(_ v: inout CGFloat, _ on: Bool) -> Bool {
            let target: CGFloat = on ? 1 : 0
            guard v != target else { return false }
            v = on ? min(1, v + popStep) : max(0, v - popStep)
            return true
        }
        func ease(_ v: CGFloat) -> CGFloat { v * v * (3 - 2 * v) }
        for kind in mouths.keys {
            var v = mouthK[kind] ?? 0
            guard pop(&v, kind == m.mouth) else { continue }
            mouthK[kind] = v
            poppedMouths.insert(kind)
        }
        if pop(&heartsK, m.hearts) { poppedHearts = true }
        if pop(&spiralK, m.dizzy) { poppedSpirals = true }
        if pop(&sweatK, m.sweat) { poppedSweat = true }
        if pop(&mugK, m.mug) { poppedMug = true }
        // Heart and spiral eyes take the place of his eyes: the one shrinks as the other grows.
        let cover = max(ease(heartsK), ease(spiralK))

        // Eyes.
        let awake = R > 0.5    // running wakes him up
        approach(&happyK, p.eyes == .happy && !awake ? 1 : 0, 28)
        approach(&eyeOpen, awake ? 1 : p.eyes == .closed ? 0.1 : p.eyes == .sleepy ? 0.45 : 1, 45)
        approach(&eyeWide, max(p.eyes == .wide ? 1 : 0, 0.6 * U), 18)
        approach(&blushK, p.blush ? 1 : 0, 20)
        let open = (1 - happyK) * (1 - cover)
        let ex = (1 + 0.18 * eyeWide) * open, ey = eyeOpen * (1 + 0.32 * eyeWide) * open
        eyesPlain = open > 0.995 && eyeOpen > 0.995 && rig?.blinks != false
        let arc = happyK * (1 - cover)

        let bt: (y: CGFloat, t: CGFloat)?       // brow height, and tilt (positive: inner ends up)
        switch m.brows {
        case .none: bt = nil
        case .flat: bt = (0.84, 0)
        case .soft: bt = (0.85, 0.14)
        case .up: bt = (0.885, 0.06)
        case .worried: bt = (0.855, 0.42)
        case .angry: bt = (0.835, -0.42)
        case .focused: bt = (0.83, -0.22)
        }
        // Brows glide from one expression to the next (and grow in where they belong, shrink away where they were).
        let browWas = (browK, browY, browT)
        if let b = bt {
            if browK == 0 { browY = b.y; browT = b.t }
            approach(&browY, b.y, 16)
            approach(&browT, b.t, 16)
            if abs(browY - b.y) < 0.0005 { browY = b.y }
            if abs(browT - b.t) < 0.001 { browT = b.t }
        }
        _ = pop(&browK, bt != nil)
        if browWas != (browK, browY, browT) { movedBrows = true }
        // Each part on its own: a mouth fading out while another fades in keeps their sum still.
        var popped: [CGFloat] = [browK, heartsK, sweatK]
        for (kind, _) in mouths { popped.append(mouthK[kind] ?? 0) }

        // Confetti: the party starts a shower (and starts it again if a new party begins); it then runs on its
        // own, whatever he does next: they flutter down, settle flat on the floor, then shrink away.
        func endShower() {
            showerStart = -1
            confettiNode.isHidden = true
            confettiNode.geometry = nil
            forceRender = true
        }
        if t < showerClock {            // back in time (a new cell or row of a sheet): that shower is over
            confettiWas = false
            if showerStart >= 0 { endShower() }
        }
        showerClock = t
        if m.confetti && !confettiWas {
            showerStart = t
            confettiNode.isHidden = false
        }
        confettiWas = m.confetti
        if showerStart >= 0 {
            let age = t - showerStart
            if age >= Self.showerEnd {
                endShower()
            } else if age <= confettiLanded + 0.05 || age >= Self.showerFade || confettiNode.geometry == nil {
                // Still moving (falling, or shrinking away): only their age changes, as the node's x; the
                // graphics card moves them (`confettiMotion`).
                if confettiNode.geometry == nil { confettiNode.geometry = confettiShower }
                showerShown = age           // the node's x, set with the rest of the rig below
            }
        }

        if wideShown != wantsWide { fit() }     // confetti: the whole width while they last

        // Squash & stretch: stretch going up, bounce on landing, breathe the rest of the time.
        let lift = f.lift / pointsPerUnit
        let vel = (lift - lastLift) / dt
        if lastLift > 0.004 && lift <= 0.004 { squashV -= 1.7 }
        lastLift = lift
        squashV += (-230 * squash - 15 * squashV) * dt
        squash += squashV * dt
        let stretch = lift > 0.004 ? min(max(vel * 0.04, -0.06), 0.11) : 0
        // Breathing: on the layer, not in the rig (see `breathe`).
        if !f.still { breathClock += dt }
        let breath = breathClock
        let chest = f.act == .sleep ? 0.028 * sin(breath * 2 * .pi / 3.0) : 0.012 * sin(breath * 2 * .pi / 1.7)
        if let rig, rig.floats { rig.hover(breath, asleep: f.act == .sleep) } else { breathe(chest, flip: flipK) }
        // Running: a little stretch between footfalls, a little squash on each one.
        // Before a wanted jump: squashed for the push-off. Thrown into his corner: a harder landing.
        if f.impact > 0 { squashV -= 1.3 * f.impact }
        let k0 = squash + stretch + 0.04 * (abs(sin(walkPhase)) - 0.4) * (deskRun ? stride : gait * 0.8) - 0.1 * min(1, max(0, f.prep))
        let sy = 1 + k0
        let sxz = 1 - k0 * 0.55
        keepBelowSpeech(f, lift: lift, stretch: sy, breath: chest)
        approach(&backK, f.act == .code && f.work == .run && R < 0.3 ? 1 : 0, 6)

        // Head down: a half turn about the middle of his body, so he stays in the same band of the window
        // (feet where his head was). No floor then: no shadow, no laptop.
        approach(&flipK, min(1, max(0, f.hang)), 10)
        if abs(flipK - f.hang) < 0.002 { flipK = f.hang }
        let th = flipK * .pi

        // Laptop pops in with a little overshoot.
        let laptopOn = p.laptop && R < 0.3 && flipK < 0.05
        laptopV += ((laptopOn ? 1 : 0) - laptopK) * 260 * dt - 17 * laptopV * dt
        laptopK += laptopV * dt
        if !laptopOn && laptopK < 0.02 { laptopK = 0; laptopV = 0 }
        let lk = max(0, laptopK)
        let k = 1 - min(0.55, lift / 0.9)

        // How far things moved on screen since the last frame shown, in pixels (rough lever arms).
        let P = pointsPerUnit * pixelScale
        let swing = swingAmp * sin(walkPhase)
        // On the keyboard (`reach` 1), an arm only shows its key press: the side pose under it, which follows each
        // press too (and more slowly), is wholly covered. Counted in full, it asked for two frames in three that
        // changed nothing on screen, the pointer near him.
        let free = max(0, 1 - reach)
        var shown: [CGFloat] = [
            (lift + bob) * P, yaw * 0.6 * P, pitch * 0.9 * P, roll * 0.9 * P, (sy - 1) * 0.9 * P, (sxz - 1) * 0.5 * P,
            lk * 0.6 * P, k * 0.5 * P, flipK * P, showerShown * P, spiralK * 0.2 * P, mugK * 0.2 * P,
        ]
        if let rig {
            shown += rig.step(f, dt, t).map { $0 * P }
        } else {
            shown += [
                shownArm[0] * 0.3 * P * free, shownArm[1] * 0.3 * P * free, swing * 0.3 * P * free, reach * 0.35 * P,
                tap[0] * 0.15 * P, tap[1] * 0.15 * P, crouch * 0.143 * P, dangle * 0.26 * P,
                legLift[0] * P, legLift[1] * P, legLift[2] * P, legLift[3] * P,
                ex * 0.1 * P, ey * 0.2 * P, happyK * 0.15 * P, blushK * 0.1 * P, lookX * 0.045 * P, lookY * 0.03 * P,
                spiralK > 0 || heartsK > 0 ? sin(t * 3) * 0.3 * P : 0,
                browK > 0 ? browY * P : 0, browK > 0 ? browT * 0.06 * P : 0, backK * 0.08 * P,
            ] + popped.map { $0 * 0.2 * P }
        }
        var moved: CGFloat = forceRender || lastShown.count != shown.count ? .infinity : 0
        if moved == 0 { for (a, b) in zip(shown, lastShown) { moved = max(moved, abs(a - b)) } }
        let due = moved > Self.motionThreshold && f.now - lastShownTime >= 1 / f.maxFps - 0.003
        // The rig is only given to SceneKit for a frame: nothing else reads it (the ground shadow is projected
        // from it just below, before the frame). Off screen, at every update: snapshots read the scene directly.
        let offScreen = layer.superlayer == nil
        guard due || offScreen else {
            // Nothing to draw. A blink shows the lid; still for a second, the eyes plainly open, a lid is made for
            // the next blink (from the scene as the last frame drew it: it is only written for a frame). Not
            // sooner: a lid is a whole drawing, for nothing when he moves again before he blinks (typing, he
            // stops for about a second at a time).
            showLid(lidBlink)
            if !lidPending, lidFor != framesPresented, eyesPlain, moved < 0.1, f.now - lastShownTime > 1 { makeLid() }
            return
        }

        // All of it from the values above, the latest of every one: as if it had been written at each update.
        for (i, arm) in arms.enumerated() {
            let side: CGFloat = i == 0 ? -1 : 1
            let a = shownArm[i]
            let sideRot = SCNVector3(side * swingAmp * sin(walkPhase), 0, side * a)
            // A hand up for Claude: the stubby arm also climbs to the top corner, so it reads from afar.
            let up = f.act == .alert ? max(0, min(1, (a - 1.0) / 1.3)) : 0
            let sidePos = SCNVector3(side * (0.50 + 0.05 * up), 0.50 + 0.08 * min(max(a, 0), 1.4) / 0.96 + 0.24 * up, 0)
            arm.eulerAngles = sideRot
            arm.position = sidePos
            let r = reach
            if r > 0.001 {
                // Arms out in front (turned to point forwards, a little inwards), then tipped down onto the keys.
                let down = simd_quatf(angle: Float(0.32 + 0.28 * tap[i]), axis: SIMD3<Float>(1, 0, 0))
                let forward = simd_quatf(angle: Float(-side * 1.72), axis: SIMD3<Float>(0, 1, 0))
                arm.simdOrientation = simd_slerp(arm.simdOrientation, down * forward, Float(r))
                let typePos = SCNVector3(side * 0.27, 0.36, 0.25)
                arm.position = SCNVector3(sidePos.x + (typePos.x - sidePos.x) * r,
                                          sidePos.y + (typePos.y - sidePos.y) * r,
                                          sidePos.z + (typePos.z - sidePos.z) * r)
            }
        }
        for (i, leg) in legs.enumerated() {
            leg.position.y = 0.26 * legScale + legLift[i]
            leg.scale = SCNVector3(1, legScale, 1)
            leg.eulerAngles.x = legX[i]
        }
        torso.position.y = -0.143 * crouch

        // The expression parts that popped since the last frame.
        for kind in poppedMouths {
            guard let n = mouths[kind] else { continue }
            let v = mouthK[kind] ?? 0, e = ease(v)        // a mouth opens from a line and closes back to one
            n.scale = SCNVector3(0.5 + 0.5 * e, max(e, 0.0001), 1)
            n.isHidden = v < 0.02
        }
        poppedMouths.removeAll(keepingCapacity: true)
        if poppedHearts { for h in heartEyes { h.isHidden = heartsK < 0.02 } }
        if poppedSpirals {
            let e = ease(spiralK)
            for n in spirals + stars { n.isHidden = spiralK < 0.02; n.scale = SCNVector3(e, e, e) }
        }
        if poppedSweat {
            let e = ease(sweatK)
            sweatNode.scale = SCNVector3(e, e, e)
            sweatNode.isHidden = sweatK < 0.02
        }
        if poppedMug {
            let e = 1.35 * ease(mugK)
            mugNode.scale = SCNVector3(e, e, e)
            mugNode.isHidden = mugK < 0.02
        }
        (poppedHearts, poppedSpirals, poppedSweat, poppedMug) = (false, false, false, false)

        for (eye, s) in zip(eyes, shines) {
            eye.scale = SCNVector3(max(ex, 0.0001), max(ey, 0.0001), 1)
            eye.isHidden = open < 0.02
            s.isHidden = eyeOpen < 0.5
        }
        for a in happy {
            a.scale = SCNVector3(arc, arc, arc)
            a.isHidden = arc < 0.02
        }
        for c in blush {
            c.scale = SCNVector3(blushK, 0.5 * blushK, 0.2 * blushK)
            c.isHidden = blushK < 0.02
        }
        face.position = SCNVector3(lookX * 0.045, -lookY * 0.03, 0)
        if movedBrows {
            movedBrows = false
            let e = ease(browK)
            for (i, n) in brows.enumerated() {
                let side: CGFloat = i == 0 ? -1 : 1
                n.isHidden = browK < 0.02
                guard !n.isHidden else { continue }
                let s = Self.browSpot(browY)
                n.position = SCNVector3(side * 0.25, s.y, s.z)
                n.eulerAngles = SCNVector3(s.rx, 0, -side * browT)
                n.scale = SCNVector3(e, e, 1)
            }
        }
        if heartsK > 0 {
            let beat = (1 + 0.07 * sin(t * 9)) * ease(heartsK)
            for h in heartEyes { h.scale = SCNVector3(beat, beat, 1) }
        }
        if spiralK > 0 {
            for (i, sp) in spirals.enumerated() { sp.eulerAngles.z = (i == 0 ? 1 : -1) * t * 5 }
            for (i, st) in stars.enumerated() {
                let a = t * 3 + CGFloat(i) * 2 * .pi / 3
                st.position = SCNVector3(0.46 * cos(a), 1.06 + 0.03 * sin(a * 2), 0.32 * sin(a))
                st.eulerAngles.z = t * 2
            }
        }
        if showerStart >= 0 { confettiNode.position = SCNVector3(showerShown, 0, 0) }

        squashNode.scale = SCNVector3(sxz, sy, sxz)
        root.position = SCNVector3(0, lift + bob, 0)
        root.eulerAngles = SCNVector3(0, yaw, 0)
        tilt.eulerAngles = SCNVector3(pitch, 0, roll)
        tilt.position = SCNVector3(0, 0, -0.08 * backK)
        let mid: CGFloat = rig?.middle ?? 0.475
        flipNode.eulerAngles = SCNVector3(0, 0, th)
        flipNode.position = SCNVector3(mid * sin(th), mid * (1 - cos(th)), 0)
        floorNode.isHidden = flipK > 0.02
        laptop.scale = SCNVector3(1.1 * lk, 1.1 * lk, 1.1 * lk)
        laptop.isHidden = lk < 0.01
        laptopPivot.eulerAngles = SCNVector3(0, yaw, 0)
        blob.scale = SCNVector3(k, k, 1)
        blob.opacity = (0.25 + 0.75 * k) * (1 - flipK)
        rig?.write(f, t)

        // The ground shadow follows the rig before a frame is drawn, and always off screen (nothing waits on Bip
        // there, so the last frame may be waited for).
        if offScreen, inFlight { lastFrame?.waitUntilCompleted() }
        if due || offScreen, !inFlight, forceRender || shadowShown.count != shown.count
            || zip(shown, shadowShown).contains(where: { abs($0 - $1) > 0.05 }) {
            updateGroundShadow()
            shadowShown = shown
        }
        showLid(false)
        if due, render() {
            lastShown = shown
            lastShownTime = f.now
            forceRender = false
        }
    }

    /// The 30 confetti as one geometry with an element per colour (5 draw calls), built once: each a slip of
    /// paper with both faces, upright where its fall starts. Each vertex also carries what `confettiMotion`
    /// needs to move it: its corner (texture coordinates 0), its tumble (x and y in 1, z in 2), how fast it
    /// falls (2) and its place in the shower (3, the beat of its flutter).
    private static func confettiGeometry(_ slips: [Confetto], _ materials: [SCNMaterial]) -> SCNGeometry {
        var verts: [SCNVector3] = [], norms: [SCNVector3] = []
        var corner: [CGPoint] = [], spin: [CGPoint] = [], fall: [CGPoint] = [], place: [CGPoint] = []
        var idx = Array(repeating: [Int32](), count: materials.count)
        let front: [(CGFloat, CGFloat)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)], back = [front[0], front[3], front[2], front[1]]
        for (i, b) in slips.enumerated() {
            let base = Int32(verts.count)
            for (n, corners) in [(CGFloat(1), front), (-1, back)] {
                for (sx, sy) in corners {
                    let k = CGPoint(x: 0.0325 * sx, y: 0.015 * sy)
                    verts.append(SCNVector3(b.p.x + k.x, b.p.y + 0.8 + k.y, b.p.z))
                    norms.append(SCNVector3(0, 0, n))
                    corner.append(k)
                    spin.append(CGPoint(x: b.spin.x, y: b.spin.y))
                    fall.append(CGPoint(x: b.spin.z, y: b.fall))
                    place.append(CGPoint(x: CGFloat(i), y: 0))
                }
            }
            idx[i % idx.count] += [base, base + 1, base + 2, base, base + 2, base + 3,
                                   base + 4, base + 5, base + 6, base + 4, base + 6, base + 7]
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: norms)]
                                + [corner, spin, fall, place].map { SCNGeometrySource(textureCoordinates: $0) },
                            elements: idx.map { SCNGeometryElement(indices: $0, primitiveType: .triangles) })
        g.materials = materials
        g.shaderModifiers = [.geometry: confettiMotion]
        // Where the card takes them, for SceneKit's culling: from where they start (fluttering 0.05 either
        // side) down to the floor, a slip being 0.036 from its centre to a corner; in the node's space, which
        // the shower's age moves along x.
        let xs = slips.map(\.p.x), zs = slips.map(\.p.z), top = slips.map(\.p.y).max() ?? 0
        g.boundingBox = (SCNVector3((xs.min() ?? 0) - 0.09 - showerEnd, -0.04, (zs.min() ?? 0) - 0.04),
                         SCNVector3((xs.max() ?? 0) + 0.09, top + 0.84, (zs.max() ?? 0) + 0.04))
        return g
    }

    /// The confetti `age` seconds into a shower, moved on the graphics card exactly as they were on the CPU:
    /// each slip flutters down tumbling (turned about z, then y, then x: SceneKit's euler order), lies on the
    /// floor once there, then they all shrink away. Its normal turns with it: both faces lit as before.
    /// The age comes as the node's x, which SceneKit hands every shader: a shader argument set by key at each
    /// frame (`setValue(_:forKey:)`) costs SceneKit 0.6 M instructions and holds 60 MB more while it changes.
    private static let confettiMotion = """
        {
            float3 node = scn_node.modelTransform[3].xyz;     // where the node is: (age, 0, 0)
            float age = node.x;
            float2 corner = _geometry.texcoords[0];
            float3 spin = float3(_geometry.texcoords[1], _geometry.texcoords[2].x);
            float3 start = _geometry.position.xyz - float3(corner, 0.0);
            float height = start.y - _geometry.texcoords[2].y * age;
            float3 centre, angle;
            if (height <= 0.01) {
                centre = float3(start.x, 0.004, start.z);
                angle = float3(-M_PI_2_F, 0.0, spin.y);       // flat on the floor, each turned its own way
            } else {
                centre = float3(start.x + 0.05 * sin(age * 3.0 + _geometry.texcoords[3].x), height, start.z);
                angle = spin * age;
            }
            float fade = 1.0 - saturate((age - \(showerFade)) / \(showerEnd - showerFade));
            float shrink = fade * fade * (3.0 - 2.0 * fade);
            float3 sn = sin(angle), cs = cos(angle);
            float3x3 turn = float3x3(float3(1.0, 0.0, 0.0), float3(0.0, cs.x, sn.x), float3(0.0, -sn.x, cs.x))
                * float3x3(float3(cs.y, 0.0, -sn.y), float3(0.0, 1.0, 0.0), float3(sn.y, 0.0, cs.y))
                * float3x3(float3(cs.z, sn.z, 0.0), float3(-sn.z, cs.z, 0.0), float3(0.0, 0.0, 1.0));
            // Placed in the scene, then given in the node's space.
            _geometry.position = float4(centre + turn * float3(corner * shrink, 0.0) - node, 1.0);
            _geometry.normal = turn * _geometry.normal;
        }
        """

    /// His breathing, on the Metal layer: a scale of the last frame about his feet, taller and a little
    /// narrower (`amount` of his height), the same as the rig's squash did but without drawing anything. Upside
    /// down (`flip` past half), it scales about his feet up top. Moved in the same steps as his drawn frames
    /// were (`motionThreshold`): the window server redraws him no more often for it than before.
    private func breathe(_ amount: CGFloat, flip: CGFloat) {
        let tall = pointsPerUnit * pixelScale            // his height in pixels, about one unit
        guard shownBreath.isNaN || abs(amount - shownBreath) * tall * 0.9 > Self.motionThreshold
                || (flip > 0.5) != (shownBreathFlip > 0.5)
        else { return }
        shownBreath = amount
        shownBreathFlip = flip
        let h = metal.bounds.height
        guard h > 0 else { return }
        // His feet, in points above the bottom edge (upside down: turned about the middle of his body).
        let feet = feetPad + (flip > 0.5 ? 0.95 * cos(Self.elevation) * pointsPerUnit : 0)
        // From the layer's centre, in its own coordinates (whose y runs down if the views above are flipped).
        let dy = (metal.contentsAreFlipped() ? -1 : 1) * (feet - h / 2)
        var t = CATransform3DMakeTranslation(bipX, dy, 0)
        t = CATransform3DScale(t, 1 - amount * 0.5, 1 + amount, 1)
        t = CATransform3DTranslate(t, -bipX, -dy, 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metal.transform = t
        CATransaction.commit()
    }

    // MARK: - Ground shadow

    /// Every box (and the mug) that casts the key light's shadow.
    private func collectShadowCasters(_ n: SCNNode) {
        if n.castsShadow, n !== floorNode, n !== blob {
            if let b = n.geometry as? SCNBox {
                // Rounded edges: a slightly smaller box casts about the same shadow.
                let r = Float(b.chamferRadius) * Self.shadowChamfer
                shadowCasters.append((n, SIMD3(Float(b.width), Float(b.height), Float(b.length)) / 2 - r))
            } else if let c = n.geometry as? SCNCylinder, c.height > 0.05 {
                shadowCasters.append((n, SIMD3(Float(c.radius), Float(c.height) / 2, Float(c.radius))))
            }
        }
        for c in n.childNodes { collectShadowCasters(c) }
    }

    /// One flat mesh on the ground, a soft-edged polygon per caster (a centre, an inner ring at full shadow and
    /// an outer ring at none), in a Metal buffer that SceneKit reads at each frame: vertices of 3 floats for the
    /// position and 4 for the color, black with the shadow's alpha.
    private func makeShadowMesh() -> SCNGeometry? {
        let k = Self.shadowCorners, perCaster = 1 + 2 * k, stride = 7 * MemoryLayout<Float>.size
        let count = Self.shadowSlots * perCaster
        guard let buf = device.makeBuffer(length: count * stride, options: .storageModeShared) else { return nil }
        memset(buf.contents(), 0, buf.length)
        shadowBuffer = buf
        var idx: [UInt16] = []
        for c in 0..<Self.shadowSlots {
            let base = UInt16(c * perCaster)
            for i in 0..<k {
                let j = (i + 1) % k
                let ini = base + 1 + UInt16(i), inj = base + 1 + UInt16(j)
                let outi = ini + UInt16(k), outj = inj + UInt16(k)
                idx += [base, ini, inj, ini, outi, outj, ini, outj, inj]
            }
        }
        let pos = SCNGeometrySource(buffer: buf, vertexFormat: .float3, semantic: .vertex, vertexCount: count,
                                    dataOffset: 0, dataStride: stride)
        let col = SCNGeometrySource(buffer: buf, vertexFormat: .float4, semantic: .color, vertexCount: count,
                                    dataOffset: 3 * MemoryLayout<Float>.size, dataStride: stride)
        let g = SCNGeometry(sources: [pos, col], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        g.boundingBox = (SCNVector3(-6, -0.1, -6), SCNVector3(6, 0.1, 6))   // the vertices move: never culled
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSColor.white      // times the vertex color
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        m.blendMode = .max                      // overlapping shadows stay as dark as one (alpha: the largest)
        g.firstMaterial = m
        return g
    }

    /// The key light's shadow of each caster, projected on the ground along the light: the outline of its
    /// eight corners' projections, given a soft edge as wide as the shadow map's blur. Rewritten when the rig
    /// moved, never while the GPU still reads it (one frame in flight at most).
    private func updateGroundShadow() {
        guard let buf = shadowBuffer, !floorNode.isHidden else { return }
        let d = keyNode.simdWorldFront             // the light's direction
        let along = SIMD2<Float>(d.x, d.z) / -d.y  // ground shift per unit of height
        let k = Self.shadowCorners, perCaster = 1 + 2 * k
        let v = buf.contents().bindMemory(to: Float.self, capacity: buf.length / 4)
        let half = Self.shadowSoftness / 2, a = Self.shadowAlpha
        func put(_ i: Int, _ p: SIMD2<Float>, _ alpha: Float) {
            let o = i * 7
            v[o] = p.x; v[o + 1] = 0.0015; v[o + 2] = p.y
            v[o + 3] = 0; v[o + 4] = 0; v[o + 5] = 0; v[o + 6] = alpha
        }
        var pts = [SIMD2<Float>](repeating: .zero, count: 8)
        for (ci, c) in shadowCasters.prefix(Self.shadowSlots).enumerated() {
            let base = ci * perCaster
            guard Self.shown(c.node) else {
                for i in 0..<perCaster { put(base + i, .zero, 0) }
                continue
            }
            let t = c.node.simdWorldTransform, h = c.half
            for i in 0..<8 {
                let corner = SIMD4<Float>(i & 1 == 0 ? -h.x : h.x, i & 2 == 0 ? -h.y : h.y, i & 4 == 0 ? -h.z : h.z, 1)
                let w = t * corner
                pts[i] = SIMD2(w.x, w.z) + max(0, w.y) * along
            }
            let hull = Self.convexHull(pts)
            let n = hull.count
            guard n >= 3 else {
                for i in 0..<perCaster { put(base + i, .zero, 0) }
                continue
            }
            var centre = SIMD2<Float>.zero
            for p in hull { centre += p }
            centre /= Float(n)
            // Edge normals (outwards: the hull turns counterclockwise), and how far in the soft edge may go.
            var normals: [SIMD2<Float>] = []
            var inner = half
            for i in 0..<n {
                let e = hull[(i + 1) % n] - hull[i]
                let nn = simd_normalize(SIMD2(e.y, -e.x))
                normals.append(nn)
                inner = min(inner, 0.8 * simd_dot(hull[i] - centre, nn))
            }
            inner = max(0, inner)
            let core = a * (inner + half) / (2 * half)   // a thin shadow never gets fully dark
            put(base, centre, core)
            for i in 0..<k {
                let j = min(i, n - 1)
                let n1 = normals[(j + n - 1) % n], n2 = normals[j]
                var m = (n1 + n2) / max(0.25, 1 + simd_dot(n1, n2))
                let len = simd_length(m)
                if len > 2 { m *= 2 / len }                // sharp corners: a bevel, not a spike
                put(base + 1 + i, hull[j] - m * inner, core)
                put(base + 1 + k + i, hull[j] + m * half, 0)
            }
        }
    }

    /// Visible, with all its parents (the laptop and the mug are hidden when not in use).
    private static func shown(_ n: SCNNode) -> Bool {
        var p: SCNNode? = n
        while let q = p {
            if q.isHidden { return false }
            p = q.parent
        }
        return true
    }

    /// Counterclockwise outline of `pts` seen from above (x right, z towards you), no point repeated.
    private static func convexHull(_ pts: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let s = pts.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        func cross(_ o: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [SIMD2<Float>] = [], upper: [SIMD2<Float>] = []
        for p in s {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 1e-7 { lower.removeLast() }
            lower.append(p)
        }
        for p in s.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 1e-7 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    private static func shaded(_ c: NSColor, _ k: CGFloat) -> NSColor {
        let s = c.usingColorSpace(.sRGB) ?? c
        return NSColor(srgbRed: s.redComponent * k, green: s.greenComponent * k, blue: s.blueComponent * k, alpha: s.alphaComponent)
    }

    // MARK: - Builders

    private static func pbr(_ color: NSColor, rough: CGFloat, metal: CGFloat = 0, coat: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = rough
        m.metalness.contents = metal
        if coat > 0 {
            m.clearCoat.contents = coat
            m.clearCoatRoughness.contents = 0.1
        }
        return m
    }

    private static func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, chamfer: CGFloat,
                            _ m: SCNMaterial, at p: SCNVector3) -> SCNNode {
        let b = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        b.chamferSegmentCount = 8
        b.firstMaterial = m
        let n = SCNNode(geometry: b)
        n.position = p
        return n
    }

    /// A flat shape (in units of `size`) standing in the xy plane, `depth` thick, with soft edges.
    private static func shape(_ path: NSBezierPath, size: CGFloat, depth: CGFloat, _ m: SCNMaterial) -> SCNNode {
        let p = path.copy() as! NSBezierPath
        p.transform(using: AffineTransform(scale: size))
        p.flatness = 0.001
        let s = SCNShape(path: p, extrusionDepth: depth)
        s.chamferRadius = min(depth / 2, 0.006)
        s.firstMaterial = m
        return SCNNode(geometry: s)
    }

    /// A round stroke through `pts` (xy plane): spheres at the points, cylinders between, merged into one.
    private static func tube(_ pts: [CGPoint], r: CGFloat, _ m: SCNMaterial) -> SCNNode {
        let n = SCNNode()
        for (i, p) in pts.enumerated() {
            let s = SCNNode(geometry: SCNSphere(radius: r))
            s.geometry?.firstMaterial = m
            s.position = SCNVector3(p.x, p.y, 0)
            n.addChildNode(s)
            guard i > 0 else { continue }
            let q = pts[i - 1], len = hypot(p.x - q.x, p.y - q.y)
            let c = SCNNode(geometry: SCNCylinder(radius: r, height: len))
            c.geometry?.firstMaterial = m
            c.position = SCNVector3((p.x + q.x) / 2, (p.y + q.y) / 2, 0)
            c.eulerAngles.z = atan2(p.y - q.y, p.x - q.x) - .pi / 2
            n.addChildNode(c)
        }
        return n.flattenedClone()
    }

    private static func oval(_ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: -w / 2, y: -h / 2, width: w, height: h))
    }

    private static func heartPath() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 0, y: -0.45))
        p.curve(to: NSPoint(x: -0.5, y: 0.1), controlPoint1: NSPoint(x: -0.12, y: -0.3), controlPoint2: NSPoint(x: -0.5, y: -0.12))
        p.curve(to: NSPoint(x: 0, y: 0.28), controlPoint1: NSPoint(x: -0.5, y: 0.45), controlPoint2: NSPoint(x: -0.06, y: 0.5))
        p.curve(to: NSPoint(x: 0.5, y: 0.1), controlPoint1: NSPoint(x: 0.06, y: 0.5), controlPoint2: NSPoint(x: 0.5, y: 0.45))
        p.curve(to: NSPoint(x: 0, y: -0.45), controlPoint1: NSPoint(x: 0.5, y: -0.12), controlPoint2: NSPoint(x: 0.12, y: -0.3))
        p.close()
        return p
    }

    private static func starPath() -> NSBezierPath {
        let p = NSBezierPath()
        for i in 0..<10 {
            let a = CGFloat(i) * .pi / 5 + .pi / 2, r: CGFloat = i % 2 == 0 ? 0.5 : 0.23
            let q = NSPoint(x: r * cos(a), y: r * sin(a))
            if i == 0 { p.move(to: q) } else { p.line(to: q) }
        }
        p.close()
        return p
    }

    /// A drop, pointing up.
    private static func dropPath() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 0, y: 0.55))
        p.curve(to: NSPoint(x: -0.32, y: -0.12), controlPoint1: NSPoint(x: -0.08, y: 0.36), controlPoint2: NSPoint(x: -0.32, y: 0.12))
        p.curve(to: NSPoint(x: 0.32, y: -0.12), controlPoint1: NSPoint(x: -0.32, y: -0.52), controlPoint2: NSPoint(x: 0.32, y: -0.52))
        p.curve(to: NSPoint(x: 0, y: 0.55), controlPoint1: NSPoint(x: 0.32, y: 0.12), controlPoint2: NSPoint(x: 0.08, y: 0.36))
        p.close()
        return p
    }

    /// A wide open smile: flat on top, round below.
    private static func grinPath() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: -0.5, y: 0.15))
        p.line(to: NSPoint(x: 0.5, y: 0.15))
        p.curve(to: NSPoint(x: -0.5, y: 0.15), controlPoint1: NSPoint(x: 0.5, y: -0.55), controlPoint2: NSPoint(x: -0.5, y: -0.55))
        p.close()
        return p
    }

    /// Happy eye '∩': half a torus standing in the xy plane.
    private static func archGeometry(ring R: CGFloat, pipe r: CGFloat) -> SCNGeometry {
        let segs = 24, sides = 12
        var v: [SCNVector3] = [], n: [SCNVector3] = [], idx: [Int32] = []
        for i in 0...segs {
            let a = CGFloat.pi * CGFloat(i) / CGFloat(segs)
            for j in 0..<sides {
                let b = 2 * CGFloat.pi * CGFloat(j) / CGFloat(sides)
                let d = SCNVector3(cos(b) * cos(a), cos(b) * sin(a), sin(b))
                v.append(SCNVector3(R * cos(a) + r * d.x, R * sin(a) + r * d.y, r * d.z))
                n.append(d)
            }
        }
        for i in 0..<segs {
            for j in 0..<sides {
                let a0 = Int32(i * sides + j), a1 = Int32(i * sides + (j + 1) % sides)
                let b0 = a0 + Int32(sides), b1 = a1 + Int32(sides)
                idx += [a0, b0, a1, a1, b0, b1]
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: v), SCNGeometrySource(normals: n)],
                           elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }

    /// Soft radial shadow texture.
    private static func blobImage() -> NSImage {
        let s = 128
        let img = NSImage(size: NSSize(width: s, height: s))
        img.lockFocus()
        if let cg = NSGraphicsContext.current?.cgContext,
           let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [CGColor(gray: 0, alpha: 0.30), CGColor(gray: 0, alpha: 0.12), CGColor(gray: 0, alpha: 0)] as CFArray,
                              locations: [0, 0.5, 1]) {
            let c = CGPoint(x: s / 2, y: s / 2)
            cg.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(s) / 2, options: [])
        }
        img.unlockFocus()
        return img
    }

    /// A simple photo-studio environment (equirectangular) for soft reflections on the glossy plastic.
    /// 128 × 64 pixels: SceneKit keeps it blurred and prefiltered, so its renders are the same as from
    /// 1024 × 512 (at most 2/255 apart, eye reflections included) for 20 MB less.
    private static func studioEnvironment() -> CGImage? {
        let w = 128, h = 64
        guard let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        // Drawn in a 512 × 256 frame, whatever the size in pixels.
        let s = CGFloat(w) / 512
        cg.scaleBy(x: s, y: s)
        let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            CGColor(red: 0.98, green: 0.97, blue: 0.95, alpha: 1),
            CGColor(red: 0.80, green: 0.79, blue: 0.77, alpha: 1),
            CGColor(red: 0.42, green: 0.38, blue: 0.35, alpha: 1),
            CGColor(red: 0.30, green: 0.27, blue: 0.25, alpha: 1),
        ] as CFArray, locations: [0, 0.45, 0.55, 1])!
        cg.drawLinearGradient(sky, start: CGPoint(x: 0, y: 256), end: CGPoint(x: 0, y: 0), options: [])
        // Two soft boxes.
        cg.setFillColor(CGColor(gray: 1, alpha: 1))
        for (x, y, bw, bh) in [(110.0, 175.0, 90.0, 50.0), (360.0, 160.0, 60.0, 40.0)] {
            let r = CGRect(x: x, y: y, width: bw, height: bh)
            cg.setShadow(offset: .zero, blur: 18 * s, color: CGColor(gray: 1, alpha: 1))   // the blur ignores the scale
            cg.fill(r)
        }
        return cg.makeImage()
    }

    // MARK: - Dev

    /// `Bip --emotions3d folder`: today's Bip next to Bip with the proposed feelings (brows, mouths, extras),
    /// two sheets rendered off-screen: visage.png and emotions.png.
    static func emotionSheets(to dir: String) {
        guard let b = Bip3D() else { return }
        let size = NSSize(width: 250, height: 216)
        b.layout(size: size, unit: 8, feetPad: 19, scale: 2)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = b.scene
        renderer.pointOfView = b.cameraNode
        func frame(_ act: Bot.Act, _ edit: (inout Pose) -> Void, lift: CGFloat = 0, actTime: CGFloat = 0,
                   mood: Mood3D = Mood3D()) -> Bip3DFrame {
            var p = Pose()
            edit(&p)
            var f = Bip3DFrame(pose: p, act: act, lift: lift, walkDirX: 0, running: false, now: 1.0, dt: 1.0 / 60)
            f.actTime = actTime
            f.mood = mood
            return f
        }
        func mood(_ edit: (inout Mood3D) -> Void) -> Mood3D { var m = Mood3D(); edit(&m); return m }
        // The very first snapshot comes out without its body (shaders still compiling): one to throw away.
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .multisampling4X)
        func shot(_ f: Bip3DFrame) -> CGImage? {
            var g = f
            for i in 0..<120 {               // let the smoothing settle
                g.now = f.now + Double(i) / 60
                b.update(g)
            }
            let img = renderer.snapshot(atTime: 0, with: CGSize(width: 1000, height: 864), antialiasingMode: .multisampling4X)
            guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let w = CGFloat(cg.width), h = CGFloat(cg.height)
            return cg.cropping(to: CGRect(x: w * 0.2, y: h * 0.25, width: w * 0.6, height: h * 0.75).integral)
        }
        typealias Pair = (title: String, before: Bip3DFrame, after: Bip3DFrame)
        func sheet(_ title: String, _ pairs: [Pair], _ file: String) {
            let shots = pairs.map { (shot($0.before), shot($0.after)) }
            guard let first = shots.first?.0 else { return }
            let cw = first.width, ch = first.height
            let margin = 40, gap = 14, pairGap = 56, head = 64, titleH = 96, perRow = 2
            let rows = (pairs.count + perRow - 1) / perRow
            let W = 2 * margin + perRow * (2 * cw + gap) + (perRow - 1) * pairGap
            let H = 2 * margin + titleH + rows * (head + ch) + (rows - 1) * 30
            guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.94, blue: 0.92, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            let ink = NSColor(white: 0.13, alpha: 1)
            (title as NSString).draw(at: NSPoint(x: margin, y: H - margin - 60),
                                     withAttributes: [.font: NSFont.systemFont(ofSize: 52, weight: .bold), .foregroundColor: ink])
            for (i, pair) in pairs.enumerated() {
                let row = i / perRow, col = i % perRow
                let x0 = margin + col * (2 * cw + gap + pairGap)
                let top = H - margin - titleH - row * (head + ch + 30)
                (pair.title as NSString).draw(at: NSPoint(x: x0, y: top - 46),
                                              withAttributes: [.font: NSFont.systemFont(ofSize: 36, weight: .semibold), .foregroundColor: ink])
                for (j, img) in [shots[i].0, shots[i].1].enumerated() {
                    let r = CGRect(x: x0 + j * (cw + gap), y: top - head - ch, width: cw, height: ch)
                    let bg = j == 0 ? CGColor(srgbRed: 0.985, green: 0.98, blue: 0.97, alpha: 1)
                                    : CGColor(srgbRed: 1.0, green: 0.965, blue: 0.94, alpha: 1)
                    ctx.setFillColor(bg)
                    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 26, cornerHeight: 26, transform: nil))
                    ctx.fillPath()
                    if let img { ctx.draw(img, in: r) }
                    let tag = j == 0 ? "AVANT" : "APRÈS"
                    let color = j == 0 ? NSColor(white: 0.55, alpha: 1) : Palette.body
                    (tag as NSString).draw(at: NSPoint(x: r.minX + 22, y: r.maxY - 52),
                                           withAttributes: [.font: NSFont.systemFont(ofSize: 28, weight: .heavy), .foregroundColor: color,
                                                            .kern: 2])
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            if let out = ctx.makeImage(), let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file))
            }
        }

        // 1. An expressive face: the same moments, with brows and a mouth.
        sheet("Visage expressif : sourcils + bouche", [
            ("Surpris (oups, une alerte)",
             frame(.idle, { $0.eyes = .wide; $0.leftArm = -2; $0.rightArm = -2 }),
             frame(.idle, { $0.eyes = .wide; $0.leftArm = -2; $0.rightArm = -2 }, mood: mood { $0.brows = .up; $0.mouth = .o })),
            ("Content (au repos)",
             frame(.idle, { _ in }),
             frame(.idle, { _ in }, mood: mood { $0.brows = .soft; $0.mouth = .smile })),
            ("Inquiet (Claude t'attend)",
             frame(.alert, { $0.eyes = .wide; $0.leftArm = -2; $0.rightArm = -1 }),
             frame(.alert, { $0.leftArm = -2; $0.rightArm = -1 }, mood: mood { $0.brows = .worried; $0.mouth = .wavy })),
            ("Concentré (il code)",
             frame(.code, { $0.crouch = true; $0.laptop = true; $0.lookY = 1; $0.leftArm = 0.5 }),
             frame(.code, { $0.crouch = true; $0.laptop = true; $0.lookY = 1; $0.leftArm = 0.5 },
                   mood: mood { $0.brows = .focused; $0.mouth = .tongue })),
        ], "visage.png")

        // 2. New feelings.
        sheet("Nouvelles émotions", [
            ("Oups + goutte de sueur",
             frame(.oops, { $0.eyes = .happy; $0.blush = true; $0.leftArm = 0.4; $0.rightArm = 0.4; $0.lookY = 1 }, actTime: 0.4),
             frame(.oops, { $0.eyes = .happy; $0.blush = true; $0.leftArm = 0.4; $0.rightArm = 0.4; $0.lookY = 1 }, actTime: 0.4,
                   mood: mood { $0.brows = .worried; $0.mouth = .smile; $0.sweat = true })),
            ("Yeux en cœur (caresse)",
             frame(.wave, { $0.eyes = .happy; $0.blush = true; $0.rightArm = -2 }),
             frame(.wave, { $0.blush = true; $0.rightArm = -2 }, mood: mood { $0.hearts = true; $0.mouth = .grin })),
            ("La fête (session terminée)",
             frame(.dance, { $0.eyes = .happy; $0.blush = true; $0.leftArm = -2; $0.rightArm = 0.5; $0.legs = 1 }),
             frame(.idle, { $0.eyes = .happy; $0.blush = true; $0.leftArm = -2; $0.rightArm = -2 }, lift: 14,
                   mood: mood { $0.mouth = .grin; $0.brows = .soft; $0.confetti = true })),
            ("La tête qui tourne (secoué)",
             frame(.dragged, { $0.legs = 3; $0.eyes = .wide; $0.leftArm = -2; $0.rightArm = -2 }),
             frame(.dragged, { $0.legs = 3; $0.leftArm = -1; $0.rightArm = -0.5 }, mood: mood { $0.dizzy = true; $0.mouth = .wavy })),
            ("L'ennui (il bâille)",
             frame(.idle, { _ in }),
             frame(.idle, { $0.eyes = .closed; $0.leftArm = -1.2 }, mood: mood { $0.brows = .soft; $0.mouth = .yawn })),
            ("Le café du matin",
             frame(.idle, { _ in }),
             frame(.idle, { $0.eyes = .sleepy; $0.rightArm = -0.6 }, mood: mood { $0.brows = .flat; $0.mouth = .smile; $0.mug = true })),
            ("La bouderie (resté trop longtemps caché)",
             frame(.wave, { $0.eyes = .happy; $0.blush = true; $0.rightArm = -2 }),
             frame(.idle, { $0.blush = true; $0.lookX = -1; $0.lookY = -0.3 }, mood: mood { $0.brows = .angry; $0.mouth = .pout; $0.turn = -0.55 })),
        ], "emotions.png")

        // 3. In time: what moves, frame by frame (60 a second).
        typealias Row = (title: String, times: [Double], frame: (Double) -> Bip3DFrame)
        func popRow(_ title: String, _ edit: @escaping (inout Mood3D) -> Void, _ pose: @escaping (inout Pose) -> Void = { _ in }) -> Row {
            // On at 0, off at 0.5 s.
            (title, [0, 2.0 / 60, 4.0 / 60, 7.0 / 60, 0.5 + 2.0 / 60, 0.5 + 4.0 / 60, 0.5 + 7.0 / 60], { t in
                let on = t < 0.5
                return frame(.idle, { if on { pose(&$0) } }, mood: mood { $0.brows = .soft; $0.mouth = .smile; if on { edit(&$0) } })
            })
        }
        let u: CGFloat = 8, g = 130 * u
        func arc(_ t: Double, _ v: CGFloat) -> CGFloat { max(0, v * CGFloat(t) - g / 2 * CGFloat(t * t)) }
        let rows: [Row] = [
            popRow("Tasse : arrive (0 → 117 ms) puis s'en va", { $0.mug = true; $0.brows = .flat }, { $0.eyes = .sleepy; $0.rightArm = -0.6 }),
            popRow("Yeux en cœur", { $0.hearts = true; $0.brows = .none; $0.mouth = .grin }, { $0.blush = true }),
            popRow("Tête qui tourne", { $0.dizzy = true; $0.brows = .none; $0.mouth = .wavy }),
            popRow("Goutte de sueur", { $0.sweat = true; $0.brows = .worried }),
            ("Confettis : la fête dure 2,6 s, ils finissent de tomber puis s'effacent", [0.5, 1.5, 2.6, 3.3, 3.95, 4.25, 4.45], { t in
                t < 2.6 ? frame(.dance, { $0.eyes = .happy; $0.blush = true; $0.leftArm = -2; $0.rightArm = -2 },
                                mood: mood { $0.brows = .soft; $0.mouth = .grin; $0.confetti = true })
                    : frame(.code, { $0.crouch = true; $0.laptop = true; $0.lookY = 1; $0.leftArm = 0.2; $0.rightArm = 0.2 },
                            mood: mood { $0.brows = .focused; $0.mouth = .flat })
            }),
            ("Au portable : tape → lit (1 s) → lance (2 s) → web (3 s)", [0.9, 1.15, 1.9, 2.15, 2.9, 3.15, 3.9], { t in
                let work: Bot.ClaudeTool = t < 1 ? .edit : t < 2 ? .read : t < 3 ? .run : .web
                var f = frame(.code, { p in
                    p.crouch = true; p.laptop = true
                    switch work {
                    case .read: p.leftArm = 0.2; p.rightArm = 0.2; p.lookY = 0.75; p.lookX = t < 1.5 ? -0.75 : 0.25
                    case .run: p.leftArm = 0.8; p.rightArm = 0.8; p.lookY = 0.5
                    case .web: p.leftArm = 0.2; p.rightArm = 0.2; p.lookY = -0.75; p.lookX = 0.5
                    default: p.leftArm = 0.5; p.lookY = 1
                    }
                }, mood: mood {
                    switch work {
                    case .read: ($0.brows, $0.mouth) = (.focused, .flat)
                    case .run: ($0.brows, $0.mouth) = (.soft, .flat)
                    case .web: ($0.brows, $0.mouth) = (.up, .smile)
                    default: ($0.brows, $0.mouth) = (.focused, .tongue)
                    }
                })
                f.work = work
                return f
            }),
            ("Esquive : démarre vite, foulée de course, freine à l'arrivée (0,4 s)", [0.03, 0.08, 0.15, 0.25, 0.33, 0.4, 0.55], { t in
                guard t < 0.4 else { return frame(.idle, { _ in }, mood: mood { $0.brows = .worried; $0.mouth = .smile }) }
                var f = frame(.walk, { $0.lookX = 1 }, mood: mood { $0.brows = .worried; $0.mouth = .wavy; $0.sweat = true })
                f.walkDirX = 1
                f.running = true
                f.stride = CGFloat(min(1, t / 0.06, max(0.3, (0.4 - t) / 0.15)))
                return f
            }),
            ("Clic : élan 70 ms, saut, réception", [0.02, 0.05, 0.07, 0.12, 0.27, 0.47, 0.52], { t in
                var f = frame(.wave, { $0.eyes = .happy; $0.blush = true; $0.rightArm = t < 0.07 ? 0 : -2 }, lift: t < 0.07 ? 0 : arc(t - 0.07, 26 * u),
                              mood: mood { $0.brows = .soft; $0.mouth = .grin })
                f.prep = t < 0.07 ? CGFloat(sin(.pi / 2 * min(1, t / 0.07))) : 0
                return f
            }),
            ("Lancé dans un coin (0,35 s) : il atterrit en s'écrasant", [0.1, 0.25, 0.34, 0.37, 0.4, 0.45, 0.6], { t in
                let flight = 0.35
                var f = frame(.idle, { $0.leftArm = t < flight ? -1.5 : 0; $0.rightArm = t < flight ? -1.5 : 0 },
                              lift: t < flight ? arc(t, 65 * u * CGFloat(flight)) : 0, mood: mood { $0.brows = .up; $0.mouth = .o })
                f.impact = abs(t - flight) < 0.5 / 60 ? 1 : 0
                return f
            }),
        ]
        let cols = rows.map { $0.times.count }.max() ?? 1
        let cw = 300, ch = 324, labelH = 48, margin = 30
        let W = 2 * margin + cols * cw, H = 2 * margin + rows.count * (labelH + ch)
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.94, blue: 0.92, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        let ink = NSColor(white: 0.13, alpha: 1)
        for (r, row) in rows.enumerated() {
            let top = H - margin - r * (labelH + ch)
            (row.title as NSString).draw(at: NSPoint(x: margin, y: top - 34),
                                         withAttributes: [.font: NSFont.systemFont(ofSize: 24, weight: .semibold), .foregroundColor: ink])
            // Settle on a plain Bip first, then play the row at 60 frames a second.
            var rest = frame(.idle, { _ in })
            for i in 0..<60 { rest.now = 500 + Double(i) / 60; b.update(rest) }
            var step = 0
            for (c, at) in row.times.enumerated() {
                while Double(step) / 60 <= at + 0.0001 {
                    var f = row.frame(Double(step) / 60)
                    f.now = 501 + Double(step) / 60
                    b.update(f)
                    step += 1
                }
                let img = renderer.snapshot(atTime: 0, with: CGSize(width: 1000, height: 864), antialiasingMode: .multisampling4X)
                guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      let crop = cg.cropping(to: CGRect(x: CGFloat(cg.width) * 0.2, y: CGFloat(cg.height) * 0.25,
                                                        width: CGFloat(cg.width) * 0.6, height: CGFloat(cg.height) * 0.75).integral) else { continue }
                let rect = CGRect(x: margin + c * cw, y: top - labelH - ch, width: cw - 8, height: ch)
                ctx.setFillColor(CGColor(srgbRed: 1, green: 0.985, blue: 0.97, alpha: 1))
                ctx.fill(rect)
                ctx.draw(crop, in: rect)
                (String(format: "%.0f ms", at * 1000) as NSString).draw(at: NSPoint(x: rect.minX + 8, y: rect.maxY - 26),
                                         withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .medium), .foregroundColor: NSColor.gray])
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        if let out = ctx.makeImage(), let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("transitions.png"))
        }
    }

    /// `Bip --snapshot3d out.png [ronin|rivet|omega]`: a sheet of poses rendered off-screen, to check the model
    /// without the app.
    static func debugSheet(to path: String, _ who: Hero = .bip) {
        guard let b = Bip3D(who) else { return }
        let size = NSSize(width: 250, height: 216 + (who.build.up * 8).rounded())
        b.layout(size: size, unit: 8, feetPad: 19, scale: 2)
        var shots: [(String, Bip3DFrame)] = []
        func frame(_ act: Bot.Act, _ edit: (inout Pose) -> Void, lift: CGFloat = 0, walk: CGFloat = 0) -> Bip3DFrame {
            var p = Pose()
            edit(&p)
            return Bip3DFrame(pose: p, act: act, lift: lift, walkDirX: walk, running: false, now: 1.0, dt: 1.0 / 60)
        }
        shots.append(("idle", frame(.idle, { _ in })))
        shots.append(("regarde", frame(.idle, { $0.lookX = 1; $0.lookY = -0.5 })))
        shots.append(("marche", frame(.walk, { $0.legs = 1; $0.lookX = 1 }, walk: 1)))
        shots.append(("code (main G)", frame(.code, { $0.crouch = true; $0.laptop = true; $0.lookY = 1; $0.leftArm = 0.5 })))
        shots.append(("code (main D)", frame(.code, { $0.crouch = true; $0.laptop = true; $0.lookY = 1; $0.rightArm = 0.5 })))
        shots.append(("alerte", frame(.alert, { $0.eyes = .wide; $0.leftArm = -2; $0.rightArm = -1 }, lift: 20)))
        shots.append(("danse", frame(.dance, { $0.eyes = .happy; $0.blush = true; $0.leftArm = -2; $0.rightArm = 0.5; $0.legs = 1 })))
        shots.append(("coucou", frame(.wave, { $0.eyes = .happy; $0.blush = true; $0.rightArm = -2 })))
        shots.append(("dodo", frame(.sleep, { $0.crouch = true; $0.eyes = .closed; $0.leftArm = 0.5; $0.rightArm = 0.5 })))
        shots.append(("attrapé", frame(.dragged, { $0.legs = 3; $0.eyes = .wide; $0.leftArm = -2; $0.rightArm = -2 })))
        for (name, dir, rate) in [("swipe : course à droite", CGFloat(1), CGFloat(4)), ("swipe : course à gauche", -1, 4),
                                  ("swipe : doigts immobiles", 1, 0), ("swipe vers le haut : regarde en haut", 0, 0)] {
            var j = frame(.code, { $0.laptop = true })
            j.run = name.contains("haut") ? 0 : 1
            j.lookUp = name.contains("haut") ? 1 : 0
            j.runDir = dir
            j.runRate = rate
            shots.append((name, j))
        }
        for (name, lx) in [("caché en haut (tête en bas)", CGFloat(0.9)), ("caché : regarde le pointeur", -0.6)] {
            var j = frame(.peek, { $0.lookX = lx; $0.lookY = -0.8; $0.leftArm = -1.6; $0.rightArm = -1.6 })
            j.hang = 1
            shots.append((name, j))
        }
        shots.append(("caché sur le côté (tient le bord)", frame(.peek, { $0.lookX = -0.8; $0.leftArm = -1 })))
        shots.append(("oups : sursaut", frame(.oops, { $0.eyes = .wide; $0.leftArm = -2; $0.rightArm = -2 })))
        var bow = frame(.oops, { $0.eyes = .happy; $0.blush = true; $0.leftArm = 0.4; $0.rightArm = 0.4; $0.lookY = 1 })
        bow.actTime = 0.4
        shots.append(("oups : pardon (courbette)", bow))
        for (name, work) in [("code : lit", Bot.ClaudeTool.read), ("code : lance, attend", .run), ("code : web", .web)] {
            var j = frame(.code, { p in
                p.crouch = true; p.laptop = true
                switch work {
                case .read: p.leftArm = 0.2; p.rightArm = 0.2; p.lookY = 0.75; p.lookX = -0.75
                case .run: p.leftArm = 0.8; p.rightArm = 0.8; p.lookY = 0.5
                default: p.leftArm = 0.2; p.rightArm = 0.2; p.lookY = -0.75; p.lookX = 0.5
                }
            })
            j.work = work
            shots.append((name, j))
        }
        shots.append(("attente : main tenue", frame(.alert, { $0.rightArm = -2.2; $0.lookX = 0.75; $0.lookY = -0.25 })))
        shots.append(("attente : 3 min, te regarde", frame(.alert, { $0.rightArm = -1 })))
        var walk = frame(.walk, { $0.lookX = 1 }, walk: 1)
        walk.running = true
        shots.append(("esquive : foulée de course", walk))
        var prep = frame(.wave, { $0.eyes = .happy; $0.blush = true })
        prep.prep = 1
        shots.append(("élan avant le saut", prep))

        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = b.scene
        renderer.pointOfView = b.cameraNode
        // The very first snapshot comes out without its body (shaders still compiling): one to throw away.
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .multisampling4X)
        let cols = 3, scale: CGFloat = 2
        let cw = size.width * scale, ch = size.height * scale
        let rows = (shots.count + cols - 1) / cols
        // The very first snapshot comes out without its body (shaders still compiling): one to throw away.
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .multisampling4X)
        let sheet = NSImage(size: NSSize(width: cw * CGFloat(cols), height: ch * CGFloat(rows)))
        var images: [NSImage] = []
        for (_, f) in shots {
            var g = f
            for i in 0..<90 {            // let the smoothing settle
                g.now = f.now + Double(i) / 60
                b.update(g)
            }
            images.append(renderer.snapshot(atTime: 0, with: CGSize(width: cw, height: ch), antialiasingMode: .multisampling4X))
        }
        sheet.lockFocus()
        NSColor(srgbRed: 0.93, green: 0.92, blue: 0.90, alpha: 1).setFill()
        NSRect(origin: .zero, size: sheet.size).fill()
        for (i, img) in images.enumerated() {
            let c = i % cols, r = rows - 1 - i / cols
            let rect = NSRect(x: CGFloat(c) * cw, y: CGFloat(r) * ch, width: cw, height: ch)
            img.draw(in: rect)
            NSColor(white: 0, alpha: 0.12).setStroke()
            NSBezierPath(rect: rect).stroke()
            (shots[i].0 as NSString).draw(at: NSPoint(x: rect.minX + 10, y: rect.maxY - 30),
                                          withAttributes: [.font: NSFont.systemFont(ofSize: 20, weight: .semibold)])
        }
        sheet.unlockFocus()
        if let tiff = sheet.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}
