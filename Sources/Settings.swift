import AppKit

/// Bip's settings: a window in the installer's colors, himself on the left above its five pages. Every choice applies
/// at once, on him, behind it: no OK button, nothing to save. Made when it opens, gone once closed.
final class SettingsWindow: NSObject, NSWindowDelegate {
    enum Page: Int, CaseIterable {
        case character, place, alerts, claude, general

        var title: String { txt.settingsPages[rawValue] }
        var symbol: String { ["face.smiling", "macwindow", "bell", "terminal", "gearshape"][rawValue] }
    }

    /// The one on screen, if any.
    private(set) static var shown: SettingsWindow?
    /// Off-screen previews: a still picture of him, nothing asked.
    private static var previewing = false

    private static let sideWidth: CGFloat = 220, margin: CGFloat = 30

    private unowned let app: AppDelegate
    private let window: SettingsPanel
    private let root = SetupBackground(frame: NSRect(x: 0, y: 0, width: SetupStyle.width, height: SetupStyle.height))
    private let side = SettingsSide(frame: NSRect(x: 0, y: 0, width: sideWidth, height: SetupStyle.height))
    private let panel = SetupFlipped(frame: NSRect(x: sideWidth + margin, y: 0, width: SetupStyle.width - sideWidth - 2 * margin,
                                                   height: SetupStyle.height))
    private var page = Page.character
    private var bot: Bot { app.bot }

    static func show(_ page: Page? = nil, for app: AppDelegate) {
        let w = shown ?? SettingsWindow(app)
        shown = w
        w.open(page ?? w.page)
    }

    /// Something changed elsewhere (his corner, Claude Code, your limits): the page on screen follows.
    static func refresh(_ pages: Page...) {
        guard let w = shown, pages.isEmpty || pages.contains(w.page) else { return }
        w.build(animated: false)
    }

