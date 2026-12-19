import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var bot: Bot!
    private var link: ClaudeLink!
    private var installer: SetupAssistant?
    private var statusItem: NSStatusItem!
    private var shownOverall: Bot.ClaudeMode?      // the icon's color, as last set
    private let badge = StatusBadge()              // on the icon while the Claude Code connection is an older Bip's
    private let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A Bip from before the assistant existed: already set up, the assistant doesn't open.
        // Read first: Bip saves his corner as soon as he appears (bot.begin), which would look like an old user.
        if defaults.object(forKey: "setupDone") == nil && defaults.object(forKey: "homeX") != nil {
            defaults.set(true, forKey: "setupDone")
        }
        defaults.register(defaults: ["unit": 8.0, "onTop": true, "bubbles": true, "sound": true, "style": "3d", "hero": "bip",
                                     "wander": false, "dodge": true])
        // Not set up on this Mac yet, or opened from the disk image: only the installer, no Bip until its end.
        if SetupAssistant.installerMode {
            let s = SetupAssistant()
            installer = s
            s.start()
            return
        }

        bot = Bot(unit: CGFloat(defaults.double(forKey: "unit")))
        bot.bubblesEnabled = defaults.bool(forKey: "bubbles")
        bot.soundEnabled = defaults.bool(forKey: "sound")
        bot.quietInFocus = defaults.bool(forKey: "quietInFocus") && Focus.allowed
        bot.setOnTop(defaults.bool(forKey: "onTop"))
        bot.setHero(Hero(rawValue: defaults.string(forKey: "hero") ?? "") ?? .bip)
        bot.setStyle(Bot.Style(rawValue: defaults.string(forKey: "style") ?? "") ?? .threeD)
        bot.wander = defaults.bool(forKey: "wander")
        bot.dodgeEnabled = defaults.bool(forKey: "dodge")
        bot.onHomeChanged = { [weak self] p in
            self?.defaults.set(Double(p.x), forKey: "homeX")
            self?.defaults.set(Double(p.y), forKey: "homeY")
        }
        bot.menuProvider = { [unowned self] in
            let m = NSMenu()
            self.populate(m)
            return m
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Sprite.statusIcon()
        statusItem.button?.toolTip = Variant.name
        if Variant.tagged {
            statusItem.button?.title = "debug"
            statusItem.button?.imagePosition = .imageLeading
        }
        if let button = statusItem.button {
            badge.frame = button.bounds
            badge.autoresizingMask = [.width, .height]
            badge.isHidden = true
            button.addSubview(badge)
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        keepLogin()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let home = defaults.object(forKey: "homeX") == nil ? nil
            : CGPoint(x: defaults.double(forKey: "homeX"), y: defaults.double(forKey: "homeY"))
        bot.begin(home: home)

        link = ClaudeLink(bot: bot)
        link.onChange = { [weak self] in
            guard let self else { return }
            self.refreshStatusIcon()
            self.bot.updateSessions(self.link.bubbleModels)
        }
        bot.onSessionClick = { [weak self] id in self?.link.openFromBubble(id) }
        bot.onSessionAnswer = { [weak self] id, ask, allow in self?.link.answer(sessionID: id, ask: ask, allow: allow) }
        bot.onAlertClick = { [weak self] in self?.link.openMostRelevant() }
        watchTermination()
        Variant.takeOver { [weak self] in self?.link.start() }
        if defaults.bool(forKey: "justInstalled") {
            // Straight out of the installer: his first hello.
            defaults.removeObject(forKey: "justInstalled")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.bot.greet(txt.setupAllSet) }
        } else {
            offerClaudeCode()
        }
        offerUpdate()
        SetupAssistant.ejectDiskImageLater()    // updated from a disk image: it goes away
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in      // after his hello, and whatever else he has to say
            Updates.shared.start { self?.tellNewBip() }
        }
    }

    /// The installer quits with its window (nothing has started yet); Bip himself has no window to close.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { installer != nil }

    /// His Claude Code sessions as they are, for the next Bip (see `SessionStore`).
    func applicationWillTerminate(_ notification: Notification) {
        link?.save(wait: true)
    }

    /// `pkill` (build.sh, release.sh) sends SIGTERM: Bip quits as from his menu, his sessions saved for the next
    /// one. If the main thread can't get to it within a second, he quits anyway, without that last save.
    private var termination: [DispatchSourceSignal] = []
    private func watchTermination() {
        signal(SIGTERM, SIG_IGN)
        let quit = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        quit.setEventHandler { NSApp.terminate(nil) }
        let deadline = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
        deadline.setEventHandler { DispatchQueue.global().asyncAfter(deadline: .now() + 1) { _exit(0) } }
        quit.resume()
        deadline.resume()
        termination = [quit, deadline]
    }

    /// The first time he runs without his hook, Bip says where to plug him into Claude Code: once, after his
    /// hello (and after asking for swipes, if he does). The menu keeps offering it in orange until then.
    private func offerClaudeCode() {
        guard !defaults.bool(forKey: "claudeCodeOffered"), !ClaudeHook.app.isInstalled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (SwipeTracker.allowed ? 4 : 10.5)) { [weak self] in
            guard let self, !ClaudeHook.app.isInstalled, !self.link.isAlive else { return }
            if self.bot.tell(txt.connectAsk, 8) { self.defaults.set(true, forKey: "claudeCodeOffered") }
        }
    }

    /// Plugged into Claude Code by an older Bip: a dot on his icon until you update it from his menu, and a word,
    /// once per version of his. He never touches ~/.bip/bip-hook.sh nor settings.json on his own: only your click does.
    private func offerUpdate() {
        showBadge(ClaudeHook.app.state)
        guard !badge.isHidden, defaults.string(forKey: "claudeUpdateTold") != Variant.label else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (SwipeTracker.allowed ? 4 : 10.5)) { [weak self] in
            guard let self, !self.badge.isHidden else { return }
            if self.bot.tell(txt.updateAsk, 8) { self.defaults.set(Variant.label, forKey: "claudeUpdateTold") }
        }
    }

    /// A newer Bip is out: a word, once per version. His menu keeps the line that opens the download page.
    private func tellNewBip() {
        guard let v = Updates.shared.available, defaults.string(forKey: "newBipTold") != v, !bot.unseen, !bot.napping else { return }
        if bot.tell(txt.newBipSaid(v), 8) { defaults.set(v, forKey: "newBipTold") }
    }

    /// Set whenever the connection is read: at launch, when the menu opens, after a click that changes it.
    private func showBadge(_ hook: ClaudeHook.State) {
        guard badge.isHidden == hook.needsUpdate else { return }
        badge.isHidden = !hook.needsUpdate
        refreshStatusIcon()
    }

    /// Menu bar icon: normal when idle, orange while Claude works, red when Claude needs you.
    /// Every Claude event calls this: the icon is only touched (and redrawn) when its color or tooltip changes.
    private func refreshStatusIcon() {
        guard let button = statusItem.button else { return }
        let overall = link.overall
        if overall != shownOverall {
            shownOverall = overall
            switch overall {
            case .idle: button.contentTintColor = nil
            case .working: button.contentTintColor = Palette.body
            case .waiting: button.contentTintColor = .systemRed
            }
        }
        let n = link.sessions.count
        let tip = (n == 0 ? Variant.name : "\(Variant.name) · \(txt.sessions(n))") + (badge.isHidden ? "" : "\n" + txt.updateAsk)
        if tip != button.toolTip { button.toolTip = tip }
    }

    func menuNeedsUpdate(_ menu: NSMenu) { populate(menu) }

    private func populate(_ m: NSMenu) {
        m.removeAllItems()
        m.autoenablesItems = false
        @discardableResult
        func add(_ title: String, _ action: Selector, symbol: String? = nil, key: String = "", to menu: NSMenu? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            if let symbol { item.image = MenuKit.symbol(symbol) }
            (menu ?? m).addItem(item)
            return item
        }

        // Read once per opening: is Bip's hook in ~/.claude/settings.json (a few KB, nothing runs meanwhile)?
        let hook = ClaudeHook.app.state
        showBadge(hook)
        let hooked = hook.hooked
        let connected = hooked || link?.isAlive == true || link?.sessions.isEmpty == false
        let status = statusLine(connected: connected, hook: hook)
        m.addItem(MenuKit.item(MenuHeaderView(status: status.text, color: status.color, hint: status.hint)))
        let asleep = bot.napping
        m.addItem(MenuKit.item(ActionRowView([
            .init(title: txt.comeHere, symbol: "location.fill") { [weak self] in self?.bot.comeHere() },
            .init(title: txt.dance, symbol: "music.note") { [weak self] in self?.bot.dance() },
            .init(title: txt.code, symbol: "laptopcomputer") { [weak self] in self?.bot.code() },
            .init(title: asleep ? txt.wakeUp : txt.nap, symbol: asleep ? "sun.max.fill" : "moon.zzz.fill") { [weak self] in
                self?.bot.toggleSleep()
            },
            .init(title: txt.talk, symbol: "bubble.left.fill") { [weak self] in self?.bot.saySomething() },
        ])))
        m.addItem(.separator())

        Updates.shared.check()
        if let v = Updates.shared.available {
            add(txt.newBip(v), #selector(openNewBip), symbol: "arrow.down.circle.fill").toolTip = txt.newBipHint(Updates.current)
            m.addItem(.separator())
        }

        if connected {
            addClaudeSection(to: m)
            let here = NSMenuItem()             // where the limits go, once Claude Code has told them
            here.isHidden = true
            m.addItem(here)
            ClaudeUsage.shared.refresh { [weak self, weak m, weak here] in if let m, let here { self?.showLimits(in: m, at: here) } }
            showLimits(in: m, at: here)         // those he already knows, meanwhile
        }
        // Not plugged in yet, or plugged in by an older Bip: in orange like a missing permission.
        if !connected || hook.needsUpdate {
            m.addItem(MenuKit.header("Claude Code"))
            let item = connected ? add(txt.updateClaude, #selector(updateClaude)) : add(txt.connectClaude, #selector(connectClaude))
            item.image = MenuKit.symbol("exclamationmark.triangle.fill", color: .systemOrange)
            item.toolTip = connected ? txt.updateClaudeHint(events: hook.missingEvents, script: hook.scriptOutdated) : txt.connectClaudeHint
            m.addItem(.separator())
        }

        let talks = NSMenuItem(title: txt.talks(bot.hero.name), action: #selector(toggleBubbles), keyEquivalent: "")
        talks.target = self
        talks.image = MenuKit.symbol("text.bubble")
        m.addItem(MenuKit.header(txt.appearance))
        let styles: [Bot.Style] = [.threeD, .pixel]
        let styleRow = SegmentRowView(label: txt.style, options: ["3D", "Pixel"],
                                      selected: styles.firstIndex(of: bot.style) ?? 0) { [weak self] i in self?.setStyle(styles[i]) }
        // The Pixel style is for Bip only: with another character, the row shows 3D and can't be changed.
        func showStyle() {
            styleRow.select(styles.firstIndex(of: bot.style) ?? 0, enabled: bot.hero == .bip,
                            hint: bot.hero == .bip ? nil : txt.styleHint(bot.hero.name))
        }
        showStyle()
        m.addItem(MenuKit.item(SegmentRowView(label: txt.character, options: Hero.allCases.map(\.name),
                                              selected: Hero.allCases.firstIndex(of: bot.hero) ?? 0) { [weak self] i in
            self?.setHero(Hero.allCases[i])
            showStyle()
            talks.title = txt.talks(Hero.allCases[i].name)
        }))
        let units = [5.0, 8.0, 11.0, 16.0]
        m.addItem(MenuKit.item(SegmentRowView(label: txt.size, options: txt.sizes,
                                              selected: units.firstIndex { abs(Double(bot.unit) - $0) < 0.1 } ?? -1) { [weak self] i in
            self?.setSize(units[i])
        }))
        m.addItem(MenuKit.item(styleRow))
        m.addItem(.separator())

        m.addItem(MenuKit.header(txt.behavior))
        add(txt.wander, #selector(toggleWander), symbol: "figure.walk").state = bot.wander ? .on : .off
        add(txt.onTop, #selector(toggleTop), symbol: "macwindow.on.rectangle").state = bot.onTop ? .on : .off
        if ContentWatch.supported {
            add(txt.dodge, #selector(toggleDodge), symbol: "eye").state = bot.dodgeEnabled ? .on : .off
        }
        talks.state = bot.bubblesEnabled ? .on : .off
        m.addItem(talks)
        add(txt.sound, #selector(toggleSound), symbol: "bell").state = bot.soundEnabled ? .on : .off
        if bot.soundEnabled {
            add(txt.quietInFocus, #selector(toggleQuietInFocus), symbol: "moon").state = bot.quietInFocus ? .on : .off
        }
        m.addItem(.separator())

        // Missing permissions: listed apart, in orange, so they are easy to spot.
        let needsScreen = ContentWatch.supported && bot.dodgeEnabled && !ContentWatch.allowed
        if needsScreen || !SwipeTracker.allowed {
            m.addItem(MenuKit.header(txt.permissions))
            let warn = MenuKit.symbol("exclamationmark.triangle.fill", color: .systemOrange)
            if needsScreen { add(txt.allowScreen, #selector(openScreenRecording)).image = warn }
            if !SwipeTracker.allowed { add(txt.allowSwipes, #selector(openInputMonitoring)).image = warn }
            m.addItem(.separator())
        }

        let settings = NSMenu()
        settings.autoenablesItems = false
        let langItem = NSMenuItem(title: txt.language, action: nil, keyEquivalent: "")
        langItem.image = MenuKit.symbol("globe")
        let langs = NSMenu()
        let auto = add(txt.automatic(Language.system.name), #selector(setLanguage(_:)), to: langs)
        auto.state = Language.choice == nil ? .on : .off
        langs.addItem(.separator())
        for l in Language.allCases {
            let item = add(l.name, #selector(setLanguage(_:)), to: langs)
            item.representedObject = l.rawValue
            item.state = Language.choice == l ? .on : .off
        }
        langItem.submenu = langs
        settings.addItem(langItem)
        add(txt.launchAtLogin, #selector(toggleLogin), symbol: "power", to: settings).state =
            SMAppService.mainApp.status == .enabled ? .on : .off
        if Updates.supported {
            let item = add(txt.checkUpdates, #selector(toggleUpdates), symbol: "arrow.down.circle", to: settings)
            item.state = Updates.shared.enabled ? .on : .off
            item.toolTip = txt.checkUpdatesHint
        }
        if hooked {
            settings.addItem(.separator())
            // An event Bip leaves out, since a Claude Code too old for it would warn about it at each start.
            if let old = hook.tooOld {
                let item = NSMenuItem(title: txt.claudeTooOld(old.found.number, old.found.place), action: nil, keyEquivalent: "")
                item.isEnabled = false
                item.image = MenuKit.symbol("info.circle")
                item.toolTip = txt.claudeTooOldHint(old.event, needed: old.needed.map(String.init).joined(separator: "."))
                settings.addItem(item)
            }
            if ClaudeUsage.shared.signedOut {
                let item = NSMenuItem(title: txt.limitsSignedOut, action: nil, keyEquivalent: "")
                item.isEnabled = false
                item.image = MenuKit.symbol("info.circle")
                item.toolTip = txt.limitsSignedOutHint
                settings.addItem(item)
            }
            add(txt.disconnectClaude, #selector(disconnectClaude), symbol: "bolt.slash", to: settings).toolTip = txt.disconnectClaudeHint
        }
        settings.addItem(.separator())
        add(txt.reportBug, #selector(reportBug), symbol: "ladybug", to: settings).toolTip = txt.reportBugHint
        let settingsItem = NSMenuItem(title: txt.settings, action: nil, keyEquivalent: "")
        settingsItem.image = MenuKit.symbol("gearshape")
        settingsItem.submenu = settings
        m.addItem(settingsItem)
        m.addItem(.separator())
        add(txt.quit, #selector(quit), symbol: "xmark.circle", key: "q")
    }

    /// One line on Claude for the menu header, and its color.
    private func statusLine(connected: Bool, hook: ClaudeHook.State) -> (text: String, color: NSColor, hint: String?) {
        guard let link, link.server.isListening else { return (txt.portBusy(EventServer.port), .systemRed, nil) }
        guard connected else { return (txt.claudeNotConnected, .systemOrange, txt.nothingHeardHint) }
        if hook.hooked, hook.hooksDisabled { return (txt.hooksDisabled, .systemOrange, txt.hooksDisabledHint) }
        let n = link.sessions.count
        switch link.overall {
        case .waiting: return (txt.claudeNeedsYou, .systemRed, nil)
        case .working:
            // How many work, out of how many open: a session done or idle is not working.
            let busy = link.sessions.values.filter { $0.state == .working || $0.compactingSince != nil }.count
            return (n > 1 ? "\(txt.claudeWorking) · \(txt.workingSessions(busy, of: n))" : txt.claudeWorking, Palette.body, nil)
        case .idle:
            if n > 0 { return (txt.sessions(n), .systemGreen, nil) }
            // Plugged in, and not a word since he was launched: no session has worked yet, or none reaches him.
            return link.lastEventAt == nil ? (txt.nothingHeard, .tertiaryLabelColor, txt.nothingHeardHint)
                : (txt.noSession, .tertiaryLabelColor, nil)
        }
    }

    /// Each session under its name in Claude, with a colored dot (orange: working, red: needs you,
    /// green: done, yellow: stopped on an error) and, below, its project and what it is doing. Clicking opens its window.
    private func addClaudeSection(to m: NSMenu) {
        let sessions = link?.orderedSessions ?? []
        guard !sessions.isEmpty else { return }
        m.addItem(MenuKit.header(txt.claudeSessions))
        for s in sessions.prefix(8) {
            let color: NSColor
            switch s.state {
            case .working: color = Palette.body
            case .waiting: color = .systemRed
            case .done: color = .systemGreen
            case .idle: color = s.failure != nil ? .systemYellow : .tertiaryLabelColor   // stopped on an error
            }
            let names = ClaudeLink.names(s)
            let line = ClaudeLink.line(s)
            var detail = [names.subtitle, line].filter { !$0.isEmpty }.joined(separator: " · ")
            if detail.count > 64 { detail = String(detail.prefix(63)) + "…" }
            let item = NSMenuItem(title: names.title, action: #selector(openSession(_:)), keyEquivalent: "")
            if #available(macOS 14.4, *) {
                item.subtitle = detail.isEmpty ? nil : detail
            } else if !line.isEmpty {
                item.title = "\(names.title) — \(line.count > 40 ? String(line.prefix(39)) + "…" : line)"
            }
            item.image = MenuKit.dot(color)
            item.target = self
            item.representedObject = s.id
            item.toolTip = txt.openSession
            if let use = s.transcript.flatMap(ClaudeLink.usage) {
                if #available(macOS 14.0, *) { item.badge = NSMenuItemBadge(string: ClaudeLink.short(tokens: use.context)) }
                let words = [txt.context(use.context.formatted(.number.locale(ClaudeLink.clockLocale))),
                             use.cost.map { txt.cost($0.formatted(.currency(code: "USD").locale(ClaudeLink.clockLocale))) }]
                item.toolTip = (words.compactMap { $0 } + [txt.openSession]).joined(separator: "\n")
            }
            m.addItem(item)
        }
        if sessions.count > 8 {
            let more = NSMenuItem(title: "+\(sessions.count - 8)", action: nil, keyEquivalent: "")
            more.isEnabled = false
            m.addItem(more)
        }
        m.addItem(.separator())
    }

    /// Your plan's limits above `here`, in place of those already there: the menu may be open when they come in.
    private func showLimits(in m: NSMenu, at here: NSMenuItem) {
        for old in m.items where old.representedObject is ClaudeUsage { m.removeItem(old) }
        let limits = ClaudeUsage.shared.limits
        guard !limits.isEmpty, m.index(of: here) >= 0 else { return }
        func put(_ item: NSMenuItem) {
            item.representedObject = ClaudeUsage.shared
            m.insertItem(item, at: m.index(of: here))
        }
        put(MenuKit.header(txt.usageLimits))
        for l in limits.prefix(4) {
            let name: String
            switch l.kind {
            case .session: name = txt.limitSession
            case .week: name = txt.limitWeek
            case .model(let n): name = txt.limitWeek(n)
            }
            let share = (Double(l.percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(ClaudeLink.clockLocale))
            let item = NSMenuItem(title: name, action: #selector(openUsage), keyEquivalent: "")
            if #available(macOS 14.0, *) { item.badge = NSMenuItemBadge(string: share) } else { item.title = "\(name) · \(share)" }
            if #available(macOS 14.4, *), let r = ClaudeLink.resumeTime([l.resets]) { item.subtitle = txt.limitResets(r.time, day: r.day) }
            item.image = MenuKit.dot(l.percent >= 90 ? .systemRed : l.percent >= 75 ? .systemOrange : .systemGreen)
            item.target = self
            item.toolTip = txt.limitHint
            put(item)
        }
        put(.separator())
    }

    @objc private func openNewBip() { NSWorkspace.shared.open(Updates.page) }
    @objc private func reportBug() { NSWorkspace.shared.open(Updates.report) }
    @objc private func toggleUpdates() {
        Updates.shared.enabled.toggle()
        Updates.shared.check()
    }

    @objc private func openUsage() { NSWorkspace.shared.open(ClaudeUsage.page) }

    /// Copies the hook to ~/.bip and adds Bip's entries to ~/.claude/settings.json (backed up first).
    /// Sessions started from now on talk to him; those already open keep their hooks until restarted.
    @objc private func connectClaude() {
        do {
            try ClaudeHook.app.install()
            bot.tell(txt.connectedToClaude, 6)
            showBadge(ClaudeHook.app.state)
        } catch {
            showHookError(error, title: txt.connectFailed)
        }
    }

    /// A connection made by an older Bip: the same install, which adds only the missing events and the current script.
    @objc private func updateClaude() {
        do {
            try ClaudeHook.app.install()
            bot.tell(txt.claudeUpdated, 6)
            showBadge(ClaudeHook.app.state)
        } catch {
            showHookError(error, title: txt.updateFailed)
        }
    }

    /// Takes only Bip's entries out of ~/.claude/settings.json (backed up first).
    @objc private func disconnectClaude() {
        do {
            try ClaudeHook.app.uninstall()
            bot.tell(txt.disconnectedFromClaude, 5)
            showBadge(ClaudeHook.app.state)
        } catch {
            showHookError(error, title: txt.disconnectFailed)
        }
    }

    private func showHookError(_ error: Error, title: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = Self.hookErrorText(error)
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    static func hookErrorText(_ error: Error) -> String {
        let file = "~/.claude/settings.json"
        switch error as? ClaudeHook.Failure {
        case .invalidJSON(let line, let column): return txt.settingsInvalid(file, line: line, column: column)
        case .unexpected(let key): return txt.settingsUnexpected(file, key: key)
        case .missingResource(let name): return txt.missingInApp(name)
        case .io(let reason): return txt.writeFailed(file, reason)
        case .changing: return txt.settingsChanging(file)
        case nil: return error.localizedDescription
        }
    }

    @objc private func openSession(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        link.open(sessionID: id)
    }

    /// Turned on, Bip asks macOS for the Focus status (its dialog, once): refused, the option stays off.
    @objc private func toggleQuietInFocus() {
        guard !bot.quietInFocus else {
            bot.quietInFocus = false
            defaults.set(false, forKey: "quietInFocus")
            return
        }
        Focus.ask { [weak self] ok in
            guard let self else { return }
            self.bot.quietInFocus = ok
            self.defaults.set(ok, forKey: "quietInFocus")
            if !ok { _ = self.bot.tell(txt.focusNotAllowed, 5) }
        }
    }

    @objc private func toggleSound() {
        let v = !bot.soundEnabled
        defaults.set(v, forKey: "sound")
        bot.soundEnabled = v
    }

    @objc private func screensChanged() {
        ScreenGeometry.forget()             // before Bip reads them again
        bot.screensChanged()
    }

    /// Takes effect at once: the menu is rebuilt each time it opens, the bubbles now.
    @objc private func setLanguage(_ sender: NSMenuItem) {
        Language.choice = (sender.representedObject as? String).flatMap(Language.init(rawValue:))
        link.onChange?()                        // the sessions' lines, in the new language
        BubbleStack.shown?.relocalize()         // and Bip's words on the bubbles
    }

    @objc private func toggleWander() {
        bot.wander.toggle()
        defaults.set(bot.wander, forKey: "wander")
    }

    private func setHero(_ h: Hero) {
        defaults.set(h.rawValue, forKey: "hero")
        bot.setHero(h, hello: true)
    }

    private func setStyle(_ st: Bot.Style) {
        bot.setStyle(st)
        defaults.set(st.rawValue, forKey: "style")
    }

    private func setSize(_ u: Double) {
        defaults.set(u, forKey: "unit")
        bot.setUnit(CGFloat(u))
    }

    @objc private func toggleDodge() {
        bot.dodgeEnabled.toggle()
        defaults.set(bot.dodgeEnabled, forKey: "dodge")
    }

    /// Settings › Privacy & Security › Screen & System Audio Recording (Bip looks at what lies under him).
    @objc private func openScreenRecording() {
        ContentWatch.request()
        NSWorkspace.shared.open(ContentWatch.settingsURL)
    }

    @objc private func toggleTop() {
        let v = !bot.onTop
        defaults.set(v, forKey: "onTop")
        bot.setOnTop(v)
    }

    @objc private func toggleBubbles() {
        let v = !bot.bubblesEnabled
        defaults.set(v, forKey: "bubbles")
        bot.bubblesEnabled = v
    }

    /// Until version 1.33 the app was « Bip.app », and macOS could go on looking for that one at login: asked again, once.
    private func keepLogin() {
        guard !defaults.bool(forKey: "loginRenamed") else { return }
        defaults.set(true, forKey: "loginRenamed")
        let service = SMAppService.mainApp
        if service.status == .enabled { try? service.unregister(); try? service.register() }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = txt.loginError
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    /// Settings › Privacy & Security › Input Monitoring, where Bip is listed once he has asked.
    @objc private func openInputMonitoring() { NSWorkspace.shared.open(SwipeTracker.settingsURL) }

    @objc private func quit() { NSApp.terminate(nil) }
}

/// Off-screen rendering: sprite sheet preview and the app icon.
enum Render {
    @discardableResult
    static func png(size: NSSize, scale: CGFloat, to path: String, _ draw: (NSRect) -> Void) -> Bool {
        guard let img = Raster.image(size: size, scale: scale, draw),
              let data = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: path))) != nil
    }

    static func preview(to path: String) {
        let u: CGFloat = 8
        var items: [(String, Pose, String?)] = []
        var p = Pose()
        items.append(("Debout", p, nil))
        p = Pose(); p.legs = 1; p.lookX = 1; p.leftArm = -0.5
        items.append(("Marche", p, nil))
        p = Pose(); p.eyes = .happy; p.blush = true; p.rightArm = -2
        items.append(("Coucou", p, "Coucou ! Moi c'est Bip."))
        p = Pose(); p.eyes = .happy; p.blush = true; p.leftArm = -2; p.rightArm = 0.5; p.legs = 2
        items.append(("Danse", p, nil))
        p = Pose(); p.crouch = true; p.laptop = true; p.lookY = 1; p.lookX = -0.5
        items.append(("Code", p, "Je code un truc…"))
        p = Pose(); p.crouch = true; p.eyes = .closed; p.leftArm = 0.5; p.rightArm = 0.5
        items.append(("Dodo", p, nil))
        p = Pose(); p.legs = 3; p.eyes = .wide; p.leftArm = -2; p.rightArm = -2
        items.append(("Attrapé", p, nil))
        p = Pose(); p.rightArm = -1; p.lookX = 0.75; p.lookY = -1
        items.append(("Réfléchit", p, "Hmm…"))
        p = Pose(); p.eyes = .closed; p.leftArm = -2.5; p.rightArm = -2.5
        items.append(("S'étire", p, nil))
        // In-betweens and the poses added with them (Bot.pixelVersion, Bot.updatePose).
        p = Pose(); p.eyes = .closed; p.leftArm = -1; p.rightArm = -1
        items.append(("S'étire (mi-chemin)", p, nil))
        p = Pose(); p.eyes = .happy; p.blush = true; p.rightArm = -1
        items.append(("Coucou (mi-chemin)", p, nil))
        p = Pose(); p.crouch = true; p.eyes = .happy; p.blush = true; p.leftArm = 0.4; p.rightArm = 0.4; p.lookY = 1
        items.append(("Courbette (oups)", p, nil))
        p = Pose(); p.crouch = true; p.eyes = .happy; p.blush = true
        items.append(("Élan / réception", p, nil))
        for (work, name) in [(Bot.ClaudeTool.read, "Code : lit"), (.run, "Code : lance, attend"), (.web, "Code : web")] {
            p = Pose(); p.crouch = true; p.laptop = true; p.lookY = 0.75
            p.pixelWork(work)          // as Bot draws him at work, for the tool Claude is using
            items.append((name, p, nil))
        }
        p = Pose(); p.rightArm = -2.2; p.lookX = 0.75; p.lookY = -0.25
        items.append(("Attente : main tenue", p, nil))
        p = Pose(); p.rightArm = -1
        items.append(("Attente : 3 min", p, nil))

        let cellW: CGFloat = 220, cellH: CGFloat = 190, cols = 3
        let rows = (items.count + cols - 1) / cols
        let size = NSSize(width: cellW * CGFloat(cols), height: cellH * CGFloat(rows))
        png(size: size, scale: 2, to: path) { bounds in
            NSColor(srgbRed: 0.95, green: 0.94, blue: 0.91, alpha: 1).setFill()
            bounds.fill()
            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.gray]
            for (i, item) in items.enumerated() {
                let cell = NSRect(x: CGFloat(i % cols) * cellW, y: CGFloat(i / cols) * cellH, width: cellW, height: cellH)
                let cx = cell.midX, feetY = cell.maxY - 32
                Sprite.shadow(centerX: cx, y: feetY, unit: u, lift: 0)
                let o = CGPoint(x: cx - 7 * u, y: feetY - 9 * u)
                Sprite.draw(item.1, at: o, unit: u)
                if let t = item.2 {
                    Sprite.bubble(t, anchorX: cx, bottom: o.y + (item.1.crouch ? u : 0) - 4, alpha: 1, in: cell, maxTextWidth: min(cell.width - 24, 200))
                }
                if item.0 == "Dodo" {
                    Sprite.glyph("Z", center: CGPoint(x: cx + 6 * u, y: o.y - 4), size: 15, color: Palette.ink, alpha: 1)
                    Sprite.glyph("z", center: CGPoint(x: cx + 4 * u, y: o.y + 10), size: 12, color: Palette.ink, alpha: 0.8)
                }
                if item.0 == "Danse" {
                    Sprite.glyph("♪", center: CGPoint(x: cx - 6 * u, y: o.y - 10), size: 16, color: Palette.note, alpha: 1)
                    Sprite.heart(at: CGPoint(x: cx + 6 * u, y: o.y - 14), pixel: 3, alpha: 1)
                }
                let label = NSAttributedString(string: item.0, attributes: labelAttrs)
                label.draw(at: NSPoint(x: cx - label.size().width / 2, y: cell.maxY - 22))
            }
        }
    }

    static func icon(to path: String) {
        png(size: NSSize(width: 1024, height: 1024), scale: 1, to: path) { _ in
            let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
            NSColor(srgbRed: 0.17, green: 0.16, blue: 0.15, alpha: 1).setFill()
            bg.fill()
            let u: CGFloat = 46
            var p = Pose()
            p.eyes = .open
            Sprite.draw(p, at: CGPoint(x: 512 - 7 * u, y: 512 - 4.5 * u + 10), unit: u)
        }
    }
}
