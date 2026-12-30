import AppKit

/// What the lock screen says of his Claude Code sessions: how many, never which ones. Anyone may walk past it, so
/// names, questions and commands don't even get here.
struct LockNews: Equatable {
    private(set) var waiting = 0, working = 0, done = 0, failed = 0
    /// Already over when the screen was locked: you know about those.
    private var known: Set<String>?

    mutating func hear(_ models: [BubbleModel]) {
        let over = Set(models.filter { $0.state == .done || $0.state == .error }.map(\.id))
        let old = known.map { $0.intersection(over) } ?? over      // (back to work, then over again: that is news)
        known = old
        func count(_ s: BubbleModel.State) -> Int { models.filter { $0.state == s && !old.contains($0.id) }.count }
        (waiting, working, done, failed) = (count(.waiting), count(.working), count(.done), count(.error))
    }

    /// What needs you first: « 1 session t'attend », « 2 au travail ».
    var parts: [(text: String, color: NSColor)] {
        let all = [(waiting, txt.lockWaiting, TeamArt.Scene.wait), (failed, txt.lockFailed, .error), (working, txt.lockWorking, .work), (done, txt.lockDone, .done)]
        return all.filter { $0.0 > 0 }.enumerated().map { i, p in ("\(i == 0 ? txt.lockSessions(p.0) : "\(p.0)") \(p.1(p.0))", p.2.color ?? .white) }
    }
    /// A dot for each in the notch, in the same order: as many as its height holds.
    var dots: [TeamArt.Scene] {
        let all: [(Int, TeamArt.Scene)] = [(waiting, .wait), (failed, .error), (working, .work), (done, .done)]
        return Array(all.flatMap { Array(repeating: $0.1, count: $0.0) }.prefix(4))
    }
    /// And how many others.
    var more: Int { waiting + failed + working + done - dots.count }
    /// Something to come back for, not only work going on.
    var calls: Bool { waiting + failed + done > 0 }
}

/// Where he shows on the lock screen: where he lives.
enum LockPlace: Equatable {
    case notch(NotchSpot)
    case corner(String, on: NSRect)
}

/// Him on the lock screen, where he lives. In his corner, over a line that counts his sessions. In the notch, closed as on
/// the desktop, with a dot for each, and a tongue that comes down for a moment with news. Another him than the one on the
/// desktop, who rests meanwhile (`Bot.unseen`), in a window of his own that clicks and keys go through. Made when it shows,
/// its 3D given back once the screen is unlocked.
///
/// macOS keeps a space for the lock screen (300) and one above it for its notifications (400): his window goes in one
/// like the latter, with the same private calls as his place above the desktops. Without them he just isn't there.
final class LockScene {
    private static let level: Int32 = 400
    private static let hello = 2.4, party = 5.8

    private let window = BotPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let space: FixedSpace
    private var stage: LockStage?
    private var place: LockPlace?
    /// Unlocked, fading out: locked again meanwhile, it all starts over.
    private var ending = false
    private let ear = NotchEar(), tongue = NotchTongue()
    private var tongueEnd: Timer?
    /// Counted since the screen was locked, even while sleeping displays keep him away.
    private var news = LockNews()
    private var counting = false
    /// Something happened, maybe with nobody in front of the Mac (the screen saver runs, the displays sleep): to be told
    /// again to whoever comes back.
    private var missed = false
    private var next: Timer?
    private var record = Record()

    /// For `GET /state`: how the last time went, while it showed (nobody can look at it meanwhile).
    private struct Record {
        var time = 0.0, cpu = 0.0, frames = 0, before = 0, visible = false
        /// Showing now: since when, and the processor time he had used by then.
        var from: (at: Double, cpu: Double)?
        mutating func begin() { if from == nil { from = (CACurrentMediaTime(), Self.used) } }
        mutating func stop() {
            guard let f = from else { return }
            from = nil
            time += CACurrentMediaTime() - f.at
            cpu += Self.used - f.cpu
        }
        static var used: Double {
            var u = rusage()
            getrusage(RUSAGE_SELF, &u)
            return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        }
    }