    private init(_ app: AppDelegate) {
        self.app = app
        window = SettingsPanel(contentRect: root.frame, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = SetupStyle.background
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.delegate = self
        panel.wantsLayer = true
        root.addSubview(side)
        root.addSubview(panel)
        window.contentView = root
        side.onPick = { [weak self] p in self?.turn(to: p) }
    }

    private func open(_ p: Page) {
        let hidden = !window.isVisible
        page = p
        build(animated: false)
        if hidden { window.center() }
        present()
    }

    private func present() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func turn(to p: Page) {
        guard p != page else { return }
        page = p
        build(animated: true)
    }

    /// Back from System Settings, or from another app: a permission, a connection may have changed.
    func windowDidBecomeKey(_ notification: Notification) { build(animated: false) }

    func windowWillClose(_ notification: Notification) {
        // Once the click that closes it is over.
        DispatchQueue.main.async { if SettingsWindow.shown === self { SettingsWindow.shown = nil } }
    }

    // MARK: Pages

    private var y: CGFloat = 0
    private var width: CGFloat { panel.bounds.width }

    private func place(_ v: NSView, gap: CGFloat = 0) {
        y += gap
        v.frame.origin = NSPoint(x: v.frame.minX, y: y)
        panel.addSubview(v)
        y += v.frame.height
    }

    private func build(animated: Bool) {
        window.title = txt.settings
        side.show(page, hero: bot.hero, pixel: bot.style == .pixel, live: !Self.previewing)
        panel.subviews.forEach { $0.removeFromSuperview() }
        y = 44
        place(SetupStyle.label(page.title, font: SetupStyle.rounded(25, .bold), color: .labelColor, width: width))
        y += 16
        switch page {
        case .character: buildCharacter()
        case .place: buildPlace()
        case .alerts: buildAlerts()
        case .claude: buildClaude()
        case .general: buildGeneral()
        }
        guard animated, !bot.reduceMotion else { return }
        let t = CATransition()
        t.type = .fade
        t.duration = 0.18
        panel.layer?.add(t, forKey: "page")
    }

    private func caption(_ s: String, gap: CGFloat = 18) {
        place(SetupStyle.label(s, font: .systemFont(ofSize: 12, weight: .semibold), color: .secondaryLabelColor, width: width), gap: gap)
        y += 7
    }

    private func note(_ s: String, gap: CGFloat = 10) {
        place(SetupStyle.label(s, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, width: width, lineSpacing: 1.5), gap: gap)
    }

    private func toggle(_ title: String, _ note: String? = nil, on: Bool, enabled: Bool = true, _ change: @escaping (Bool) -> Void) -> SettingsRow {
        let s = SettingsSwitch(title, on: on, animated: !bot.reduceMotion, change)
        s.isEnabled = enabled
        return SettingsRow(width: width, title: title, note: note, control: s, enabled: enabled)
    }

    private static let units = [5.0, 8.0, 11.0, 16.0]
    private static let styles: [Bot.Style] = [.threeD, .pixel]

    private func buildCharacter() {
        let gap: CGFloat = 10, n = CGFloat(Hero.allCases.count), w = (width - gap * (n - 1)) / n
        let row = SetupFlipped(frame: NSRect(x: 0, y: 0, width: width, height: 132))
        for (i, h) in Hero.allCases.enumerated() {
            let card = SettingsButton(h.name, selected: h == bot.hero, radio: true, paint: { SettingsArt.hero(h, $0, $1) }) { [weak self] in
                guard let self, h != self.bot.hero else { return }
                self.app.setHero(h)
                self.build(animated: false)
                self.side.cheer()
            }
            card.frame = NSRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: row.bounds.height)
            row.addSubview(card)
        }
        place(row)

        let size = SetupStyle.segmented(txt.sizes, selected: Self.units.firstIndex { abs(Double(bot.unit) - $0) < 0.1 } ?? -1, width: 250) { [weak self] i in
            self?.app.setSize(Self.units[i])
        }
        let style = SetupStyle.segmented(["3D", "Pixel"], selected: Self.styles.firstIndex(of: bot.style) ?? 0, width: size.frame.width) { [weak self] i in
            self?.app.setStyle(Self.styles[i])
            self?.build(animated: false)
        }
        // The pixels are for Bip only: the others are always in 3D.
        let hasStyle = bot.hero == .bip
        (style as? NSSegmentedControl)?.isEnabled = hasStyle
        size.setAccessibilityLabel(txt.size)
        style.setAccessibilityLabel(txt.style)
        place(SettingsGroup(width: width, rows: [
            SettingsRow(width: width, title: txt.size, control: size),
            SettingsRow(width: width, title: txt.style, note: hasStyle ? nil : txt.styleHint(bot.hero.name), control: style, enabled: hasStyle),
        ]), gap: 14)

        caption(txt.askHim(bot.hero.name))
        var x: CGFloat = 0
        let pills = SetupFlipped(frame: NSRect(x: 0, y: 0, width: width, height: 28))
        for (title, run) in [(txt.dance, { $0.dance() }), (txt.code, { $0.code() }), (txt.talk, { $0.saySomething() })] as [(String, (Bot) -> Void)] {
            let p = SetupPill(title, kind: .secondary, small: true) { [weak self] in if let b = self?.bot { run(b) } }
            p.frame.origin = NSPoint(x: x, y: 0)
            pills.addSubview(p)
            x = p.frame.maxX + 8
        }
        place(pills)
    }

    private func buildPlace() {
        let map = SettingsMap(width: width, screen: bot.ownScreen, corner: bot.inNotch ? SettingsMap.notch : bot.roams ? nil : bot.corner,
                              face: SettingsArt.face(bot.hero)) { [weak self] corner in
            guard let self else { return }
            guard corner != SettingsMap.notch else {
                self.bot.goToNotch()
                self.later()
                return
            }
            if self.bot.roams { self.app.setWander(false) }
            self.bot.settle(corner)
            self.build(animated: false)
        }
        place(map)
        note(bot.roams && !bot.inNotch ? txt.mapRoaming : bot.hasNotch ? txt.mapHintNotch : txt.mapHint, gap: 8)

        var rows: [SettingsRow] = []
        if bot.hasNotch {
            let side = SetupStyle.segmented(txt.notchSides, selected: Bot.NotchSide.allCases.firstIndex(of: bot.notchSide) ?? 0, width: 190) { [weak self] i in
                self?.bot.notchSide = Bot.NotchSide.allCases[i]
            }
            side.setAccessibilityLabel(txt.notchSide)
            rows.append(SettingsRow(width: width, title: txt.notchSide, note: txt.notchSideNote, control: side))
        }
        if ContentWatch.supported {
            let blind = bot.dodgeEnabled && !ContentWatch.allowed
            rows.append(toggle(txt.dodge, blind ? txt.dodgeBlind : nil, on: bot.dodgeEnabled) { [weak self] on in
                self?.app.setDodge(on)
                self?.later()
            })
        }
        rows.append(toggle(txt.onTop, txt.onTopNote, on: bot.onTop) { [weak self] on in self?.app.setOnTop(on) })
        rows.append(toggle(txt.wander, txt.wanderNote, on: bot.roams) { [weak self] on in
            self?.app.setWander(on)
            self?.later()
        })
        place(SettingsGroup(width: width, rows: rows), gap: 14)
    }

