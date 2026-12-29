import AppKit

struct Particle {
    enum Kind: Hashable { case heart, bang, z(big: Bool), note(String), code(String) }
    var kind: Kind
    var x: CGFloat          // relative to the feet, flipped (negative = up)
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var age: CGFloat = 0
    var life: CGFloat
}

/// Transparent, borderless, non-activating window that follows the bot around.
final class BotPanel: NSPanel {
    func configure() {
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        // On every desktop, standing still while they slide past during a three-finger swipe.
        // No .fullScreenAuxiliary, yet macOS 26 still shows this non-activating panel over full-screen apps.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Layer-hosting view: every frame only moves cached images around (cheap on CPU).
final class BotView: NSView {
    weak var bot: Bot?
    let shadowLayer = CALayer()
    let spriteLayer = CALayer()
    let bubbleLayer = CALayer()
    let debugTag = Variant.makeTag()        // any Bip not built from main: « DEBUG » under his feet

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer()
        layer = root
        wantsLayer = true
        for l in [shadowLayer, spriteLayer, bubbleLayer] {
            l.magnificationFilter = .nearest
            root.addSublayer(l)
        }
        if let t = debugTag { root.addSublayer(t) }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { bot?.mouseDown(event) }
    override func mouseDragged(with event: NSEvent) { bot?.mouseDragged(event) }
    override func mouseUp(with event: NSEvent) { bot?.mouseUp(event) }
    override func rightMouseDown(with event: NSEvent) { bot?.rightMouseDown(event) }
}

private struct RenderSig: Equatable {
    var pose: Pose
    var jump: CGFloat
    var bubble: String?
    var bubbleAlpha: CGFloat
    var unit: CGFloat
    var bubbleWindow: CGPoint       // while he speaks: his window's place (the speech is kept on his screen)
    var bubbleSpot: CGRect?         // while he speaks: where, when the column of bubbles is in the way
}

/// The bot: position, brain (what it is doing), animation and input.
final class Bot: NSObject {
    enum Act { case idle, walk, sleep, dance, code, wave, look, think, dragged, stretch, alert, oops, peek }
    enum ClaudeMode { case idle, working, waiting }
    enum Style: String { case pixel, threeD = "3d" }

    /// Set by ClaudeLink from all Claude Code sessions.
    var claudeMode: ClaudeMode = .idle {
        didSet { if claudeMode != oldValue { claudeModeChanged(); followVideo() } }
    }
    /// What Claude is doing at the moment (set by ClaudeLink from the last tool): how Bip works at his laptop.
    enum ClaudeTool { case edit, read, run, web, other }
    var claudeTool: ClaudeTool = .edit
    /// What happened in Claude while you were away (set by ClaudeLink), said when Bip welcomes you back.
    /// Given how long you were away, in seconds; nil when there is nothing to tell.
    var claudeAwayNote: ((_ away: TimeInterval) -> String?)?
    var soundEnabled = true
    /// No sound while a macOS Focus is on (only once you allowed Bip to know, see `Focus`).
    var quietInFocus = false
    /// The last request's sound: played, or why not (`/state` → `son_alerte`).
    private(set) var alertSound = "aucun"
    var onAlertClick: (() -> Void)?

    /// His grid step, in points, where he is now: the size you chose (`size`), or the notch's.
    private(set) var unit: CGFloat
    private var size: CGFloat
    private(set) var onTop = true
    private(set) var act: Act = .idle
    var bubblesEnabled = true { didSet { if !bubblesEnabled { bubble = nil } } }
    var menuProvider: (() -> NSMenu)?
    /// Off (default): Bip stays where you put him. On: he roams the screen like before.
    var roams = false {
        didSet {
            chase = nil
            if wander { dodge = nil; hide = nil; slide = nil }      // roaming: he has no spot to keep clear
            // Back to his corner within a second, whatever he was doing out there: working for Claude, he would stay
            // in the middle of the screen until the work ends.
            if !wander, !followCursor, ![.dragged, .alert, .oops].contains(act) { start(.idle, CACurrentMediaTime(), 1) }
            updateScrollWatch()
            if roams, inNotch, begun { leaveNotch() }           // a stroll starts with getting out of there
        }
    }
    /// Roaming, right now: not from the notch.
    private var wander: Bool { roams && !inNotch }
    /// He moves aside when he covers something (text, a picture…) in the window behind him.
    var dodgeEnabled = true {
        didSet {
            if !dodgeEnabled { checkAt = .infinity; if dodge != nil { comeBackHome() } }
            updateScrollWatch()
        }
    }
    var onHomeChanged: ((CGPoint) -> Void)?
    var onSessionClick: ((String) -> Void)?
    /// The "✕" of a finished session.
    var onSessionClose: ((String) -> Void)?
    /// Allow / Deny on a session's card: session, request, allowed?
    var onSessionAnswer: ((String, UUID, Bool) -> Void)?

    private(set) var window: BotPanel
    let view: BotView
    private let container = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
    private let speech = SpeechPill()
    /// Where his words go when they would come over his session bubbles (see `placeSpeech`), nil above his head.
    private var speechSpot: NSRect?
    private var speechFor: (text: String, rows: [NSRect], head: NSPoint)?
    private let stack = BubbleStack(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
    private var home: CGPoint?
    private var bubbleSide: CGFloat = -1
    private var winAlpha: CGFloat = 1
    private var bodyAlpha: CGFloat = 1
    private var pressWasDown = false
    private var pressOutside = false
    private var pressStart = CGPoint.zero
    /// macOS › Accessibility › Reduce motion, followed live: no confetti, no hop, no run, nothing that slides. His
    /// looks, his raised hand, his bubbles and his words stay.
    private(set) var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private(set) var style: Style = .pixel
    /// The style picked for Bip, and the character picked: the others are only in 3D (see `setHero`).
    private(set) var wantedStyle: Style = .pixel
    private var wantedHero: Hero = .bip
    /// The character on screen, his size, and his words.
    var hero: Hero { bip3D?.hero ?? .bip }
    private var build: Build { hero.build }
    private var voice: Voice { txt.voice(hero) }
    private var bip3D: Bip3D?
    private var last3D: Double = 0

    // Brain
    private var pos = CGPoint.zero          // feet centre, screen coordinates
    private var actStart: Double = 0
    private var actEnd: Double = 0
    private var target: CGPoint?
    private var walkDir = CGPoint(x: 1, y: 0)
    private var running = false
    private var followCursor = false
    private var called = false              // "Come here", roaming: on his way to the pointer, whatever is on show
    /// "Come here": running after your pointer, then at your heels (see `runAfterYou`). `left`: seconds before he gives up.
    private struct Chase { var since: Double; var left = 12.0, caught = false }
    private var chase: Chase?
    private static let heelTime = 8.0       // how long he stays at your heels, waiting for a click
    private static let leash: CGFloat = 60  // how far the pointer may go from him before he runs again
    private var menuUp = false              // his menu is open: he holds still under it
    private var greetOnArrive = false
    private var wakeOnAnyInput = false
    /// Asleep (in his corner, or behind his edge: `hideNap`), with nobody at the Mac for `unwatchedAfter` (no key,
    /// click or pointer move). Nobody to see his breath or his z: he holds still, no z floats up, and his loop
    /// ticks 4 times a second, still enough to wake him at your first touch (see `updateBrain`).
    private var dozing = false
    private var asleep: Bool { act == .sleep || (act == .peek && hideNap) }
    private static let unwatchedAfter = 300.0
    private var alertOnArrive = false
    private var alertText = ""
    private var alertAcknowledged = false
    private var lastAlertSay: Double = 0
    private var lastClaudeBubble: Double = 0
    private var pendingClaudeText: String?
    /// His last three choices in `nextActivity`: a third as likely to come again (see `pick`).
    private var recentChoices: [String] = []
    /// A quick look somewhere for a moment (a bubble that just changed, the screen when you switch apps):
    /// only where his eyes go, while he rests.
    private var glance: (x: CGFloat, y: CGFloat, until: Double)?
    private var lastGlance: Double = -10
    private var bubbleStates: [String: BubbleModel.State] = [:]
    /// When you usually start and stop your day (learned): his coffee, his nights, his evening yawns.
    private var rhythm = Rhythm()
    private var lastMinute: Double = 0
    /// His slow mood (energy, affection): it shifts what he picks next, never adds an animation.
    private var mood = Mood()
    private var lastParty: Double = -1
    /// A party due while you were away: it waits for your return, however short your absence (see `cameBack`).
    private var partyOwed = false
    private var waitMinutes = 0             // minutes Claude has been waiting for you, while you were there
    /// What last changed his mood (not petting, not the slow drift), for `GET /state`.
    private var moodLog: [String] = []
    private var boredFor: Double = -1       // the `lastExcite` whose lull already cost him some energy
    private var hideHurt = false            // this hiding already cost him some affection
    /// You at the Mac, or away since when (see `Presence`), from your last input even if it came before launch.
    private var presence = Presence(idle: Bot.anyInput.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) } ?? 0)
    /// Your last return after a long absence, and what he did then (for `GET /state`).
    private var lastReturn: (at: Date, away: TimeInterval, did: String)?
    /// Quiet mode (see `quietReason`): seconds in a row with a key pressed in the last one.
    private var typingRun = 0
    /// The app in front when it is in full screen: then, and only then, a video may be playing over the whole screen.
    private var fullScreenApp: String? { didSet { updateVideoWatch() } }
    private let video = VideoWatch()
    private var videoMark: VideoMark?
    /// You clicked the mark over the video: he is out for the card, until it is answered or put away.
    private var videoCard = false
    private static let filmWhy = "vidéo en plein écran"
    /// A video plays in full screen on his screen: he and his bubbles are gone until it stops. (On the desktop, under
    /// the windows, it covers him already.)
    private var filmAway: Bool { video.playing && (onTop || inNotch) && !videoCard && !isDragging }
    private var fullScreenCheck = 0
    private var beatIndex = -1

    // Animation
    private var jumpH: CGFloat = 0
    private var jumpV: CGFloat = 0
    private var facing: CGFloat = 1
    private var lookX: CGFloat = 0
    private var lookY: CGFloat = 0
    private var lookTarget: CGFloat = 0
    private var nextLookChange: Double = 0
    private var nextBlink: Double = 0
    private var blinkUntil: Double = 0
    /// The eyes the current blink closes (for the 3D, which can blink without drawing), nil when not blinking.
    private var blinkOf: EyeStyle?
    private var pose = Pose()
    private var bubble: (text: String, start: Double, end: Double)?
    var currentBubble: String? { bubble?.text }
    private var particles: [Particle] = []
    private var lastEmit: Double = 0
    private var lastHeart: Double = 0
    /// A feeling shown for a moment over what he does (the 3D face: hearts, confetti, spirals, a mug…).
    enum Feeling: String { case hearts, party, dizzy, yawn, coffee, sulk }
    private(set) var feeling: Feeling?
    private var sulkDir: CGFloat = 1             // sulking: the way he turns (away from the pointer)
    private var lastExcite: Double = 0           // last time something happened to him (bored after a while)
    /// Hiding: seconds spent hidden while you were there to see it (your absence doesn't count, and your
    /// return starts it again). It makes him sulk and costs him a little affection.
    private var hideSeen: Double = 0
    private var lastPresenceTick: Double = 0
    /// Hiding, you away and Claude resting: he naps where he is, behind his edge, until you are back.
    private var hideNap = false { didSet { if !hideNap { napAsked = false } } }
    /// That nap was asked for (menu): it goes on with you there, until Claude needs you or starts again.
    private var napAsked = false
    /// Hiding, you are back after a long absence: he peeks out with heart eyes until then.
    private var hideWelcomeUntil: Double = 0
    private var coffeeDay = UserDefaults.standard.string(forKey: "coffeeDay") ?? ""
    // Shaking him while he is held makes him dizzy.
    private var shake: CGFloat = 0
    private var shakeDir = CGPoint.zero
    private var lastDrag: (at: Double, p: CGPoint) = (0, .zero)
    private var dragVel = CGPoint.zero      // points per second, smoothed: a throw picks the corner he flies to
    private var dizzyFromDrag = false
    // Lot animation.
    /// Claude's work, waiting (at most `feelingGrace`) for the feeling under way to end softly.
    private var pending: (act: Act, duration: Double, at: Double)?
    /// A wanted jump (a click, a wave): squashed first, off at `at`.
    private var hopPrep: (strength: CGFloat, at: Double)?
    private var jumpPeak: CGFloat = 0
    private var landedAt: Double = -10
    private var thrownAt: Double = -1           // the throw into his corner being followed (its slide's start)
    private var landBlow: CGFloat = 0           // for the 3D: a hard landing, once
    private var walkSpeed: CGFloat = 0          // points per second, ramping up and braking
    private var walkTop: CGFloat = 1
    /// A session finished while another works: until then, he looks up from his laptop at its bubble, glad.
    private var cheerUntil: Double = 0
    /// Claude needs you: the next little hop towards the card, and the end of the waving that goes with it.
    private var nudgeAt: Double = .infinity
    private var nudgeUntil: Double = 0
    /// At his laptop: what he does there (from `claudeTool`, each kept a moment).
    private var work: ClaudeTool = .edit
    private var workSince: Double = 0
    private var readFix = 0
    // For the `/test/emo-…` checks: a tool at the laptop (nil: each in turn), Claude waiting.
    private var testWork: (tool: ClaudeTool?, start: Double, until: Double)?
    private var testWaitUntil: Double = 0
    /// Pixel style: the pose drawn (in-between arms, bow, squats), nil when it is `pose` itself.
    private var pixelShown: Pose?
    private var pixArm: [CGFloat] = [0, 0], pixArmUntil: [Double] = [0, 0]

    // Input
    private var mouse = CGPoint.zero
    private var lastMouseMove: Double = 0
    private var hoverStart: Double?
    private var mouseIsDown = false
    private var isDragging = false
    private var takenFrom = NSRect.null         // the opened notch, as it was when your hand took him out of it
    private var handGone: Double?       // your hand holds him no more, and no event has said so yet: since when
    private var dragOffset = CGPoint.zero
    private var dragStart = CGPoint.zero

    private var timer: Timer?
    /// While he moves: the screen's own beat, so that each step of his is on screen for as long as the others.
    private var beat: AnyObject?
    /// The screen stopped calling: a timer until then.
    private var noBeatUntil: Double = 0
    private var lastTick: Double = 0
    /// Seconds since the tick before this one.
    private var tickGap: Double = 0
    private var lastClockCheck: Double = 0
    private var lastHour = -1
    private var lastSig: RenderSig?
    private var particlesShown = false
    private var tickHz: Double = 0
    private var lastMoving: Double = 0
    /// The pointer is within 160 points of Bip himself (not of his window, which is much wider).
    private var pointerNear = false
    private var lastParticleDraw: Double = 0
    private var typingNow = true
    private var typingPhaseEnd: Double = 0
    private var layerUpdates = 0
    private var statsStart: Double = 0
    private var frames3DAtStart = 0
    /// Screen updates per second, for `GET /state`.
    private(set) var renderStats: [String: Int] = [:]
    /// The 3D's Metal layer (see `Bip3D.tightSide`), for `GET /state`; nil in Pixel.
    var layer3DState: String? { bip3D?.layerState }
    /// Nobody can see him: the screen is locked, the displays sleep, another user is on the Mac, or a video plays in
    /// full screen (see `followVideo`). Then he draws nothing and his loop ticks once every two seconds, just to keep
    /// his day going (sleep, Claude's sessions); the notice that the screen is back sets it going again at once.
    private(set) var unseen = false
    private var unseenWhy: Set<String> = []
    /// The sessions as last heard of meanwhile: their bubbles are brought up to date once, when the screen is back.
    private var unseenSessions: [BubbleModel]?
    private var ticks = 0
    private var scale: CGFloat = 2
    /// The pixel sprite's latest poses. One image is 143 KB at the default size, 573 KB at the largest, and the
    /// gaze alone makes 81 poses: kept without a limit (emptied at 600), they took up to 86 MB (340 MB at the
    /// largest), then were all drawn again. The 64 latest: 9 MB at most (37 MB at the largest).
    private var poseCache = RecentImages<Pose>(capacity: 64)
    private var particleCache: [Particle.Kind: (CGImage, CGSize)] = [:]
    private var shownPose: Pose?
    private var shownBubble: String?
    private var particleLayers: [CALayer] = []
    private var cachedIdle: (at: Double, keys: Double, any: Double) = (0, 0, 0)
    private let spaces = SpaceWatcher()
    private var spaceReaction = "aucune"
    private var fixedSpace: FixedSpace?
    private var begun = false
    /// Bip runs on the spot while the desktops slide under him, as on a treadmill, facing the desktop that
    /// comes in. Followed live from the three-finger swipe itself, in 3D and in Pixel (legs and arms in step,
    /// eyes on the desktop coming in: `pixRunPhase`).
    private let swipe = SwipeTracker()
    private struct DeskRun {
        var dir: CGFloat = 0            // 1: runs right (fingers to the left), -1: left, 0: towards you
        var progress: CGFloat = 0       // the swipe, in screen widths (positive: fingers to the left)
        var tickProgress: CGFloat = 0   // the same at the previous tick
        var speed: CGFloat = 0          // how fast the desktops slide, screen widths per second
        var fingers = true              // still on the trackpad
        var edge = false                // no desktop that way: the slide only rubber-bands
        var back = false                // macOS slides back to the desktop he came from
        var until: Double = 0           // once the fingers are up: the slide is over by then
        var k: CGFloat = 0              // 0...1 into the run pose
        var rate: CGFloat = 0           // stride cycles per second
        var x: CGFloat = 0              // drift forwards, in points
    }
    private var deskRun: DeskRun?
    private var pixRunPhase: CGFloat = 0     // Pixel style, running along with a swipe: stride cycles so far
    /// "Oops, sorry": after a window switch, a look at what is under him (one screenshot, without him).
    /// Covering something, he moves to the nearest empty spot, or hides past the edge of the screen.
    private let content = ContentWatch()
    private var checkAt: Double = .infinity
    private var checkReason = ""
    private var checkForced = false
    private var lastCheck: Double = -10
    /// Looks in a row that a scroll asked for and that changed nothing (see `scrollGap`).
    private var idleScrolls = 0
    private var askedCapture = false
    private var dodgeLog: [String: Any] = [:]
    private var dodgeLogAt: Double = 0
    private var triggers: [String: Int] = [:]     // what asked for a look, for `GET /state`
    /// Where he stays while his own spot (`home`) is covered: a corner of his screen.
    private var dodge: CGPoint? {
        didSet { if dodge != nil, oldValue == nil { dodgeSince = CACurrentMediaTime() } }
    }
    /// Out of his corner, when he last looked whether it is free again without being asked (see `lookAgain`).
    private var lastLookAgain: Double = 0
    /// No corner free: he slips behind an edge from that corner.
    private var hide: Hide?
    private var peekOut = false             // hiding: peeking out right now
    private var peekNext: Double = 0        // hiding: when to peek out (or back in)
    private var peekCheer = false           // hiding: this peek is for a Claude session that finished, smiling
    private var wasRoomBelow = false
    /// Hiding, the pointer called him out to say hello: once it has gone, he slips back in without a fuss.
    private var visit: (hide: Hide, asked: Bool)?
    private var showUntil: Double = 0       // out to do what the menu asked: the end of it (see `fromMenu`)
    private var lastOver: Double = 0        // last time the pointer was on him
    private var calledFrom: CGPoint?        // out of hiding: where the pointer that called him was
    private var wasAround = true            // hiding: the pointer was around him at the last tick (see `isCalled`)
    /// Hiding: the pointer is around him without having come for him, since then (see `isCalled`).
    private var uninvited: Double? = 0
    private var bubbleHovered = false       // the pointer is on one of his session bubbles
    private var checkHeld: String?          // a look under him waits: why (see `cardHold`)
    private var quietHide = false           // the next hiding needs no "I'm hiding" line
    /// Last time he said how to bring him back from hiding: a hiding without a word says it again in a
    /// few words, once in 10 minutes (out of a visit of yours, you know already).
    private var lastHideHint: Double = -.infinity
    // The notch (see `NotchSpot`): another home than his corner, which he keeps for when he leaves it.
    private var notch: NotchSpot?
    private let ear = NotchEar()
    /// He is in it, small, and whether it is his home: on a screen without one, he is in his corner meanwhile.
    private(set) var inNotch = false
    private(set) var livesInNotch = UserDefaults.standard.bool(forKey: "inNotch") {
        didSet { if livesInNotch != oldValue { UserDefaults.standard.set(livesInNotch, forKey: "inNotch") } }
    }
    /// Which side of the notch he stands at: your choice, or wherever he covers nothing of the menu bar (see `MenuBarRoom`).
    enum NotchSide: String, CaseIterable { case auto, left, right }
    var notchSide = NotchSide(rawValue: UserDefaults.standard.string(forKey: "notchSide") ?? "") ?? .auto {
        didSet {
            guard notchSide != oldValue else { return }
            UserDefaults.standard.set(notchSide.rawValue, forKey: "notchSide")
            freeSide = nil
            lookBeside(after: 0)
        }
    }
    /// Who stands beside the notch, and at which side: him; another of the team, whose session asks for you; or nobody (menus
    /// at both sides: he waits behind it).
    private struct Stand: Equatable {
        enum Who: Equatable { case him, guest(Hero), nobody }
        var side: CGFloat, who = Who.him
        var guest: Hero? { if case .guest(let h) = who { return h } else { return nil } }
    }
    private let guest = TeamGuest()
    private var guestSince = 0.0
    private var stand = Stand(side: UserDefaults.standard.string(forKey: "notchSide") == "left" ? -1 : 1)
    /// One goes behind the notch, then the next one comes out: never two, and never across it.
    private var swap: (to: Stand, start: Double, leaving: Bool)?
    /// Hide-and-seek, now and then at rest: he runs behind the camera, peeks out at the other side (surprised, then happy,
    /// a wave), and runs back home. The other side is covered less than 2 s, and only if nothing is there.
    private enum Peekaboo: String { case hide, cross, peek, back, home, out }
    private var peekaboo: (phase: Peekaboo, start: Double, home: CGFloat)?
    private var nextPeekaboo = CACurrentMediaTime() + .random(in: 180...360)
    /// Where the menu bar leaves room for him, as last seen; and when he looks at it again.
    private var freeSide: Stand?
    private var lookBesideAt = Double.infinity
    private var freeSeen: MenuBarRoom.Free?
    /// The questions that wait for a pause of yours before the notch opens by itself, since when; and whether you may have
    /// them all before your eyes already, in their own apps (looked at every 0.25 s; when it is sure: see `lookInView`).
    private var asked: (ids: [String], since: Double, seenAt: Double, seen: Bool)?
    /// By teleport (see `Teleport`): into the notch, or out of it to the corner nearest `near`.
    private struct Beam {
        enum Phase { case squash, leaving, arriving, there }
        var into: Bool, near: CGPoint?, phase = Phase.squash, since: Double, stage: BotPanel? = nil
        mutating func go(_ p: Phase, _ now: Double) { phase = p; since = now }
    }
    private var beam: Beam?
    /// His hop into the notch: from where you let go, at the speed your hand had, over `span` seconds, `arc` points up.
    private var leapIn: (from: CGPoint, shrink: CGFloat, start: Double, push: CGPoint, span: Double, arc: CGFloat)?
    /// Out of it, on his way back to his size.
    private var growing: (from: CGFloat, start: Double)?
    /// The notch opened (see `NotchTeam`): the whole team, or the one who waits for you; whose detail it shows.
    private struct Opened {
        var all: Bool, since: Double, inside: Double, chosen: String? = nil
        var aim: (id: String, since: Double)? = nil, off: Double? = nil      // the pointer on another one, or off the card
        /// Under your pointer, at once; by itself, you were not expecting it: softly, that many times longer.
        var slow = 1.0
        /// Him alone: asleep when it opened (he wakes up in it, then walks after your pointer), or stretching already.
        var nap = TeamMember.Nap.awake
    }
    /// Him alone in the opened notch, walking after your pointer: 60 ticks a second while he does (see `tick`).
    private var teamWalks = false
    private var opened: Opened?
    private let team = NotchTeam()
    private var cast = Cast()
    /// The pointer beside the notch, since when; and closed by its "–", until the pointer has gone.
    private var knocking: Double?, shut = false
    /// How full a session's context is, in tokens; what was last read.
    var contextOf: ((String) -> Int?)?
    private var context: (id: String, at: Double, tokens: Int?)?
    /// Drawn smaller than he is, around his feet: a transform of his layers, nothing is drawn again.
    private var shrink: CGFloat = 1 { didSet { if shrink != oldValue { applyShrink() } } }
    /// A smooth move with legs still (into hiding, a peek, back out, thrown into his corner).
    private var slide: (from: CGPoint, to: CGPoint, start: Double, duration: Double, easeOut: Bool, holds: Bool)?
    private var dodgeWalk = false           // on his way to `dodge`: arriving does not move his home
    private var dodgeSpeed: CGFloat = 0
    /// When he last moved aside from his corner (for `GET /state`).
    private var dodgeSince: Double = 0
    /// When he last said sorry in front of each app (bundle id): once is enough for a while.
    private var oopsByApp: [String: Double] = [:]
    private var frontApp: String?
    private var appObservers: [NSObjectProtocol] = []
    /// His corner on each screen, and which screen is his (see `followScreens`).
    private var corners = ScreenCorners()
    /// Three fingers up (Mission Control): he looks up, following the fingers, for as long as it stays
    /// open; three fingers down: he just lowers his head again.
    private var lookUp: CGFloat = 0
    private var lookUpTarget: CGFloat = 0 {
        didSet { if oldValue > 0.5, lookUpTarget <= 0.5 { mcClosedAt = CACurrentMediaTime() } }
    }
    /// When Mission Control last closed (fingers down, a click or Escape). Opened from a full-screen app,
    /// it shows a plain desktop, then macOS goes back to the app about 0.35 s after it closes: that
    /// switch is no reason to run.
    private var mcClosedAt: Double = -10
    private var vSwipe: (base: CGFloat, ignore: Bool)?
    private var mcCheckAt: Double = .infinity
    private var lastSwipeEnd: Double = -10
    private var swipeLog: [String: Any] = [:]
    /// Last desktop switch and how Bip reacted, for `GET /state`.
    var spaceState: [String: Any] {
        var d = spaces.info
        d["reaction"] = spaceReaction
        var g = swipeLog
        g["suivi_en_direct"] = !swipe.running ? "non (écoute des gestes impossible)"
            : SwipeTracker.allowed ? "oui" : "non (autorisation manquante)"
        g["gestes_vus"] = swipe.gestures
        g["autorisation_surveillance_entree"] = SwipeTracker.allowed ? "oui"
            : "non : les swipes ne sont vus qu'une fois le bureau arrivé (Réglages › Confidentialité et sécurité › Surveillance de l'entrée)"
        g["autorisation_accessibilite"] = AXIsProcessTrusted() ? "oui" : "non"
        d["geste"] = g
        d["regard_haut"] = lookUpTarget > 0.5 ? "oui (Mission Control ouvert)" : "non"
        d["couche_fixe"] = fixedSpace?.contains(window) == true ? "oui (reste à l'écran pendant le swipe)"
            : onTop ? "non (indisponible sur ce macOS)" : "non (mode « sur le bureau »)"
        if let f = fixedSpace {
            d["couche_fixe_ressorti_des_bureaux"] = f.desktopExits
            d["couche_fixe_refaite"] = f.renewedAt.map { "\(f.renewals) fois, la dernière à \(Self.clock.string(from: $0)) (les écrans ont changé)" }
                ?? "jamais (les écrans n'ont pas changé)"
        }
        d["fenetre_refaite"] = windowRenewed.map { "\(windowRenewals) fois, la dernière à \(Self.clock.string(from: $0.at)) (\($0.why))" } ?? "jamais"
        return d
    }

    init(unit: CGFloat) {
        self.unit = unit
        size = unit
        window = BotPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        view = BotView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        super.init()
        window.configure()
        view.bot = self
        container.wantsLayer = true
        view.autoresizingMask = [.width, .height]
        stack.autoresizingMask = [.width, .height]
        speech.isHidden = true
        container.addSubview(view)
        container.addSubview(guest)
        container.addSubview(speech)
        container.addSubview(stack)
        window.contentView = container
        stack.onClick = { [weak self] id in self?.onSessionClick?(id) }
        stack.onClose = { [weak self] id in self?.onSessionClose?(id) }
        stack.onAnswer = { [weak self] id, ask, allow in self?.onSessionAnswer?(id, ask, allow) }
        stack.onMore = { [weak self] in self?.openMenu() }
        stack.onFold = { [weak self] in self?.shut = true; self?.closeTeam() }
        team.onClick = { [weak self] id in self?.teamClicked(id) }
        team.onMenu = { [weak self] in self?.openMenu() }
        team.onGrab = { [weak self] id, e in self?.takeOut(id, e) ?? false }
        team.onDrag = { [weak self] e in self?.mouseDragged(e) }
        team.onDrop = { [weak self] e in self?.mouseUp(e) }
        stack.onTyped = { [weak self] in if let self, self.chase != nil { self.sendOff(CACurrentMediaTime()) } }
        // Where you type an answer is above his card: in his space too, which is above every window.
        AnswerField.onWindow = { [weak self] w, shown in
            guard let self, let space = self.fixedSpace, space.contains(self.window) || !shown else { return }
            if shown { space.insert(w) } else { space.remove(w) }
        }
        view.bubbleLayer.isHidden = true
    }

    // MARK: - Public

    func begin(home saved: CGPoint?) {
        let now = CACurrentMediaTime()
        let main = NSScreen.screens.first ?? NSScreen.main!
        lastHour = Calendar.current.component(.hour, from: Date())
        // His corner (default: bottom right, just above the Dock), on his own screen if it is there, else the
        // one he last had on the main screen.
        let saved = saved.flatMap { p in NSScreen.screens.first { $0.frame.contains(p) }.map { (p, $0) } }
        if corners.own == nil, let (p, s) = saved { corners.set(ScreenCorners.name(of: p, on: s), on: ScreenCorners.key(s)) }
        if let k = corners.own, let s = ScreenCorners.screen(k), let c = corners.corners[k] {
            pos = cornerPoint(near: ScreenCorners.point(c, on: s), on: s)
        } else if let c = corners.corners[ScreenCorners.key(main)] {
            pos = cornerPoint(near: ScreenCorners.point(c, on: main), on: main)
        } else {
            pos = cornerPoint(near: saved?.0 ?? ScreenCorners.point("bas-droite", on: main))
        }
        home = pos
        notch = NotchSpot.find()
        notch?.side = stand.side
        inNotch = livesInNotch && notch != nil
        lookBeside(after: 0.5)
        ClaudeUsage.shared.onRead = { [weak self] in self?.hearLimits() }
        mouse = NSEvent.mouseLocation
        lastMouseMove = now
        lastTick = now
        nextBlink = now + 2
        relayout()
        window.orderFrontRegardless()
        begun = true
        updateLevel()
        wave(now, voice.hello.randomElement()!)
        hop(1)
        setTickRate(60)
        watchUnseen()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.setReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
        spaces.screenProvider = { [weak self] in self.map { $0.screen(for: $0.anchor) } }
        spaces.onChange = { [weak self] c in self?.spaceChanged(c) }
        spaces.start()
        swipe.onSwipe = { [weak self] phase, progress, velocity in self?.swiped(phase, progress, velocity) }
        swipe.onVerticalSwipe = { [weak self] phase, progress in self?.swipedVertically(phase, progress) }
        swipe.onAllowed = { [weak self] in
            self?.content.watchScrolls()
            self?.say(txt.swipeThanks, 3.5)
        }
        swipe.start()
        content.onChange = { [weak self] why in
            self?.requestCheck(why, after: 0.2)
            self?.lookBeside(after: 0.6)                // its menus are there by then
        }
        content.onScroll = { [weak self] in self?.requestCheck(Self.scroll, after: 0.2) }
        content.area = { [weak self] in self?.lookArea() }
        updateScrollWatch()
        content.start()
        video.screen = { [weak self] in self.map { $0.screen(for: $0.anchor) } }
        video.onChange = { [weak self] _ in self?.videoChanged() }
        watchApps()
        requestCheck("lancement", after: 3)
        // Without the permission he only reacts once the new desktop is there: better to say it than look late.
        if !SwipeTracker.allowed {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                guard !SwipeTracker.allowed else { return }
                self?.say(txt.swipeAsk, SpeechPill.readingTime(txt.swipeAsk))
            }
        }
    }