    init?() {
        guard let s = FixedSpace(level: Self.level) else { return nil }
        space = s
        window.configure()
        window.appearance = NSAppearance(named: .darkAqua)      // white on dark glass, like the clock
        window.level = NotchEar.level                           // over the black beside the notch
        for w in windows { w.alphaValue = 0 }
    }

    private(set) var isShown = false
    var saying: String { stage == nil ? "" : news.parts.map(\.text).joined(separator: " · ") }
    var mood: String { stage.map { "\($0.mood)" } ?? "" }
    private var windows: [NSWindow] { [tongue.window, ear.window, window] }
    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The screen has just been locked: what is over by now is no news.
    private func count(from models: [BubbleModel]) {
        guard !counting else { return }
        counting = true
        stage?.live = false
        (stage, ending, missed) = (nil, false, false)
        news = LockNews()
        news.hear(models)
        record = Record()
    }

    func show(_ hero: Hero, unit: CGFloat, at p: LockPlace, _ models: [BubbleModel]) {
        count(from: models)
        if stage == nil || p != place {             // (a screen plugged in or taken away: he lives elsewhere)
            guard let v = LockStage(hero, unit: unit, at: p) else { return }
            stage?.live = false
            record.before += stage?.frames ?? 0
            ear.close(animated: false)
            hush(animated: false)
            (stage, place) = (v, p)
            let r = v.spot
            window.contentView = v                  // (the window gives it its own size, then follows it)
            window.setFrame(r, display: true)
            v.live = isShown
            if isShown { settle(hop: false) }
        }
        news.hear(models)
        count()
        join(window)
        guard !isShown else { return }
        isShown = true
        record.begin()
        stage?.live = true
        fade(to: 1)
        feel(.hello, for: Self.hello)
        if missed { tell() }                        // you come back to a screen that slept: what happened meanwhile
        missed = false
    }

    /// The screens changed: its space made again, like Bip's own (see `FixedSpace.renew`).
    func renewSpace() { space.renew() }

    /// In the space above the lock screen, and in no other.
    private func join(_ w: NSWindow) {
        w.orderFrontRegardless()
        space.insert(w)
        space.leaveDesktops(w)
    }

    /// How many, under his feet or in dots beside him.
    private func count() {
        stage?.say(news.parts)
        guard case .notch(let n)? = place, let b = stage?.build else { return }
        let m = EarMarks(dots: news.dots, more: news.more)
        ear.show(m, animated: isShown && !still)
        ear.open(n, n.ear(b, marks: m.width).width, animated: isShown && !still)
        join(ear.window)
        join(window)                                // (over it)
    }

    /// The tongue under the notch, for a moment.
    private func tell() {
        guard case .notch(let n)? = place, isShown, news.calls, let first = news.parts.first else { return }
        tongue.say(first.text, news.parts.dropFirst().map(\.text).joined(separator: " · "), first.color, under: n, animated: !still)
        tongue.window.alphaValue = 1
        join(tongue.window)
        tongueEnd?.invalidate()
        tongueEnd = Timer.scheduledTimer(withTimeInterval: NotchTongue.stay, repeats: false) { [weak self] _ in self?.hush(animated: true) }
    }

    private func hush(animated: Bool) {
        tongueEnd?.invalidate()
        tongueEnd = nil
        tongue.close(animated: animated && !still)
    }

    func hear(_ models: [BubbleModel]) {
        guard counting else { return }
        let before = news
        news.hear(models)
        guard news != before, isShown else { return }       // (asleep: brought up to date once it shows again)
        count()
        if news.waiting > before.waiting || news.done > before.done || news.failed > before.failed { tell(); missed = true }
        else if tongue.isOpen { if news.calls { tell() } else { hush(animated: true) } }      // (answered from your phone: it goes back up)
        if news.waiting > before.waiting { settle(hop: true) }
        else if news.done > before.done, news.waiting == 0 { feel(still ? .hello : .party, for: still ? Self.hello : Self.party) }
        else if next == nil { settle(hop: false) }
    }