    private func buildAlerts() {
        place(SettingsGroup(width: width, rows: [
            toggle(txt.sound, txt.soundNote, on: bot.soundEnabled) { [weak self] on in
                self?.app.setSound(on)
                self?.later()
            },
            toggle(txt.quietInFocus, txt.quietNote, on: bot.quietInFocus, enabled: bot.soundEnabled) { [weak self] on in
                self?.app.setQuietInFocus(on) { self?.later() }     // macOS may ask you first, and you may refuse
            },
        ]))
        var rows = [
            toggle(txt.talks(bot.hero.name), txt.talksNote, on: bot.bubblesEnabled) { [weak self] on in self?.app.setTalks(on) },
            toggle(txt.lockScreen, txt.lockScreenNote, on: bot.onLockScreen) { [weak self] on in
                self?.bot.onLockScreen = on
                self?.later()
            },
        ]
        if bot.hasNotch {
            rows.append(toggle(txt.lockInNotch, txt.lockInNotchNote, on: bot.lockInNotch, enabled: bot.onLockScreen) { [weak self] on in self?.bot.lockInNotch = on })
        }
        place(SettingsGroup(width: width, rows: rows), gap: 14)
        if bot.hasNotch {
            place(SettingsGroup(width: width, rows: [
                toggle(txt.limitAlert, txt.limitAlertNote, on: bot.limitAlerts) { [weak self] on in self?.bot.limitAlerts = on },
            ]), gap: 14)
        }
    }

    private func buildClaude() {
        let hook = app.hookState
        func act(_ title: String, _ run: @escaping () -> Void) -> SetupPill {
            SetupPill(title, kind: .primary, small: true) { [weak self] in
                run()
                self?.build(animated: false)
            }
        }
        if app.claudeConnected(hook), !hook.needsUpdate {
            // Plugged in, and yet he hears nothing: the port is taken, or Claude Code runs no hook at all.
            let status = app.claudeStatus(hook), deaf = !app.listening || (hook.hooked && hook.hooksDisabled)
            let card = SetupCard(width: width, symbol: deaf ? "exclamationmark.triangle.fill" : "terminal.fill", tint: deaf ? .systemOrange : .systemGreen,
                                 title: deaf ? status.text : "Claude Code", body: deaf ? status.hint ?? txt.portBusyNote : status.text,
                                 accessory: deaf ? nil : SetupStatus(txt.setupConnected))
            if !deaf { card.toolTip = status.hint }
            place(card)
        } else if hook.needsUpdate {
            place(SetupCard(width: width, symbol: "exclamationmark.triangle.fill", tint: .systemOrange, title: txt.updateClaude,
                            body: txt.updateClaudeHint(events: hook.missingEvents, script: hook.scriptOutdated),
                            accessory: act(txt.setupUpdate) { [app] in app.updateClaude() }))
        } else {
            place(SetupCard(width: width, symbol: "exclamationmark.triangle.fill", tint: .systemOrange, title: txt.claudeNotConnected,
                            body: txt.connectClaudeHint, accessory: act(txt.setupConnect) { [app] in app.connectClaude() }))
        }
        // An event Bip leaves out, since a Claude Code too old for it would warn about it at each start.
        if hook.hooked, let old = hook.tooOld {
            note(txt.claudeTooOld(old.found.number, old.found.place) + ". "
                 + txt.claudeTooOldHint(old.event, needed: old.needed.map(String.init).joined(separator: ".")), gap: 12)
        }

        if DuetWatch.installed {
            let blind = app.watchesDuet && !DuetWatch.allowed
            place(SettingsGroup(width: width, rows: [
                toggle(txt.watchDuet, blind ? txt.watchDuetBlind : txt.watchDuetNote, on: app.watchesDuet) { [weak self] on in
                    self?.app.setWatchDuet(on)
                    self?.later()
                },
            ]), gap: 14)
        }

        let limits = ClaudeUsage.shared.limits.prefix(4)
        if !limits.isEmpty {
            caption(txt.usageLimits)
            place(SettingsGroup(width: width, rows: limits.map { l in
                SettingsRow(width: width, title: ClaudeUsage.name(l), note: ClaudeUsage.resets(l), control: SettingsGauge(percent: l.percent))
            }))
        } else if hook.hooked, ClaudeUsage.shared.signedOut {
            caption(txt.usageLimits)
            note(txt.limitsSignedOutHint, gap: 0)
        }
        if hook.hooked {
            let p = SetupPill(txt.disconnectClaude, kind: .plain, small: true) { [weak self] in
                self?.app.disconnectClaude()
                self?.build(animated: false)
            }
            p.toolTip = txt.disconnectClaudeHint
            p.frame.origin.x = -10
            place(p, gap: 16)
        }
    }