    private func setReduceMotion(_ on: Bool) {
        reduceMotion = on
        if on, deskRun != nil {         // running with a swipe: he brakes
            deskRun?.fingers = false
            deskRun?.until = 0
        }
    }

    /// 60 ticks a second while Bip moves, 30 when he is calm (his calm frames are capped at 30 anyway),
    /// 15 when he is calm and nothing is near him or on show (see the end of `tick`).
    private func setTickRate(_ hz: Double) {
        guard hz != tickHz || (timer == nil && beat == nil) else { return }
        tickHz = hz
        timer?.invalidate()
        timer = nil
        if #available(macOS 14.0, *) { (beat as? CADisplayLink)?.invalidate() }
        beat = nil
        // A timer at 60 Hz falls anywhere between two refreshes of the screen (120 Hz here): a step of his then stayed
        // 8 ms on screen, the next one 25, and he jerked along. In time with the screen, every step lasts as long.
        if hz >= 50, CACurrentMediaTime() >= noBeatUntil, #available(macOS 14.0, *) {
            let l = view.displayLink(target: self, selector: #selector(onBeat(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: Float(hz), preferred: Float(hz))
            l.add(to: .main, forMode: .common)
            beat = l
            // Should the screen stop calling (his window off it), he goes on all the same: a step a tenth of a second.
            let t = Timer(timeInterval: 0.1, target: self, selector: #selector(onBackup), userInfo: nil, repeats: true)
            t.tolerance = 0.02
            RunLoop.main.add(t, forMode: .common)
            timer = t
            return
        }
        let t = Timer(timeInterval: 1.0 / hz, target: self, selector: #selector(onTimer), userInfo: nil, repeats: true)
        // The slower he ticks, the more room macOS has to wake him along with something else: a tenth of the
        // period or so, and half a second when nobody sees him (what brings him back is a notice, not a tick).
        t.tolerance = hz > 40 ? 0.002 : hz > 20 ? 0.004 : hz > 10 ? 0.008 : hz > 1 ? 0.025 : 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Ticks a second while nobody can see him (see `unseen`): one every two seconds.
    private static let unseenRate = 0.5

    func setUnit(_ u: CGFloat) { size = u; relayout() }

    /// Pixel sprite or real-time 3D (the SceneKit view sits under the bubbles and particles). Another character than
    /// Bip is always in 3D: the pixels wait for Bip to be back.
    func setStyle(_ s: Style) {
        wantedStyle = s
        dressUp()
    }

    /// Another character takes over, right where he is and in the middle of what he was doing; `hello`: he comes out to
    /// say hello.
    func setHero(_ h: Hero, hello: Bool = false) {
        guard h != wantedHero else { return }
        wantedHero = h
        dressUp()
        guard hello, act != .alert, act != .dragged else { return }
        fromMenu { wave($0, voice.hello.randomElement()!) }
    }

    private func dressUp() {
        let s: Style = wantedHero == .bip ? wantedStyle : .threeD
        // No hanging head down in pixels: out of there, then a look for another way to make room (another edge,
        // or fading in his corner), quietly: he already said sorry.
        if s == .pixel, hiding, (hide?.dir.y ?? 0) > 0 {
            leaveHiding(CACurrentMediaTime(), greet: false)
            requestCheck(Self.pixelSwitch, after: 0.4)
        }
        if s == .threeD, bip3D?.hero != wantedHero, let b = Bip3D(wantedHero) {
            bip3D?.layer.removeFromSuperlayer()
            view.layer?.insertSublayer(b.layer, at: 0)
            bip3D = b
        } else if s == .pixel, let b = bip3D {
            b.layer.removeFromSuperlayer()    // frees the GPU work entirely
            bip3D = nil
        }
        style = bip3D == nil ? .pixel : s     // no Metal: stay in pixel style
        view.spriteLayer.isHidden = style == .threeD
        view.shadowLayer.isHidden = style == .threeD
        shownPose = nil
        lastSig = nil
        relayout()
    }

    func setOnTop(_ v: Bool) {
        onTop = v
        updateLevel()
        // What he covers is not the same any more (on the desktop, only the icons): a new look.
        requestCheck("au-dessus des fenêtres \(v ? "activé" : "désactivé")", after: 0.5)
    }

    /// In the notch, or on his way there, over the menu bar, whatever you chose for his corner.
    private var high: Bool { inNotch || leapIn != nil || beam != nil || isDragging }

    private func updateLevel() {
        let level = high ? NotchEar.level : onTop ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if window.level != level {
            window.level = level
            if window.isVisible { window.orderFrontRegardless() }
        }
        updateFixedSpace()
    }

    /// Level of Bip's own space. The desktops are at 0, but a full-screen app's space goes up to 1 while
    /// it zooms in or out of Mission Control. At 1 too, Bip was drawn inside it: shrunk with it into its
    /// thumbnail, under the Dock's overlay, gone for about two seconds on the swipe down. macOS keeps its
    /// own system spaces (password prompts, lock screen) far higher.
    private static let fixedSpaceLevel: Int32 = 20

    /// Above the windows: Bip lives in his own space, so desktop swipes slide underneath him.
    /// On the desktop (under the windows) he stays an ordinary window of every desktop.
    private func updateFixedSpace() {
        guard begun else { return }
        if onTop || high {
            if fixedSpace == nil { fixedSpace = FixedSpace(level: Self.fixedSpaceLevel) }
            if ear.isOpen { fixedSpace?.insert(ear.window) }
            fixedSpace?.insert(window)
        } else {
            fixedSpace?.remove(window)
        }
    }

    /// His spaces made again once the screens have settled (see `FixedSpace.renew`): a cable or a USB display adapter
    /// sends several changes in a row, the last one counts. Until then he may be gone for that second.
    static let spacesRenewDelay = 1.0
    private var renewSpaces: DispatchWorkItem?

    private func renewSpacesSoon() {
        renewSpaces?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.renewSpaces = nil
            self.fixedSpace?.renew()
            self.lockScene?.renewSpace()
            self.renewWindow("les écrans ont changé")
        }
        renewSpaces = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.spacesRenewDelay, execute: w)
    }

    // MARK: After the Dock

    /// Once the Dock has come up over his window, the screen goes on showing that window cut at the Dock's top
    /// after the Dock has gone: often only his horns, his DEBUG badge cut too, and less of him at each pass (macOS 27,
    /// three screens). The cut goes with the window wherever he is dragged; a screenshot still shows him whole; moving,
    /// resizing or putting the window in front again, a new Metal layer or a new space change nothing. A new window
    /// brings him back whole. The Dock comes up when the pointer touches its edge of the screen: once the pointer has
    /// been far from there for a moment, no button held, he gets a new window if the Dock reached his.
    static let dockReach: CGFloat = 150, dockGone = 1.5
    private var dockCame: (screen: NSRect, side: String)?
    private var dockOverHim = false
    private var dockAwaySince: Double?
    private(set) var windowRenewals = 0
    private var windowRenewed: (at: Date, why: String)?

    /// Where the Dock is and whether it hides: macOS's own settings for it.
    private static var dockSettings: (side: String, hides: Bool) {
        let d = UserDefaults(suiteName: "com.apple.dock")
        return (d?.string(forKey: "orientation") ?? "bottom", d?.bool(forKey: "autohide") == true)
    }

    /// How far `p` is from that side of `f`.
    private static func depth(_ p: CGPoint, _ f: NSRect, _ side: String) -> CGFloat {
        side == "left" ? p.x - f.minX : side == "right" ? f.maxX - p.x : p.y - f.minY
    }

    /// The band along that side of `f` where the Dock comes up.
    private static func dockBand(_ f: NSRect, _ side: String) -> NSRect {
        switch side {
        case "left": return NSRect(x: f.minX, y: f.minY, width: dockReach, height: f.height)
        case "right": return NSRect(x: f.maxX - dockReach, y: f.minY, width: dockReach, height: f.height)
        default: return NSRect(x: f.minX, y: f.minY, width: f.width, height: dockReach)
        }
    }

    private func watchDock(_ now: Double, _ m: CGPoint, pressed: Bool) {
        let here = ScreenGeometry.screen(at: m)?.frame
        // At an edge of its screen with no other screen past it: the Dock's, if it hides there.
        if let f = here, min(m.y - f.minY, m.x - f.minX, f.maxX - m.x) <= 2 {
            let d = Self.dockSettings
            let past = d.side == "left" ? CGPoint(x: f.minX - 1, y: m.y) : d.side == "right" ? CGPoint(x: f.maxX + 1, y: m.y) : CGPoint(x: m.x, y: f.minY - 1)
            if d.hides, Self.depth(m, f, d.side) <= 2, ScreenGeometry.screen(at: past) == nil {
                if dockCame?.screen != f { dockOverHim = false }
                dockCame = (f, d.side)
                dockAwaySince = nil
            }
        }
        guard let came = dockCame else { return }
        if window.frame.intersects(Self.dockBand(came.screen, came.side)) { dockOverHim = true }
        let away = here != came.screen || Self.depth(m, came.screen, came.side) > Self.dockReach
        guard away, !pressed, !isDragging, !menuUp, beam == nil else { dockAwaySince = nil; return }
        if dockAwaySince == nil { dockAwaySince = now }
        guard now - (dockAwaySince ?? now) >= Self.dockGone else { return }
        let over = dockOverHim
        dockCame = nil; dockOverHim = false; dockAwaySince = nil
        if over { renewWindow("le Dock était passé sur lui") }
    }

    /// A new window for him, the same in every way, with his view and his bubbles moved into it; the old one goes.
    private func renewWindow(_ why: String) {
        guard begun else { return }
        let old = window
        let w = BotPanel(contentRect: old.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.configure()
        w.level = old.level
        w.alphaValue = old.alphaValue
        w.ignoresMouseEvents = old.ignoresMouseEvents
        old.contentView = NSView()
        w.contentView = container
        w.setFrame(old.frame, display: true)
        window = w
        if old.isVisible { w.orderFrontRegardless() }
        fixedSpace?.remove(old)
        updateFixedSpace()
        old.orderOut(nil)
        windowRenewals += 1
        windowRenewed = (Date(), why)
    }

    func screensChanged() {
        renewSpacesSoon()
        if hide != nil {                                    // the edge he hid past may be gone: the next look decides
            hide = nil; dodge = nil; slide = nil
            if act == .peek { start(.idle, CACurrentMediaTime(), 1) }
        }
        followScreens()
        followNotch()
        followLock()
        if !inNotch { pos = clamp(pos, screen(for: anchor).visible) }
        resnapHome()
        placeWindow()
    }

    /// He runs after the pointer, wherever it goes. Click anywhere: he leaps into the nearest corner, his from now on.
    /// Left alone, he runs back to his own. With Reduce motion he does not run: a second later, the time for the
    /// pointer to come down from the menu, he is in the corner nearest to it.
    func comeHere() {
        guard reduceMotion else { startChase(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.comeWithoutRunning() }
    }

    private func startChase() {
        guard !isDragging else { return }
        leaveHidingPlace()
        let now = CACurrentMediaTime()
        chase = Chase(since: now)
        stepOut(now)
        start(.walk, now, .infinity)
        running = true
    }

    private func comeWithoutRunning() {
        let now = CACurrentMediaTime()
        if inNotch { leaveNotch(); return }
        guard !wander else { visitCursor(now, run: false); called = true; return }
        leaveHidingPlace()
        start(.walk, now, 30)
        target = cornerPoint(near: mouse)
        greetOnArrive = true
    }

    private func leaveHidingPlace() {
        peekOut = false
        dodge = nil
        hide = nil
        slide = nil
        visit = nil
    }

    /// Points per second: across any screen in about a second and a half.
    private var chaseSpeed: CGFloat { max(1050, screen(for: pos).visible.width * 0.7) }

    /// The chase, tick by tick. He runs under the pointer, then stands there looking at it: close enough to be
    /// clicked, and still as long as it stays near (it has to reach him). He runs again once it is gone.
    private func runAfterYou(_ now: Double, _ dt: CGFloat) {
        guard var c = chase else { return }
        // Claude asks several things: he stays until you have answered the last one.
        c.since = max(c.since, stack.touchedAt)
        if clicked(since: c.since, now) { sendOff(now); return }
        // Under your finger or his menu, he holds still. Arrived, so does a card waiting for an answer: you are about
        // to click it. (On the run, it may sweep under the pointer: that stops nobody.)
        let pinned = mouseIsDown || menuUp
        let held = pinned || (c.caught && act != .walk && (bubbleHovered || !stack.answerFrames.isEmpty))
        if !held { c.left -= min(0.5, tickGap) }
        chase = c
        guard c.left > 0, !reduceMotion else {
            chase = nil
            if livesInNotch, hopIn(now) { return }
            nextActivity(now)                   // back to his corner first
            requestCheck("rentré dans son coin", after: 1)
            return
        }
        let asks = claudeMode == .waiting && !alertAcknowledged
        let spot = cursorSpot()
        if act == .walk {
            target = spot
            guard !pinned, step(to: spot, top: chaseSpeed, dt) else { return }
            if c.caught { start(asks ? .alert : .idle, now, .infinity); return }
            (c.left, c.caught) = (Self.heelTime, true)
            chase = c
            wave(now, UserDefaults.standard.bool(forKey: "chaseClicked") ? voice.greet.randomElement()! : txt.clickMe)
        } else if !c.caught || (!held && hypot(spot.x - pos.x, spot.y - pos.y) > Self.leash
                                && !spriteRect.insetBy(dx: -Self.leash, dy: -Self.leash).contains(mouse)) {
            start(.walk, now, .infinity)
            running = true
        } else if now > actEnd || (act != .wave && (act == .alert) != asks) {
            start(asks ? .alert : .idle, now, .infinity)
        }
    }

    /// A click anywhere, since he was called, sends him off as soon as the button goes down: the click itself is for what
    /// is under it. On him or on a bubble, only once it is released: he may be dragged, and a card's button must get its
    /// click. (The first instants don't count: a double click in his menu.)
    private func clicked(since start: Double, _ now: Double) -> Bool {
        func ago(_ a: CGEventType, _ b: CGEventType) -> Double {
            min(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: a),
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: b))
        }
        guard !mouseIsDown, !menuUp, ago(.leftMouseDown, .rightMouseDown) < now - start - 0.3 else { return false }
        guard bubbleHovered || spriteRect.insetBy(dx: -2, dy: -2).contains(mouse) else { return true }
        return NSEvent.pressedMouseButtons == 0 && ago(.leftMouseUp, .rightMouseUp) > 0.15
    }

    /// The chase is over: into the corner nearest to where he stands (roaming, he goes on with his stroll).
    private func sendOff(_ now: Double) {
        UserDefaults.standard.set(true, forKey: "chaseClicked")
        lastExcite = now
        chase = nil
        if notchCalls, hopIn(now) { return }
        chooseCorner()
        guard !wander else { nextActivity(now); return }
        leapIntoCorner(near: pos, on: screen(for: pos), now)
        start(.idle, now, 1.8)
    }

    /// What can't cut the chase short (Claude at work, a session over…): it waits, or goes without.
    private func afterChase(_ a: Act) -> Bool { chase != nil && ![.walk, .idle, .wave, .alert, .dragged].contains(a) }

    /// Asked for something else from his menu during the chase: he leaps back into his corner and does it there.
    private func dropChase(_ now: Double) {
        guard chase != nil else { return }
        chase = nil
        if livesInNotch, hopIn(now) { return }
        if !wander, let h = home { leap(to: h, now) }
    }

    /// Flies to `p` in an arc, fast then settling, as if pulled by a magnet (see `followThrow`). How long it takes.
    @discardableResult
    private func leap(to p: CGPoint, _ now: Double) -> Double {
        let d = hypot(p.x - pos.x, p.y - pos.y), flight = min(0.45, max(0.2, Double(d) / 1600))
        if d > 1 { slideTo(p, flight, now, easeOut: true) }
        return flight
    }

    /// Into the corner of `scr` nearest `p`, his from now on.
    private func leapIntoCorner(near p: CGPoint, on scr: NSScreen, _ now: Double) {
        setHome(cornerPoint(near: p, on: scr))
        requestCheck("posé dans son coin", after: leap(to: home ?? pos, now) + 0.6)
    }
    /// Picked in his settings ("haut-droite"…): that corner of the screen he is on, his from now on.
    func settle(_ corner: String) {
        guard !isDragging else { return }
        let now = CACurrentMediaTime(), scr = screen(for: pos)
        guard !inNotch else { leaveNotch(near: ScreenCorners.point(corner, on: scr)); return }
        leaveHidingPlace()
        chase = nil
        chooseCorner()
        leapIntoCorner(near: ScreenCorners.point(corner, on: scr), on: scr, now)
        if act != .alert { start(.idle, now, 1.8) }
    }

    /// The screen he lives on, and his corner there.
    var ownScreen: NSScreen { screen(for: inNotch ? pos : home ?? pos) }
    var corner: String? { inNotch ? nil : home.map { ScreenCorners.name(of: $0, on: screen(for: $0)) } }

    func dance() { fromMenu(startDance) }

    /// Asked for from the menu. Hiding past his edge, or faded in his corner, he would do it out of sight: he comes
    /// out into his corner first, and goes back in once it is over, if his corner is still taken (as after a hello).
    private func fromMenu(_ what: (Double) -> Void) {
        let now = CACurrentMediaTime()
        dropChase(now)
        if hiding, let h = hide {
            visit = (h, false)
            calledFrom = nil
            lastOver = now
            leaveHiding(now, greet: false)
        }
        what(now)
        if visit != nil { showUntil = min(actEnd, now + 15) }
    }

    /// As last told, for the lock screen.
    private var lastSessions: [BubbleModel] = []

    func updateSessions(_ models: [BubbleModel]) {
        lastSessions = models
        // Nobody can see them: kept for when the screen is back, as they are then (see `setUnseen`).
        if unseen { unseenSessions = models; lockScene?.hear(models); return }
        stack.newsTime = inNotch ? Self.notchNews : SessionBubble.newsTime
        lookInView(CACurrentMediaTime())
        stack.update(models)
        // A bubble that appears or changes state (finished, needs you): a glance its way.
        var states: [String: BubbleModel.State] = [:]
        for m in models where stack.order.contains(m.id) { states[m.id] = m.state }
        let changed = states.contains { bubbleStates[$0.key] != $0.value }
        bubbleStates = states
        if changed { glanceAt(bubblesAt.x, bubblesAt.y, CACurrentMediaTime()) }
    }

    /// Tiny in the notch, his bubbles put away: what a session has just finished says stays longer there.
    private static let notchNews: TimeInterval = 15

    /// Whether you have a session before your eyes. What it asks is there already: no card, no raised hand, until you go
    /// elsewhere. Looked at when one asks or finishes, then every 0.3 s while it has something to tell you.
    var inView: ((String) -> InView)?
    private var viewAt = 0.0, allInView = false

    private func lookInView(_ now: Double) {
        viewAt = now
        let waiting = lastSessions.filter { $0.state == .waiting }.map(\.id)
        let news = !inNotch ? [] : lastSessions.filter { $0.state != .waiting && $0.state != .working && (bubbleStates[$0.id] != $0.state || stack.tells($0.id)) }.map(\.id)
        var ids = Set((waiting + news).filter { inView?($0) == .yes })
        // The card under your pointer, or that you are writing on, stays.
        if stack.held || stack.typing { ids.subtract(Set(stack.waitingIDs).subtracting(stack.inView)) }
        stack.see(ids)
        let all = !waiting.isEmpty && ids.isSuperset(of: waiting)
        guard all != allInView else { return }
        allInView = all
        guard claudeMode == .waiting else { return }
        alertAcknowledged = all
        if all { if act == .alert { start(.idle, now, 2) } } else if act != .alert, act != .dragged, !movingAside { start(.alert, now, .infinity) }
    }

    /// New desktop. After a swipe he was already running: the slide is over, he brakes. Keyboard, Dock or
    /// Mission Control (no swipe): a few strides the way the desktops went; Pixel style: a short slide.
    func spaceChanged(_ c: SpaceWatcher.Change, test: Bool = false) {
        let tag = test ? "(test) " : "", now = CACurrentMediaTime()
        fixedSpace?.leaveDesktops(window)
        requestCheck("bureau", after: 0.3)      // the look also waits for his run to end
        lookBeside(after: 0.8)
        if isDragging { spaceReaction = tag + "aucune : Bip est tenu à la souris"; return }
        // Hidden past an edge (or faded in his corner): out of sight he stays, no run, no slide out of it.
        if hiding { spaceReaction = tag + "aucune : caché, il le reste pendant le changement de bureau"; return }
        if var r = deskRun, r.fingers || now - lastSwipeEnd < 1.5 {
            r.until = min(r.until, now)
            deskRun = r
            if !r.fingers { swipeLog["bureau_arrive_apres_lacher_s"] = ((now - lastSwipeEnd) * 100).rounded() / 100 }
            return
        }
        // Through Mission Control (three fingers up, then a desktop picked, or a switch while it opens):
        // he was looking up, not running; he just lowers his head once it closes.
        if lookUpTarget > 0.5 || vSwipe != nil || SpaceWatcher.missionControlShown() {
            spaceReaction = tag + "aucune course : changement par Mission Control (il regarde en haut)"
            if lookUpTarget > 0.5 { mcCheckAt = min(mcCheckAt, now) }
            return
        }
        if now - mcClosedAt < 1.5 {
            spaceReaction = tag + "aucune course : retour d'app plein écran à la fermeture de Mission Control"
            return
        }
        let dir: CGFloat = c.step.map { $0 > 0 ? 1 : -1 } ?? 0
        let way = dir > 0 ? "la droite" : dir < 0 ? "la gauche" : "toi (sens inconnu)"
        if reduceMotion {
            if dir != 0 { glance = (dir * 0.9, 0, now + 0.9) }
            spaceReaction = tag + "un regard vers \(way) (Réduire les animations)"
            return
        }
        if style == .threeD, bip3D != nil {
            var r = DeskRun()
            r.dir = dir; r.fingers = false; r.speed = 1; r.rate = 4.5; r.until = now + 0.3
            view.layer?.removeAnimation(forKey: "spaceSlide")
            deskRun = r
            spaceReaction = tag + "quelques foulées vers \(way) (changement sans swipe)"
        } else if dir != 0 {
            let d = slideAcross(-dir)
            spaceReaction = tag + "glissade de \(Int(d)) pt vers \(dir < 0 ? "la droite" : "la gauche") puis retour (0,6 s)"
        } else {
            hop(0.5)
            spaceReaction = tag + "petit saut (sens inconnu)"
        }
    }

    private func swiped(_ phase: SwipeTracker.Phase, _ progress: CGFloat, _ velocity: CGFloat, test: Bool = false) {
        let now = CACurrentMediaTime()
        guard style == .pixel || bip3D != nil, !isDragging else { return }
        if reduceMotion {       // only his eyes follow the desktops
            if phase == .changed, abs(progress) > 0.01 { glance = (progress > 0 ? 0.9 : -0.9, 0, now + 0.4) }
            return
        }
        switch phase {
        case .began:
            // Hiding: no running on the spot, it would carry him out past his edge (see `spaceChanged`).
            if hiding { return }
            // Several screens with desktops of their own: only a swipe on Bip's screen moves his.
            let mine = screen(for: anchor)
            if !test, NSScreen.screensHaveSeparateSpaces, NSScreen.screens.count > 1,
               let there = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }),
               there != mine { return }
            var r = deskRun ?? DeskRun()      // a swipe during the last slide: he just keeps going
            r.fingers = true; r.back = false; r.progress = progress; r.tickProgress = progress
            deskRun = r
            setTickRate(60)                   // calm, he may have been ticking slowly
            view.layer?.removeAnimation(forKey: "spaceSlide")
            swipeLog = ["debut": test ? "test" : "geste"]
        case .changed:
            guard var r = deskRun, r.fingers else { return }
            r.progress = progress
            if abs(progress) > 0.01, (progress > 0 ? 1 : -1) != r.dir {
                r.dir = progress > 0 ? 1 : -1
                r.edge = spaces.hasNeighbour(Int(r.dir)) == false
            }
            deskRun = r
        case .ended, .cancelled:
            guard var r = deskRun, r.fingers else { return }
            r.fingers = false
            r.progress = progress
            // Where macOS takes the slide from here: "ended" goes on to the next desktop (even a short
            // flick), "cancelled" slides back to the one he came from.
            r.back = phase == .cancelled && !r.edge && r.dir != 0
            if r.back { r.dir = -r.dir }        // the desktops slide back: so does he
            r.until = now + (r.edge ? 0 : r.back ? 0.35 : 0.9)
            deskRun = r
            lastSwipeEnd = now
            let way = r.dir > 0 ? "la droite" : "la gauche"
            spaceReaction = (test ? "(test) " : "") + (r.edge ? "course vers \(way) stoppée : pas de bureau de ce côté"
                : r.back ? "course, puis demi-tour : le bureau revient" : "course vers \(way) pendant le swipe")
            swipeLog["avancement_au_lacher"] = (progress * 100).rounded() / 100
            swipeLog["vitesse_au_lacher"] = (velocity * 100).rounded() / 100
            swipeLog["prevu"] = r.edge ? "bout de la rangée" : r.back ? "retour au même bureau" : "bureau suivant"
        }
    }

    private func swipedVertically(_ phase: SwipeTracker.Phase, _ progress: CGFloat, test: Bool = false) {
        guard style == .pixel || bip3D != nil else { return }
        switch phase {
        case .began:
            fixedSpace?.leaveDesktops(window)     // before Mission Control starts moving the desktops
            setTickRate(60)
            // Fingers up to close App Exposé: nothing to look up at.
            vSwipe = (lookUpTarget, lookUpTarget < 0.5 && !test && SpaceWatcher.missionControlShown())
            mcCheckAt = .infinity
        case .changed:
            guard let v = vSwipe, !v.ignore else { return }
            let amount = min(1, abs(progress) * 2.2)
            lookUpTarget = progress < 0 ? max(v.base, amount) : min(v.base, 1 - amount)
        case .ended, .cancelled:
            guard let v = vSwipe else { return }
            vSwipe = nil
            if v.ignore { return }
            lookUpTarget = phase == .cancelled ? v.base : progress < 0 ? 1 : 0
            // Then, while he looks up, a glance at the Dock's windows now and then: Mission Control may
            // also close with a click or Escape.
            if lookUpTarget > 0.5 { mcCheckAt = CACurrentMediaTime() + (test ? 2.5 : 0.7) }
        }
    }

    private func updateLookUp(_ now: Double, _ dt: Double) {
        if lookUpTarget > 0.5, vSwipe == nil, now >= mcCheckAt {
            mcCheckAt = now + 0.25
            if !SpaceWatcher.missionControlShown() { lookUpTarget = 0; mcCheckAt = .infinity }
        }
        lookUp += (lookUpTarget - lookUp) * CGFloat(min(1, dt * 14))
        if abs(lookUp - lookUpTarget) < 0.002 { lookUp = lookUpTarget }
    }

    /// For checking without a trackpad: three fingers up (Mission Control open for 2.5 s) or down.
    func testVerticalSwipe(up: Bool) {
        let sign: CGFloat = up ? -1 : 1
        swipedVertically(.began, 0, test: true)
        for i in 1...8 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03 * Double(i)) {
                self.swipedVertically(.changed, sign * 0.06 * CGFloat(i), test: true)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.27) { self.swipedVertically(.ended, sign * 0.48, test: true) }
    }

    /// For checking without a trackpad: a quick flick (fingers 0.12 s), the desktop arriving 0.35 s later.
    func testSwipe(_ dir: CGFloat) {
        swiped(.began, 0, 0, test: true)
        for i in 1...6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02 * Double(i)) {
                self.swiped(.changed, dir * 0.06 * CGFloat(i), 0, test: true)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { self.swiped(.ended, dir * 0.36, dir * 4, test: true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) {
            self.spaceChanged(SpaceWatcher.Change(step: dir > 0 ? 1 : -1), test: true)
        }
    }

    /// Each tick while it lasts: stride rate from how fast the desktops slide, then braking and turning
    /// back to you once the new desktop is there. The drift moves Bip's whole layer (3D view, shadow).
    private func updateDeskRun(_ now: Double, _ dt: Double) {
        guard var r = deskRun else { return }
        let dt = CGFloat(min(0.1, max(0.001, dt)))
        func approach(_ v: inout CGFloat, _ target: CGFloat, _ rate: CGFloat) { v += (target - v) * min(1, dt * rate) }
        if isDragging { r = DeskRun(); r.fingers = false }
        let going: Bool
        var rateT: CGFloat
        if r.fingers {
            approach(&r.speed, abs(r.progress - r.tickProgress) / dt, 10)
            r.tickProgress = r.progress
            going = true
            rateT = r.speed < 0.04 ? 0 : min(5.5, 2.8 + 2 * r.speed)     // fingers still: he stands ready
        } else {
            going = now < r.until               // macOS is finishing the slide on its own
            rateT = going ? 4.5 : 0
            approach(&r.speed, going ? 1.2 : 0, 6)
        }
        if r.edge { rateT = min(rateT, 2.5) }
        approach(&r.rate, rateT, rateT > r.rate ? 12 : 7)
        approach(&r.k, going || r.rate > 1.2 ? 1 : 0, 10)
        approach(&r.x, going ? r.dir * min(1, r.speed / 1.2) * 2.5 * unit * r.k : 0, 6)
        let done = !r.fingers && !going && r.k < 0.02 && abs(r.x) < 0.3
        deskRun = done ? nil : r
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer?.setAffineTransform(CGAffineTransform(translationX: done ? 0 : r.x, y: 0))
        CATransaction.commit()
    }

    /// Played by Core Animation on Bip's own layers (3D view, sprite, particles), not on the glass bubbles:
    /// no tick, no 3D frame, the window server just moves the image, at 60 fps at most.
    @discardableResult
    private func slideAcross(_ dir: CGFloat) -> CGFloat {
        let distance = (7.5 * unit).rounded()      // 60 pt at the default size
        guard let root = view.layer else { return distance }
        // A second swipe during the first: start from where he is, not from his spot.
        let from = (root.presentation()?.value(forKeyPath: "transform.translation.x") as? CGFloat) ?? 0
        let a = CAKeyframeAnimation(keyPath: "transform.translation.x")
        a.values = [from, dir * distance, 0]
        a.keyTimes = [0, 0.4, 1]
        a.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        a.duration = 0.6
        a.isAdditive = true
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        root.add(a, forKey: "spaceSlide")
        return distance
    }

    /// His spot is always one of the four corners of a screen: the one nearest `p`. `chosen` (by you: dropped,
    /// thrown, called): that corner and that screen become his, remembered; otherwise only for now.
    private func setHome(_ p: CGPoint, chosen: Bool = true) {
        let c = cornerPoint(near: p)
        home = c
        chase = nil
        dodge = nil
        hide = nil
        slide = nil
        visit = nil
        quietHide = false
        guard chosen else { return }
        let s = screen(for: c)
        corners.set(ScreenCorners.name(of: c, on: s), on: ScreenCorners.key(s))
        onHomeChanged?(c)
    }

    /// Screens plugged or unplugged. His own screen back: to his corner there. His screen gone: to the corner
    /// he last had on the main screen (bottom right if none), without forgetting his own.
    private func followScreens() {
        guard !wander, !inNotch, !isDragging, act != .dragged, let h = home, let main = NSScreen.screens.first else { return }
        // By their ids: macOS may hand out new screen objects after a change.
        let current = NSScreen.screens.first { $0.frame.contains(h) }.map(ScreenCorners.key)
        let to: NSScreen
        if let k = corners.own, k != current, let s = ScreenCorners.screen(k) { to = s }
        else if current == nil { to = main }
        else { return }
        let c = cornerPoint(near: ScreenCorners.point(corners.corners[ScreenCorners.key(to)] ?? "bas-droite", on: to), on: to)
        let now = CACurrentMediaTime()
        setHome(c, chosen: false)
        if act == .peek || act == .walk || act == .oops { start(.idle, now, 0.5) }
        pos = c
        hop(0.5)
        requestCheck("écran branché ou débranché", after: 0.8)
    }

    /// His display went away (seen by the loop, if no notice came): as in `followScreens`.
    private func screenGone() {
        guard let main = NSScreen.screens.first else { return }
        let name = wander ? "bas-droite" : corners.corners[ScreenCorners.key(main)] ?? "bas-droite"
        setHome(ScreenCorners.point(name, on: main), chosen: false)
        pos = home ?? pos
    }

    /// The corner of `scr` (by default the screen `p` is on) nearest `p`: wholly visible there, laptop
    /// and speech bubble included (see `cornerBounds`).
    private func cornerPoint(near p: CGPoint, on scr: NSScreen? = nil) -> CGPoint {
        let vf = (scr ?? screen(for: p)).visible, b = cornerBounds(vf)
        guard b.maxX > b.minX, b.maxY > b.minY else { return clamp(p, vf) }
        return CGPoint(x: p.x < vf.midX ? b.minX : b.maxX, y: p.y < vf.midY ? b.minY : b.maxY)
    }

    /// His corner moves with the screen's visible area (Dock, resolution) and with his size: back onto it.
    private func resnapHome() {
        guard !inNotch, let h = home else { return }
        let c = cornerPoint(near: h)
        home = c
        guard hypot(c.x - h.x, c.y - h.y) > 0.5, !wander, !isDragging, act != .dragged, chase == nil else { return }
        if hide != nil {
            hide?.door = c
            dodge = c
        } else if act != .walk {
            dodge = nil
            slide = nil
            pos = c
        }
        requestCheck("taille ou écran", after: 0.6)
    }

    /// Where he looks to see his bubbles: up, gathered over his head; on their side, in a column.
    private var bubblesAt: (x: CGFloat, y: CGFloat) {
        inNotch ? (bubbleSide * 0.3, 0.9) : stack.gathered ? (bubbleSide * 0.35, -0.9) : (bubbleSide * 0.9, roomBelow ? 0.3 : -0.3)
    }

    /// In a top corner (or hanging from the top edge) his bubbles have their room below him, not above.
    private var roomBelow: Bool {
        if hanging || inNotch { return true }
        guard !wander, let h = home else { return false }
        return h.y > screen(for: h).visible.midY
    }

    private var cornerName: String {
        guard let h = home else { return "?" }
        let vf = screen(for: h).visible
        return (h.y < vf.midY ? "en bas" : "en haut") + (h.x < vf.midX ? " à gauche" : " à droite")
    }
    func code() { fromMenu(startCode) }
    func saySomething() { fromMenu(chatter) }
    /// A message from the app (Claude Code to connect, connected…), with a little hop. False if he doesn't talk.
    @discardableResult
    func tell(_ text: String, _ duration: Double) -> Bool {
        guard bubblesEnabled else { return false }
        say(text, duration)
        hop(0.5)
        return true
    }
    /// The first hello after the installer: a wave, with a word.
    func greet(_ text: String?) {
        guard act != .dragged, !hiding else { return }
        wave(CACurrentMediaTime(), bubblesEnabled ? text : nil)
    }

    /// Asleep, in his corner or where he hides: the menu offers to wake him.
    var napping: Bool { act == .sleep || hideNap }

    func toggleSleep() {
        let now = CACurrentMediaTime()
        if hiding {                     // he naps where he is, his corner is taken
            let nap = !hideNap
            hideNap = nap
            napAsked = nap
            return
        }
        dropChase(now)
        if act == .sleep { wakeUp(now) } else { startSleep(now, long: true) }
    }

    // MARK: - In the notch

    /// For his menu and his settings: is there one to live in?
    var hasNotch: Bool { (notch ?? NotchSpot.find()) != nil }

    /// From his menu or his settings: he is teleported into the notch.
    func goToNotch() { teleport(into: true) }

    /// And out of it, to the corner nearest `near` (his own by default).
    func leaveNotch(near: CGPoint? = nil) { teleport(into: false, near: near) }

    private func teleport(into: Bool, near: CGPoint? = nil) {
        guard beam == nil, leapIn == nil, !isDragging, into != inNotch, !into || notch != nil else { return }
        let now = CACurrentMediaTime()
        closeTeam()
        let unseenThere = hiding || (inNotch && stand.who != .him)      // past his edge, faded or behind the notch: nothing of him to take away
        chase = nil
        growing = nil
        shrink = 1
        leaveHidingPlace()
        bubble = nil
        jumpH = 0; jumpV = 0
        hopPrep = nil
        start(act == .alert ? .alert : .idle, now, act == .alert ? .infinity : 1.2)
        beam = Beam(into: into, near: near, since: now)
        updateLevel()
        if reduceMotion || unseenThere { arriveByBeam(now) }
        lastMoving = now
        setTickRate(60)
    }

    /// While his picture stands for him, he is not drawn himself. (Two frames together: none without him.)
    private func gone(_ now: Double) -> Bool {
        guard let b = beam else { return false }
        return b.phase == .arriving || (b.phase == .leaving && now - b.since > 0.03)
    }

    /// Him as he is on the screen, for his teleport.
    private func picture() -> Teleport.Still? {
        let feet = CGPoint(x: window.frame.minX + (view.bounds.width / 2).rounded(), y: window.frame.minY + areaY + feetPad)
        if let b = bip3D { return b.picture(feet: feet, area: areaSize, feetPad: feetPad, unit: unit) }
        let f = CGRect(x: feet.x - 7 * unit, y: feet.y, width: 14 * unit, height: 10 * unit)
        return spriteImage(pixelPose).flatMap { Teleport.Still($0, frame: f, feet: feet, unit: unit, build: build) }
    }

    private func play(arriving: Bool) {
        guard let p = picture() else { return }
        let w = Teleport.play(p, arriving: arriving, level: NSWindow.Level(rawValue: NotchEar.level.rawValue + 1))
        w.orderFrontRegardless()
        fixedSpace?.insert(w)
        beam?.stage = w
    }

    /// Each tick: his teleport, his hop into the notch, his size on the way out. True if it changed where he lives.
    @discardableResult
    private func updateNotch(_ now: Double) -> Bool {
        if let g = growing {
            let k = CGFloat(min(1, (now - g.start) / 0.32))
            shrink = g.from + (1 - g.from) * k * (2 - k)
            if k >= 1 { growing = nil }
        }
        if let l = leapIn, let n = notch {
            // On from your hand at its speed, slowing down to land (a cubic curve: no jolt as you let go, none on arrival),
            // and a bump that leaves and lands flat.
            let k = CGFloat(min(1, (now - l.start) / l.span)), e = k * k * (3 - 2 * k), to = n.feet(build)
            let a = 2 * k * k * k - 3 * k * k + 1, b = k * k * k - 2 * k * k + k, bump = 16 * k * k * (1 - k) * (1 - k) * l.arc
            pos = CGPoint(x: a * l.from.x + b * l.push.x + (1 - a) * to.x, y: a * l.from.y + b * l.push.y + (1 - a) * to.y + bump)
            shrink = l.shrink + (n.unit(build) / size - l.shrink) * e
            if let t = view.debugTag {          // there is no room for it up there: it goes on the way
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                t.opacity = Float(1 - e)
                CATransaction.commit()
            }
            guard k >= 1 else { return false }
            leapIn = nil
            settleInNotch()
            landBlow = reduceMotion ? 0 : 1
            return true
        }
        guard let b = beam else { return false }
        let t = now - b.since
        switch b.phase {
        case .squash:
            guard t >= Teleport.squash else { return false }
            play(arriving: false)
            beam?.go(.leaving, now)
        case .leaving:
            if b.into, t > Teleport.sweep - 0.06 { openEar() }
            guard t >= Teleport.sweep + 0.06 else { return false }
            let was = b.stage           // its flash goes on a moment after he is away
            DispatchQueue.main.asyncAfter(deadline: .now() + Teleport.leaving - t + 0.05) { was?.orderOut(nil) }
            arriveByBeam(now)
        case .arriving:
            if t >= Teleport.arriving { beam?.go(.there, now) }
        case .there:
            guard t > 0.04 else { return false }
            b.stage?.orderOut(nil)
            beam = nil
            return true
        }
        return false
    }

    /// At the other end: in his place already, and drawn by the light.
    private func arriveByBeam(_ now: Double) {
        guard let b = beam else { return }
        if b.into { settleInNotch() } else {
            inNotch = false
            livesInNotch = false
            ear.close(animated: !reduceMotion)
            relayout()
            if let p = b.near { setHome(p) } else if let h = home { home = cornerPoint(near: NSScreen.screens.contains { $0.frame.contains(h) } ? h : pos) }
            pos = home ?? pos
            placeWindow()
            requestCheck("sorti de l'encoche", after: 1)
        }
        guard !reduceMotion else { beam = nil; updateLevel(); return }
        updatePose(now, 1)
        update3D(now)
        beam?.stage = nil
        play(arriving: true)
        beam?.go(.arriving, CACurrentMediaTime())
    }

    private func settleInNotch() {
        guard notch != nil else { return }
        chase = nil
        dodge = nil; hide = nil; slide = nil; visit = nil
        jumpH = 0; jumpV = 0
        growing = nil
        inNotch = true
        livesInNotch = true
        standAlone()
        updateScrollWatch()
        relayout(shrink: 1)
        updateLevel()
        lookBeside(after: 0.5)
        hearLimits()
    }

    /// Let go near it (`speed`: how fast your hand was going), or sent there: he hops in, getting smaller on the way.
    /// False where there is none.
    @discardableResult
    private func hopIn(_ now: Double, speed: CGPoint = .zero) -> Bool {
        guard let n = notch, !inNotch, beam == nil else { return false }
        leaveHidingPlace()
        growing = nil
        openEar()
        bubble = nil                    // what he was saying in your hand stays there: up there he is alone
        if act != .alert { start(.idle, now, 1.8) }
        guard !reduceMotion else { settleInNotch(); return true }
        jumpH = 0; jumpV = 0
        let to = n.feet(build), d = CGPoint(x: to.x - pos.x, y: to.y - pos.y), far = max(1, hypot(d.x, d.y))
        // Only what your hand gave him towards the notch, and never so much that he would go past it: thrown hard, he
        // gets there sooner, at your hand's speed (with the time a gentle drop takes, he braked hard as you let go).
        let along = max(0, (speed.x * d.x + speed.y * d.y) / far)
        let span = min(0.2 + min(0.16, Double(far) / 600), max(0.12, Double(2.5 * far / max(1, along))))
        let towards = min(2.5 * far, along * CGFloat(span))
        let end = n.unit(build) / size, head = build.head * unit * max(shrink, end)
        let room = screen(for: to).frame.maxY - 1 - max(pos.y, to.y) - head        // his head never past the top of the screen
        leapIn = (pos, shrink, now, CGPoint(x: d.x / far * towards, y: d.y / far * towards), span, max(0, min(14, far / 4, room)))
        updateLevel()
        return true
    }

    /// Himself in his place, at once: he arrives there, or leaves.
    private func standAlone() {
        stand.who = .him
        swap = nil
        guest.leave()
    }

    /// Out of it on his own feet (called, or in your hand): where he is, and back to his size (`running`: by himself).
    private func stepOut(_ now: Double, running: Bool = true) {
        guard inNotch else { return }
        closeTeam()
        let small = unit / size, at = pos
        inNotch = false
        standAlone()
        relayout(shrink: small, at: at)
        if running {
            growing = (small, now)
            ear.close(animated: !reduceMotion)
        }
        placeWindow()
        updateScrollWatch()
        updateLevel()
    }

    /// A corner chosen for him while the notch was there to choose: it is his home no more. (Its screen unplugged, it
    /// stays his, for when it is back.)
    private func chooseCorner() { if notch != nil { livesInNotch = false } }

    private func openEar() {
        guard let n = notch else { return }
        let w = earRect.width
        guard w > 0 else { ear.close(animated: !reduceMotion && begun); return }
        ear.open(n, w, animated: !reduceMotion && begun)
        ear.window.alphaValue = winAlpha
        updateLevel()
    }
    /// The black beside the notch, around whoever stands there.
    private var earRect: NSRect { notch?.ear(standing, marks: ear.marks.width) ?? .zero }
    /// Whoever stands there, for how much room he takes.
    private var standing: Build? { stand.who == .nobody ? nil : stand.guest?.build ?? build }

    /// The stand as it must be: the side that is free, and on it the one whose session asks, until it is answered.
    private func wantedStand() -> Stand {
        var want = notchSide == .auto ? freeSide ?? stand : Stand(side: notchSide == .left ? -1 : 1)
        if want.guest != nil { want.who = .him }
        guard let id = stack.waitingIDs.first else { return want }
        want.side = stand.side                  // (the side waits for your answer)
        if stand.who == .nobody { want.who = .nobody } else if style == .threeD, let h = cast.roles[id], h != wantedHero { want.who = .guest(h) } else { want.who = .him }
        return want
    }

    /// He takes his place at `out` (0: behind the notch), or the one who stands there for him.
    private func standAt(_ out: CGFloat) {
        guard let n = notch else { return }
        pos = n.feet(standing ?? build, out: stand.who == .nobody ? 0 : out)
    }

    // The limits of your plan, told before they stop Claude (see `LimitNews`): under the notch, then a ring in his ear.
    var limitAlerts = UserDefaults.standard.object(forKey: "limitAlerts") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(limitAlerts, forKey: "limitAlerts")
            limitsAt = 0
            if limitAlerts { hearLimits() } else { toTell = [] }
        }
    }
    private let tongue = NotchTongue()
    private var limitNews = LimitNews.saved { didSet { if limitNews != oldValue { limitNews.save() } } }
    private var toTell: [ClaudeUsage.Limit] = [], telling: ClaudeUsage.Limit?, tongueUntil = 0.0, limitsAt = 0.0, forgetAt = 0.0

    private func hearLimits() {
        guard inNotch, limitAlerts else { return }
        toTell += limitNews.hear(ClaudeUsage.shared.fresh)
    }

    /// Each tick: Claude Code is asked every 10 min at most, and only while a session works (a quarter of a second of
    /// processor, no tokens). What there is to tell waits until you can see it.
    private func updateLimits(_ now: Double) {
        guard inNotch, limitAlerts, let n = notch else {
            tongue.close(animated: false)
            telling = nil
            tongueUntil = min(tongueUntil, now)
            return
        }
        if now >= limitsAt, stack.order.contains(where: { stack.model($0)?.state == .working }) {
            limitsAt = now + 600
            ClaudeUsage.shared.refresh {}
        }
        if now >= forgetAt {                    // started over: no ring any more, Claude at work or not
            forgetAt = now + 5
            limitNews.forget()
        }
        let busy = opened != nil || beam != nil || leapIn != nil || isDragging || unseen || filmAway || menuUp
        if tongue.isOpen {
            guard busy || now > tongueUntil else { return }
            tongue.close(animated: !reduceMotion)
            if let l = telling, tongueUntil - now > NotchTongue.stay - 2.5 { toTell.insert(l, at: 0) }      // (no time to read it: again, later)
            telling = nil
            tongueUntil = min(tongueUntil, now)
        } else if !busy, stack.isHidden, now > tongueUntil + 0.5, !toTell.isEmpty {
            let l = toTell.removeFirst()
            telling = l
            tongueUntil = now + NotchTongue.stay
            tongue.say(l, under: n, animated: !reduceMotion)
            fixedSpace?.insert(tongue.window)
        }
    }

    /// A dot for each session, in the order of the team: with one session alone, he says it himself, unless he is behind
    /// the notch.
    private func updateMarks() {
        let scenes = cast.order.compactMap { stack.model($0).map { TeamArt.Scene($0.state) } }
        let m = EarMarks(dots: scenes.count > (stand.who == .him ? 1 : 0) ? scenes : [], ring: limitAlerts ? limitNews.fullest : nil)
        guard m != ear.marks else { return }
        let wide = m.width != ear.marks.width
        ear.show(m, animated: !reduceMotion)
        if wide { openEar() }
    }

    /// The menus or the icons beside the notch may be others: a look at them, a moment later.
    private func lookBeside(after delay: Double) {
        guard notchSide == .auto else { return }
        lookBesideAt = CACurrentMediaTime() + delay
    }

    /// Each tick, in the notch: at the side where he covers nothing, or behind it if there is none; and when a session asks
    /// for you, its own character takes his place. Nothing moves while it is open, nor from side to side under your pointer.
    private func updateStand(_ now: Double) {
        guard inNotch, let n = notch, beam == nil, leapIn == nil, !isDragging, !unseen else { endPeekaboo(place: false); return }
        if opened == nil { cast.update(stack.order, lead: wantedHero, held: false) }
        updateMarks()
        if now >= lookBesideAt, swap == nil, opened == nil, let s = NSScreen.screens.first(where: { $0.frame.intersects(n.notch) }) {
            lookBesideAt = .infinity
            let need = n.ear(build, marks: max(ear.marks.width, EarMarks(dots: [.work]).width)).width         // (with its dots, there or not)
            MenuBarRoom.look(s, n.notch, need: need) { [weak self] free in
                guard let self, self.notchSide == .auto, let free else { return }       // (no menu bar: nothing to cover)
                self.freeSeen = free
                // At the right if it is free. Otherwise at the left, unless there are menus there too.
                self.freeSide = free.right >= need ? Stand(side: 1) : free.left.map { $0 >= need } ?? true ? Stand(side: -1) : Stand(side: self.stand.side, who: .nobody)
            }
        }
        if peekaboo != nil || mayPeekaboo(now) { playPeekaboo(now); return }
        if swap == nil {
            let want = wantedStand(), relay = want.side == stand.side && want.who != .nobody && stand.who != .nobody
            guard want != stand, opened == nil, !menuUp, !mouseIsDown,
                  relay || !spriteRect.union(n.notch).insetBy(dx: -30, dy: -20).contains(mouse) else { return }
            swap = (want, now, true)
            if want.side != stand.side { ear.close(animated: !reduceMotion) }
        }
        guard let s = swap else { return }
        if s.leaving {
            let k = reduceMotion || stand.who == .nobody ? 1 : CGFloat(min(1, (now - s.start) / 0.2))
            standAt(1 - k * k)
            guard k >= 1 else { return }
            comeOutOfNotch(s.to, now)
        } else {
            let k = reduceMotion || stand.who == .nobody ? 1 : CGFloat(min(1, (now - s.start) / 0.32)), b = k - 1
            standAt(1 + 2.1 * b * b * b + 1.1 * b * b)          // a little too far, then back
            if k >= 1 { swap = nil }
        }
    }

    /// The place is free: `to` comes out from behind the notch.
    private func comeOutOfNotch(_ to: Stand, _ now: Double) {
        stand = to
        notch?.side = to.side
        swap = (to, now, false)
        standAt(0)
        openEar()
        if let h = to.guest, let n = notch {
            guestSince = now
            guest.raise(h, unit: n.unit(h.build), feet: CGPoint(x: (container.bounds.width / 2).rounded(), y: areaY + feetPad), moving: !reduceMotion)
            forgetTeam()
        } else { guest.leave() }
    }

    /// Time for hide-and-seek: at rest, every 3 to 6 minutes, with you at the Mac but your pointer away, nothing asking for
    /// you, and the other side free of menus (or unknown: no screen recording permission).
    private func mayPeekaboo(_ now: Double) -> Bool {
        guard now >= nextPeekaboo, let n = notch else { return false }
        let other: CGFloat = -stand.side, need = n.ear(build, marks: ear.marks.width).width
        let free = freeSeen.map { other > 0 ? $0.right >= need : $0.left.map { $0 >= need } ?? true } ?? true
        let calm = [.idle, .look, .think].contains(act) && feeling == nil && swap == nil && opened == nil && knocking == nil && stand == wantedStand() && stand.who == .him
            && stack.waitingIDs.isEmpty && stack.isHidden && !reduceMotion && !dozing && !menuUp && !mouseIsDown && !filmAway
            && userIdle(now) < 60 && !spriteRect.union(n.notch).insetBy(dx: -160, dy: -80).contains(mouse)
        guard calm, free else {
            nextPeekaboo = now + 20             // another try soon
            return false
        }
        nextPeekaboo = now + .random(in: 180...360)
        peekaboo = (.hide, now, stand.side)
        ear.close(animated: true)
        start(.idle, now, 4)
        return true
    }

    /// Each tick of hide-and-seek: where he is, and his black beside the notch.
    private func playPeekaboo(_ now: Double) {
        guard var p = peekaboo else { return }
        let lasts: [Peekaboo: Double] = [.hide: 0.3, .cross: 0.22, .peek: 1.75, .back: 0.24, .home: 0.18, .out: 0.34]
        let t = now - p.start, k = CGFloat(min(1, t / lasts[p.phase]!))
        func next(_ to: Peekaboo) { p = (to, now, p.home); peekaboo = p }
        switch p.phase {
        case .hide:
            standAt(1 - k * k)
            if k >= 1 { next(.cross); notch?.side = -p.home }
        case .cross:
            standAt(0)
            if k >= 1 { next(.peek); openEar() }
        case .peek:
            // Out a little more than half, in 0.3 s; a moment of surprise; then happy, a wave; and back in.
            let o = CGFloat(min(1, t / 0.3)), e = 1 - (1 - o) * (1 - o)
            standAt(0.6 * e)
            if t >= 0.5, act != .wave, t < 1.4 { start(.wave, now, 1.3) }
            if k >= 1 { next(.back); ear.close(animated: true); start(.idle, now, 2) }
        case .back:
            standAt(0.6 * (1 - k * k))
            if k >= 1 { next(.home); notch?.side = p.home }
        case .home:
            standAt(0)
            if k >= 1 { next(.out); openEar() }
        case .out:
            let b = k - 1
            standAt(1 + 2.1 * b * b * b + 1.1 * b * b)          // a little too far, then back, as when he changes side
            if k >= 1 { peekaboo = nil; standAt(1) }
        }
    }

    /// Hide-and-seek stopped short: at home at once (the notch opens from there), or only his side back (he is taken, he
    /// leaves the notch).
    private func endPeekaboo(place: Bool = true) {
        guard let p = peekaboo else { return }
        peekaboo = nil
        notch?.side = p.home
        if act == .wave { start(.idle, CACurrentMediaTime(), 1) }
        guard place else { return }
        standAt(1)
        openEar()
    }

    /// Their pictures (2 MB each) stay a minute, for next time.
    private func forgetTeam() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in if let self, self.opened == nil, self.stand.guest == nil { TeamArt.forget() } }
    }

    /// A click while he is at your heels, at the top of the screen, around its middle: he goes into the notch.
    private var notchCalls: Bool {
        guard let n = notch, let f = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: n.notch.midX, y: n.notch.midY)) })?.frame,
              f.contains(mouse) else { return false }
        return abs(mouse.x - n.notch.midX) < f.width * 0.17 && mouse.y > f.maxY - f.height * 0.3
    }

    /// Screens came or went: the notch with them, or back with them.
    private func followNotch() {
        closeTeam(animated: false)
        notch = NotchSpot.find()
        notch?.side = stand.side
        freeSide = nil
        if notch == nil {                       // gone while he was on his way there
            beam?.stage?.orderOut(nil)
            beam = nil
            leapIn = nil
            shrink = 1
            ear.close(animated: false)
        }
        guard beam == nil, leapIn == nil, !isDragging, chase == nil else { return }
        if inNotch, notch == nil {
            inNotch = false                     // (still his home: for when it is back)
            relayout()
            pos = home ?? pos
        } else if inNotch || (livesInNotch && notch != nil) {
            settleInNotch()
        }
        updateLevel()
    }

    // MARK: - The notch opened

    /// Each tick, in the notch: it opens under your pointer, with the whole team, or by itself for a question, with the one
    /// who asks it; and closes once you have gone. `fast`: the pointer is passing by.
    private func updateTeam(_ now: Double, _ m: CGPoint, pressed: Bool, fast: Bool) {
        team.tidy(held: mouseIsDown || isDragging)
        guard inNotch, let n = notch, beam == nil, leapIn == nil, !isDragging, !unseen, !filmAway else { closeTeam(); return }
        let asks = stack.waitingIDs
        if asks.isEmpty { asked = nil }
        let inside = opened != nil && team.frame.insetBy(dx: -3, dy: -3).contains(m)
        if opened == nil {
            let at = spriteRect.union(n.notch).insetBy(dx: -2, dy: -2).contains(m)
            if !at { shut = false }
            knocking = at && !shut && !pressed && !mouseIsDown && !menuUp ? knocking ?? now : nil
            if let k = knocking, now - k > 0.15 {
                endPeekaboo()
                opened = Opened(all: true, since: now, inside: now)
                ClaudeUsage.shared.refresh {}
                // Asleep in his ear: your pointer came to see him. He wakes up in the opened notch, where you see it; and
                // here too, quietly, to be awake once it closes.
                if act == .sleep || act == .stretch {
                    opened?.nap = act == .sleep ? .asleep : .waking
                    if act == .sleep { start(.idle, now, 3) }
                }
            } else if !asks.isEmpty, !menuUp, mayDrop(asks, now), swap == nil, peekaboo == nil, stand == wantedStand(), stand.guest == nil || now - guestSince > 0.6 {      // (time to see who comes)
                opened = Opened(all: false, since: now, inside: now, slow: 1.6)
            } else { return }
            knocking = nil
            bubble = nil
            team.window.level = NSWindow.Level(rawValue: NotchEar.level.rawValue - 1)
        }
        guard var o = opened else { return }
        if inside || menuUp || stack.typing { o.inside = now }
        if now - o.inside > 0.35 {
            guard !asks.isEmpty, !o.all || mayDrop(asks, now) else { closeTeam(); return }
            o.all = false
        }
        // The one who asks, alone: the pointer on him, or beside his card, brings the others.
        o.off = inside && !o.all && !bubbleHovered && !fast && !stack.typing ? o.off ?? now : nil
        if let t = o.off, now - t > 0.3 { o.all = true; o.off = nil; ClaudeUsage.shared.refresh {} }

        cast.update(stack.order, lead: wantedHero, held: inside)
        if let c = o.chosen, !cast.order.contains(c) { o.chosen = nil }
        // A question is shown at once, unless you are reading something else.
        if let first = asks.first, !inside, !stack.typing, !asks.contains(o.chosen ?? "") { o.chosen = first }
        if o.chosen == nil { o.chosen = asks.first ?? cast.order.first { stack.inView.contains($0) && stack.model($0)?.state == .waiting } ?? cast.order.first }
        // On another one for a moment: not on your way from him to his card, across the others.
        if o.all, inside, !stack.typing, let c = team.cell(at: m), c != o.chosen, cast.order.contains(c) {
            if o.aim?.id != c || fast { o.aim = (c, now) }
            if let a = o.aim, now - a.since > 0.1 { o.chosen = c; o.aim = nil }
        } else { o.aim = nil }
        opened = o
    }

    /// Not in the middle of your sentence: it waits for a pause in your typing, 10 s at most. Nor over the very session that
    /// asks, if you may have its question before your eyes: until you go to another app, 30 s at most. Meanwhile his hand is
    /// up and its dot red, and your pointer opens it at once.
    private func mayDrop(_ asks: [String], _ now: Double) -> Bool {
        var a = asked ?? ([], now, -1, false)
        if asks.contains(where: { !a.ids.contains($0) }) {
            a = (asks, now, -1, false)
            cachedIdle.at = -1                  // the keyboard is read again: you may have just begun to type
        }
        if now - a.seenAt > 0.25 { (a.seenAt, a.seen) = (now, asks.allSatisfy { (inView?($0) ?? .no) != .no }) }
        asked = a
        return !(now - a.since < 10 && keyIdle(now) < 1.5 || now - a.since < 30 && a.seen)
    }

    /// Where its card goes, in his window. (Before the card is laid out: its own height changes nothing to it.)
    private func placeCard() {
        guard let o = opened, let n = notch else { stack.rejoin(); return }
        let p = teamPlan(o, n, card: 0), at = p.card ?? .zero
        stack.stand(o.chosen, at: NSPoint(x: (n.notch.midX - p.size.width / 2 + at.x - window.frame.minX).rounded(), y: (n.notch.maxY - at.y - window.frame.minY).rounded()))
    }

    private func teamPlan(_ o: Opened, _ n: NotchSpot, card: CGFloat?) -> TeamPlan {
        TeamPlan(cast.order.isEmpty ? [""] : cast.order, chosen: o.chosen, all: o.all, strip: n.notch.height,
                 card: o.chosen == nil ? nil : card, gauges: o.all ? figures(o.chosen).count : 0)
    }

    /// The limits of your plan, then how full the context of that session is.
    private func figures(_ id: String?) -> [TeamGauge.Figure] {
        var all = ClaudeUsage.shared.limits.prefix(3).map { l -> TeamGauge.Figure in
            let name: String
            switch l.kind {
            case .session: name = txt.limitSessionShort
            case .week: name = txt.limitWeekRing
            case .model(let m): name = m
            }
            return .init(name: name, value: "\(l.percent)", share: Double(l.percent) / 100, percent: l.percent)
        }
        if let id {
            let now = CACurrentMediaTime()
            if context?.id != id || now - (context?.at ?? 0) > 5 { context = (id, now, contextOf?(id)) }
            if let t = context?.tokens { all.append(.init(name: txt.contextShort, value: ClaudeLink.short(tokens: t), share: nil, percent: 0)) }
        }
        return all
    }

    /// The black and the team, around the card as it is now.
    private func showTeam(_ now: Double) {
        guard let o = opened, let n = notch else { return }
        let p = teamPlan(o, n, card: stack.soloSize.height), pixel = style == .pixel
        let members = cast.order.isEmpty ? [TeamMember(alone: wantedHero, pixel: pixel, nap: reduceMotion ? .awake : o.nap, roams: !reduceMotion)]
            : cast.order.compactMap { id in stack.model(id).map { TeamMember($0, cast.roles[id] ?? wantedHero, pixel: pixel) } }
        let first = members.first { $0.hero == (stand.guest ?? wantedHero) && p.cells[$0.id] != nil }, b = standing ?? build
        team.show(n, ear: earRect.width, p, members, chosen: o.chosen, extra: stack.extra, o.all ? figures(o.chosen) : [],
                  lead: first.map { ($0.id, n.feet(b, out: stand.who == .nobody ? 0 : 1), n.unit(b) / TeamArt.unit) }, slow: o.slow, animated: !reduceMotion)
        if let s = fixedSpace, !menuUp, !s.contains(team.window) { s.insert(team.window) }
        let on = team.frame.contains(mouse) && o.all ? team.cell(at: mouse) : nil
        for (id, c) in team.cells {
            c.light(o.all && (id == o.chosen || id == on), dim: o.all && members.count > 1 && id != o.chosen && id != on)
            // Only he moves, under your pointer or waiting for you: a few seconds, if you are not there.
            let waits = c.member?.scene == .wait
            c.play(!reduceMotion && (id == on || (id == o.chosen && (waits || on == nil && o.all))), during: waits ? 8 : 30)
        }
        let mine = team.frame.contains(mouse) && !bubbleHovered
        if team.window.ignoresMouseEvents == mine { team.window.ignoresMouseEvents = !mine }
        // Alone, he walks to under your pointer, wherever it is across the notch.
        if let c = team.cells[""], let w = c.window {
            let f = team.frame.insetBy(dx: -40, dy: -40)
            let aim = f.contains(mouse) ? c.convert(w.convertPoint(fromScreen: mouse), from: nil).x : nil
            teamWalks = c.roam(aim: aim, now: now, dt: now - teamTick)
        } else { teamWalks = false }
        teamTick = now
    }
    private var teamTick = 0.0

    private func closeTeam(animated: Bool = true, held: Bool = false) {
        knocking = nil
        guard opened != nil else { return }
        opened = nil
        stack.rejoin()
        stack.isHidden = true
        bubblesUntil = 0
        bubbleHovered = false
        // The one who had taken his place went in with the others: he comes back himself.
        if stand.guest != nil { comeOutOfNotch(Stand(side: stand.side), CACurrentMediaTime()) }
        team.close(ear: earRect.width, animated: animated && !reduceMotion, held: held)
        teamWalks = false
        lastMoving = CACurrentMediaTime()
        lastSig = nil
        forgetTeam()
    }

    /// A click on one of them opens his session; on him alone, he waves.
    private func teamClicked(_ id: String) {
        if !id.isEmpty { onSessionClick?(id) } else if !reduceMotion { team.cells[id]?.wave() }
    }

    /// Taken by hand out of the opened notch, as from beside it: himself only.
    private func takeOut(_ id: String, _ e: NSEvent) -> Bool {
        guard inNotch, cast.order.isEmpty || cast.roles[id] == wantedHero else { return false }
        let black = team.frame
        closeTeam(held: true)
        mouseDown(e)
        takenFrom = black
        dragOffset = CGPoint(x: 0, y: -build.head * 0.5 * unit)
        dragStart = CGPoint(x: dragStart.x - TeamCell.grip - 1, y: dragStart.y)         // (it has begun already)
        mouseDragged(e)
        return true
    }

    private func applyShrink() {
        guard let root = view.layer else { return }
        // Around his feet. A sublayer transform works from the layer's anchor point, which AppKit puts at the bottom left
        // corner of a view's layer: around there, he slid off towards that corner of his wide window, out of the screen.
        let a = root.anchorPoint, b = root.bounds
        let feet = CGPoint(x: b.width * (0.5 - a.x), y: areaY + feetPad - b.height * a.y)
        var t = CATransform3DIdentity
        t.m11 = shrink; t.m22 = shrink
        t.m41 = feet.x * (1 - shrink); t.m42 = feet.y * (1 - shrink)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.sublayerTransform = shrink == 1 ? CATransform3DIdentity : t
        CATransaction.commit()
    }

    /// For `GET /state`.
    var notchState: [String: Any] {
        ["encoche": notch.map { "\(Int($0.notch.width)) × \(Int($0.notch.height)) pt" } ?? "aucune sur ces écrans", "dedans": inNotch, "chez_lui": livesInNotch,
         "oreille_pt": ear.isOpen ? Int(spriteRect.width) : 0, "cote": stand.side > 0 ? "droite" : "gauche",
         "cachecache": peekaboo?.phase.rawValue ?? "", "cote_oreille": (notch?.side ?? 1) > 0 ? "droite" : "gauche", "cote_choisi": notchSide.rawValue,
         "debout": !inNotch ? "" : stand.who == .nobody ? "personne" : stand.guest?.rawValue ?? wantedHero.rawValue, "derriere": inNotch && stand.who == .nobody, "change": swap != nil || lookBesideAt < .infinity, "place_libre_pt": freeSeen.map { ["droite": Double($0.right), "gauche": $0.left.map(Double.init) ?? -1] } ?? [:],
         "languette": tongue.saying, "anneau": ear.isOpen ? ear.marks.ring ?? 0 : 0, "points": ear.isOpen ? ear.marks.dots.map(\.rawValue) : [], "attend_une_pause": opened == nil && asked != nil, "ecran": NotchSpot.described ?? "", "pas_de_grille_pt": Double(unit), "en_route": beam != nil ? "téléportation" : leapIn != nil ? "d'un bond" : "non",
         "ouverte": opened.map { $0.all ? "toute l'équipe" : "sur celle qui t'attend" } ?? "non", "detail": opened?.chosen ?? "",
         "equipe": opened == nil ? [] : cast.order.map { "\($0) · \(cast.roles[$0]?.rawValue ?? "") · \(team.cells[$0]?.member?.scene.rawValue ?? "")" }]
    }

    // MARK: - Oops, sorry (moving aside from what he covers)

    /// Making room when no spot is free in his corner: past one of the corner's two edges, or (no real
    /// edge there: another screen, the Dock, the menu bar) faded where he stands, clicks passing through.
    private struct Hide {
        var door: CGPoint       // his corner (on screen): where he slips out of sight from, and comes back to
        var dir: CGPoint        // which edge: (±1, 0) left or right, (0, -1) bottom, (0, 1) top (hanging head down);
                                // .zero: no edge, he fades in his corner
        var edge: CGFloat       // that edge's x or y
        var fades: Bool { dir == .zero }
        var name: String {
            fades ? "aucun (s'efface dans son coin)"
                : dir.x > 0 ? "droite" : dir.x < 0 ? "gauche" : dir.y > 0 ? "haut (tête en bas)" : "bas"
        }
    }

    /// A point of his that is on a screen, even while he hides past its edge or comes back from there.
    private var anchor: CGPoint {
        if ScreenGeometry.screen(at: pos) != nil { return pos }
        if let h = hide, !h.fades {
            return h.dir.x != 0 ? CGPoint(x: h.edge - h.dir.x * 4, y: pos.y) : CGPoint(x: pos.x, y: h.edge - h.dir.y * 4)
        }
        if act == .walk, let t = target { return t }
        if let s = slide { return s.to }
        return pos
    }

    /// Settled behind the edge, peeking now and then (or faded in his corner).
    private var hiding: Bool { act == .peek }
    /// Faded in his corner: see-through, and clicks go to what is under him.
    private var faded: Bool { hiding && hide?.fades == true }
    /// Hiding past the top edge: upside down, his window laid out the other way round (room below him).
    private var hanging: Bool { act == .peek && (hide?.dir.y ?? 0) > 0 }

    /// Saying sorry, on his way to the spot found for him, or hiding: Claude's news wait (his bubbles show it).
    private var movingAside: Bool { act == .oops || act == .peek || (act == .walk && dodgeWalk) }

    /// What he covers standing at `p` (feet centre): the 3D body with its arms, or the pixel sprite.
    private func footprint(_ p: CGPoint) -> NSRect {
        NSRect(x: p.x - build.half * unit, y: p.y - 0.6 * unit, width: 2 * build.half * unit, height: (10.8 + build.up) * unit)
    }

    /// What a look at his screen needs (see `scanned`): where he stands and his own spot, as far as he may move
    /// in his corner (`spotInCorner`) or peek past its edges (`hidePlace`), with room to spare. Only that part of
    /// the screen is captured (see `ContentWatch.area`).
    private func lookArea() -> NSRect? {
        guard let home else { return nil }
        let pad = cornerReach + 3 * unit
        return footprint(home).union(footprint(pos)).insetBy(dx: -pad, dy: -pad)
    }

    /// Content pixels under him that make him move: a word, an icon (a lone corner or a line does not).
    private static let coveredPixels = 48
    /// Back to his own spot once almost nothing is left there.
    private static let clearPixels = 20
    /// A new spot must be empty, margin included.
    private static let emptyPixels = 6

    /// Something new may be under him: one look, a moment later (window switches in a row: after the last).
    private func requestCheck(_ why: String, after delay: Double, force: Bool = false) {
        guard dodges, ContentWatch.supported else { return }
        if why == Self.scroll {
            let at = max(CACurrentMediaTime() + delay, lastCheck + scrollGap)
            // A look already due sooner for another reason stays (it waits for the page to stop, too).
            if checkAt <= at, checkReason != Self.scroll { return }
            checkReason = why
            checkAt = at
            return
        }
        idleScrolls = 0                         // something else may have changed: the next scrolls count in full
        checkReason = why
        if force { checkForced = true; lastCheck = -10 }
        checkAt = max(CACurrentMediaTime() + delay, lastCheck + 0.8)
    }

    /// Reading a long page, each pause of the scroll asks for a look (a screenshot), and most change nothing: after
    /// two of those, never more than one every 2 s.
    private var scrollGap: Double { idleScrolls < 2 ? 0.8 : 2 }
    private static let scroll = "défilement"

    /// A page that changes by itself (Claude's answer is over, a window closes) tells nobody. Out of his corner, moved
    /// aside or hidden, he looks by himself every few seconds whether it is free again, as long as you are there to see
    /// him come back. In his corner he never does.
    private func lookAgain(_ now: Double) {
        guard hiding || dodge != nil, checkAt == .infinity, now - max(lastCheck, lastLookAgain) >= Self.lookAgainEvery,
              dodges, !unseen, !hideNap, userIdle(now) < Self.awayAfter else { return }
        lastLookAgain = now
        checkReason = "de temps en temps, hors de son coin"
        checkAt = now
    }
    private static let lookAgainEvery: Double = 4

    /// Scrolls only matter while a look under him may follow: not roaming, nor with the dodge switched off, nor
    /// while nobody sees the screen. Called whenever one of these changes: listening comes back by itself.
    private func updateScrollWatch() {
        content.listening = dodges && !unseen && ContentWatch.supported
    }

    private func runCheck(_ now: Double) {
        guard dodges else { checkAt = .infinity; return }
        // Nobody sees the screen (it shows the lock screen): looked at again once it's back.
        if unseen { checkAt = .infinity; return }
        // Not while he moves or is held, nor while the screen itself moves (a slide, Mission Control, a drag), nor
        // in the middle of a sulk.
        if isDragging || mouseIsDown || NSEvent.pressedMouseButtons != 0 || act == .walk || act == .oops
            || act == .dragged || chase != nil || slide != nil || deskRun != nil || lookUpTarget > 0.5 || content.busy || greeting {
            checkAt = now + 0.4
            return
        }
        // Not while you may be about to answer: moving him would move the card (and its buttons) too.
        checkHeld = cardHold()
        if checkHeld != nil { checkAt = now + 0.5; return }
        if now - content.lastScroll < 0.2 { checkAt = now + 0.1; return }     // still scrolling (or gliding)
        if SpaceWatcher.missionControlShown() { checkAt = now + 0.3; return }
        checkAt = .infinity
        guard ContentWatch.allowed else {
            dodgeLog = ["decision": "pas d'autorisation d'enregistrement de l'écran"]
            dodgeLogAt = now
            if !askedCapture {
                askedCapture = true
                ContentWatch.request()
                say(txt.screenAsk, SpeechPill.readingTime(txt.screenAsk))
            }
            return
        }
        lastCheck = now
        let why = checkReason, force = checkForced
        triggers[why, default: 0] += 1
        checkForced = false
        // On the desktop (under the windows), the windows over him are not his business: only the icons under him.
        content.scan(screen(for: anchor), under: onTop ? nil : window.level.rawValue) { [weak self] map, info in
            self?.scanned(map, info, why: why, force: force)
        }
    }

    private func scanned(_ map: ContentMap?, _ info: [String: Any], why: String, force: Bool) {
        let now = CACurrentMediaTime()
        var log = info
        log["raison"] = why + (force ? " (forcé)" : "")
        defer { dodgeLog = log; dodgeLogAt = now }
        guard let map else { log["decision"] = "capture impossible"; return }
        guard dodges, let home else { log["decision"] = "désactivé"; return }
        if isDragging || act == .walk || act == .oops || act == .dragged || slide != nil || greeting {
            log["decision"] = greeting ? "Bip dit coucou, boude ou pardonne : nouvel essai ensuite" : "Bip bougeait : nouvel essai"
            requestCheck(why, after: 0.4, force: force)
            return
        }
        if let hold = cardHold() {
            log["decision"] = "\(hold) : rien ne bouge, nouvel essai ensuite"
            requestCheck(why, after: 0.5, force: force)
            return
        }
        let here = hiding ? 0 : map.count(footprint(pos)), atHome = map.count(footprint(home))
        log["pixels_sous_bip"] = here
        log["pixels_sous_sa_place"] = atHome
        log["coin"] = cornerName
        // Out to say hello to the pointer: once it has gone, back where he was, without saying sorry again.
        if visit != nil, hoverStart != nil {
            log["decision"] = "sorti dire coucou, la souris est encore sur lui"
            visit?.asked = false
            return
        }
        let visited = visit != nil
        visit = nil
        let still = why == Self.scroll ? idleScrolls + 1 : 0       // if this look changes nothing
        idleScrolls = 0
        // His own corner is clear again: back there at once, quietly.
        if dodge != nil, atHome <= Self.clearPixels, !force {
            log["decision"] = "son coin est libre : il y retourne"
            comeBackHome()
            return
        }
        if !hiding, here < Self.coveredPixels, !force {
            log["decision"] = dodge == nil ? "rien sous lui" : "rien sous lui (reste poussé, son coin est pris)"
            idleScrolls = still
            return
        }
        // Sorry once per app: in front of the same app again within 10 minutes, he moves without a word.
        let app = frontApp ?? "?"
        let sorryAgo = oopsByApp[app].map { now - $0 }
        let switched = why == Self.pixelSwitch
        let quiet = visited || switched || (!force && (sorryAgo ?? .infinity) < Self.oopsMemory)
        let quietWhy = visited ? "après le coucou" : switched ? "après le passage en Pixel"
            : "déjà excusé devant \(app) il y a \(Int(sorryAgo ?? 0)) s"
        if !quiet, !force { oopsByApp[app] = now }
        let spot = spotInCorner(map, avoid: force ? pos : nil)
        if hiding {
            guard let s = spot else {
                log["decision"] = "toujours pas de place : reste caché"
                idleScrolls = still
                return
            }
            log["decision"] = "une place s'est libérée dans son coin : sort de sa cachette"
            leaveHiding(now, greet: false)
            dodge = s
        } else if let s = spot {
            let d = Int(hypot(s.x - pos.x, s.y - pos.y))
            if quiet {
                log["decision"] = "\(quietWhy) : se pousse de \(d) pt, sans s'excuser"
                dodge = s
                walkAside(to: s, now)
            } else {
                log["decision"] = "oups : se pousse de \(d) pt dans son coin"
                oops(to: s, hide: nil, now)
            }
        } else {
            let h = hidePlace(map)
            if quiet {
                log["decision"] = "\(quietWhy) : se cache sans rien dire (bord \(h.name))"
                dodge = h.door
                hide = h
                quietHide = true
                if visited { lastHideHint = now }       // you just called him out: you know how
                if hypot(h.door.x - pos.x, h.door.y - pos.y) > 2 { walkAside(to: h.door, now) } else { startHide(now) }
            } else {
                log["decision"] = "oups : pas de place dans son coin, laisse la place (bord \(h.name))"
                oops(to: h.door, hide: h, now)
            }
        }
    }

    /// Quiet mode: while you type (a burst of keys) or macOS is set to reduce motion, none of his spontaneous
    /// gestures: no stretch, no yawn, no peek from hiding. Everything else still shows: what Claude does, his glances
    /// at a bubble that finishes or waits for you, his morning coffee. An app in full screen is a window like any
    /// other; a video in full screen sends him away altogether (see `filmAway`).
    private func quietReason(_ now: Double) -> String? {
        if reduceMotion { return "Réduire les animations" }
        if typingRun >= 2, keyIdle(now) < 3 { return "frappe au clavier" }
        return nil
    }

    /// He has a corner to keep clear: neither on a stroll, nor in the notch, where he covers nothing.
    private var dodges: Bool { dodgeEnabled && !wander && !inNotch && beam == nil && leapIn == nil }

    /// Seconds since the last key press anywhere, as macOS counts it (which key, Bip never sees).
    private func keyIdle(_ now: Double) -> Double {
        _ = userIdle(now)                       // refreshes the reading (once per 0.2 s at most)
        return cachedIdle.keys + (now - cachedIdle.at)
    }

    /// Once a second: a key pressed in the last second makes the run of typing one longer; a pause of more
    /// than 2.5 s ends it. Two seconds of typing make a burst.
    private func sampleTyping(_ now: Double) {
        let k = keyIdle(now)
        if k < 1.1 { typingRun += 1 } else if k > 2.5 { typingRun = 0 }
    }

    /// Is the app in front in full screen: on a desktop of its own, as macOS says, or (a game, a slide show) with a
    /// window as large as the screen, menu bar included? One look at each, the window list off the main thread,
    /// once the switch has settled.
    private func checkFullScreen(_ pid: pid_t?) {
        fullScreenCheck += 1
        let ticket = fullScreenCheck, name = frontApp ?? "?"
        guard let pid, pid != getpid() else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.6) { [weak self] in
            let state = ContentWatch.frontState(pid)       // one read of the window list for both
            DispatchQueue.main.async {
                guard let self, ticket == self.fullScreenCheck else { return }
                self.fullScreenApp = state.fillsScreen || self.spaces.inFullScreen == true ? name : nil
                self.content.noteFront(state.front)
            }
        }
    }

    // MARK: - A video in full screen

    private func updateVideoWatch() {
        video.active = fullScreenApp != nil && unseenWhy.subtracting([Self.filmWhy]).isEmpty
    }

    private func videoChanged() {
        if !video.playing { videoCard = false }
        followVideo()
        lastMoving = CACurrentMediaTime()
        if !unseen { setTickRate(60) }          // to fade out, or back in, smoothly
    }

    /// Faded out, he is as if the screen were locked (`unseen`: nothing drawn, nothing moves, the sessions caught up
    /// with at the end). If Claude waits for you meanwhile, a small mark at the edge of the screen says so, and
    /// nothing else: no sound, no card until you click it.
    private func followVideo() {
        let waits = claudeMode == .waiting && !alertAcknowledged
        if videoCard, !waits || (!unseen && !stack.waitingShown) { videoCard = false }
        if !filmAway {
            if unseenWhy.contains(Self.filmWhy) { setUnseen(Self.filmWhy, false) }
        } else if winAlpha == 0 {
            if !unseenWhy.contains(Self.filmWhy) { setUnseen(Self.filmWhy, true) }
        }
        guard filmAway, waits else {
            if let m = videoMark, m.isVisible { m.orderOut(nil) }
            return
        }
        let mark = videoMark ?? VideoMark()
        videoMark = mark
        mark.onClick = { [weak self] in
            self?.videoCard = true
            self?.followVideo()
        }
        mark.show(near: home ?? pos, on: screen(for: anchor))
    }

    /// The look after switching to pixels while he hung from the top edge (see `setStyle`).
    private static let pixelSwitch = "passage en Pixel (il était suspendu en haut)"

    /// One "sorry" per app in this long.
    private static let oopsMemory: Double = 600

    /// The app in front (for one "sorry" per app), noted on each switch: nothing runs in between.
    private func watchApps() {
        guard appObservers.isEmpty else { return }
        let me = getpid()
        if let a = NSWorkspace.shared.frontmostApplication, a.processIdentifier != me { frontApp = a.bundleIdentifier ?? "pid \(a.processIdentifier)" }
        let nc = NSWorkspace.shared.notificationCenter
        appObservers.append(nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != me else { return }
            self.frontApp = app.bundleIdentifier ?? "pid \(app.processIdentifier)"
            self.checkFullScreen(app.processIdentifier)
            // Another app in front: a glance towards the middle of the screen.
            self.glanceAt(self.bubbleSide * 0.7, self.roomBelow ? 0.5 : -0.5, CACurrentMediaTime())
        })
        // Into or out of full screen is a switch of desktop: one look at the window list then.
        appObservers.append(nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkFullScreen(NSWorkspace.shared.frontmostApplication?.processIdentifier)
        })
        checkFullScreen(NSWorkspace.shared.frontmostApplication?.processIdentifier)
    }

    /// Why he must not move right now (nil: he may): Claude waits for an answer (he raises his hand to its
    /// card), a card shows its Allow / Deny buttons, or the pointer is on a bubble.
    private func cardHold(alert: Bool = true) -> String? {
        if (alert && act == .alert) || (claudeMode == .waiting && !alertAcknowledged) { return "Claude attend ta réponse" }
        if !stack.answerFrames.isEmpty { return "une carte attend ta réponse (Autoriser / Refuser ou une question)" }
        if bubbleHovered { return "ta souris est sur une bulle" }
        return nil
    }

    /// Where he may stand in a corner: wholly on screen, laptop and speech bubble included, with some room.
    private func cornerBounds(_ vf: NSRect) -> (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat) {
        let u = unit, side = (build.half + 0.5 + build.margin) * u + 12
        return (vf.minX + side, vf.maxX - side, vf.minY + feetPad + 8, vf.maxY - (10.5 + build.up) * u - 40)
    }

    /// How far he may move along the edges of his corner when it is covered: a little less than his width.
    private var cornerReach: CGFloat { 12 * unit }

    /// Where he may stand when his corner is covered: a little way along its edges (see `cornerReach`), the
    /// smallest move first. Never another corner: he does not cross the screen.
    private func spotInCorner(_ map: ContentMap, avoid: CGPoint?) -> CGPoint? {
        guard let home else { return nil }
        let u = unit, vf = map.visible, b = cornerBounds(vf)
        guard b.maxX > b.minX, b.maxY > b.minY else { return nil }
        let sx: CGFloat = home.x < vf.midX ? 1 : -1, sy: CGFloat = home.y < vf.midY ? 1 : -1
        let step = max(6, (1.5 * u).rounded()), reach = cornerReach, margin = 0.75 * u
        var best: CGPoint?, bestD = CGFloat.infinity
        var dy: CGFloat = 0
        while dy <= reach {
            var dx: CGFloat = 0
            while dx <= reach {
                let d = hypot(dx, dy), p = CGPoint(x: home.x + sx * dx, y: home.y + sy * dy)
                if d < bestD, d <= reach, p.x >= b.minX, p.x <= b.maxX, p.y >= b.minY, p.y <= b.maxY,
                   avoid.map({ hypot(p.x - $0.x, p.y - $0.y) > 3 * u }) ?? true,
                   map.count(footprint(p).insetBy(dx: -margin, dy: -margin)) <= Self.emptyPixels {
                    best = p
                    bestD = d
                }
                dx += step
            }
            dy += step
        }
        return best
    }

    /// Past one of the two edges of his corner: where the bit of him that peeks out covers the least (a
    /// little chance decides between equals). Only a real edge of the screen: not the side of the menu bar or
    /// of the Dock (he would stand on them), not towards another screen. Hanging head down from the top: 3D
    /// only. Neither edge will do: he fades where he stands. `only`: that edge whatever, from the corner
    /// nearest his own that has it (for tests).
    private func hidePlace(_ map: ContentMap?, only: CGPoint? = nil) -> Hide {
        let own = home ?? cornerPoint(near: pos)
        let scr = screen(for: own)
        let f = scr.frame, vf = scr.visible, b = cornerBounds(vf)
        let doors = only == nil ? [own] : [b.minX, b.maxX].flatMap { x in [b.minY, b.maxY].map { CGPoint(x: x, y: $0) } }
        var best: Hide?, bestScore = CGFloat.infinity
        for door in doors {
            let cx = door.x, cy = door.y
            for d in [CGPoint(x: cx < vf.midX ? -1 : 1, y: 0), CGPoint(x: 0, y: cy < vf.midY ? -1 : 1)] {
                let edge = d.x > 0 ? f.maxX : d.x < 0 ? f.minX : d.y > 0 ? f.maxY : f.minY
                if let o = only {
                    guard o == d else { continue }
                } else {
                    if d.y > 0 && style != .threeD { continue }
                    let inner = d.x > 0 ? vf.maxX : d.x < 0 ? vf.minX : d.y > 0 ? vf.maxY : vf.minY
                    guard abs(edge - inner) < 8 else { continue }
                    let beyond = CGPoint(x: d.x != 0 ? edge + d.x * 8 : cx, y: d.y != 0 ? edge + d.y * 8 : cy + 5 * unit)
                    guard !NSScreen.screens.contains(where: { $0 != scr && $0.frame.contains(beyond) }) else { continue }
                }
                let h = Hide(door: door, dir: d, edge: edge)
                let shows = CGFloat(map?.count(footprint(hidePoint(h, peek: true)).intersection(f)) ?? 0)
                let score = shows * 20 + hypot(door.x - own.x, door.y - own.y) + .random(in: 0...40)
                if score < bestScore { bestScore = score; best = h }
            }
        }
        return best ?? Hide(door: own, dir: .zero, edge: 0)
    }

    /// Where he waits (only a hand, or the top of his head, shows) or peeks (an eye or both show).
    /// Bip upright, his head top is about 9.2 units above his feet and his eyes 4.8 to 6.8; hanging head down,
    /// his head is at the bottom of the same band and his eyes 0.6 to 2.6 units above it. (The others: `Build`.)
    private func hidePoint(_ h: Hide, peek: Bool) -> CGPoint {
        let u = unit, b = build
        if h.fades { return h.door }
        if h.dir.x != 0 { return CGPoint(x: h.edge + h.dir.x * (peek ? b.sides.peek : b.sides.wait) * u, y: h.door.y) }
        if h.dir.y < 0 { return CGPoint(x: h.door.x, y: h.edge - (peek ? b.bottom.peek : b.bottom.wait) * u) }
        return CGPoint(x: h.door.x, y: h.edge - (peek ? b.top.peek : b.top.wait) * u)
    }

    /// What his bubbles gather around, in his window. His head, wherever he stands (or is on his way to: they are there
    /// before him), faded in his corner too. Hidden behind an edge, what shows of him there, the same as he waits and as
    /// he peeks. At your heels ("Come here"), over the pointer, which stands on his head: your click is not for them.
    private var perch: Perch {
        let s = winSize, below = roomBelow, foot = areaY + feetPad, head = build.head * unit
        if inNotch, let n = notch {             // under the ear, as around one who hangs from the top edge
            let ear = earRect.isEmpty ? n.notch : earRect, o = CGPoint(x: (pos.x - s.width / 2).rounded(), y: (pos.y - foot).rounded())
            let vf = screen(for: pos).visible
            return Perch(dir: CGPoint(x: 0, y: 1), body: ear.offsetBy(dx: -o.x, dy: -o.y), round: 9,
                         area: vf.offsetBy(dx: -o.x, dy: -o.y).insetBy(dx: 2, dy: 2), side: bubbleSide, downward: true, clear: nil)
        }
        let clear = chase == nil ? head * 1.02 + 3 : underPointer * unit + 6        // (1.02: as he breathes in)
        let behind = hiding ? hide.flatMap { $0.fades ? nil : $0 } : nil
        let vf = screen(for: behind?.door ?? slide?.to ?? anchor).visible
        let at = behind.map { hidePoint($0, peek: false) } ?? clamp(slide?.to ?? pos, vf)
        let dir = behind?.dir ?? CGPoint(x: 0, y: -1)
        let half = (dir.x != 0 ? build.flank : build.skull) * unit
        // On the screen as he stands or waits there, and in his window.
        let area = vf.offsetBy(dx: -(at.x - s.width / 2).rounded(), dy: -(at.y - foot).rounded()).insetBy(dx: 2, dy: 2)
            .intersection(NSRect(origin: .zero, size: s).insetBy(dx: 1, dy: 1))
        return Perch(dir: dir, body: NSRect(x: s.width / 2 - half, y: foot, width: 2 * half, height: head), round: (behind == nil ? 4 : 3) * unit,
                     area: area, side: bubbleSide, downward: below, clear: behind == nil ? foot + clear : nil)
    }

    /// Startled, a look down at what he was covering, a little bow, then off to `p` (see `.oops`), and
    /// out of sight from there if `hide` says so.
    private func oops(to p: CGPoint, hide h: Hide?, _ now: Double) {
        dodge = p
        hide = h
        slide = nil
        start(.oops, now, 0.6)
        hop(0.45)
        say(voice.oops.randomElement()!, 2.2)
    }

    /// A dash to `p`, there in about 0.4 s however far it is, without making it his new spot.
    private func walkAside(to p: CGPoint, _ now: Double) {
        let d = hypot(p.x - pos.x, p.y - pos.y)
        slide = nil
        start(.walk, now, 5)
        target = p
        running = true
        dodgeWalk = true
        dodgeSpeed = max(60 * unit, d / 0.4)
    }

    /// Moves him smoothly to `p`, legs still (slipping behind an edge, peeking, popping back out). `easeOut`:
    /// he starts fast and settles, as when thrown into his corner.
    /// `holds`: stops where it is while your pointer is on one of his bubbles. A peek begun just as it got there would take
    /// the bubble away from under it, and the pointer, left beside him, would call him out.
    private func slideTo(_ p: CGPoint, _ duration: Double, _ now: Double, easeOut: Bool = false, holds: Bool = false) {
        slide = (pos, p, now, reduceMotion ? 0.001 : duration, easeOut, holds)
    }

    private func updateSlide(_ now: Double) {
        guard let s = slide else { return }
        if s.holds, bubbleHovered { slide?.start += tickGap; return }
        let k = CGFloat(min(1, (now - s.start) / s.duration))
        let e = s.easeOut ? 1 - (1 - k) * (1 - k) * (1 - k) : k * k * (3 - 2 * k)
        pos = CGPoint(x: s.from.x + (s.to.x - s.from.x) * e, y: s.from.y + (s.to.y - s.from.y) * e)
        if k >= 1 { slide = nil }
    }

    /// At the corner: he slips behind the edge (no walking), then peeks out now and then (see `.peek`).
    private func startHide(_ now: Double) {
        guard let h = hide else { return }
        start(.peek, now, .infinity)
        hideSeen = 0
        hideHurt = false
        hideNap = false
        hideWelcomeUntil = 0
        peekOut = false
        peekCheer = false
        peekNext = now + .random(in: 1.4...2.4)
        slideTo(hidePoint(h, peek: false), 0.24, now)
        if !quietHide {
            say(h.fades ? voice.fade.randomElement()! : voice.hide.randomElement()!, 3.6)
            lastHideHint = now
        } else if now - lastHideHint > 600 {
            say(h.fades ? voice.fadeHint : voice.hideHint, 2.6)     // without a word, but not without a clue
            lastHideHint = now
        }
        quietHide = false
    }

    /// Back out to his corner, in one smooth move, saying hello when the pointer called him.
    private func leaveHiding(_ now: Double, greet: Bool) {
        guard let h = hide else { return }
        hide = nil
        peekOut = false
        peekCheer = false
        hideNap = false
        let welcoming = now < hideWelcomeUntil
        hideWelcomeUntil = 0
        slideTo(h.door, 0.24, now)
        if greet && welcoming {
            // Called out while he welcomes you back: a wave, and his news stay on show.
            start(.wave, now, 2)
            hop(0.5)
        } else if greet && hideSeen > sulkDelay {
            // Left hiding for ages while you were there: a little sulk first (turned away), then he forgives.
            sulkDir = mouse.x > h.door.x ? -1 : 1
            feel(.sulk, .idle, now, 2.4)
            say(voice.sulk.randomElement()!, 2.4)
        } else if greet {
            start(.wave, now, 2)
            say(voice.greet.randomElement()!, 2.4)
            hop(0.5)
        } else {
            start(.idle, now, 0.3)      // then on to wherever he is going
        }
    }

    /// Out of hiding, called by the pointer or from the menu: saying hello, sulking, waving that he forgives you, or
    /// doing what you asked. Nothing sends him back in before it is over (see `tick`, `runCheck`).
    private var greeting: Bool { feeling == .sulk || (visit != nil && (act == .wave || CACurrentMediaTime() < showUntil)) }

    /// Hidden this long while you were there (`hideSeen`), he sulks a moment when you call him out: 3 minutes
    /// at his usual affection, more the fonder he is of you, never under 2 min 30.
    private var sulkDelay: Double { max(150, 60 + 200 * mood.affection) }

    /// His own spot is clear again (or moving aside was switched off): a dash back there.
    private func comeBackHome() {
        let now = CACurrentMediaTime()
        dodge = nil
        if hiding { leaveHiding(now, greet: false); return }      // out first: the dash follows
        hide = nil
        guard let h = home, act != .dragged, act != .alert, hypot(h.x - pos.x, h.y - pos.y) > 2 else { return }
        walkAside(to: h, now)
    }

    /// The pointer (or a click) found him hiding: out he pops into his corner and says hello. Once the pointer
    /// has gone, he goes back in if his corner is still taken (see `scanned`).
    private func comeOut(_ now: Double) {
        guard let h = hide else { return }
        visit = (h, false)
        calledFrom = mouse
        leaveHiding(now, greet: true)
    }

    /// Hiding, a Claude session just finished: his next peek comes now, smiling (no animation of its own: the
    /// usual peek, brought forward). Faded in his corner he has no peeks; Claude waiting, he is out already.
    private func peekWithSmile(_ now: Double) {
        // Napping, you are away: nobody to smile at (his news wait for your return).
        guard hiding, let h = hide, !h.fades, !hideNap, !(claudeMode == .waiting && !alertAcknowledged) else { return }
        peekCheer = true
        if peekOut { peekNext = max(peekNext, now + 1.6) } else { peekNext = min(peekNext, now) }
    }

    /// Hiding: how long the pointer must stay around him to call him out, moving or not (one passing by is gone
    /// before), and how near him counts. One that had not come for him: longer, and on him (see `isCalled`).
    private static let callTime = 0.25, uninvitedCallTime = 0.5
    private static let callMargin: CGFloat = 16
    /// Hiding: how long he stays in between two peeks, and how long a peek lasts.
    private static let peekEvery = 3.0...6.0, peekFor = 1.3...2.4

    /// Within 2 points of an edge of the screen it is on: where scroll bars, window handles and hot corners are.
    private func atScreenEdge(_ m: CGPoint) -> Bool {
        guard let f = NSScreen.screens.first(where: { NSMouseInRect(m, $0.frame, false) })?.frame else { return false }
        return min(m.x - f.minX, f.maxX - 1 - m.x, m.y - f.minY, f.maxY - 1 - m.y) <= 2
    }

    /// In a corner of the screen it is on: macOS may have a hot corner there.
    private func atScreenCorner(_ m: CGPoint) -> Bool {
        guard let f = NSScreen.screens.first(where: { NSMouseInRect(m, $0.frame, false) })?.frame else { return false }
        return min(m.x - f.minX, f.maxX - m.x) <= 8 && min(m.y - f.minY, f.maxY - m.y) <= 8
    }

    /// Hiding behind an edge, is the pointer around him? Near the bit of him that shows, or between his bubbles and the
    /// edge: what they take of the screen anyway. The edge itself counts: a pointer thrown at him stops there. On one
    /// of his bubbles, it is there for the bubble; in the menu bar, for the menu bar.
    private func isAround(_ m: CGPoint) -> Bool {
        guard let h = hide, !h.fades, !bubbleHovered, m.y <= screen(for: h.door).visible.maxY, !atScreenCorner(m) else { return false }
        if spriteRect.insetBy(dx: -Self.callMargin, dy: -Self.callMargin).contains(m) { return true }
        guard stack.gathered, !stack.isHidden else { return false }
        let o = window.frame.origin
        return stack.beads.contains { bead in
            let b = bead.offsetBy(dx: o.x, dy: o.y).insetBy(dx: -3, dy: -3)      // with the gap to the next one
            let edge = h.dir.x != 0 ? NSRect(x: h.edge, y: b.minY, width: 1, height: b.height)
                : NSRect(x: b.minX, y: h.edge, width: b.width, height: 1)
            return b.union(edge).contains(m)
        }
    }

    /// Hiding: does the pointer call him out? Yes as soon as it comes around him. Not if it was there already when he
    /// hid or peeked out, nor if it drags something or clicks beside him: it has work there (a button, a scroll bar).
    /// That one has to move onto him, off the edge, or to leave and come back.
    private func isCalled(_ m: CGPoint, _ now: Double, pressed: Bool, dragging: Bool) -> Bool {
        guard hiding, !filmAway else {
            (wasAround, uninvited) = (true, now)
            return false
        }
        let around = isAround(m)
        defer { wasAround = around }
        guard around else { uninvited = nil; return false }
        if dragging || (pressed && !spriteRect.contains(m)) || (!wasAround && now - lastMouseMove > 0.2) { uninvited = now }
        guard let since = uninvited else { return true }
        return lastMouseMove > since && spriteRect.contains(m) && !atScreenEdge(m)
    }

    /// For checking: `/test/oups` looks under him now, `/test/pardon` as if his corner were covered (he moves
    /// a little along its edges), `/test/cache` hides him as if there were no room in his corner (no
    /// screenshot needed); `/test/cache-haut` (or `-bas`, `-gauche`, `-droite`): past that edge, even where it
    /// would not be chosen; `/test/cache-efface`: faded in his corner, as when no edge will do;
    /// `/test/cache-sourire`: already hidden, as if a Claude session had just finished (a smiling peek, now).
    func testDodge(force: Bool) { requestCheck("test", after: 0, force: force) }
    func testHide(_ edge: String? = nil) {
        if edge == "sourire" { peekWithSmile(CACurrentMediaTime()); return }
        // Already hidden: as if he had napped there while you were away 20 minutes, and you were back.
        if edge == "retour" {
            if hiding { hideNap = true; cameBack(20 * 60, CACurrentMediaTime()) }
            return
        }
        guard !wander, !inNotch, let h0 = home else { return }
        let dirs = ["haut": CGPoint(x: 0, y: 1), "bas": CGPoint(x: 0, y: -1), "gauche": CGPoint(x: -1, y: 0), "droite": CGPoint(x: 1, y: 0)]
        let h = edge == "efface" ? Hide(door: h0, dir: .zero, edge: 0) : hidePlace(nil, only: edge.flatMap { dirs[$0] })
        if hiding { hide = nil; dodge = nil; start(.idle, CACurrentMediaTime(), 0.1) }
        oops(to: h.door, hide: h, CACurrentMediaTime())
        dodgeLog = ["raison": "test", "decision": "(test) se cache derrière le bord \(h.name)"]
        dodgeLogAt = CACurrentMediaTime()
    }

    /// `/test/coin-haut-gauche` (or `-haut-droite`, `-bas-gauche`, `-bas-droite`): as if thrown into that corner.
    func testCorner(_ name: String) {
        guard !wander, !isDragging else { return }
        let now = CACurrentMediaTime()
        let p = ScreenCorners.point(name, on: screen(for: anchor))
        guard !inNotch else { leaveNotch(near: p); return }
        if hiding { hide = nil; peekOut = false }
        leapIntoCorner(near: p, on: screen(for: anchor), now)
        start(.idle, now, 1.8)
        hop(0.6)
    }

    /// For `GET /state` (in `esquive`): his rhythms, mood and quiet mode.
    private var behaviorState: [String: Any] {
        var humeur = mood.state
        humeur["boude_apres_cache_s"] = Int(sulkDelay)
        humeur["derniers_changements"] = moodLog
        if waitMinutes > 0 { humeur["attente_de_claude_comptee_min"] = waitMinutes }
        let now = CACurrentMediaTime(), keys = keyIdle(now)
        let quiet: [String: Any] = [
            "actif": quietReason(now).map { "oui : \($0)" } ?? "non",
            "frappe": typingRun >= 2 && keys < 3 ? "rafale en cours (\(typingRun) s)"
                : keys < 1e6 ? "aucune rafale (dernière touche il y a \(Int(keys)) s)" : "illisible : pas de mode discret à la frappe",
        ]
        let film: [String: Any] = ["app_en_plein_ecran": fullScreenApp ?? "non", "regard": video.found,
                                   "bip": filmAway ? "parti le temps de la vidéo" : video.playing && videoCard ? "sorti pour la carte" : "là",
                                   "pastille": videoMark?.isVisible == true]
        return ["video": film, "rythme": rhythm.state, "humeur": humeur, "mode_discret": quiet, "absence": absenceState(now)]
    }

    /// For `GET /state` (in `esquive.comportement`): your absence as he sees it, his nap, your last return.
    private func absenceState(_ now: Double) -> [String: Any] {
        let wall = Date()
        var d: [String: Any] = ["derniere_presence": Self.clock.string(from: presence.last),
                                "derniere_presence_il_y_a_s": Int(wall.timeIntervalSince(presence.last))]
        if let since = presence.awaySince {
            let away = wall.timeIntervalSince(since)
            d["debut_absence"] = Self.clock.string(from: since)
            d["absent_depuis_s"] = Int(away)
            d["au_retour"] = away >= Self.welcomeAfter ? "accueil (\(act == .sleep ? "yeux en cœur" : hideNap ? "coup d'œil de sa cachette, yeux en cœur" : "phrase seule") et « pendant ton absence »)"
                : "rien (accueil après \(Int(Self.welcomeAfter)) s d'absence, dans \(Int(Self.welcomeAfter - away)) s)"
        } else {
            d["debut_absence"] = "aucune : tu es là"
        }
        if act == .sleep {
            d["sieste"] = (wakeOnAnyInput ? "se prolonge tant que tu es absent ou que l'écran n'est pas vu, réveil à ton retour"
                : "fin dans \(max(0, Int(actEnd - now))) s (prolongée si tu es absent)")
                + stillState
        } else if hideNap {
            d["sieste"] = "caché derrière son bord, jusqu'à ton retour" + stillState
        }
        if hiding { d["cache_toi_present_s"] = Int(hideSeen) }
        if let r = lastReturn {
            d["dernier_retour"] = "\(Self.clock.string(from: r.at)), après \(Int(r.away / 60)) min : \(r.did)"
        }
        d["cafe_aujourd_hui"] = coffeeDay == today ? "bu" : rhythm.morning(wall) ? "à son prochain moment calme, toi présent" : "pas encore l'heure"
        return d
    }

    private var stillState: String {
        dozing ? " ; personne devant le Mac depuis 5 min : ni z ni respiration, boucle à 4 Hz" : ""
    }

    /// For `GET /state`.
    var dodgeState: [String: Any] {
        var d: [String: Any] = ["derniere_verification": dodgeLog]
        if dodgeLogAt > 0 { d["il_y_a_s"] = ((CACurrentMediaTime() - dodgeLogAt) * 10).rounded() / 10 }
        d["active"] = !dodgeEnabled ? "non (désactivée dans le menu)" : wander ? "non (mode balade)"
            : !ContentWatch.supported ? "non (macOS 14 minimum)" : "oui"
        d["autorisation_enregistrement_ecran"] = ContentWatch.allowed ? "oui"
            : "non (Réglages › Confidentialité et sécurité › Enregistrement de l'écran et de l'audio système)"
        d["captures"] = content.scans
        if let h = checkHeld, checkAt < .infinity { d["verification_differee"] = h }
        d["defilements"] = ["vus": content.scrolls, "pres_de_son_coin": content.scrollsNear, "ecoute": content.listening ? "oui" : "non",
                            "regards_sans_effet_de_suite": idleScrolls, "ecart_entre_deux_regards_s": scrollGap] as [String: Any]
        d["declencheurs"] = triggers
        d["coin"] = wander ? "aucun (mode balade)" : cornerName
        d["ecran"] = home.map { screen(for: $0).localizedName } ?? "?"
        d["coins_par_ecran"] = corners.state
        d["comportement"] = behaviorState
        if let h = hide {
            d["etat"] = !hiding ? "en route vers sa cachette (bord \(h.name))"
                : h.fades ? "effacé dans son coin, les clics passent à travers"
                : "caché derrière le bord \(h.name), \(peekOut ? "jette un œil" : "attend") (survole-le pour le faire sortir)"
        } else if visit != nil {
            d["etat"] = "sorti dire coucou : se recache quand la souris s'en va (si son coin est toujours pris)"
        } else {
            d["etat"] = dodge != nil ? "poussé un peu dans son coin" : "dans son coin"
        }
        if let h = home, let p = dodge { d["ecart_pt"] = Int(hypot(p.x - h.x, p.y - h.y)) }
        d["ecart_max_pt"] = Int(cornerReach)
        let now = CACurrentMediaTime()
        if dodge != nil {
            d["hors_de_son_coin_depuis_s"] = Int(now - dodgeSince)
            d["retour"] = "dès que son coin est libre (il regarde au moins toutes les \(Int(Self.lookAgainEvery)) s, toi présent)"
        }
        if hiding, hide?.fades == false {
            d["coup_d_oeil"] = ["en_ce_moment": hideNap ? "endormi (tu es absent)" : peekOut ? "dehors" : "caché",
                                "sourire": peekCheer ? "oui : une session Claude vient de finir" : "non",
                                "prochain_changement_dans_s": max(0, Int((peekNext - now).rounded()))]
        }
        d["app_au_premier_plan"] = frontApp ?? "?"
        d["oups_par_app"] = oopsByApp.filter { now - $0.value < Self.oopsMemory }
            .mapValues { "il y a \(Int(now - $0)) s : sans s'excuser encore \(Int(Self.oopsMemory - (now - $0))) s" }
        return d
    }

    // MARK: - Layout

    /// Bip's own area (sprite or 3D view), at the bottom centre of the window: wide enough for what the 3D draws on
    /// his right (the key light's shadow, the laptop: `Build.reach`), which the largest size used to cut off.
    private var areaSize: NSSize {
        if inNotch { return NSSize(width: 2 * (max(7, build.area) * unit).rounded(.up) + 4, height: ((15.5 + build.up) * unit).rounded(.up)) }
        let w = max(14 * unit + 40, 250, 2 * (build.area * unit).rounded(.up))
        return NSSize(width: (w / 2).rounded() * 2, height: ((15.5 + build.up) * unit + 92).rounded())
    }
    /// The window also holds the session bubbles beside and above him (transparent, clicks pass through),
    /// taller while the column needs it (see `fitColumn`).
    private var winSize: NSSize {
        let a = areaSize
        return NSSize(width: a.width + 2 * 330, height: a.height + 150 + columnExtra)
    }
    /// What the window has grown by for the column of bubbles (cards stacked up), in steps of 40 points.
    private var columnExtra: CGFloat = 0
    /// The bottom of his speech bubble over his head (infinite: none there).
    private var speechBottom: CGFloat = .infinity
    /// For `GET /state` (`colonne`): the room the column has on screen, what the window grew by, folded cards.
    var columnState: [String: Any] {
        ["en_arc": stack.gathered, "place_ecran_pt": stack.room < 1e6 ? Int(stack.room) : -1, "fenetre_agrandie_pt": Int(columnExtra),
         "hauteur_colonne_pt": Int(stack.reach), "cartes_repliees": stack.folded.sorted(),
         "cartes_rangees": stack.putAway, "sous_tes_yeux": stack.inView.sorted(), "ordre": stack.order, "tenue_par_la_souris": stack.held]
    }
    /// Since when the column has needed less room: the window shrinks back a moment later, once a card on
    /// its way out has gone.
    private var columnShrinkSince: Double?
    private var feetPad: CGFloat { ((style == .threeD ? 2.4 : 1.2) * unit).rounded() }
    private var spriteRect: NSRect {
        if inNotch, notch != nil { return earRect }
        return NSRect(x: pos.x - build.half * unit, y: pos.y + jumpH, width: 2 * build.half * unit, height: (9 + build.up) * unit)
    }

    /// Everything laid out again for his size (`shrink`, `at`: how small he shows and where, from that very frame).
    private func relayout(shrink small: CGFloat? = nil, at: CGPoint? = nil) {
        closeTeam()
        let was = unit
        unit = inNotch ? notch?.unit(build) ?? size : size
        let s = winSize                             // the window itself takes it in `placeWindow`, along with its place
        container.frame = NSRect(origin: .zero, size: s)
        view.frame = container.bounds
        stack.frame = container.bounds
        layout3D()
        resnapHome()                                 // his corner depends on his size
        if let p = at {
            pos = p
        } else if hiding, let h = hide {
            slide = nil
            pos = hidePoint(h, peek: peekOut)       // how far he shows depends on his size
        } else if inNotch, let n = notch {
            slide = nil
            pos = n.feet(standing ?? build, out: stand.who == .nobody ? 0 : 1)
            openEar()
        } else if hide == nil {
            pos = clamp(pos, screen(for: anchor).visible)
        }
        view.debugTag?.isHidden = inNotch           // no room for it there: the menu bar says it
        if !inNotch, leapIn == nil { view.debugTag?.opacity = 1 }
        resetImages()
        // His new size, then the window: moving it sends the screen what is there so far, and without his frame drawn
        // at that size he flashed big or tiny for a refresh as he landed in the notch or left it.
        if let k = small { shrink = k }
        if unit != was, begun { update3D(max(CACurrentMediaTime(), last3D)); bip3D?.presentNow() }       // (ticks run a frame ahead)
        placeWindow()
    }

    /// His window grows with the column of bubbles (cards waiting for you, stacked up), never past the
    /// visible area of his screen: above him in a bottom corner, below him in a top one. A column that would
    /// still not fit keeps a single card open (see `BubbleStack.room`), so a card never loses its top. Grows
    /// at once, shrinks back 0.6 s after the column did. Nothing moves on screen: in a bottom corner the
    /// window keeps its bottom; in a top one it keeps its top, and what is inside moves the other way.
    private func fitColumn(_ now: Double, _ vf: NSRect, below: Bool) {
        let f = window.frame, base = winSize.height - columnExtra
        let start = f.minY + stack.anchor.y
        // His words at the column's end are in his window too.
        let words = speechSpot.map { below ? stack.anchor.y - $0.minY : $0.maxY - stack.anchor.y } ?? 0
        let reach = max(stack.reach, words) + 6
        let need = below ? (f.maxY - base) - (start - reach) : start + reach - (f.minY + base)
        let cap = below ? (f.maxY - base) - vf.minY : vf.maxY - (f.minY + base)
        let want = max(0, min(cap, (need / 40).rounded(.up) * 40))
        if want < columnExtra {
            let since = columnShrinkSince ?? now
            columnShrinkSince = since
            guard now - since >= 0.6 else { return }
        }
        columnShrinkSince = nil
        guard want != columnExtra else { return }
        let areaY0 = areaY
        columnExtra = want
        let s = winSize
        window.setFrame(NSRect(x: (pos.x - s.width / 2).rounded(), y: (pos.y - feetPad - areaY).rounded(),
                               width: s.width, height: s.height), display: false)
        container.frame = NSRect(origin: .zero, size: s)
        view.setFrameSize(s)
        stack.frame = container.bounds
        let dy = areaY - areaY0
        if dy != 0 {
            stack.shift(dy)
            if let b = bip3D {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                b.layer.frame.origin.y = areaY
                CATransaction.commit()
            }
        }
        lastSig = nil
    }

    private func resetImages() {
        scale = max(1, window.backingScaleFactor)
        poseCache.removeAll()
        particleCache.removeAll()
        shownPose = nil
        shownBubble = nil
        lastSig = nil
        for l in [view.shadowLayer, view.spriteLayer, view.bubbleLayer] + particleLayers { l.contentsScale = scale }
        layout3D()
    }

    /// Where his own area sits in the window: at the bottom, or at the top in a top corner (and while he
    /// hangs from the top edge), so that his bubbles have room below him.
    private var areaY: CGFloat { roomBelow ? winSize.height - areaSize.height : 0 }

    /// His window follows him everywhere, and so do his bubbles in it: when he moves aside, hides past an edge, peeks
    /// out and comes back, they stay right beside him.
    private func placeWindow() {
        let s = winSize
        let o = NSPoint(x: (pos.x - s.width / 2).rounded(), y: (pos.y - feetPad - areaY).rounded())
        guard window.frame.origin != o || window.frame.size != s else { return }
        let vf = screen(for: anchor).visible, below = roomBelow, y = columnY(vf, below)
        // Its size and its place in one go: in two, the screen showed one frame of him squeezed into his new window
        // at its old place (he flashed tiny as he landed in the notch).
        if window.frame.size != s { window.setFrame(NSRect(origin: o, size: s), display: false) } else { window.setFrameOrigin(o) }
        // Past the bottom or the top edge, they stop there while he goes on: still on the screen, in the same step.
        let dy = columnY(vf, below) - y
        if dy != 0 { stack.shift(dy) }
    }

    /// Where the column of bubbles starts in the window: beside him, but never outside the visible area `vf`.
    /// (Gathered around him, his bubbles go with him all the way: see `perch`. Not a card beside him.)
    private func columnY(_ vf: NSRect, _ below: Bool) -> CGFloat {
        if inNotch { return (areaY + feetPad - 4 - 8).rounded() }          // right under the ear
        if stack.gathered, stack.aside.isEmpty { return (areaY + feetPad + (below ? build.head * unit : 4)).rounded() }
        return (below ? min(areaY + feetPad + build.head * unit, vf.maxY - window.frame.minY - 6)
            : max(areaY + feetPad + 4, vf.minY - window.frame.minY + 6)).rounded()
    }

    /// In the notch: his bubbles show until then.
    private var bubblesUntil: Double = 0

    /// On the run for more than a moment ("Come here", a stroll), his window takes his bubbles along, and their glass
    /// is rendered again at each step, 60 times a second. They are put away for the run and back as he arrives, or
    /// as soon as Claude needs you: a card that waits for you always shows. Not for a dash aside (0.4 s): they
    /// would only flash. (After your pointer he runs much faster: from 0.15 s away.)
    private func putBubblesAway() {
        if beam != nil || leapIn != nil { stack.isHidden = true; return }
        if inNotch {            // at rest, he is alone there: they come out under your pointer, or with news
            let now = CACurrentMediaTime()
            // A question has his place: what another session has just finished says waits for it.
            if opened.map({ !$0.all }) ?? (asked != nil || tongue.isOpen) { stack.tellLater(by: min(1, tickGap)) }
            if let o = opened {                 // its card, once the black is there for it
                let wait = now - o.since < (reduceMotion ? 0 : 0.18 * o.slow)
                if stack.isHidden, !wait, !reduceMotion, let l = stack.layer {
                    let a = CABasicAnimation(keyPath: "opacity")
                    a.fromValue = 0; a.duration = 0.12 * o.slow
                    l.add(a, forKey: "in")
                }
                stack.isHidden = wait
                return
            }
            if asked != nil || tongue.isOpen { bubblesUntil = 0 }       // (a card waits for a pause of yours: not under your nose)
            else if bubbleHovered || stack.telling { bubblesUntil = now + 0.4 }
            stack.isHidden = now >= bubblesUntil
            return
        }
        if act != .walk || claudeMode == .waiting {
            if stack.isHidden { stack.isHidden = false }
        } else if !stack.isHidden, walkSpeed > 0, let t = target, hypot(t.x - pos.x, t.y - pos.y) > walkTop * (chase != nil ? 0.15 : 0.5) {
            stack.isHidden = true
        }
    }

    private func screen(for p: CGPoint) -> NSScreen {
        ScreenGeometry.screen(at: p) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Where he may stand on a stroll: whole on the screen, with room over his head for his bubbles and for a card beside
    /// him, as in a top corner (`cornerBounds`).
    private func clamp(_ p: CGPoint, _ vf: NSRect) -> CGPoint {
        let minX = vf.minX + build.half * unit + 4, maxX = vf.maxX - build.half * unit - 4
        let minY = vf.minY + feetPad + 2, maxY = cornerBounds(vf).maxY
        return CGPoint(x: min(max(p.x, minX), max(minX, maxX)),
                       y: min(max(p.y, minY), max(minY, maxY)))
    }

    // MARK: - Loop

    /// Each refresh of the screen while he moves: where he is when this frame shows, not when it is computed.
    @available(macOS 14.0, *)
    @objc private func onBeat(_ l: CADisplayLink) { tick(at: max(CACurrentMediaTime(), l.targetTimestamp)) }

    @objc private func onTimer() { tick(at: CACurrentMediaTime()) }

    @objc private func onBackup() {
        let now = CACurrentMediaTime()
        guard now - lastTick > 0.05 else { return }
        noBeatUntil = now + 5               // a timer as before, for a while
        tickHz = 0
        setTickRate(60)
        tick(at: now)
    }

    private func tick(at now: Double) {
        tickGap = now - lastTick
        let dt = CGFloat(min(tickHz < 20 ? 0.08 : 0.05, max(0, tickGap)))
        lastTick = now
        ticks += 1

        let m = NSEvent.mouseLocation
        let moved = hypot(m.x - mouse.x, m.y - mouse.y)
        if moved > 0.5 { lastMouseMove = now }
        mouse = m
        // Hiding, the bit of him that shows lets every click through to what is under it, as all of him does when he
        // is faded in his corner. (The pointer calls him out of there another way: see `isCalled`.) On one of his
        // bubbles, gathered close around him, the pointer is there for the bubble.
        if updateNotch(now) { updateLevel() }
        updateStand(now)
        updateLimits(now)
        let pressing = NSEvent.pressedMouseButtons & 1 != 0
        feelHand(now, pressing)
        if !unseen, now - viewAt > 0.3, claudeMode == .waiting || (inNotch && stack.telling) { lookInView(now) }
        watchDock(now, m, pressed: pressing)
        updateTeam(now, m, pressed: pressing, fast: moved > 500 * max(0.008, tickGap))
        let over = opened == nil && !hiding && !filmAway && !bubbleHovered && beam == nil && leapIn == nil && spriteRect.insetBy(dx: -2, dy: -2).contains(m)

        // Session bubbles grow on the side with more room, and go with him even past an edge (see `placeWindow`).
        let a = anchor
        bubbleSide = a.x > screen(for: a).frame.midX ? -1 : 1
        stack.side = bubbleSide
        bip3D?.tightSide = bubbleSide
        // In a top corner: from his head down, beside him (above him they would run under the menu bar).
        let vfa = screen(for: a).visible
        let below = roomBelow
        stack.downward = below
        // They gather around him; as he slips behind an edge or comes out, as fast as he does (see `slideTo`).
        stack.gather(around: perch, length: reduceMotion ? 0 : 0.28)
        // In 3D, the bubbles start past what he draws on their side (`Bip3D.tightSide`), and their column curves
        // in towards his head only as far as that.
        let reach = bip3D?.reach(bubbleSide)
        let gap = max(build.half * unit + 12, (reach ?? 0) + 4)
        stack.inwardMax = inNotch ? 0 : reach.map { gap - $0 - 2 } ?? .infinity
        let beside = inNotch ? (stand.side > 0 ? spriteRect.maxX : spriteRect.minX) - pos.x : bubbleSide * gap      // (a card: its edge under the ear's)
        stack.anchor = NSPoint(x: (container.bounds.width / 2 + beside).rounded(), y: columnY(vfa, below))
        // From where the column starts to the edge of the visible area: what it may take on screen.
        let columnStart = window.frame.minY + stack.anchor.y
        stack.room = below ? columnStart - vfa.minY - 6 : vfa.maxY - 6 - columnStart
        placeCard()
        // Nobody can see them (screen locked, displays asleep): the bubbles wait, untouched, until the screen is
        // back (see `setUnseen`). Every change since is caught up at that tick: modes, layout, the buttons' guard.
        // Put away for a long run (see `putBubblesAway`), they are under no pointer.
        let away = stack.isHidden
        let overBubble = !unseen && stack.tick(mouse: away ? NSPoint(x: -1e6, y: -1e6)
            : NSPoint(x: m.x - window.frame.minX, y: m.y - window.frame.minY)) && !away
        bubbleHovered = overBubble
        showTeam(now)

        // Something dragged from elsewhere passes near Bip: he fades away and lets the drop through.
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        if pressed && !pressWasDown { pressOutside = !(over || overBubble); pressStart = m }
        // A click elsewhere may bring another window (or page) forward: worth a look under him.
        if !pressed && pressWasDown && pressOutside && dodges { content.clicked() }
        pressWasDown = pressed
        let foreignDrag = pressed && pressOutside && hypot(m.x - pressStart.x, m.y - pressStart.y) > 6
        let film = filmAway
        let fade: CGFloat = film ? 0 : foreignDrag && !inNotch && spriteRect.insetBy(dx: -40, dy: -40).contains(m) ? 0.15 : 1
        winAlpha += (fade - winAlpha) * min(1, dt * 10)
        if film, winAlpha < 0.01 { winAlpha = 0 }
        if abs(window.alphaValue - winAlpha) > 0.004 || (winAlpha == 0 && window.alphaValue != 0) {
            window.alphaValue = winAlpha
            ear.window.alphaValue = winAlpha
            team.window.alphaValue = winAlpha
        }
        followVideo()
        // Faded in his corner: only Bip himself, his session bubbles stay readable.
        let bodyFade: CGFloat = faded ? (peekOut ? 0.7 : 0.28) : 1
        bodyAlpha = abs(bodyFade - bodyAlpha) < 0.004 ? bodyFade : bodyAlpha + (bodyFade - bodyAlpha) * min(1, dt * 8)
        let shown = gone(now) || opened != nil || (inNotch && stand.who != .him) ? 0 : bodyAlpha         // (one of the team, meanwhile)
        if view.alphaValue != shown { view.alphaValue = shown }
        if stand.guest != nil, guest.isHidden != (opened != nil) { guest.isHidden = opened != nil }

        let called = isCalled(m, now, pressed: pressed, dragging: foreignDrag)
        hoverStart = ((over || called) && !isDragging && !foreignDrag) ? (hoverStart ?? now) : nil
        if called, pressed { hoverStart = now }        // a button held down: the count starts once it is released
        // Out of hiding, the pointer still where it called him from (against the edge, say) has not gone.
        if over || called || (visit != nil && calledFrom.map { hypot(m.x - $0.x, m.y - $0.y) < 30 } ?? false) { lastOver = now }
        // Hiding: the pointer that stays around him brings him back.
        if called, let hs = hoverStart, now - hs >= (uninvited == nil ? Self.callTime : Self.uninvitedCallTime) { comeOut(now) }
        // Out to say hello: the pointer gone a moment, he looks whether his corner is still taken; not before his
        // hello is over, nor his sulk and the wave that forgives you (hidden again halfway, he never would).
        if let v = visit, !v.asked, hoverStart == nil, now - lastOver > 1.5, !isDragging, act != .dragged,
           !greeting {
            visit?.asked = true
            requestCheck("souris partie après le coucou", after: 0)
        }

        if now - lastClockCheck > 1 && window.backingScaleFactor != scale { resetImages() }
        if !isDragging && chase == nil && now - lastClockCheck > 1 && !NSScreen.screens.contains(where: { $0.frame.contains(anchor) }) {
            ScreenGeometry.forget()
            screenGone()        // his display went away: to his corner on the main one
        }

        lookAgain(now)
        if now >= checkAt { runCheck(now) }
        updateSlide(now)
        followThrow()
        if beam == nil, leapIn == nil { updateBrain(now, dt) }
        if roomBelow != wasRoomBelow {      // top corner or upside down: Bip at the top of his window, bubbles below
            wasRoomBelow = roomBelow
            // (His window turns around him, and his bubbles stay where they are on the screen.)
            stack.shift((roomBelow ? 1 : -1) * (winSize.height - areaSize.height))
            layout3D()
            lastSig = nil
        }
        updateJump(now, dt)
        updateParticles(dt)
        if let b = bubble, now >= b.end { bubble = nil }
        updatePose(now, dt)
        placeWindow()
        stack.keepGliding(in: vfa.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY).insetBy(dx: 2, dy: 2))
        putBubblesAway()
        placeSpeech()
        fitColumn(now, vfa, below: below)
        updateDeskRun(now, dt)
        updateLookUp(now, dt)
        // Nothing he draws goes under the glass over his head, his words or his bubbles, as long as he stays below it.
        bip3D?.ceiling = hanging || inNotch ? .infinity : min(speechBottom, stack.arcBottom ?? .infinity) - areaY - 2
        // Tucked in behind the edge, only a sliver of him shows: one look at his pose a second is plenty there.
        let tucked = hiding && !faded && !peekOut && slide == nil && now - lastMoving > 0.3
        if !unseen, opened == nil, !inNotch || stand.who == .him, !tucked || now - last3D >= 1 { update3D(now) }

        // The 3D view draws itself: the 2D layers only change for the pixel sprite, particles and speech.
        // (Touching them every tick made the window server recompose the window 60 times a second.)
        // (Of the 3D's pose, only sitting counts here: his speech bubble comes down with his head.)
        var seat = Pose()
        seat.crouch = pose.crouch && bubble != nil
        let sig = RenderSig(pose: style == .pixel ? pixelPose : seat, jump: style == .pixel ? jumpH.rounded() : 0,
                            bubble: bubble?.text, bubbleAlpha: (bubbleAlpha(now) * 50).rounded() / 50, unit: unit,
                            bubbleWindow: bubble != nil ? window.frame.origin : .zero,
                            bubbleSpot: bubble != nil ? speechSpot : nil)
        // Particles (hearts, z, notes) are small pixel sprites: 20 fps is plenty for them.
        let particlesDue = (!particles.isEmpty || particlesShown) && now - lastParticleDraw >= 1.0 / 20 - 0.003
        if !unseen, sig != lastSig || particlesDue {
            lastSig = sig
            updateLayers(now)
            layerUpdates += 1
            if particlesDue { lastParticleDraw = now }
        }
        if now - statsStart >= 2 {
            let span = now - statsStart
            renderStats = ["calques_par_s": Int((Double(layerUpdates) / span).rounded()),
                           "images_3d_par_s": Int((Double((bip3D?.framesPresented ?? 0) - frames3DAtStart) / span).rounded()),
                           "clignements_sans_3d": bip3D?.lidBlinks ?? 0,
                           "boucle_par_s": Int((Double(ticks) / span).rounded())]
            statsStart = now
            layerUpdates = 0
            ticks = 0
            frames3DAtStart = bip3D?.framesPresented ?? 0
        }

        // Only catch clicks when the pointer is on the bot itself.
        let wantMouse = !film && (((over || overBubble) && !foreignDrag) || isDragging || mouseIsDown)
        if window.ignoresMouseEvents == wantMouse { window.ignoresMouseEvents = !wantMouse }

        pointerNear = (opened == nil ? spriteRect : team.frame).insetBy(dx: -160, dy: -160).contains(m)
        // A button held down only matters near him: something dragged from elsewhere fades him within 40 points
        // (60 ticks a second from 160 points away, so the fade starts on time). A text selection, a window
        // dragged at the other end of the screen leave his loop as it was.
        let moving = act == .walk || act == .dragged || act == .dance || act == .wave || act == .stretch || act == .oops
            || slide != nil || jumpH > 0 || (opened.map { now - $0.since < 0.3 * $0.slow } ?? false) || beam != nil || leapIn != nil || growing != nil || swap != nil || peekaboo != nil || isDragging || mouseIsDown || (pressed && pointerNear)
            || abs(winAlpha - fade) > 0.01 || bodyAlpha != bodyFade
            || deskRun != nil || lookUp != lookUpTarget || feeling == .party || feeling == .dizzy || dizzyFromDrag || stack.gliding || teamWalks
        if moving { lastMoving = now }
        // Calm, with the pointer away from him and nothing on show, 15 ticks a second keep his breathing and
        // gaze smooth. Back to 30 as the pointer comes near (it is still 160 points away), while his speech
        // bubble fades in or out (its glass holds still in between), for particles, or a blink (from just before
        // it starts). Dozing (nobody at the Mac), 4 once nothing is on show any more: the pointer near him has not
        // moved for 5 minutes.
        let showing = speechFading(now) || !particles.isEmpty || particlesShown
        let lively = pointerNear || showing
            || (!asleep && (now > nextBlink - 0.1 || now < blinkUntil + 0.15))
        // (Peeking out and back in, his window slides and nothing in him has to settle afterwards.)
        let settle = hiding ? 0.1 : 0.6
        setTickRate(unseen ? Self.unseenRate : now - lastMoving < settle ? 60 : dozing && !showing ? 4 : lively ? 30 : 15)
    }

    /// Screen locked, displays asleep, another user on the Mac: `unseen` until it's over, then a look under him
    /// (what is in his corner may have changed meanwhile).
    private func watchUnseen() {
        let ws = NSWorkspace.shared.notificationCenter, dist = DistributedNotificationCenter.default()
        let pairs: [(NotificationCenter, Notification.Name, String, Bool)] = [
            (ws, NSWorkspace.screensDidSleepNotification, "écrans en veille", true),
            (ws, NSWorkspace.screensDidWakeNotification, "écrans en veille", false),
            (ws, NSWorkspace.sessionDidResignActiveNotification, "autre session", true),
            (ws, NSWorkspace.sessionDidBecomeActiveNotification, "autre session", false),
            (dist, Notification.Name("com.apple.screenIsLocked"), Self.lockedWhy, true),
            (dist, Notification.Name("com.apple.screenIsUnlocked"), Self.lockedWhy, false),
        ]
        for (center, name, why, on) in pairs {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.setUnseen(why, on)
                self?.updateVideoWatch()
                self?.followLock()
            }
        }
        for (name, on) in [("didstart", true), ("willstop", false), ("didstop", false)] {
            dist.addObserver(forName: Notification.Name("com.apple.screensaver." + name), object: nil, queue: .main) { [weak self] _ in
                self?.setScreenSaver(on)
            }
        }
        for (name, on) in [("Shown", true), ("Hidden", false)] {
            dist.addObserver(forName: Notification.Name("com.apple.screenLockUIIs" + name), object: nil, queue: .main) { [weak self] _ in
                self?.setLockUp(on)
            }
        }
        // Launched while the screen is locked (at login, say).
        if let d = CGSessionCopyCurrentDictionary() as? [String: Any], (d["CGSSessionScreenIsLocked"] as? Bool) == true {
            setUnseen(Self.lockedWhy, true)
            followLock()
        }
    }

    // MARK: - On the lock screen

    private static let lockedWhy = "écran verrouillé"
    private var lockScene: LockScene?
    /// The screen saver runs. Once it has locked the screen, macOS says it is over only when the password is in: the
    /// clock and the password field come up over it long before that (`lockUp`).
    private var screenSaver = false
    /// The clock and the password field are on the screen.
    private var lockUp = false
    private var lockDown: DispatchWorkItem?
    /// Him and how many sessions, while the screen is locked (off until you ask: others see that screen).
    var onLockScreen = UserDefaults.standard.bool(forKey: "lockScreen") {
        didSet {
            UserDefaults.standard.set(onLockScreen, forKey: "lockScreen")
            followLock()
        }
    }
    /// There, always in the notch, wherever he lives (on a Mac that has one). Off: he stays where he was.
    var lockInNotch = UserDefaults.standard.object(forKey: "lockInNotch") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(lockInNotch, forKey: "lockInNotch")
            followLock()
        }
    }

    /// It mostly ends because the screen is being unlocked: he does not show up for the tenth of a second left.
    private func setScreenSaver(_ on: Bool) {
        screenSaver = on
        guard !on else { lockUp = false; followLock(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.followLock() }
    }

    /// The clock and the password field also go away as the screen is unlocked, a moment before macOS says so: he waits
    /// to know which it is, not to blink on the way out.
    private func setLockUp(_ on: Bool) {
        lockDown?.cancel()
        lockDown = nil
        guard !on else { lockUp = true; followLock(); return }
        let w = DispatchWorkItem { [weak self] in
            self?.lockUp = false
            self?.followLock()
        }
        lockDown = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }

    private func followLock() {
        guard onLockScreen, unseenWhy.contains(Self.lockedWhy) else { lockScene?.end(); return }
        if lockScene == nil { lockScene = LockScene() }
        // The screen saver has the screen to itself, displays asleep, another user.
        guard !screenSaver || lockUp, unseenWhy == [Self.lockedWhy] else { lockScene?.pause(lastSessions); return }
        let place: LockPlace
        if livesInNotch || lockInNotch, var n = notch {
            n.side = peekaboo?.home ?? (notchSide == .auto ? n.side : notchSide == .left ? -1 : 1)
            place = .notch(n)
        } else {
            let at = roams ? pos : home ?? pos, s = screen(for: at)         // (roaming: the corner he was nearest)
            place = .corner(ScreenCorners.name(of: at, on: s), on: s.frame)
        }
        lockScene?.show(hero, unit: size, at: place, lastSessions)
    }

    /// For `GET /state`.
    var lockState: [String: Any] {
        ["option": onLockScreen, "economiseur": screenSaver, "heure_affichee": lockUp].merging(lockScene?.state ?? ["a_l_ecran": false]) { a, _ in a }
    }

    private func setUnseen(_ why: String, _ on: Bool) {
        if on { unseenWhy.insert(why) } else { unseenWhy.remove(why) }
        let was = unseen
        unseen = !unseenWhy.isEmpty
        guard unseen != was else { return }
        updateScrollWatch()
        if unseen {
            setTickRate(Self.unseenRate)
        } else {
            lastMoving = CACurrentMediaTime()       // back to full speed at once
            if let models = unseenSessions {
                unseenSessions = nil
                updateSessions(models)
            }
            stack.backInView()
            setTickRate(60)
            requestCheck("écran de retour", after: 0.8)
        }
    }

    /// Why he is not drawing, for `GET /state`.
    var unseenState: String { unseen ? "non (" + unseenWhy.sorted().joined(separator: ", ") + ")" : "oui" }

    private func layout3D() {
        guard let b = bip3D else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let a = areaSize
        b.layer.frame = NSRect(x: ((view.bounds.width - a.width) / 2).rounded(), y: areaY, width: a.width, height: a.height)
        CATransaction.commit()
        b.layout(size: a, unit: unit, feetPad: feetPad, scale: max(1, window.backingScaleFactor))
    }

    /// His 3D pose is worked out every tick, but given to SceneKit and drawn only when Bip visibly moved
    /// (each frame also costs the window server a screen recomposition). Ceiling: 60 fps in action,
    /// 30 when calm, 15 asleep.
    private func update3D(_ now: Double) {
        guard let b = bip3D else { return }
        let mood = face3D(now)
        let busy = act == .walk || act == .dragged || act == .dance || act == .wave || act == .stretch || act == .oops || peekaboo != nil
            || (slide != nil && !hiding) || jumpH > 0 || deskRun != nil || lookUp != lookUpTarget || mood.confetti || mood.dizzy
        let cap: Double = busy ? 60 : (act == .sleep ? 15 : 30)
        let dt = CGFloat(min(0.1, now - last3D))
        last3D = now
        var f = Bip3DFrame(pose: pose, act: act, lift: jumpH, walkDirX: walkDir.x,
                           running: running, now: now, dt: dt, maxFps: cap,
                           run: deskRun?.k ?? 0, runDir: deskRun?.dir ?? 0, runRate: deskRun?.rate ?? 0,
                           lookUp: lookUp, actTime: CGFloat(now - actStart), hang: hanging ? 1 : 0, mood: mood)
        f.still = dozing
        f.party = feeling == .party
        f.calm = reduceMotion
        if let b = beam, b.phase == .squash { f.prep = CGFloat(sin(.pi / 2 * min(1, (now - b.since) / Teleport.squash))) }
        if let h = hopPrep { f.prep = CGFloat(sin(.pi / 2 * min(1, max(0, 1 - (h.at - now) / Self.prepTime)))) }
        f.impact = landBlow
        landBlow = 0
        f.stride = walkTop > 0 ? min(1, walkSpeed / walkTop) : 1
        f.work = work
        f.cheer = act == .code && now < cheerUntil
        f.sway = pointerNear
        f.blinkOf = pose.eyes == .closed ? blinkOf : nil
        if let p = peekaboo { peekabooPose(&f, p, now) }
        b.update(f)
    }

    /// Hide-and-seek: he runs behind the camera and back, sideways; out at the other side, surprised for a moment.
    private func peekabooPose(_ f: inout Bip3DFrame, _ p: (phase: Peekaboo, start: Double, home: CGFloat), _ now: Double) {
        let t = now - p.start
        switch p.phase {
        case .hide, .back, .out:
            f.act = .walk
            f.running = p.phase != .out
            f.stride = 1
            // In, towards the notch; out, away from it (his side then: home, or the other one while he peeks).
            f.walkDirX = p.phase == .hide ? -p.home : p.home
        case .peek where t < 0.5:
            f.pose.eyes = .wide
            f.pose.lookX = -p.home * 0.7
            f.mood.brows = .up
            f.mood.mouth = .o
        default: break
        }
    }

    /// What his 3D face shows: brows and a mouth for what he is doing, and the feeling of the moment.
    private func face3D(_ now: Double) -> Mood3D {
        var m = Mood3D()
        switch act {
        case .idle: (m.brows, m.mouth) = (.soft, .smile)
        case .look: (m.brows, m.mouth) = (.flat, .smile)
        case .think: (m.brows, m.mouth) = (.focused, .flat)
        case .walk:
            if dodgeWalk && dodge != nil {
                (m.brows, m.mouth) = (.worried, .wavy)      // scurrying out of the way
                m.sweat = true
            } else {
                (m.brows, m.mouth) = (.soft, .smile)        // on his way, or back into his corner once it is free
            }
        case .sleep: break
        case .dance, .wave: (m.brows, m.mouth) = (.soft, .grin)
        case .code where now < cheerUntil:
            (m.brows, m.mouth) = (.soft, .grin)                     // another session just finished
        case .code:
            switch work {
            case .read: (m.brows, m.mouth) = (.focused, .flat)
            case .run: (m.brows, m.mouth) = (.soft, .flat)          // leaning back, waiting for it to finish
            case .web: (m.brows, m.mouth) = (.up, .smile)
            case .edit, .other: (m.brows, m.mouth) = (.focused, typingNow ? .tongue : .flat)
            }
        case .dragged: (m.brows, m.mouth) = (.up, .o)
        case .stretch: (m.brows, m.mouth) = (.soft, .yawn)
        case .alert: (m.brows, m.mouth) = (.worried, .wavy)
        case .oops:
            if now - actStart < 0.22 { (m.brows, m.mouth) = (.up, .o) } else { (m.brows, m.mouth) = (.worried, .smile); m.sweat = true }
        case .peek:
            if claudeMode == .waiting && !alertAcknowledged { (m.brows, m.mouth) = (.worried, .wavy) }
            else if hideNap { break }                                                   // asleep behind his edge
            else if now < hideWelcomeUntil { m.hearts = true; m.mouth = .grin }         // you are back
            else if peekOut && peekCheer { (m.brows, m.mouth) = (.soft, .grin) }      // a session finished
            else { m.brows = peekOut ? .up : .soft }
        }
        if deskRun != nil { (m.brows, m.mouth) = (.focused, .smile) }
        if lookUp > 0.5 { (m.brows, m.mouth) = (.up, .o) }          // Mission Control: wow
        // Petted (the pointer resting on him): heart eyes.
        let petted = (hoverStart.map { now - $0 > 0.8 } ?? false) && act != .sleep && act != .dragged && act != .alert && !hiding
        if petted || feeling == .hearts { m.hearts = true; m.brows = .none; m.mouth = .grin }
        switch feeling {
        case .party?: (m.brows, m.mouth) = (.soft, .grin); m.confetti = !reduceMotion; m.hearts = false
        case .dizzy?: m.dizzy = true; m.brows = .none; m.mouth = .wavy; m.hearts = false
        case .yawn?: (m.brows, m.mouth) = (.soft, .yawn); m.hearts = false
        case .coffee?: m.mug = true; if !m.hearts { (m.brows, m.mouth) = (.flat, .smile) }
        case .sulk?: (m.brows, m.mouth) = (.angry, .pout); m.turn = sulkDir * 0.55; m.hearts = false
        default: break
        }
        if act == .dragged && dizzyFromDrag { m.dizzy = true; m.brows = .none; m.mouth = .wavy }
        return m
    }

    /// Seconds since you last touched the Mac: a key, the pointer, a click, a scroll (macOS's own counters,
    /// read at most every 0.2 s; which key, Bip never sees). The count of any input costs about 20 µs: only
    /// read when neither a key nor the pointer already says you are here.
    private func userIdle(_ now: Double) -> Double {
        if now - cachedIdle.at > 0.2 {
            let keys = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
            let cheap = min(now - lastMouseMove, keys)
            let any = cheap < 1 ? cheap : Self.anyInput.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) } ?? keys
            cachedIdle = (now, keys, any)
        }
        let since = now - cachedIdle.at
        return min(now - lastMouseMove, cachedIdle.keys + since, cachedIdle.any + since)
    }
    private static let anyInput = CGEventType(rawValue: ~0)     // kCGAnyInputEventType

    // MARK: - Brain

    /// Claude's news wait at most this long for a feeling under way (a coffee, a party, a sulk, a dizzy spell).
    private static let feelingGrace = 1.5

    /// `waits`: work for Claude (coding, raising a hand) does not cut a feeling short, the mug or the confetti
    /// gone from one frame to the next: the feeling goes on at most `feelingGrace`, ends (its extras fade out),
    /// then the work begins. Anything else (an "oops", a grab) still ends it at once, as softly.
    private func start(_ a: Act, _ now: Double, _ duration: Double, waits: Bool = true) {
        if afterChase(a) { return }
        if waits, a == .code || a == .alert, feeling != nil {
            let at = min(actEnd, now + Self.feelingGrace)
            if at > now {
                pending = (a, duration, at)
                actEnd = at
                return
            }
        }
        pending = nil
        if a == .walk && act != .walk { walkSpeed = 0 }
        if a == .alert && act != .alert { nudgeAt = now + .random(in: 45...60); nudgeUntil = 0 }
        act = a
        actStart = now
        actEnd = now + duration
        beatIndex = -1
        followCursor = false
        called = false
        greetOnArrive = false
        wakeOnAnyInput = false
        dozing = false
        alertOnArrive = false
        running = false
        dodgeWalk = false
        feeling = nil
        if a != .walk { target = nil }
    }

    /// `a` for `duration`, with `f` on his face meanwhile.
    private func feel(_ f: Feeling, _ a: Act, _ now: Double, _ duration: Double) {
        if afterChase(a) { return }
        start(a, now, duration)
        feeling = f
    }

    private var today: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// His first quiet moment of the morning (around when you usually start: see `Rhythm`), with you there to
    /// see it (not alone at dawn, not before he has welcomed you back): a coffee, once a day.
    private func coffeeDue(_ now: Double) -> Bool {
        coffeeDay != today && claudeMode == .idle && !unseen && userIdle(now) < Self.awayAfter && rhythm.morning(Date())
    }

    private func haveCoffee(_ now: Double) {
        coffeeDay = today
        UserDefaults.standard.set(coffeeDay, forKey: "coffeeDay")
        feel(.coffee, .idle, now, 7)
        sayAmbient(voice.coffee.randomElement()!, 3)
    }

    private func yawn(_ now: Double) {
        feel(.yawn, .idle, now, 2.2)
    }

    /// Yawns: now and then, more in the evening (around when you usually stop), and more still when nothing
    /// has happened for a while.
    private func yawnWeight(_ now: Double) -> Double {
        1.5 + (rhythm.evening(Date()) ? 4 : 0) + (now - lastExcite > 600 ? 4 : 0)
    }

    /// A change of mood for something that happened (not petting, not the slow drift), noted for `GET /state`.
    private func moodHit(_ why: String, energy e: Double = 0, affection a: Double = 0) {
        mood.nudge(energy: e, affection: a)
        func signed(_ v: Double) -> String { v == 0 ? "=" : String(format: "%+.2f", v) }
        moodLog = Array((moodLog + ["\(Self.clock.string(from: Date())) \(why) : énergie \(signed(e)), affection \(signed(a))"]).suffix(6))
    }
    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// Once a minute: you were active in the last minute? Then it counts for your usual day (see `Rhythm`).
    /// His mood: what wears him down costs a little once per episode, never by the minute, so it cannot run
    /// down to nothing; a night, your absence, Claude waiting or him hiding while you are away cost nothing.
    /// Sleep (in his corner or behind his edge) rests him.
    /// Petting, parties and your return (see `updateBrain`, `cameBack`) do the rest, and between all that it
    /// drifts back to the middle (see `Mood.minute`).
    private func everyMinute(_ now: Double) {
        let idle = userIdle(now), here = idle < Self.awayAfter && !unseen      // (not a key on the lock screen)
        if here { rhythm.active(at: Date()) }
        // Claude waiting for your answer, more than 2 minutes counted while you are there: once per wait.
        if claudeMode == .waiting && !alertAcknowledged {
            if here {
                waitMinutes += 1
                if waitMinutes == 3 { moodHit("Claude t'attend depuis 3 min", energy: -0.03, affection: -0.01) }
            }
        } else {
            waitMinutes = 0
        }
        // Hidden more than 3 minutes while you were there: once per hiding.
        if hiding, !hideHurt, hideSeen > 180 { hideHurt = true; moodHit("caché depuis 3 min, toi présent", affection: -0.02) }
        if act == .sleep || hideNap { mood.nudge(energy: 0.01) }
        // Nothing has happened for 10 minutes, you there and Claude resting (not while it works): once per lull.
        else if here, claudeMode == .idle, now - lastExcite > 600, boredFor != lastExcite {
            boredFor = lastExcite
            moodHit("rien ne se passe depuis 10 min", energy: -0.02)
        }
        mood.minute()
    }

    private func nextActivity(_ now: Double) {
        // Not while a card waits for your answer or the pointer is on a bubble: they would move with him. (An
        // alert ending right now does not count.)
        let held = cardHold(alert: false) != nil
        // Claude Code comes first: Bip works while Claude works, and comes to you when Claude needs you.
        if !wander, !inNotch {
            if let h = home, !NSScreen.screens.contains(where: { $0.frame.contains(h) }) { home = cornerPoint(near: pos) }   // display unplugged
            // Back to his spot first (or to where he moved aside), wherever he was interrupted, unless `held`.
            if let d = dodge {
                if hypot(d.x - pos.x, d.y - pos.y) > 2 { if !held { walkAside(to: d, now); return } }
                else if hide != nil { startHide(now); return }      // at his corner: out of sight from there
            } else if let h = home, hypot(h.x - pos.x, h.y - pos.y) > 2, !held {
                walkAside(to: h, now); return
            }
        }
        if claudeMode == .waiting && !alertAcknowledged { start(.alert, now, .infinity); return }
        if claudeMode == .working { start(.code, now, 3600); return }
        let quiet = quietReason(now) != nil     // you type: no stretch, no yawn
        if coffeeDue(now) { haveCoffee(now); return }
        let night = rhythm.night(Date())        // from when you usually stop until you usually start
        // His mood (1 at its usual middle): full of energy he does more, tired he yawns and naps more and
        // rests longer; fond of you, his eyes stay on you rather than wandering about.
        let e = mood.energy, fond = mood.affection
        let lively = 0.58 + 0.7 * e, tired = 1.6 - e, rest = 1.3 - 0.5 * e
        if !wander {
            // Stays put and lives quietly: breathing, glances, a stretch now and then, naps at night.
            let calm: [Choice] = [
                (30 * rest, "idle", { self.start(.idle, now, .random(in: 3...7) * rest) }),
                (9 * lively * (1.42 - 0.7 * fond), "look", { self.start(.look, now, .random(in: 2.5...4)) }),
                (4 * lively, "think", { self.start(.think, now, .random(in: 2.5...4)) }),
                (quiet ? 0 : 2 * lively, "stretch", { self.start(.stretch, now, 1.4) }),
                (quiet ? 0 : yawnWeight(now) * tired, "yawn", { self.yawn(now) }),
                ((night ? 12 : 0.5) * tired, "sleep", { self.startSleep(now, long: false) }),
            ]
            if !pick(calm) { start(.idle, now, 3) }
            return
        }
        let options: [(w: Double, id: String, run: () -> Void)] = [
            (28 * lively, "walk", { self.walkRandom(now) }),
            (16 * rest, "idle", { self.start(.idle, now, .random(in: 1.5...4)) }),
            (10, "look", { self.start(.look, now, .random(in: 2.5...4)) }),
            (8, "code", { self.startCode(now) }),
            (5 * lively, "dance", { self.startDance(now) }),
            (8 * (0.7 + 0.5 * fond), "chat", { self.chatter(now) }),
            (5 * (0.4 + fond), "visit", { self.visitCursor(now, run: false) }),
            (4, "think", { self.startThink(now) }),
            ((night ? 22 : 2.5) * tired, "sleep", { self.startSleep(now, long: false) }),
            (3 * lively, "hop", { self.start(.idle, now, 1.2); self.hop(1) }),
            (quiet ? 0 : yawnWeight(now) * tired, "yawn", { self.yawn(now) }),
        ]
        let staying: Set<String> = reduceMotion ? ["walk", "visit", "hop", "dance"] : held ? ["walk", "visit"] : []
        if !pick(options.filter { !staying.contains($0.id) }) { start(.idle, now, 2) }
    }

    private typealias Choice = (w: Double, id: String, run: () -> Void)

    /// One of `options` by weight; what he did in his last three choices is a third as likely, so he does
    /// not repeat himself. Resting and walking about are not repeats.
    private func pick(_ options: [Choice]) -> Bool {
        let w = options.map { o in o.w * (o.id != "idle" && o.id != "walk" && recentChoices.contains(o.id) ? 0.3 : 1) }
        let total = w.reduce(0, +)
        guard total > 0 else { return false }
        var r = Double.random(in: 0..<total)
        for (o, wi) in zip(options, w) {
            guard r < wi else { r -= wi; continue }
            recentChoices = Array((recentChoices + [o.id]).suffix(3))
            o.run()
            return true
        }
        return false
    }

    /// His eyes go to (`x`, `y`) for a moment, if he is only resting (see `glance`); not too often. Quiet mode
    /// does not stop it: only his eyes move.
    private func glanceAt(_ x: CGFloat, _ y: CGFloat, _ now: Double) {
        guard act == .idle || act == .look, feeling == nil, hoverStart == nil, now - lastGlance > 4 else { return }
        lastGlance = now
        glance = (x, y, now + 0.9)
    }

    private func walkRandom(_ now: Double) {
        let vf = screen(for: pos).visible
        var dest = pos
        for _ in 0..<10 {
            dest = CGPoint(x: .random(in: vf.minX...vf.maxX), y: .random(in: vf.minY...vf.maxY))
            let d = hypot(dest.x - pos.x, dest.y - pos.y)
            if d > 120 && d < 650 { break }
        }
        start(.walk, now, 40)
        target = clamp(dest, vf)
        running = Double.random(in: 0...1) < 0.12
    }

    /// How far under the pointer he stands, come to it: the top of his head just below it.
    private var underPointer: CGFloat { 11 + build.up }

    private func cursorSpot() -> CGPoint {
        clamp(CGPoint(x: mouse.x, y: mouse.y - underPointer * unit), screen(for: mouse).visible)
    }

    private func visitCursor(_ now: Double, run: Bool) {
        dodge = nil                 // his new spot will be wherever he meets the pointer
        hide = nil
        slide = nil
        start(.walk, now, 15)
        followCursor = true
        greetOnArrive = true
        running = run
        target = cursorSpot()
    }

    private func startThink(_ now: Double) {
        start(.think, now, .random(in: 2.5...4))
        sayAmbient(voice.think.randomElement()!, 2.5)
    }

    private func startCode(_ now: Double) {
        start(.code, now, .random(in: 7...14), waits: false)
        sayAmbient(voice.codeLines.randomElement()!, 3)
    }

    private func startDance(_ now: Double) {
        start(.dance, now, .random(in: 4.5...7.5))
        if Bool.random() { sayAmbient(voice.danceLines.randomElement()!, 2.5) }
    }

    private func startSleep(_ now: Double, long: Bool, auto: Bool = false) {
        start(.sleep, now, long ? 3600 : .random(in: 20...50))
        wakeOnAnyInput = auto
        lastEmit = now
        sayAmbient(voice.sleep.randomElement()!, 2)
    }

    /// A stretch, then on with his day (his morning coffee, if it is due, at the next quiet moment). Your
    /// return after a long absence is welcomed elsewhere (see `cameBack`).
    private func wakeUp(_ now: Double) {
        start(.stretch, now, 1.4)
        sayAmbient(voice.wake.randomElement()!, 2.5)
        hop(0.5)
    }

    /// Away this long (wall clock), you are welcomed back when you touch the Mac again.
    private static let welcomeAfter: TimeInterval = 600

    /// Every tick: are you at the Mac (see `Presence`)? Back after `welcomeAfter`, you are welcomed.
    private func trackPresence(_ now: Double) {
        // A card opened over a full-screen video is not your return: the news waits for the end of it.
        let absent = unseen || videoCard
        let idle = absent ? .infinity : userIdle(now)       // (the counters need no reading while unseen)
        // Hidden: only the time you are there to see it counts.
        if hiding, idle < Self.awayAfter { hideSeen += min(0.5, max(0, now - lastPresenceTick)) }
        lastPresenceTick = now
        if let away = presence.update(idle: idle, unseen: absent), away >= Self.welcomeAfter || partyOwed { cameBack(away, now) }
    }

    /// You are back after `away` seconds, the screen on show. A party was due meanwhile (a long job, the last of your
    /// sessions done): here it is, with the news, unless Claude waits for you now. Otherwise only after
    /// `welcomeAfter`: whatever he is doing, he tells you what Claude did meanwhile ("While you were away: Y is
    /// waiting for you, X finished"). Asleep, he wakes with heart eyes first; asleep behind his edge, he peeks out
    /// with them. His coffee waits for his next quiet moment (see `coffeeDue`). Hidden, his count of the time you
    /// left him there starts again.
    private func cameBack(_ away: TimeInterval, _ now: Double) {
        let celebrate = partyOwed && claudeMode != .waiting && act != .dragged && !movingAside
        partyOwed = false
        guard away >= Self.welcomeAfter || celebrate else { return }
        lastExcite = now
        if away >= Self.welcomeAfter {
            moodHit("ton retour après \(Int(away / 60)) min", affection: 0.03)
            hideSeen = 0
        }
        let note = claudeAwayNote?(away)
        var did: String
        // Long enough to read it all: a few names take four lines.
        let noteTime = note.map(SpeechPill.readingTime) ?? 2.6
        if hiding, hideNap {
            hideNap = false
            hideWelcomeUntil = now + 2.6        // out for a look, heart eyes, then back in (see `.peek`)
            peekNext = hideWelcomeUntil
            peekCheer = false
            say(note ?? voice.welcome.randomElement()!, noteTime)
            did = "caché, réveillé : coup d'œil, yeux en cœur"
        } else if celebrate {
            party(now)
            say(note ?? voice.welcome.randomElement()!, noteTime)
            did = "la fête, gardée pour ton retour"
        } else if act == .sleep {
            feel(.hearts, .wave, now, 2.6)
            say(note ?? voice.welcome.randomElement()!, noteTime)
            hop(0.7)
            did = "réveillé, yeux en cœur"
        } else if let note, act != .dragged {
            say(note, noteTime)
            did = "éveillé (\(act)) : la phrase seule"
        } else {
            did = "éveillé (\(act)) : rien à dire"
        }
        if let note { did += " : « \(note) »" }
        lastReturn = (Date(), away, did)
    }

    /// A long job done, or the last of your sessions: the party, confetti and all. With Reduce motion, a wave.
    private func party(_ now: Double) {
        guard !reduceMotion else { wave(now, nil); return }
        feel(.party, .dance, now, 2.6)
        hop(0.8)
        emitHeart()
    }

    /// Small talk nobody asked for: only when Bip roams (the calm mode stays silent).
    private func sayAmbient(_ text: String, _ duration: Double) {
        if wander { say(text, duration) }
    }

    private func wave(_ now: Double, _ text: String?) {
        start(.wave, now, 2.2)
        if let t = text { say(t, 3) }
        hop(0.6, prep: true)
    }

    private func chatter(_ now: Double) {
        let text = Double.random(in: 0...1) < 0.2 ? txt.time(Date()) : voice.chatter.randomElement()!
        if Bool.random() { wave(now, text) } else { start(.idle, now, 3.5); say(text, 3.5) }
    }

    private func arrive(_ now: Double) {
        let greet = greetOnArrive, aside = dodgeWalk
        followCursor = false
        greetOnArrive = false
        dodgeWalk = false
        if !wander && !aside {                      // a spot he only moved to while his own is covered stays temporary
            setHome(pos)
            requestCheck("arrivé dans son coin", after: 0.6)
        }
        target = nil
        if greet {
            wave(now, voice.greet.randomElement()!)
        } else if aside && hide != nil {
            startHide(now)
        } else {
            nextActivity(now)
        }
    }

    /// One step of a walk or a run towards `t`, at most at `top` points per second; true once there. Off at once
    /// (full speed in about 0.1 s), then braking over the last stretch: he slows into his spot instead of stopping dead.
    private func step(to t: CGPoint, top: CGFloat, _ dt: CGFloat) -> Bool {
        let dx = t.x - pos.x, dy = t.y - pos.y, d = hypot(dx, dy)
        let brake = max(2 * unit, top * 0.09)
        walkSpeed += (top * min(1, max(0.3, d / brake)) - walkSpeed) * min(1, dt * 20)
        walkTop = top
        let step = walkSpeed * dt
        guard d > max(1.5, step) else { pos = t; return true }
        pos.x += dx / d * step
        pos.y += dy / d * step
        walkDir = CGPoint(x: dx / d, y: dy / d)
        if abs(dx) > 0.5 { facing = dx > 0 ? 1 : -1 }
        return false
    }

    /// How long he squashes down before a wanted jump (`prep`). A start (the "oops") has none.
    private static let prepTime = 0.07

    private func hop(_ strength: CGFloat, prep: Bool = false) {
        guard jumpH < 0.5 && !isDragging && !reduceMotion else { return }
        if prep {
            hopPrep = (max(strength, hopPrep?.strength ?? 0), hopPrep?.at ?? CACurrentMediaTime() + Self.prepTime)
        } else {
            hopPrep = nil
            jumpV = 26 * unit * strength
        }
    }

    private func say(_ text: String, _ duration: Double) {
        guard bubblesEnabled else { return }
        let now = CACurrentMediaTime()
        bubble = (text, now, now + duration)
    }

    private func updateBrain(_ now: Double, _ dt: CGFloat) {
        trackPresence(now)
        if now - lastClockCheck > 1 {
            lastClockCheck = now
            sampleTyping(now)
            if now - lastMinute >= 60 { lastMinute = now; everyMinute(now) }
            let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
            if let h = c.hour, let mi = c.minute, mi == 0, h != lastHour {
                lastHour = h
                if wander && act != .sleep && act != .dragged { wave(now, txt.hour(h).randomElement()!) }
            }
        }
        // The feeling has ended: Claude's work begins, if Claude still needs it.
        if let p = pending, now >= p.at {
            pending = nil
            let testing = (testWork?.until ?? 0) > now
            let still = p.act == .code ? claudeMode == .working || testing
                : (claudeMode == .waiting && !alertAcknowledged) || now < testWaitUntil
            if still { start(p.act, now, p.duration, waits: false) }
        }

        if chase != nil { runAfterYou(now, dt); return }
        switch act {
        case .walk:
            // Roaming, he stops where he is as soon as a card shows buttons or the pointer is on a bubble. Called,
            // he comes all the same.
            if wander, !called, cardHold(alert: false) != nil { start(.idle, now, 2); return }
            if followCursor { target = cursorSpot() }
            guard let t = target else { nextActivity(now); return }
            if reduceMotion { pos = t; arrive(now); return }
            // A dash aside still takes 0.4 s at most.
            let top = dodgeWalk ? max(26 * unit, dodgeSpeed) : (running ? 26 : 11) * unit
            if step(to: t, top: top, dt) || now > actEnd { arrive(now) }

        case .sleep:
            let idle = userIdle(now)
            dozing = idle >= Self.unwatchedAfter
            // A few z to fall asleep, then only now and then: a whole night of floating z would keep the screen busy.
            // None while he dozes (nobody to see them), nor over a full screen app.
            if !dozing, now - lastEmit > (now - actStart < 15 ? 1.3 : 8) { lastEmit = now; emitZ() }
            // Nobody to wake up for (you are away, or the screen is locked or dark): the nap goes on, quietly,
            // until you are back (see `cameBack`). Nothing that happens on the lock screen wakes him.
            if now > actEnd, unseen || idle >= Self.awayAfter { wakeOnAnyInput = true; actEnd = now + 3600 }
            // (In the notch, your pointer near him opens it, and he wakes up in there: see `updateTeam`.)
            let near = !unseen && !inNotch && hypot(mouse.x - pos.x, mouse.y - (pos.y + 4 * unit)) < 140
            // Any input since he last looked, so that a single key wakes him. From 15 ticks a second up, 0.3 s
            // covers it (macOS's counters are read at most every 0.2 s: `userIdle`); dozing, at 4, the last tick
            // may be 0.25 s ago or more.
            let touched = idle < (tickHz < 10 ? max(0.3, tickGap + 0.25) : 0.3)
            let woken = now - actStart > 2.5 && !unseen && ((near && now - lastMouseMove < 0.25) || (wakeOnAnyInput && touched))
            if woken || now > actEnd { wakeUp(now) }

        case .dance:
            if feeling == .party, actStart != lastParty { lastParty = actStart; moodHit("la fête", energy: 0.04, affection: 0.02) }
            let k = Int((now - actStart) / 0.42)
            if k != beatIndex {
                beatIndex = k
                if jumpH <= 0, !reduceMotion { jumpV = 13 * unit }
                if k % 2 == 0 && feeling != .party { emitNote() }
            }
            if now > actEnd { nextActivity(now) }

        case .code:
            // Bits of code fly from the keyboard only while he types (not while he reads, waits or searches).
            let typing = typingNow && (work == .edit || work == .other)
            if style == .pixel && typing && now - lastEmit > 0.24 { lastEmit = now; emitCode() }
            if claudeMode == .waiting && !alertAcknowledged { start(.alert, now, .infinity); return }
            if claudeMode == .working {
                actEnd = max(actEnd, now + 60)
            } else if now > actEnd {
                nextActivity(now)
            }

        case .dragged:
            break

        case .oops:
            // Startled, a look at what he covered, a little bow: then off to the spot found for him.
            if now > actEnd { nextActivity(now) }

        case .peek:
            // Out of sight behind the edge: a peek now and then; out he stays while Claude needs you.
            guard let h = hide else { nextActivity(now); return }
            let needed = claudeMode == .waiting && !alertAcknowledged
            let welcome = now < hideWelcomeUntil
            // You away (nothing touched for 2 min 30, or the screen unseen) and Claude resting: he naps right
            // where he is, as he would in his corner; your return wakes him (see `cameBack`).
            let away = unseen || userIdle(now) > 150
            if hideNap, needed || (!napAsked && (claudeMode != .idle || !away)) {
                hideNap = false
            } else if !hideNap, !needed, !welcome, !peekCheer, claudeMode == .idle, away {
                hideNap = true
            }
            dozing = hideNap && userIdle(now) >= Self.unwatchedAfter
            if h.fades {
                peekOut = needed || welcome         // faded: no peeking, only clearer while Claude needs you
            } else if slide == nil {
                if needed || welcome {
                    // (Not from under your pointer either: his bubbles would go with him.)
                    if !peekOut, !bubbleHovered { peekOut = true; slideTo(hidePoint(h, peek: true), 0.2, now, holds: true) }
                } else if hideNap {
                    if peekOut { peekOut = false; slideTo(hidePoint(h, peek: false), 0.28, now, holds: true) }
                } else if now >= peekNext, bubbleHovered || hoverStart != nil {
                    peekNext = now + 0.3        // his bubbles go with him: not from under your pointer, nor as it calls him
                } else if now >= peekNext, !peekOut, !peekCheer, unseen || quietReason(now) != nil {
                    // Quiet mode (see `quietReason`) or nobody to see him (screen locked or asleep): the next peek waits.
                    peekNext = now + 2
                } else if now >= peekNext {
                    peekOut.toggle()
                    slideTo(hidePoint(h, peek: peekOut), peekOut ? 0.2 : 0.28, now, holds: true)
                    if peekOut {
                        peekNext = now + .random(in: Self.peekFor)
                        nextLookChange = 0
                    } else {
                        peekCheer = false
                        peekNext = now + .random(in: Self.peekEvery)
                    }
                }
            }

        case .alert:
            // In place: he turns to the bubble and raises a hand towards it. The bubble says what it is.
            let waiting = (claudeMode == .waiting && !alertAcknowledged) || now < testWaitUntil
            if !waiting { nextActivity(now); return }
            // A wait in steps: the hand up and waving the first seconds, then held still (nothing to draw); a
            // little hop towards the card every 45–60 s while you are at the Mac, none while you are away.
            let k = now - actStart
            if k > Self.alertWave, now >= nudgeAt {
                nudgeAt = now + .random(in: 45...60)
                if userIdle(now) < Self.awayAfter {
                    nudgeUntil = now + 0.7
                    hop(0.35)
                }
            }
            if style == .pixel && (k < Self.alertWave || now < nudgeUntil) && now - lastEmit > 1.4 { lastEmit = now; emitBang() }

        case .idle, .look, .think:
            if claudeMode == .idle && now - actStart > 1 && userIdle(now) > 150 && feeling == nil {
                startSleep(now, long: true, auto: true); return
            }
            if now > actEnd {
                if feeling == .sulk { wave(now, voice.forgive.randomElement()!); return }      // sulked enough
                nextActivity(now)
            }

        case .wave, .stretch:
            if now > actEnd { nextActivity(now) }
        }

        // Petting: hover the pointer over Bip (not while he sulks, nor while Claude waits for you: no hearts then).
        if let hs = hoverStart, now - hs > 0.8, act != .sleep, act != .dragged, act != .alert, feeling != .sulk, now - lastHeart > 0.5 {
            lastHeart = now
            mood.nudge(energy: 0.001, affection: 0.004)       // about +0.1 for 12 s of petting
            emitHeart()
        }
    }

    // MARK: - Animation

    /// Claude needs you: the hand waves this long, then is held still; after `alertWorry` he looks at you,
    /// worried. No more hops once you have not touched the Mac for `awayAfter`.
    private static let alertWave = 6.0, alertWorry = 180.0, awayAfter = 60.0

    private func updateJump(_ now: Double, _ dt: CGFloat) {
        if let h = hopPrep, now >= h.at {           // squashed long enough: off he goes
            hopPrep = nil
            if jumpH < 0.5 && !isDragging { jumpV = 26 * unit * h.strength }
        }
        guard jumpH > 0 || jumpV > 0 else { return }
        jumpV -= 130 * unit * dt
        jumpH = min(jumpH + jumpV * dt, 4.8 * unit)
        jumpPeak = max(jumpPeak, jumpH)
        if jumpH <= 0 {
            jumpH = 0; jumpV = 0
            if jumpPeak > 0.9 * unit { landedAt = now }     // a real jump: the pixel sprite squats as he lands
            jumpPeak = 0
        }
    }

    /// Thrown into his corner (the slide that starts fast and settles): he flies there in an arc, timed to come
    /// down just as he arrives, and lands with a squash.
    private func followThrow() {
        if let s = slide, s.easeOut {
            guard s.start != thrownAt else { return }
            thrownAt = s.start
            if !isDragging, !reduceMotion {
                hopPrep = nil
                jumpV = 65 * unit * CGFloat(s.duration)      // up and down again in `duration`: 130 u/s² of gravity
            }
        } else if thrownAt >= 0 {
            thrownAt = -1
            if !isDragging, !reduceMotion { landBlow = 1 }
        }
    }

    private func updateParticles(_ dt: CGFloat) {
        if inNotch { particles.removeAll(); return }            // they would fly off the top of the screen
        guard !particles.isEmpty else { return }
        for i in particles.indices {
            particles[i].age += dt
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
        }
        particles.removeAll { $0.age >= $0.life }
    }

    private func emitHeart() {
        let u = unit
        particles.append(Particle(kind: .heart, x: .random(in: -4 * u...4 * u), y: -(8 + build.up) * u - jumpH,
                                  vx: .random(in: -12...12), vy: -50, life: 1.3))
    }

    private func emitZ() {
        let u = unit
        let big = Bool.random()
        particles.append(Particle(kind: .z(big: big),
                                  x: 5 * u, y: -(build.headAsleep - 0.4) * u, vx: 10, vy: -22, life: 2.4))
    }

    private func emitNote() {
        let u = unit
        particles.append(Particle(kind: .note(["♪", "♫"].randomElement()!),
                                  x: .random(in: -6 * u...6 * u), y: -(9 + build.up) * u - jumpH,
                                  vx: .random(in: -15...15), vy: -40, life: 1.5))
    }

    private func emitBang() {
        let u = unit
        particles.append(Particle(kind: .bang, x: .random(in: -2 * u...2 * u), y: -(10 + build.up) * u - jumpH,
                                  vx: .random(in: -8...8), vy: -45, life: 1.0))
    }

    private func emitCode() {
        let u = unit
        let chars = ["{", "}", "<", ">", "/", ";", "0", "1", "=", "(", ")", "*"]
        if style == .threeD {   // from the sides of the laptop, clear of the face
            let side: CGFloat = Bool.random() ? 1 : -1
            particles.append(Particle(kind: .code(chars.randomElement()!),
                                      x: 2 * u + side * .random(in: 2.4 * u...3.8 * u), y: -2.4 * u,
                                      vx: side * .random(in: 4...18), vy: -36, life: 1.2))
            return
        }
        particles.append(Particle(kind: .code(chars.randomElement()!),
                                  x: .random(in: -3 * u...3 * u), y: -4.5 * u,
                                  vx: .random(in: -14...14), vy: -38, life: 1.2))
    }

    private func bubbleAlpha(_ now: Double) -> CGFloat {
        guard let b = bubble else { return 0 }
        return CGFloat(max(0, min(1, (now - b.start) / Self.speechFadeIn, (b.end - now) / Self.speechFadeOut)))
    }
    private static let speechFadeIn = 0.12, speechFadeOut = 0.3

    /// His speech bubble is fading in, or out: from its start, and from a little before its fade out begins
    /// (the next tick may be 1/15 s away), until it is gone. In between, its glass holds still: the loop needs
    /// no more ticks for it.
    private func speechFading(_ now: Double) -> Bool {
        guard let b = bubble, bubblesEnabled else { return false }
        return now - b.start < Self.speechFadeIn || b.end - now < Self.speechFadeOut + 0.1
    }

    private func updatePose(_ now: Double, _ dt: CGFloat) {
        let u = unit
        var p = Pose()
        if act == .code { updateWork(now) }

        // Where to look: at the pointer by default.
        var tx: CGFloat = 0, ty: CGFloat = 0
        let mdx = mouse.x - pos.x, mdy = mouse.y - (pos.y + jumpH + build.eyes * u)
        if hypot(mdx, mdy) < 800 {
            let k = 5 * u + 60
            tx = max(-1, min(1, mdx / k))
            ty = max(-1, min(1, -mdy / k))
        }
        switch act {
        case .walk:
            tx = walkDir.x
            ty = -walkDir.y * 0.7
        case .look:
            // Calm looks around: mostly a small turn, now and then a longer look aside, each held a while.
            if now > nextLookChange {
                var t: CGFloat = Double.random(in: 0..<1) < 0.15 ? (Bool.random() ? 0.9 : -0.9) : [-0.5, -0.25, 0, 0.25, 0.5].randomElement()!
                if abs(t - lookTarget) < 0.2 { t = t == 0 ? (Bool.random() ? 0.35 : -0.35) : -t }    // a real change
                lookTarget = t
                nextLookChange = now + .random(in: 1.4...3)
            }
            tx = lookTarget; ty = 0
        case .think:
            tx = 0.8; ty = -1
        case .code:
            switch work {
            case .read:
                // Line by line: four stops along a line, then back to the start of the next one (four lines).
                // Jumps, not a drift: a few frames per stop, nothing in between.
                if now > nextLookChange {
                    readFix = (readFix + 1) % 16
                    nextLookChange = now + (readFix % 4 == 0 ? 0.55 : .random(in: 0.34...0.5))
                }
                tx = -0.75 + 0.5 * CGFloat(readFix % 4); ty = 0.7 + 0.1 * CGFloat(readFix / 4)
            case .run:
                tx = 0.1; ty = 0.5                      // eyes on the screen from a little further, waiting
            case .web:
                if now > nextLookChange {               // head up, glancing over the page
                    lookTarget = [-0.6, -0.1, 0.4, 0.7].randomElement()!
                    nextLookChange = now + .random(in: 0.9...1.8)
                }
                tx = lookTarget; ty = -0.75
            case .edit, .other:
                tx = typingNow ? CGFloat(sin(now * 1.3)) * 0.35 : 0; ty = typingNow ? 1 : 0.6
            }
        case .alert:
            // Three minutes on: he turns to you, worried.
            if now - actStart > Self.alertWorry { tx = 0; ty = 0 } else { tx = bubbleSide * (inNotch ? 0.3 : 0.85); ty = inNotch ? 0.8 : -0.3 }
        case .sleep:
            tx = 0; ty = 0
        case .oops:
            tx = 0; ty = now - actStart < 0.12 ? 0 : 1     // then down, at what he was standing on
        default:
            break
        }
        if let g = glance {                                     // a quick look at a bubble, at the screen
            if now >= g.until { glance = nil } else if act == .idle || act == .look { tx = g.x; ty = g.y }
        }
        if act == .code, now < cheerUntil { (tx, ty) = bubblesAt }   // at its bubble
        if feeling == .sulk { tx = sulkDir; ty = -0.3 }        // not looking at you
        if feeling == .dizzy { tx = CGFloat(sin(now * 3)) * 0.6; ty = CGFloat(cos(now * 3)) * 0.4 }
        // Hiding: turned towards the screen. Peeking out, he glances around, or at the pointer when it is near.
        if hiding, let h = hide {
            let near = hypot(mdx, mdy) < 320
            if peekOut, !near, now > nextLookChange {
                lookTarget = [-1, -0.5, 0.5, 1].randomElement()!
                nextLookChange = now + .random(in: 0.6...1.2)
            }
            if h.dir.x != 0 {
                tx = -h.dir.x * (near && peekOut ? max(0.5, abs(tx)) : peekOut ? 0.6 + 0.4 * abs(lookTarget) : 0.8)
                ty = peekOut && !near ? lookTarget * 0.35 : near ? ty : 0
            } else {
                // Head down from the top, his left and his "up" are the screen's right and down: up he looks.
                let flip: CGFloat = h.dir.y > 0 ? -1 : 1
                tx = near ? tx * flip : peekOut ? lookTarget * 0.9 : 0
                ty = near && h.dir.y < 0 ? min(ty, -0.4) : -0.8
            }
        }
        let lookRate: CGFloat = act == .code && work == .read ? 30 : 10     // reading: quick jumps
        lookX += (tx - lookX) * min(1, dt * lookRate)
        lookY += (ty - lookY) * min(1, dt * lookRate)
        p.lookX = (lookX * 4).rounded() / 4
        p.lookY = (lookY * 4).rounded() / 4

        if now > nextBlink {
            blinkUntil = now + 0.13
            nextBlink = now + .random(in: 2...5.5)
        }

        switch act {
        case .idle, .look, .peek:
            break
        case .think:
            p.rightArm = -1
        case .walk:
            let step = Int(now / (running ? 0.09 : 0.16)) % 2
            p.legs = step + 1
            p.leftArm = step == 0 ? -0.5 : 0
            p.rightArm = step == 0 ? 0 : -0.5
        case .sleep:
            p.crouch = true
            p.eyes = .closed
            p.leftArm = 0.5; p.rightArm = 0.5
        case .dance:
            let k = Int((now - actStart) / 0.21) % 4
            p.eyes = .happy; p.blush = true
            p.leftArm = k < 2 ? -2 : 0.5
            p.rightArm = k < 2 ? 0.5 : -2
            p.legs = k % 2 + 1
        case .code:
            p.crouch = true; p.laptop = true
            if now > typingPhaseEnd {
                typingNow.toggle()
                // A long piece of work, the pointer away from him: he reads the screen a little longer between two
                // bursts (as many fewer frames, and nobody watches him that closely).
                let pause: ClosedRange<Double> = now - actStart > Self.longWork && !pointerNear ? 1.2...3 : 0.5...1.4
                typingPhaseEnd = now + .random(in: typingNow ? 1.4...3.2 : pause)
            }
            switch work {
            case .read, .web:
                p.leftArm = 0.2; p.rightArm = 0.2           // hands still on the keyboard: reading, searching
            case .run:
                p.leftArm = 0.8; p.rightArm = 0.8           // hands off, sat back: the command runs
            case .edit, .other:
                // Types in bursts, then stops a moment to read the screen, like a person.
                if typingNow {
                    let k = Int(now / 0.13) % 2
                    p.leftArm = k == 0 ? 0 : 0.5
                    p.rightArm = k == 0 ? 0.5 : 0
                } else {
                    p.leftArm = 0.2; p.rightArm = 0.2
                }
            }
            if now < cheerUntil {                           // another session just finished: glad, hands off
                p.eyes = .happy; p.blush = true
                p.leftArm = 0.5; p.rightArm = 0.5
            }
        case .wave:
            p.eyes = .happy; p.blush = true
            p.rightArm = Int(now / 0.17) % 2 == 0 ? -2 : -1
        case .dragged:
            p.legs = 3; p.eyes = .wide
            p.leftArm = -2; p.rightArm = -2
        case .stretch:
            p.eyes = .closed
            p.leftArm = -2.5; p.rightArm = -2.5
        case .alert:
            // Waving the first seconds (and with each little hop), then the hand held up, still; three minutes
            // on, lowered halfway, and he looks at you.
            let k = now - actStart
            let waving = k < Self.alertWave || now < nudgeUntil
            let up: CGFloat = k > Self.alertWorry ? -1 : waving && Int(now / 0.32) % 2 == 1 ? -1.6 : -2.2
            p.eyes = waving ? .wide : .open
            if bubbleSide < 0 { p.leftArm = up } else { p.rightArm = up }
        case .oops:
            if now - actStart < 0.22 {
                p.eyes = .wide                                  // startled, hands up
                p.leftArm = -2; p.rightArm = -2
            } else {
                p.eyes = .happy; p.blush = true                 // sheepish, during the bow
                p.leftArm = 0.4; p.rightArm = 0.4
            }
        }
        // Feelings (the sprite shows these too, without the 3D extras).
        switch feeling {
        case .party?:
            let k = Int((now - actStart) / 0.21) % 2
            p.eyes = .happy; p.blush = true
            p.leftArm = k == 0 ? -2.2 : -1.5
            p.rightArm = k == 0 ? -1.5 : -2.2
        case .dizzy?:
            p.eyes = .closed
            p.leftArm = CGFloat(sin(now * 4)) * 0.6 - 0.3
            p.rightArm = CGFloat(-sin(now * 4)) * 0.6 - 0.3
        case .yawn?:
            p.eyes = .closed
            p.leftArm = -1.2
        case .coffee?:
            p.eyes = (now - actStart).truncatingRemainder(dividingBy: 2.6) < 0.9 ? .closed : .sleepy     // little sips
            p.rightArm = -0.6
        case .sulk?:
            p.blush = true
            p.leftArm = 0.3; p.rightArm = 0.3
        case .hearts?:
            p.eyes = .happy; p.blush = true
        case nil:
            break
        }
        // Pixel style, running along with a desktop swipe: legs and arms in step at the pace of the fingers
        // (standing ready while they rest), eyes on the desktop coming in, the laptop put away as in 3D.
        if style == .pixel, let r = deskRun, r.k > 0.3 {
            pixRunPhase += dt * r.rate
            p.crouch = false; p.laptop = false
            p.eyes = .open                                  // even out of his sleep: he looks where he runs
            if r.rate > 0.3 {
                let step = Int(pixRunPhase * 2) % 2
                p.legs = step + 1
                p.leftArm = step == 0 ? -0.5 : 0.3
                p.rightArm = step == 0 ? 0.3 : -0.5
            } else {
                p.legs = 0; p.leftArm = 0; p.rightArm = 0
            }
            p.lookX = r.dir; p.lookY = 0
        } else {
            pixRunPhase = 0
        }
        // Pixel style, three fingers up: his eyes go up with them, wide open at Mission Control, as in 3D.
        if style == .pixel, lookUp > 0.02, act != .sleep, act != .dragged, !hiding {
            p.lookX = (p.lookX * (1 - 0.6 * lookUp) * 4).rounded() / 4
            p.lookY = ((p.lookY + (-1 - p.lookY) * lookUp) * 4).rounded() / 4
            if lookUp > 0.5 { p.eyes = .wide }
        }
        // Hiding: he holds on to the edge with the hand that shows; hanging head down, his arms dangle.
        if hiding, let h = hide {
            if h.dir.x > 0 { p.leftArm = -1 } else if h.dir.x < 0 { p.rightArm = -1 }
            if h.dir.y > 0 { p.leftArm = -1.6; p.rightArm = -1.6 }
            if claudeMode == .waiting && !alertAcknowledged { p.eyes = .wide }
            else if hideNap { p.eyes = .closed }
            else if now < hideWelcomeUntil || (peekOut && peekCheer) { p.eyes = .happy; p.blush = true }
        }

        blinkOf = nil
        if now < blinkUntil && (p.eyes == .open || p.eyes == .wide) { blinkOf = p.eyes; p.eyes = .closed }
        if beam != nil { p.eyes = .happy; p.blush = true; blinkOf = nil }
        // The pointer resting on him (not just passing by): happy eyes.
        if let hs = hoverStart, now - hs > 0.4, act != .sleep, act != .dragged, act != .alert, feeling != .sulk, feeling != .dizzy {
            p.eyes = .happy; p.blush = true
        }
        if jumpH > 0.4 * u && act != .dance && act != .wave && act != .dragged {
            p.leftArm = min(p.leftArm, -1.5)
            p.rightArm = min(p.rightArm, -1.5)
        }
        pose = p
        pixelShown = style == .pixel ? pixelVersion(p, now) : nil
    }

    /// At his laptop for this long: longer pauses between his bursts of typing, the pointer away (`updatePose`).
    private static let longWork = 180.0

    /// At his laptop, what he does follows Claude's tool: reads (`read`), types (`edit`, anything else), sits
    /// back while a command runs (`run`), looks up while searching the web (`web`). Each is kept at least 1 s,
    /// so a quick run of tools does not make him flicker; the 3D glides from one to the next.
    private func updateWork(_ now: Double) {
        var want: ClaudeTool = claudeMode == .working ? claudeTool : .edit
        if let t = testWork, now < t.until {
            want = t.tool ?? [.read, .edit, .run, .web][Int((now - t.start) / 3) % 4]
        }
        if want == .other { want = .edit }
        guard want != work, now - workSince > 1 else { return }
        work = want
        workSince = now
        nextLookChange = 0
    }

    /// The pixel sprite has no in-betweens of its own: an arm going right up or down (a stretch, a wave, the
    /// dance) passes through the half-raised pose for 0.1 s; he bows as in 3D (body down a row), and squats
    /// before a wanted jump and as he lands. At his laptop, each of Claude's tools has its own outline (see
    /// `Pose.pixelWork`): the 3D shows them by leaning, which the grid cannot.
    private func pixelVersion(_ pose: Pose, _ now: Double) -> Pose {
        var p = pose
        if act == .code && p.laptop && now >= cheerUntil { p.pixelWork(work) }     // (not while running with a swipe)
        var arms = [p.leftArm, p.rightArm]
        // Dizzy, his arms swing without a stop: by quarters of a grid step, a few images drawn once, where each tick
        // drew a new one (and they pushed every other pose out of `poseCache`).
        if feeling == .dizzy { arms = arms.map { ($0 * 4).rounded() / 4 } }
        for i in 0..<2 {
            if now >= pixArmUntil[i] {
                if abs(arms[i] - pixArm[i]) > 1.6 {
                    pixArm[i] = ((arms[i] + pixArm[i]) / 2).rounded()
                    pixArmUntil[i] = now + 0.1
                } else {
                    pixArm[i] = arms[i]
                }
            }
            arms[i] = pixArm[i]
        }
        p.leftArm = arms[0]
        p.rightArm = arms[1]
        let bowing = act == .oops && (0.26...0.54).contains(now - actStart)
        let squat = hopPrep != nil || (now - landedAt < 0.09 && act != .dance)
        if bowing || squat { p.crouch = true }
        return p
    }

    // MARK: - Drawing

    private func spriteImage(_ p: Pose) -> CGImage? {
        if let img = poseCache.image(p) { return img }
        let u = unit
        // One extra unit on top for raised hands.
        guard let img = Raster.image(size: CGSize(width: 14 * u, height: 10 * u), scale: scale, { _ in
            Sprite.draw(p, at: CGPoint(x: 0, y: u), unit: u)
        }) else { return nil }
        poseCache.keep(img, for: p)
        return img
    }

    private func particleImage(_ k: Particle.Kind) -> (CGImage, CGSize)? {
        if let c = particleCache[k] { return c }
        let u = unit
        let made: (CGImage, CGSize)?
        switch k {
        case .heart: made = Sprite.heartImage(pixel: max(2, (u * 0.35).rounded()), scale: scale)
        case .bang: made = Sprite.glyphImage("!", size: 12 + 0.9 * u, color: Palette.heart, scale: scale)
        case .z(let big): made = Sprite.glyphImage(big ? "Z" : "z", size: 9 + u * (big ? 0.8 : 0.6), color: Palette.ink, scale: scale)
        case .note(let s): made = Sprite.glyphImage(s, size: 10 + 0.6 * u, color: Palette.note, scale: scale)
        case .code(let s): made = Sprite.glyphImage(s, size: 8 + 0.5 * u, color: Palette.code, scale: scale)
        }
        if let m = made { particleCache[k] = m }
        return made
    }

    /// Layer coordinates are y-up: feet sit at `feetPad` above the window bottom.
    /// The pixel sprite only needs a few gaze steps; a continuous gaze would redraw (and cache) a new image every tick.
    private var pixelPose: Pose {
        var p = pixelShown ?? pose
        p.lookX = (p.lookX * 4).rounded() / 4
        p.lookY = (p.lookY * 4).rounded() / 4
        return p
    }

    private func updateLayers(_ now: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let u = unit
        let cx = (view.bounds.width / 2).rounded()
        let fp = feetPad + areaY
        let lift = jumpH.rounded()

        if style == .pixel {
            let k = max(0.4, 1 - lift / (7 * u))
            let sw = (11 * u * k).rounded(), sh = max(2, (1.1 * u * k).rounded())
            view.shadowLayer.frame = CGRect(x: cx - sw / 2, y: fp - sh / 2, width: sw, height: sh)
            view.shadowLayer.cornerRadius = sh / 2
            view.shadowLayer.backgroundColor = CGColor(gray: 0, alpha: 0.18 * k)
            let pp = pixelPose
            if pp != shownPose {
                view.spriteLayer.contents = spriteImage(pp)
                shownPose = pp
            }
            view.spriteLayer.frame = CGRect(x: cx - 7 * u, y: fp + lift, width: 14 * u, height: 10 * u)
        }
        if let t = view.debugTag {
            let o = CGPoint(x: (cx - t.bounds.width / 2).rounded(), y: (fp - t.bounds.height + 4).rounded())
            if t.frame.origin != o { t.frame.origin = o }
        }

        while particleLayers.count < particles.count {
            let l = CALayer()
            l.contentsScale = scale
            view.layer?.insertSublayer(l, below: view.bubbleLayer)
            particleLayers.append(l)
        }
        particlesShown = !particles.isEmpty
        for (i, l) in particleLayers.enumerated() {
            guard i < particles.count, let img = particleImage(particles[i].kind) else {
                if !l.isHidden { l.isHidden = true }
                continue
            }
            let p = particles[i]
            l.isHidden = false
            l.contents = img.0
            l.bounds = CGRect(origin: .zero, size: img.1)
            l.position = CGPoint(x: (cx + p.x).rounded(), y: (fp - p.y).rounded())
            l.opacity = Float(max(0, min(1, (p.life - p.age) / 0.4, p.age / 0.1)))
        }

        if let b = bubble, bubblesEnabled {
            if b.text != shownBubble {
                speech.setText(b.text)
                shownBubble = b.text
            }
            let f = speechSpot ?? headSpeech(SpeechPill.size(b.text), lift: act == .dance ? 0 : lift)     // (a dance: still)
            if speech.frame != f { speech.frame = f }
            // Beside him instead, it is past what the 3D draws.
            speechBottom = f.maxX <= cx - build.half * u || f.minX >= cx + build.half * u ? .infinity : f.minY
            let a = bubbleAlpha(now)
            if abs(speech.alphaValue - a) > 0.01 { speech.alphaValue = a }
            if speech.isHidden { speech.isHidden = false }
        } else {
            if !speech.isHidden { speech.isHidden = true }
            speechBottom = .infinity
            shownBubble = nil
        }
    }

    /// Where his words go by default: above his head, nudged away from the session bubbles (below it when he hangs
    /// head down). Kept on his screen, even when he stands at the edge or peeks from past it: too high, beside him.
    private func headSpeech(_ size: NSSize, lift: CGFloat) -> NSRect {
        let u = unit, cx = (view.bounds.width / 2).rounded(), fp = feetPad + areaY
        // Sitting, the 3D's head is a little higher than the sprite's.
        let sitting = style == .pixel ? 8 : act == .sleep ? build.headAsleep : build.headWorking
        var y = hanging || inNotch ? fp - 10 - size.height : fp + lift + (pose.crouch ? sitting : build.head) * u + 6
        var x = cx - size.width / 2 - bubbleSide * min(40, size.width / 3)
        let vf = screen(for: anchor).visible, ox = window.frame.minX, top = vf.maxY - window.frame.minY - 4
        if y + size.height > top {
            y = top - size.height
            x = besideHim(size.width)
        }
        x = max(vf.minX - ox + 6, min(x, vf.maxX - ox - 6 - size.width))
        return NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }

    /// Where something `width` wide starts, beside him: past what the 3D draws on that side, so that nothing moves under
    /// its glass.
    private func besideHim(_ width: CGFloat) -> CGFloat {
        let past = max(build.half * unit + 8, (bip3D?.reach(bubbleSide) ?? 0) + 4)
        return (view.bounds.width / 2).rounded() + bubbleSide * past - (bubbleSide < 0 ? width : 0)
    }

    /// His words never come over his session bubbles, which would hide them. In the way: above his head all the
    /// same, in lines short enough to fit between the column and the edge of the screen; too long for that, past
    /// the column's end. Worked out again only when he says something else, or when the column or he has moved.
    private func placeSpeech() {
        if opened != nil { bubble = nil }           // the notch is full: what it shows says it all
        guard let b = bubble, bubblesEnabled else { speechSpot = nil; speechFor = nil; return }
        let rows = stack.rows, size = SpeechPill.size(b.text), usual = headSpeech(size, lift: 0)
        if let f = speechFor, f.text == b.text, f.rows == rows, f.head == usual.origin { return }
        speechFor = (b.text, rows, usual.origin)
        speechSpot = nil
        func clear(_ f: NSRect) -> Bool { !rows.contains { $0.insetBy(dx: -4, dy: -4).intersects(f) } }
        guard !clear(usual) else { return }
        let vf = screen(for: anchor).visible.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY).insetBy(dx: 6, dy: 4)
        // Gathered around him: past their arc, on the side away from the edge he is behind. In a top corner, where
        // there is no room there, under it, beside him.
        if stack.gathered {
            let arc = rows.reduce(NSRect.null) { $0.union($1) }
            let over = NSRect(origin: CGPoint(x: usual.minX, y: arc.maxY + 6), size: size)
            let under = NSRect(origin: CGPoint(x: hiding && !faded ? usual.minX : besideHim(size.width), y: arc.minY - 6 - size.height), size: size)
            speechSpot = (hanging || inNotch ? [under, over] : [over, under]).first(where: vf.contains)
            return
        }
        // Between the column and the edge of the screen behind him.
        let inner = bubbleSide < 0 ? (rows.map(\.maxX).max() ?? 0) + 8 : vf.minX
        let outer = bubbleSide < 0 ? vf.maxX : (rows.map(\.minX).min() ?? 0) - 8
        if let s = SpeechPill.narrow(b.text, outer - inner) {
            var f = headSpeech(s, lift: 0)
            f.origin.x = max(inner, min(f.minX, outer - s.width)).rounded()
            // Not over him either: in a top corner there is no room above his head.
            let cx = (view.bounds.width / 2).rounded()
            let body = NSRect(x: cx - 5 * unit, y: feetPad + areaY, width: 10 * unit, height: (8 + build.up) * unit)
            if clear(f), !body.intersects(f), vf.contains(f) { speechSpot = f; return }
        }
        let y = stack.downward ? stack.anchor.y - stack.reach - 8 - size.height : stack.anchor.y + stack.reach + 8
        let x = bubbleSide < 0 ? stack.anchor.x - size.width : stack.anchor.x
        let end = NSRect(x: max(vf.minX, min(x, vf.maxX - size.width)).rounded(), y: y.rounded(), width: size.width, height: size.height)
        if clear(end), vf.contains(end) { speechSpot = end }
    }

    /// Dev helper (`Bip --snapshot out.png`): renders the live layer tree off-screen.
    func debugSnapshot(to path: String) {
        relayout()
        var p = Pose()
        p.eyes = .happy; p.blush = true; p.rightArm = -2
        pose = p
        pixelShown = nil
        jumpH = 2 * unit
        bubble = ("Coucou ! Moi c'est Bip.", CACurrentMediaTime() - 1, CACurrentMediaTime() + 10)
        emitHeart(); emitNote(); emitZ()
        particles = particles.map { var q = $0; q.age = 0.5; return q }
        updateLayers(CACurrentMediaTime())
        let size = view.bounds.size
        Render.png(size: size, scale: 2, to: path) { r in
            NSColor(white: 0.85, alpha: 1).setFill()
            r.fill()
            guard let cg = NSGraphicsContext.current?.cgContext, let root = self.view.layer else { return }
            cg.saveGState()
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            root.render(in: cg)
            cg.restoreGState()
        }
    }

    // MARK: - Mouse

    func mouseDown(_ e: NSEvent) {
        mouseIsDown = true
        isDragging = false
        let m = NSEvent.mouseLocation
        dragStart = m
        takenFrom = .null
        dragOffset = CGPoint(x: pos.x - m.x, y: pos.y - m.y)
        shake = 0
        shakeDir = .zero
        dizzyFromDrag = false
        dragVel = .zero
        lastDrag = (CACurrentMediaTime(), m)
    }

    func mouseDragged(_ e: NSEvent) {
        let m = NSEvent.mouseLocation
        // (In the notch, a press that slides a little is still a click: see `TeamCell.grip`.)
        if !isDragging, hypot(m.x - dragStart.x, m.y - dragStart.y) > (inNotch ? TeamCell.grip : 4) {
            isDragging = true
            chase = nil
            leapIn = nil                // caught on his way into the notch: he stays in your hand
            slide = nil
            growing = nil
            if inNotch {                // held where you took him, whatever his size
                dragOffset = CGPoint(x: dragOffset.x * size / unit, y: dragOffset.y * size / unit)
                stepOut(CACurrentMediaTime(), running: false)
            }
            updateLevel()
            jumpH = 0; jumpV = 0
            start(.dragged, CACurrentMediaTime(), .infinity)
            say(voice.grabbed.randomElement()!, 2)
        }
        if isDragging {
            // Shaken: quick turns back and forth, in either direction.
            let now = CACurrentMediaTime()
            shake *= CGFloat(exp(-(now - lastDrag.at) * 1.3))
            let d = CGPoint(x: m.x - lastDrag.p.x, y: m.y - lastDrag.p.y)
            let span = CGFloat(now - lastDrag.at)
            if span > 0.001 {
                let k = min(1, span / 0.05)         // about the last 50 ms of the drag
                dragVel = CGPoint(x: dragVel.x + (d.x / span - dragVel.x) * k, y: dragVel.y + (d.y / span - dragVel.y) * k)
            }
            lastDrag = (now, m)
            if abs(d.x) > 6 {
                let s: CGFloat = d.x > 0 ? 1 : -1
                if s != shakeDir.x { if shakeDir.x != 0 { shake += 1 }; shakeDir.x = s }
            }
            if abs(d.y) > 6 {
                let s: CGFloat = d.y > 0 ? 1 : -1
                if s != shakeDir.y { if shakeDir.y != 0 { shake += 1 }; shakeDir.y = s }
            }
            if shake >= 4.5 && !dizzyFromDrag {
                dizzyFromDrag = true
                say(voice.dizzy.randomElement()!, 2.5)
            }
            if let n = notch {          // the closer to the notch, the smaller; and it opens for him
                let d = n.distance(m)
                shrink = NotchSpot.shrink(d, to: n.unit(build) / size)
                if d < NotchSpot.near { openEar() } else if d > NotchSpot.near + 25 { ear.close(animated: !reduceMotion) }
            }
            pos = CGPoint(x: m.x + dragOffset.x * shrink, y: m.y + dragOffset.y * shrink)
            placeWindow()
        }
    }

    /// Each tick, held: is there still a hand? macOS may never say that you let go (another app came forward meanwhile, the
    /// window you had pressed is closing): he would hang there, in the air, until you took him again. A moment later, for
    /// the event itself to come if it is only late.
    private func feelHand(_ now: Double, _ pressed: Bool) {
        guard mouseIsDown || isDragging, !pressed else { handGone = nil; return }
        let since = handGone ?? now
        handGone = since
        guard now - since > (isDragging ? 0.15 : 1) else { return }
        handGone = nil
        mouseIsDown = false
        if isDragging { letGo(at: lastDrag.p) }         // where he hangs: your pointer may be far away by now
    }

    /// Out of your hand, at `m`: into the notch if it is near, or if he has not left the black it had opened; otherwise to a
    /// corner.
    private func letGo(at m: CGPoint) {
        let now = CACurrentMediaTime(), scr = screen(for: m)
        isDragging = false
        defer { updateLevel() }
        if let n = notch, n.distance(m) < NotchSpot.near || takenFrom.contains(m) {
            dizzyFromDrag = false
            // The speed your hand still had: none once it has held still a moment. (At the speed it had before it
            // stopped, he stood still in your hand, then shot off.)
            let still = CGFloat(now - lastDrag.at) / 0.06
            guard !hopIn(now, speed: still < 1 ? CGPoint(x: dragVel.x * (1 - still), y: dragVel.y * (1 - still)) : .zero) else { return }
            // In it already: nothing to hop over, and never left as he was in your hand.
            start(.idle, now, 1.8)
            if inNotch { settleInNotch() }
            return
        }
        chooseCorner()
        if shrink < 1 { growing = (shrink, now) }
        ear.close(animated: !reduceMotion)
        if wander {
            pos = clamp(pos, scr.visible)
            setHome(pos)
        } else {
            // Locked to a corner: the one he was dropped nearest, or thrown towards (a flick), on the
            // screen under the pointer. He flies there, fast then settling, as if pulled by a magnet.
            let v = now - lastDrag.at < 0.08 ? dragVel : .zero
            leapIntoCorner(near: CGPoint(x: pos.x + v.x * 0.2, y: pos.y + v.y * 0.2), on: scr, now)
        }
        lastExcite = now
        if dizzyFromDrag {
            dizzyFromDrag = false
            feel(.dizzy, .idle, now, 2.8)      // the world keeps turning a little
            say(voice.dizzy.randomElement()!, 2.5)
        } else {
            start(.idle, now, 1.8)
            hop(0.6)
            say(voice.dropped.randomElement()!, 2.2)
        }
    }

    func mouseUp(_ e: NSEvent) {
        guard mouseIsDown else { return }       // (let go already: see `feelHand`)
        mouseIsDown = false
        let now = CACurrentMediaTime()
        if wander { chase = nil }           // roaming, he has no corner to leap into: petted where he is
        if isDragging {
            letGo(at: NSEvent.mouseLocation)
        } else if chase != nil, !wander {
            sendOff(now)
            say(voice.dropped.randomElement()!, 2.2)
        } else if hiding {
            comeOut(now)                    // a click on the bit that shows: out he pops
        } else if e.clickCount >= 2 {
            startDance(now)
        } else if act == .alert {
            // Clicking Bip while Claude needs you opens the right window.
            alertAcknowledged = true
            start(.idle, now, 2)
            say(txt.openingClaude, 2)
            onAlertClick?()
        } else {
            lastExcite = now
            emitHeart(); emitHeart()
            if act == .sleep {
                wakeUp(now)
            } else {
                wave(now, voice.click.randomElement()!)
                hop(1, prep: true)                  // squashed a moment first, then up
            }
        }
    }

    // MARK: - Claude Code reactions (called by ClaudeLink)

    private func claudeModeChanged() {
        let now = CACurrentMediaTime()
        if claudeMode != .waiting { alertAcknowledged = false }
        if act == .dragged { return }
        switch claudeMode {
        case .waiting:
            if !alertAcknowledged && act != .alert && !movingAside { start(.alert, now, .infinity) }
        case .working:
            // Woken by Claude: a stretch first, then to work (`nextActivity` sends him coding once it's over).
            if act == .sleep { start(.stretch, now, 1.2) }
            else if act == .alert || act == .idle || act == .look || act == .think { start(.code, now, 3600) }
        case .idle:
            if act == .alert || act == .code { nextActivity(now) }
        }
    }

    func claudeStarted(project: String) {
        let now = CACurrentMediaTime()
        lastExcite = now
        if napAsked { hideNap = false }
        // Asleep: he stretches, then codes. Another session still waiting wins; on his way aside, he codes once there.
        if act == .sleep { start(.stretch, now, 1.2); return }
        if act == .stretch || act == .dragged || act == .alert || movingAside { return }
        start(.code, now, 3600)
    }

    /// Claude needs an answer: one sound, Bip turns to the session's card and raises a hand. No chasing.
    /// `quiet`: you are in the session's own app right now (`ClaudeLink.inView`), its request before your
    /// eyes: no sound, the rest as usual. `seen`: it is sure, so no raised hand either.
    func claudeNeedsYou(urgent: Bool, quiet: Bool = false, seen: Bool = false) {
        guard urgent else { return }
        let now = CACurrentMediaTime()
        lastExcite = now
        alertSound = !soundEnabled ? "coupé (son désactivé)" : video.playing && onTop ? "coupé (vidéo en plein écran)" : quiet ? "coupé (tu étais dans l'app de la session)"
            : quietInFocus && Focus.on ? "coupé (Concentration)" : "joué"
        if alertSound == "joué" { NSSound(named: "Glass")?.play() }
        if seen { return }
        alertAcknowledged = false
        if act != .dragged && act != .alert && !movingAside {      // moving aside: he raises his hand once there
            start(.alert, now, .infinity)
            hop(0.6)
        }
    }

    /// A session finished, and Bip is glad in proportion (the bubble shows the summary): a smile for a quick
    /// answer (under 30 s), a wave for a few minutes' work, the party, confetti and all, for a long job or when
    /// it was the last of your sessions to finish (you are away: it waits for you, see `partyOwed`). Tasks left
    /// running in the background: a smile, no party.
    /// `others`: what the other sessions are doing. One still works (he codes for it): a second turned to the
    /// bubble, glad, a little hop, then back to the laptop (`cheerUntil`); the party for a long job only.
    /// One waits for you: his hand stays up for it.
    func claudeFinished(others: ClaudeMode, worked: TimeInterval, background: Bool, allDone: Bool) {
        let now = CACurrentMediaTime()
        lastExcite = now
        if hiding { peekWithSmile(now) }        // hidden: a smiling peek, brought forward
        guard others != .waiting, act != .dragged, !movingAside else { return }
        if !background, worked >= 5 * 60 || allDone, unseen || userIdle(now) >= Self.awayAfter {
            partyOwed = true                    // nobody to see it: when you are back
            return
        }
        if others == .working {
            // Hidden, his smiling peek says it; asleep, nothing; away from his laptop, the bubble's glance.
            guard !hiding, act != .sleep else { return }
            if !background, worked >= 5 * 60 {
                party(now)                      // then back to his laptop (`nextActivity`)
            } else if act == .code {
                cheerUntil = now + 1.2
                hop(0.3)
            }
            return
        }
        if background || (worked < 30 && !allDone) {
            start(.idle, now, 1.6)
            hop(0.3)
        } else if worked < 5 * 60 && !allDone {
            wave(now, nil)
        } else {
            party(now)
        }
    }

    /// For checking: `/test/emo-coeur`, `-fete`, `-vertige`, `-baille`, `-cafe`, `-boude`; and `-cafe-code`,
    /// `-fete-code`, `-fete-retour`, `-lit`, `-tape`, `-lance`, `-web`, `-outils`, `-attente`, `-attente-3min`,
    /// `-etire`, `-coucou`, `-fin-autre` (at the laptop, another session ends 3 s later: the short look at its bubble),
    /// `-parle` (a word over his head for 12 s, at rest).
    func testFeeling(_ name: String) {
        let now = CACurrentMediaTime()
        guard act != .dragged, !hiding else { return }
        switch name {
        case "coeur": feel(.hearts, .wave, now, 2.6); say(voice.welcome.randomElement()!, 2.6); hop(0.7)
        case "fete": feel(.party, .dance, now, 2.6); hop(0.8)
        case "vertige": feel(.dizzy, .idle, now, 2.8); say(voice.dizzy.randomElement()!, 2.5)
        case "baille": yawn(now)
        case "cafe": haveCoffee(now)
        // Your return after 20 min away, as when you touch the Mac again (`absence.dernier_retour` in `/state`).
        case "retour": cameBack(20 * 60, now)
        // Back after a minute and a half, a long job done meanwhile: the party kept for you.
        case "fete-retour": partyOwed = true; cameBack(90, now)
        case "boude":
            sulkDir = mouse.x > pos.x ? -1 : 1
            feel(.sulk, .idle, now, 2.4)
            say(voice.sulk.randomElement()!, 2.4)
        // Lot animation.
        // A prompt during a feeling: it goes on at most 1.5 s more, its extras fade, then he codes (10 s).
        case "cafe-code": feel(.coffee, .idle, now, 7); testPrompt(after: 1)
        case "fete-code": feel(.party, .dance, now, 2.6); hop(0.8); testPrompt(after: 0.6)
        // At the laptop by Claude's tool, 12 s: reads, types, sits back (a command), looks up (the web); each in turn.
        case "lit": testCode(.read)
        case "tape": testCode(.edit)
        case "lance": testCode(.run)
        case "web": testCode(.web)
        case "outils": testCode(nil)
        case "fin-autre":
            testCode(.edit)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.claudeFinished(others: .working, worked: 90, background: false, allDone: false)
            }
        // Claude waiting 75 s: waves 6 s, then holds the hand still, a little hop at 45–60 s. `-3min`: as if
        // three minutes had gone (he looks at you, worried), for 20 s.
        case "attente", "attente-3min":
            let late = name == "attente-3min"
            testWaitUntil = now + (late ? 20 : 75)
            start(.alert, now, .infinity, waits: false)
            if late { actStart = now - Self.alertWorry - 1 } else { hop(0.6) }
        case "etire": start(.stretch, now, 1.4)
        case "coucou": wave(now, nil)
        // At rest, a word over his head for 12 s: what his speech bubble's glass costs (`rendu.couche_3d` says
        // whether the 3D is cut under it).
        case "parle": start(.idle, now, 12); say(voice.hello.randomElement()!, 12)
        default: break
        }
    }

    private func testPrompt(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.act != .dragged else { return }
            let now = CACurrentMediaTime()
            self.testWork = (.edit, now, now + 11.5)
            self.start(.code, now, 10)
        }
    }

    private func testCode(_ tool: ClaudeTool?) {
        let now = CACurrentMediaTime()
        testWork = (tool, now, now + 12)
        start(.code, now, 12, waits: false)
    }

    func rightMouseDown(_ e: NSEvent) { openMenu(e) }

    /// His menu: under a right click on him, or under the pointer for a click on "+N" in the column.
    private func openMenu(_ e: NSEvent? = nil) {
        guard let menu = menuProvider?() else { return }
        // His space is above every window, menus included: step out of it while his menu is open.
        let fixed = fixedSpace?.contains(window) == true
        if fixed { for w in [window, ear.window, team.window, tongue.window] { fixedSpace?.remove(w) } }
        stack.stopTyping()
        menuUp = true
        defer { menuUp = false }
        if let e { NSMenu.popUpContextMenu(menu, with: e, for: view) } else { menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
        if fixed { updateFixedSpace() }
    }
}