    /// The clock and the password field have come up.
    func someoneIsBack() {
        guard isShown, missed else { return }               // (displays still asleep: `show` tells it)
        missed = false
        tell()
    }

    /// The displays sleep: nothing moves nor is drawn until they are back.
    func pause(_ models: [BubbleModel]) {
        count(from: models)
        missed = true
        guard isShown else { return }
        isShown = false
        note()
        record.stop()
        next?.invalidate()
        next = nil
        stage?.live = false
        hush(animated: false)
        for w in windows { w.alphaValue = 0 }
        window.orderOut(nil)
        ear.window.orderOut(nil)
    }

    /// Unlocked. The window stays, empty: closing one that is in a space of its own is what crashes others.
    func end() {
        counting = false
        guard stage != nil, !ending else { return }
        note()
        record.stop()
        ending = true
        next?.invalidate()
        next = nil
        isShown = false
        fade(to: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.ending else { return }
            self.stage?.live = false
            (self.stage, self.place, self.ending) = (nil, nil, false)
            self.hush(animated: false)
            self.ear.close(animated: false)
            self.window.contentView = NSView()
            self.window.orderOut(nil)
        }
    }

    private func fade(to alpha: CGFloat) {
        guard !still else { windows.forEach { $0.alphaValue = alpha }; return }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = alpha > 0 ? 0.35 : 0.18
            for w in windows { w.animator().alphaValue = alpha }
        }
    }

    // MARK: What he does

    private func feel(_ m: SetupMood, for time: Double) {
        stage?.set(m, hop: m == .party)
        next?.invalidate()
        next = Timer.scheduledTimer(withTimeInterval: time, repeats: false) { [weak self] _ in self?.settle(hop: false) }
    }

    private func settle(hop: Bool) {
        next?.invalidate()
        next = nil
        note()
        stage?.set(news.waiting > 0 ? .asking(stage?.inward ?? 1) : news.working > 0 ? .coding : news.done + news.failed > 0 ? .calm : .asleep, hop: hop)
    }

    // MARK: For `GET /state`

    private func note() {
        if let s = stage { record.frames = record.before + s.frames }
        record.visible = record.visible || window.occlusionState.contains(.visible)
    }

    var state: [String: Any] {
        if isShown { note() }
        var r = record
        r.stop()
        var at = ""
        if case .notch? = place { at = "encoche" } else if case .corner(let c, _)? = place { at = c }
        return ["a_l_ecran": isShown, "ou": at, "languette": tongue.saying, "dit": saying, "humeur": mood, "duree_s": (r.time * 10).rounded() / 10, "images": r.frames,
                "cpu_pourcent": r.time > 0 ? (r.cpu / r.time * 1000).rounded() / 10 : 0, "vu_par_macos": r.visible]
    }
}

/// What his window holds: him and, in a corner, the line that counts his sessions, under his feet.
private final class LockStage: NSView {
    let build: Build
    /// Where it goes on the screen.
    let spot: NSRect
    /// Which way the middle of the screen is, or the side of the notch he is at: where he raises his hand.
    let inward: CGFloat
    private let bip: SetupLiveBip
    private let pill = GlassPill(radius: 14, plain: true)       // (the plain glass: nothing to render again when nothing changes)
    private let line = NSTextField(labelWithString: "")
    private let debugTag: CALayer?
    private let inNotch: Bool, right: Bool
    private static let edge: CGFloat = 20, height: CGFloat = 28