    private func buildGeneral() {
        let choices: [Language?] = [nil] + Language.allCases
        let language = SetupStyle.segmented([txt.automaticShort] + Language.allCases.map(\.name),
                                            selected: choices.firstIndex { $0 == Language.choice } ?? 0, width: 250) { [weak self] i in
            self?.app.setLanguage(choices[i])
            self?.build(animated: false)
        }
        language.setAccessibilityLabel(txt.language)
        var rows = [SettingsRow(width: width, title: txt.language, control: language),
                    toggle(txt.launchAtLogin, on: app.opensAtLogin) { [weak self] on in
                        self?.app.setOpensAtLogin(on)
                        self?.later()                   // macOS may have refused
                    }]
        if Updates.supported {
            rows.append(toggle(txt.checkUpdates, txt.checkUpdatesHint, on: Updates.shared.enabled) { [weak self] on in
                self?.app.setChecksUpdates(on)
                self?.later()
            })
        }
        place(SettingsGroup(width: width, rows: rows))

        caption(txt.permissions)
        func allowed(_ title: String, _ pane: String, _ ok: Bool, _ open: @escaping () -> Void) -> SettingsRow {
            SettingsRow(width: width, title: title, note: pane,
                        control: ok ? SetupStatus(txt.setupAllowed) : SetupPill(txt.allowButton, kind: .primary, small: true, onClick: open))
        }
        var access = [allowed(txt.setupSwipesTitle, txt.setupPaneSwipes, SwipeTracker.allowed) { [app] in app.openInputMonitoring() }]
        if ContentWatch.supported {
            access.append(allowed(txt.setupScreenTitle, txt.setupPaneScreen, ContentWatch.allowed) { [app] in app.openScreenRecording() })
        }
        place(SettingsGroup(width: width, rows: access))

        let foot = SetupFlipped(frame: NSRect(x: 0, y: 0, width: width, height: 28))
        var right = width
        func pill(_ p: SetupPill, _ hint: String) {
            p.toolTip = hint
            p.frame.origin = NSPoint(x: right - p.frame.width, y: 0)
            foot.addSubview(p)
            right = p.frame.minX - 4
        }
        if let v = Updates.shared.available {
            let line = app.updateLine(v), p = SetupPill(line.title, kind: .primary, small: true) { [weak self] in
                self?.app.update()
                self?.build(animated: false)
            }
            p.isEnabled = line.on
            pill(p, line.hint)
        }
        pill(SetupPill(txt.reportBug, kind: .plain, small: true) { [app] in app.reportBug() }, txt.reportBugHint)
        let version = SetupStyle.label(Variant.tagged ? Variant.label : "\(Variant.name) \(Updates.current)", font: .systemFont(ofSize: 11.5),
                                       color: .tertiaryLabelColor, width: right - 8)
        version.maximumNumberOfLines = 1
        version.frame.origin = NSPoint(x: 0, y: 7)
        foot.addSubview(version)
        place(foot, gap: 14)
    }

    /// The page again, once the switch you just clicked has finished sliding.
    private func later() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.build(animated: false) }
    }
}