    init?(_ hero: Hero, unit: CGFloat, at place: LockPlace) {
        let b = hero.build, him: NSRect, u: CGFloat, pad: CGFloat, size: NSSize
        switch place {
        case .notch(let n):
            (u, pad, inNotch, right, inward) = (n.unit(b), 8, true, n.side > 0, n.side)
            size = NSSize(width: 2 * (max(7, b.area) * u).rounded(.up) + 4, height: ((15.5 + b.up) * u).rounded(.up))
            him = NSRect(origin: .zero, size: size)
            let feet = n.feet(b)
            spot = NSRect(x: feet.x - size.width / 2, y: feet.y - pad, width: size.width, height: size.height)
            debugTag = nil                                      // no room for it there (as on the desktop)
        case .corner(let c, let s):
            (u, pad, inNotch, right, inward) = (unit, 12, false, c.hasSuffix("droite"), c.hasSuffix("droite") ? -1 : 1)
            let wide = (2 * max(b.area, b.half + 4) * u).rounded(.up), high = ((b.head + 8) * u).rounded(.up) + pad
            // From the edge to his middle: the room he takes, and what he holds.
            let middle = Self.edge + ((b.half + b.margin) * u).rounded(.up), width = max(420, middle + wide / 2), floor = Self.edge + Self.height + 4
            size = NSSize(width: width, height: floor + high)
            him = NSRect(x: (right ? width - middle : middle) - wide / 2, y: floor, width: wide, height: high)
            // At the top, under the line of the battery and the Wi-Fi.
            spot = NSRect(x: right ? s.maxX - width : s.minX, y: c.hasPrefix("haut") ? s.maxY - 40 - size.height : s.minY, width: width, height: size.height)
            debugTag = Variant.makeTag()
        }
        guard let v = SetupLiveBip(frame: him, unit: u, feetPad: pad, hero: hero) else { return nil }
        (bip, build) = (v, b)
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        v.sparing = true
        v.confined = inNotch
        v.running = false
        v.layer?.masksToBounds = false
        pill.isHidden = true
        line.font = .systemFont(ofSize: 13, weight: .semibold)
        pill.content.addSubview(line)
        if !inNotch { addSubview(pill) }
        addSubview(v)
        if let t = debugTag { layer?.addSublayer(t) }
        placeTag()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    var live = false { didSet { bip.running = live } }
    var frames: Int { bip.frames }
    var mood: SetupMood { bip.mood }
    func set(_ m: SetupMood, hop: Bool) { bip.set(m, hop: hop) }

    func say(_ parts: [(text: String, color: NSColor)]) {
        guard !inNotch else { return }
        let s = NSMutableAttributedString()
        for (text, color) in parts {
            if s.length > 0 { s.append(NSAttributedString(string: "    ")) }
            s.append(NSAttributedString(string: "● ", attributes: [.foregroundColor: color, .font: NSFont.systemFont(ofSize: 10), .baselineOffset: 1]))
            s.append(NSAttributedString(string: text, attributes: [.foregroundColor: NSColor.labelColor, .font: NSFont.systemFont(ofSize: 13, weight: .semibold)]))
        }
        line.attributedStringValue = s
        line.sizeToFit()
        let w = line.frame.width.rounded(.up) + 24
        pill.frame = NSRect(x: right ? bounds.width - Self.edge - w : Self.edge, y: Self.edge, width: w, height: Self.height)
        line.setFrameOrigin(NSPoint(x: 12, y: ((Self.height - line.frame.height) / 2).rounded()))
        pill.isHidden = parts.isEmpty
        placeTag()
    }

    /// « DEBUG », under his feet, or beside the line when there is one.
    private func placeTag() {
        guard let t = debugTag else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let y = Self.edge + Self.height / 2
        t.position = pill.isHidden ? CGPoint(x: bip.frame.midX, y: y)
            : CGPoint(x: right ? pill.frame.minX - 8 - t.bounds.width / 2 : pill.frame.maxX + 8 + t.bounds.width / 2, y: y)
        CATransaction.commit()
    }
}