/// Esc and ⌘W close it: an app without a menu bar has no shortcut of its own.
final class SettingsPanel: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(nil) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

// MARK: - The left side

/// Him, as he is now, and the pages under him.
final class SettingsSide: SetupFlipped {
    var onPick: (SettingsWindow.Page) -> Void = { _ in }
    private var live: SetupLiveBip?
    private let still = NSImageView()
    private var shown: (hero: Hero, pixel: Bool)?
    private static let stage = NSRect(x: 0, y: 18, width: 220, height: 186), tabs: CGFloat = 226

    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true                 // the halo stays on this side
        still.imageScaling = .scaleProportionallyUpOrDown
        still.frame = NSRect(x: 35, y: 42, width: 150, height: 150)
        addSubview(still)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ page: SettingsWindow.Page, hero: Hero, pixel: Bool, live wanted: Bool) {
        if shown?.hero != hero || shown?.pixel != pixel {
            shown = (hero, pixel)
            live?.removeFromSuperview()
            live = nil
            // Smaller for those who stand taller, so that all of them fit under the window's buttons.
            let unit = min(8.5, 108 / hero.build.head)
            if wanted, !pixel, let v = SetupLiveBip(frame: Self.stage, unit: unit, feetPad: 26, hero: hero) {
                v.set(.calm, hop: false)
                addSubview(v)
                live = v
            }
            still.isHidden = live != nil
            still.image = pixel ? SetupSidePanel.pixelBip : SettingsArt.picture(hero) ?? SetupSidePanel.pixelBip
        }
        subviews.filter { $0 is SettingsButton }.forEach { $0.removeFromSuperview() }
        for (i, p) in SettingsWindow.Page.allCases.enumerated() {
            let b = SettingsButton(p.title, selected: p == page, radio: true, paint: { SettingsArt.tab(p, $0, $1) }) { [weak self] in self?.onPick(p) }
            b.frame = NSRect(x: 16, y: Self.tabs + CGFloat(i) * 40, width: bounds.width - 32, height: 34)
            addSubview(b)
        }
    }

    /// A little hop: you picked him.
    func cheer() { live?.hop() }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        SetupStyle.drawWash(in: bounds, dark: dark, haloAt: NSPoint(x: bounds.midX, y: 122), haloRadius: 104)
    }
}

// MARK: - Pieces

/// A button that draws itself: a page, a character, a corner. VoiceOver and the keyboard see an ordinary button.
final class SettingsButton: NSButton {
    private(set) var hover = false { didSet { if hover != oldValue { needsDisplay = true } } }
    let selected: Bool
    private let name: String
    private let paint: (SettingsButton, NSRect) -> Void
    private let onClick: () -> Void

    init(_ name: String, selected: Bool, radio: Bool, paint: @escaping (SettingsButton, NSRect) -> Void, onClick: @escaping () -> Void) {
        (self.name, self.selected, self.paint, self.onClick) = (name, selected, paint, onClick)
        super.init(frame: .zero)
        title = ""
        isBordered = false
        target = self
        action = #selector(fire)
        setAccessibilityLabel(name)
        if radio {
            setAccessibilityRole(.radioButton)
            setAccessibilityValue(selected ? 1 : 0)
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { onClick() }
    override var isFlipped: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func draw(_ dirtyRect: NSRect) { paint(self, bounds) }
}

/// What the buttons look like, and the characters' pictures.
enum SettingsArt {
    /// His portrait, rendered once by build.sh (see `SetupArt.render`); nil in a build without Metal.
    static func picture(_ h: Hero) -> NSImage? {
        Bundle.main.url(forResource: "hero-\(h.rawValue)", withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }

    /// The same, for the little screen.
    static func face(_ h: Hero) -> NSImage { picture(h) ?? MenuKit.face }

    static func tab(_ p: SettingsWindow.Page, _ b: SettingsButton, _ r: NSRect) {
        let shape = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
        if b.selected { Palette.body.setFill(); shape.fill() } else if b.hover || b.isHighlighted {
            NSColor.labelColor.withAlphaComponent(b.isHighlighted ? 0.12 : 0.07).setFill()
            shape.fill()
        }
        let color: NSColor = b.selected ? .white : .labelColor
        symbol(p.symbol, size: 14, color: color, in: NSRect(x: r.minX + 10, y: r.minY, width: 24, height: r.height))
        let s = NSAttributedString(string: p.title, attributes: [.font: SetupStyle.rounded(13.5, b.selected ? .semibold : .medium), .foregroundColor: color])
        s.draw(at: NSPoint(x: r.minX + 42, y: r.midY - s.size().height / 2))
    }

    static func hero(_ h: Hero, _ b: SettingsButton, _ r: NSRect) {
        let box = r.insetBy(dx: 1, dy: 1), shape = NSBezierPath(roundedRect: box, xRadius: 14, yRadius: 14)
        SetupStyle.card.setFill()
        shape.fill()
        if b.hover || b.isHighlighted { NSColor.labelColor.withAlphaComponent(b.isHighlighted ? 0.1 : 0.05).setFill(); shape.fill() }
        (b.selected ? Palette.body : SetupStyle.cardEdge).setStroke()
        shape.lineWidth = b.selected ? 2 : 1
        shape.stroke()
        let side = min(r.width - 12, r.height - 40)
        let at = NSRect(x: r.midX - side / 2, y: r.minY + 8, width: side, height: side)
        (picture(h) ?? SetupSidePanel.pixelBip).draw(in: at, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let s = NSAttributedString(string: h.name, attributes: [.font: SetupStyle.rounded(13, .semibold), .foregroundColor: NSColor.labelColor])
        s.draw(at: NSPoint(x: r.midX - s.size().width / 2, y: r.maxY - 26))
    }

    static func symbol(_ name: String, size: CGFloat, color: NSColor, in r: NSRect) {
        guard let shape = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium).applying(.preferringMonochrome())) else { return }
        // Tinted as a whole: a palette would paint a symbol of several layers as one blot.
        let i = NSImage(size: shape.size, flipped: false) { r in
            shape.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
        i.draw(in: NSRect(x: r.midX - i.size.width / 2, y: r.midY - i.size.height / 2, width: i.size.width, height: i.size.height),
               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

/// A switch in Bip's color, whatever the Mac's accent is.
final class SettingsSwitch: NSButton {
    private let onChange: (Bool) -> Void
    private let slides: Bool
    /// Where the knob is, 0 (off) to 1 (on).
    @objc dynamic private var knob: CGFloat = 0 { didSet { needsDisplay = true } }

    init(_ name: String, on: Bool, animated: Bool, _ onChange: @escaping (Bool) -> Void) {
        (self.onChange, slides) = (onChange, animated)
        super.init(frame: NSRect(x: 0, y: 0, width: 40, height: 24))
        setButtonType(.pushOnPushOff)
        title = ""
        isBordered = false
        state = on ? .on : .off
        knob = on ? 1 : 0
        target = self
        action = #selector(flipped)
        setAccessibilityLabel(name)
        setAccessibilityRole(.checkBox)
        setAccessibilitySubrole(.switch)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func flipped() {
        let to: CGFloat = state == .on ? 1 : 0
        if slides {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.16; animator().knob = to }
        } else { knob = to }
        onChange(state == .on)
    }

    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
        key == "knob" ? CABasicAnimation() : super.defaultAnimation(forKey: key)
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill() }
    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2), fade: CGFloat = isEnabled ? 1 : 0.4
        NSColor.labelColor.withAlphaComponent(0.18 * fade).setFill()
        track.fill()
        Palette.body.withAlphaComponent(knob * fade).setFill()
        track.fill()
        let d = bounds.height - 4
        NSGraphicsContext.saveGraphicsState()
        let shade = NSShadow()
        shade.shadowColor = .black.withAlphaComponent(0.25)
        shade.shadowBlurRadius = 2
        shade.shadowOffset = NSSize(width: 0, height: -0.5)
        shade.set()
        NSColor.white.withAlphaComponent(isEnabled ? 1 : 0.6).setFill()
        NSBezierPath(ovalIn: NSRect(x: 2 + (bounds.width - 4 - d) * knob, y: 2, width: d, height: d)).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// A line of a group: a title, a few words under it, and what you set on the right.
final class SettingsRow: SetupFlipped {
    let title: String
    let control: NSView

    init(width: CGFloat, title: String, note: String? = nil, control: NSView, enabled: Bool = true) {
        (self.title, self.control) = (title, control)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 44))
        let pad: CGFloat = 14, room = width - 2 * pad - control.frame.width - 14
        let t = SetupStyle.label(title, font: .systemFont(ofSize: 13, weight: .medium), color: enabled ? .labelColor : .disabledControlTextColor, width: room)
        addSubview(t)
        var h = t.frame.height
        if let note {
            let n = SetupStyle.label(note, font: .systemFont(ofSize: 11), color: enabled ? .secondaryLabelColor : .disabledControlTextColor, width: room, lineSpacing: 1)
            n.frame.origin = NSPoint(x: pad, y: h + 2)
            addSubview(n)
            h = n.frame.maxY
        }
        let tall = max(42, h + 18), top = (tall - h) / 2
        for v in subviews { v.frame.origin = NSPoint(x: pad, y: v.frame.minY + top) }
        frame.size.height = tall
        control.frame.origin = NSPoint(x: width - pad - control.frame.width, y: (tall - control.frame.height) / 2)
        addSubview(control)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
}

/// A card of lines, a hairline between two.
final class SettingsGroup: SetupFlipped {
    private let rows: [SettingsRow]

    init(width: CGFloat, rows: [SettingsRow]) {
        self.rows = rows
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: rows.reduce(0) { $0 + $1.frame.height }))
        var y: CGFloat = 0
        for r in rows {
            r.frame.origin.y = y
            addSubview(r)
            y += r.frame.height
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        SetupStyle.card.setFill()
        path.fill()
        SetupStyle.cardEdge.setStroke()
        path.stroke()
        NSColor.separatorColor.setFill()
        for r in rows.dropFirst() { NSRect(x: 14, y: r.frame.minY, width: bounds.width - 28, height: 0.5).fill() }
    }
}

/// How much of a limit is used: a bar and its number.
final class SettingsGauge: NSView {
    private let percent: Int

    init(percent: Int) {
        self.percent = percent
        super.init(frame: NSRect(x: 0, y: 0, width: 168, height: 18))
        setAccessibilityElement(true)
        setAccessibilityRole(.levelIndicator)
        setAccessibilityValue(percent)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let s = NSAttributedString(string: ClaudeUsage.share(percent), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor])
        s.draw(at: NSPoint(x: bounds.width - s.size().width, y: (bounds.height - s.size().height) / 2))
        let bar = NSRect(x: 0, y: bounds.midY - 3, width: bounds.width - 50, height: 6)
        NSColor.labelColor.withAlphaComponent(0.1).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 3, yRadius: 3).fill()
        let full = NSRect(x: bar.minX, y: bar.minY, width: max(6, bar.width * CGFloat(min(100, max(0, percent))) / 100), height: 6)
        ClaudeUsage.color(percent).setFill()
        NSBezierPath(roundedRect: full, xRadius: 3, yRadius: 3).fill()
    }
}

/// His screen in small, with its notch if it has one: a click on a corner, and he leaps there.
final class SettingsMap: SetupFlipped {
    static let notch = "encoche"
    private static let corners = ["haut-gauche", "haut-droite", "bas-gauche", "bas-droite"]

    init(width: CGFloat, screen: NSScreen, corner: String?, face: NSImage, pick: @escaping (String) -> Void) {
        let cut = NotchSpot(screen).map { $0.notch.width / screen.frame.width } ?? 0
        // Its own shape, but never so tall that the switches below no longer fit (one more of them with a notch).
        let h = min(cut > 0 ? 150 : 168, width * screen.frame.height / max(1, screen.frame.width))
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: h))
        let spot = NSSize(width: 58, height: 50)
        for (i, c) in Self.corners.enumerated() {
            let his = c == corner
            let b = SettingsButton(txt.corners[i], selected: his, radio: true, paint: { b, r in
                let shape = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
                NSColor.white.withAlphaComponent(b.isHighlighted ? 0.5 : b.hover ? 0.4 : his ? 0.32 : 0.16).setFill()
                shape.fill()
                guard his else { return }
                NSColor.white.withAlphaComponent(0.9).setStroke()
                shape.lineWidth = 1.5
                shape.stroke()
                let s = r.height - 8
                face.draw(in: NSRect(x: r.midX - s / 2, y: r.midY - s / 2, width: s, height: s), from: .zero, operation: .sourceOver, fraction: 1,
                          respectFlipped: true, hints: nil)
            }, onClick: { pick(c) })
            b.toolTip = txt.corners[i]
            b.frame = NSRect(x: c.hasSuffix("gauche") ? 10 : width - 10 - spot.width, y: c.hasPrefix("haut") ? 18 : h - 10 - spot.height,
                             width: spot.width, height: spot.height)
            addSubview(b)
        }
        guard cut > 0 else { return }
        // Around the notch, dashed; he is drawn just under it, bigger than he is there.
        let his = corner == Self.notch, w = max(96, width * cut + 24)
        let b = SettingsButton(txt.notch, selected: his, radio: true, paint: { b, r in
            let shape = NSBezierPath()
            let box = r.insetBy(dx: 1, dy: 1), c: CGFloat = 11
            shape.move(to: NSPoint(x: box.minX, y: 0))
            shape.line(to: NSPoint(x: box.minX, y: box.maxY - c))
            shape.appendArc(withCenter: NSPoint(x: box.minX + c, y: box.maxY - c), radius: c, startAngle: 180, endAngle: 90, clockwise: true)
            shape.line(to: NSPoint(x: box.maxX - c, y: box.maxY))
            shape.appendArc(withCenter: NSPoint(x: box.maxX - c, y: box.maxY - c), radius: c, startAngle: 90, endAngle: 0, clockwise: true)
            shape.line(to: NSPoint(x: box.maxX, y: 0))
            NSColor.white.withAlphaComponent(b.isHighlighted ? 0.5 : b.hover ? 0.4 : his ? 0.32 : 0.10).setFill()
            shape.fill()
            NSColor.white.withAlphaComponent(his ? 0.9 : 0.6).setStroke()
            shape.lineWidth = his ? 1.5 : 1
            if !his { shape.setLineDash([4, 3], count: 2, phase: 0) }
            shape.stroke()
            NSGraphicsContext.saveGraphicsState()
            r.clip()                    // its top corners are past the edge of the screen
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: r.midX - width * cut / 2, y: -6, width: width * cut, height: 16), xRadius: 5, yRadius: 5).fill()
            NSGraphicsContext.restoreGraphicsState()
            guard his else { return }
            let s = r.height - 14
            face.draw(in: NSRect(x: r.midX - s / 2, y: 11, width: s, height: s), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }, onClick: { pick(Self.notch) })
        b.toolTip = txt.notch
        b.frame = NSRect(x: (width - w) / 2, y: 0, width: w, height: 54)
        addSubview(b)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.49, blue: 0.76, alpha: 1), NSColor(srgbRed: 0.80, green: 0.61, blue: 0.68, alpha: 1),
                            NSColor(srgbRed: 0.95, green: 0.76, blue: 0.60, alpha: 1)])?.draw(in: bounds, angle: 30)
        NSColor.white.withAlphaComponent(0.22).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 10).fill(using: .sourceOver)        // the menu bar
        NSGraphicsContext.restoreGraphicsState()
        SetupStyle.cardEdge.setStroke()
        shape.stroke()
    }
}

// MARK: - Preview

extension SettingsWindow {
    /// Every page in each language, light and dark, as PNGs: his picture stands in for him, nothing is asked nor saved.
    static func preview(to dir: String, for app: AppDelegate) {
        previewing = true
        defer { previewing = false }
        ClaudeUsage.shared.pretend("Current session: 42% used · resets Dec 18, 3pm (Europe/Paris)\nCurrent week (all models): 78% used · resets Dec 22 at 5pm (Europe/Paris)")
        for lang in Language.allCases {
            Language.preview(lang)
            for (name, look) in [("clair", NSAppearance.Name.aqua), ("sombre", .darkAqua)] {
                guard let appearance = NSAppearance(named: look) else { continue }
                let w = SettingsWindow(app)
                w.window.appearance = appearance
                for p in Page.allCases {
                    w.page = p
                    w.build(animated: false)
                    let v = w.root
                    v.appearance = appearance
                    v.layoutSubtreeIfNeeded()
                    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                    appearance.performAsCurrentDrawingAppearance {
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?
                            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(lang.rawValue)-\(name)-\(p.rawValue + 1).png"))
                    }
                }
            }
        }
        Language.preview(nil)
    }
}
