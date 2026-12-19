import AppKit
import ServiceManagement

/// Bip's installer. On a Mac where Bip was never set up (or reset), or when opened from the disk image, the app
/// runs as this installer and nothing else: a window, its steps down the left side, a Dock icon to quit it.
/// Bip himself (the character, the Claude Code listener, his menu) starts only from its last button.
///
/// Steps: hello and language; installation (copies itself to Applications, then carries on from that copy in
/// the same spot, and ejects the disk image); Claude Code; each macOS permission, required, with a picture of
/// the switch to turn on; preferences; launch. Closing the window quits: nothing starts, the next opening resumes.
/// While System Settings is open for a permission, the window shrinks to a small card beside it, above it, and
/// grows back once the switch is on. Grants are checked once a second, by a fresh copy of the binary
/// (`--check-access`): macOS tells a running app about some grants only after it relaunches.
final class SetupAssistant: NSObject, NSWindowDelegate {
    enum Step: Int, CaseIterable { case welcome, install, claude, swipes, screen, prefs, launch }

    /// The pages on this Mac (the screen one needs macOS 14).
    static var steps: [Step] { Step.allCases.filter { $0 != .screen || ContentWatch.supported } }

    /// Run as the installer, not as Bip: never finished on this Mac (or reset), or opened from the disk image.
    static var installerMode: Bool { !UserDefaults.standard.bool(forKey: "setupDone") || !installed }

    /// In an Applications folder (/Applications, or ~/Applications when /Applications can't be written).
    static var installed: Bool {
        let p = Bundle.main.bundlePath
        return p.hasPrefix("/Applications/") || p.hasPrefix(NSHomeDirectory() + "/Applications/")
    }

    /// Posted by the installed copy once its window is up: the copy in the disk image can then quit.
    private static let shownNote = Notification.Name("local.bip.setup.shown")

    /// Off-screen previews: no timers, no animation, nothing asked or saved.
    fileprivate static var previewing = false

    private enum Install { case idle, copying, done(String), failed }

    private let defaults = UserDefaults.standard
    private let window: NSWindow
    private var step: Step
    private let root = SetupBackground(frame: NSRect(x: 0, y: 0, width: SetupStyle.width, height: SetupStyle.height))
    private let side = SetupSidePanel(frame: NSRect(x: 0, y: 0, width: 280, height: SetupStyle.height))
    private let panel = SetupFlipped(frame: NSRect(x: 304, y: 0, width: SetupStyle.width - 304 - 32, height: SetupStyle.height))
    private var compact: SetupCompactView?
    private var fullFrame: NSRect?          // where the window was before shrinking beside Settings
    private var poll: Timer?
    private var appObserver: NSObjectProtocol?
    private var quitObserver: NSObjectProtocol?
    private var settingsSeen: NSRect?       // where Settings was when the small card last moved
    private let updating: Bool              // opened from the disk image on a Mac where Bip is already set up
    private var launched = false            // Bip, or the installed copy, has taken over: nothing to keep
    private var probing = false
    private var access = (listen: false, screen: false)
    private var install = Install.idle
    private var claudeError: String?
    private var previewNothing = false      // preview: as on a new Mac (nothing granted, not connected)
    private var previewFromDisk = false

    override init() {
        let saved = Step(rawValue: UserDefaults.standard.integer(forKey: "setupStep")) ?? .welcome
        updating = !Self.installed && UserDefaults.standard.bool(forKey: "setupDone")
        // Not installed yet: start over from the top (a step saved by an earlier try needs the installed copy).
        step = Self.steps.contains(saved) && (Self.installed || saved.rawValue <= Step.install.rawValue) ? saved : .welcome
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SetupStyle.width, height: SetupStyle.height),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = txt.setupWindowTitle
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = SetupStyle.background
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.delegate = self
        root.addSubview(side)
        panel.wantsLayer = true
        root.addSubview(panel)
        window.contentView = root
        access = (SwipeTracker.allowed, ContentWatch.allowed)
    }

    /// The app as an installer: a Dock icon and a menu to quit it, the window, nothing else.
    func start() {
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = Self.menu()
        build(animated: false)
        // Handed over by the copy in the disk image, or reopened by macOS after a permission: same spot.
        if let saved = defaults.string(forKey: "setupFrame") {
            window.setFrameOrigin(NSRectFromString(saved).origin)
            window.setFrame(window.constrainFrameRect(window.frame, to: window.screen ?? NSScreen.main), display: false)
            defaults.removeObject(forKey: "setupFrame")
        } else {
            window.center()
            if step == .welcome { side.enter() }        // he runs in, then says hello
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if step == .install && needsCopy { runInstall() }
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                                              queue: .main) { [weak self] _ in self?.saveSpot() }
        DistributedNotificationCenter.default().postNotificationName(Self.shownNote, object: nil, userInfo: nil,
                                                                     deliverImmediately: true)
        Self.ejectDiskImageLater()
        refreshAccess()
    }

    private static func menu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: txt.setupQuitInstaller, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: txt.setupWindowMenu)
        windowMenu.addItem(withTitle: txt.setupCloseWindow, action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        return main
    }

    // MARK: Steps

    private func go(_ s: Step) {
        step = s
        if !Self.previewing { defaults.set(s.rawValue, forKey: "setupStep") }
        claudeError = nil
        build(animated: true)
        if s == .install && needsCopy && !Self.previewing { runInstall() }
        if s == .swipes || s == .screen { refreshAccess() }
    }

    private func next() {
        let all = Self.steps
        if let i = all.firstIndex(of: step), i + 1 < all.count { go(all[i + 1]) }
    }

    private func back() {
        let all = Self.steps
        if let i = all.firstIndex(of: step), i > 0 { go(all[i - 1]) }
    }

    private func build(animated: Bool) {
        poll?.invalidate()
        poll = nil
        side.show(mood(for: step), steps: Self.steps.map(navTitle), current: Self.steps.firstIndex(of: step) ?? 0, animated: animated)
        panel.subviews.forEach { $0.removeFromSuperview() }
        let w = panel.bounds.width
        var y: CGFloat = 54

        func place(_ v: NSView, gap: CGFloat = 0) {
            y += gap
            v.frame.origin = NSPoint(x: 0, y: y)
            if v.frame.width == 0 { v.frame.size.width = w }
            panel.addSubview(v)
            y += v.frame.height
        }

        let numbered = Self.steps.filter { $0 != .launch }
        if let i = numbered.firstIndex(of: step) {
            var label = txt.setupStep(i + 1, of: numbered.count)
            if permission(step) != nil { label += "  ·  " + txt.setupRequiredTag }
            place(SetupStyle.label(label, font: .systemFont(ofSize: 11, weight: .bold), color: Palette.body, width: w, kern: 1.2))
        }
        place(SetupStyle.label(title(step), font: SetupStyle.rounded(27, .bold), color: .labelColor, width: w), gap: 6)
        place(SetupStyle.label(body(step), font: .systemFont(ofSize: 13.5), color: .secondaryLabelColor, width: w, lineSpacing: 2.5),
              gap: 8)
        y += 20

        switch step {
        case .welcome: buildWelcome(place)
        case .install: buildInstall(place)
        case .claude: buildClaude(place)
        case .swipes, .screen: buildPermission(place)
        case .prefs: buildPrefs(place)
        case .launch: buildLaunch(place)
        }
        buildFooter()

        if animated {
            let t = CATransition()
            t.type = .fade
            t.duration = 0.22
            panel.layer?.add(t, forKey: "step")
        }
    }

    /// What Bip does beside each page: he runs while copying, codes at Claude Code, raises a hand for a
    /// permission, gets heart eyes once it's done, dances at the end.
    private func mood(for s: Step) -> SetupMood {
        switch s {
        case .welcome: return .hello
        case .install:
            guard needsCopy else { return .calm }
            switch install {
            case .idle, .copying: return .busy
            case .done: return .love
            case .failed: return .asking(1)
            }
        case .claude: return claudeConnected ? .love : .coding
        case .swipes, .screen: return granted(s) ? .love : .asking(1)
        case .prefs: return .calm
        case .launch: return .party
        }
    }

    private func navTitle(_ s: Step) -> String {
        switch s {
        case .welcome: return txt.setupNavWelcome
        case .install: return txt.setupNavInstall
        case .claude: return "Claude Code"
        case .swipes: return txt.setupNavSwipes
        case .screen: return txt.setupNavScreen
        case .prefs: return txt.setupNavPrefs
        case .launch: return txt.setupNavLaunch
        }
    }

    private func title(_ s: Step) -> String {
        switch s {
        case .welcome: return txt.setupWelcomeTitle
        case .install: return txt.setupInstallTitle
        case .claude: return txt.setupClaudeTitle
        case .swipes: return txt.setupSwipesTitle
        case .screen: return txt.setupScreenTitle
        case .prefs: return txt.setupTasteTitle
        case .launch: return txt.setupDoneTitle
        }
    }

    private func body(_ s: Step) -> String {
        switch s {
        case .welcome: return updating ? txt.setupUpdateBody(Updates.current) : txt.setupWelcomeBody
        case .install: return txt.setupInstallBody
        case .claude: return txt.setupClaudeBody
        case .swipes: return txt.setupSwipesBody
        case .screen: return txt.setupScreenBody
        case .prefs: return txt.setupTasteBody
        case .launch: return txt.setupDoneBody
        }
    }

    private func buildWelcome(_ place: (NSView, CGFloat) -> Void) {
        let w = panel.bounds.width
        let langs = Language.allCases
        place(SetupRow(width: w, title: txt.language, control: SetupStyle.segmented(langs.map(\.name),
            selected: langs.firstIndex(of: Language.current) ?? 0, width: 190) { [weak self] i in
                guard let self else { return }
                if !Self.previewing { Language.choice = langs[i] }
                NSApp.mainMenu = Self.menu()
                self.window.title = txt.setupWindowTitle
                self.build(animated: true)
                self.side.cheer()
            }), 0)
    }

    // MARK: Installation

    /// Not yet in an Applications folder: the install step copies it there.
    private var needsCopy: Bool { !Self.installed || previewFromDisk }

    private func buildInstall(_ place: (NSView, CGFloat) -> Void) {
        let w = panel.bounds.width
        switch needsCopy ? install : .done(Bundle.main.bundleURL.deletingLastPathComponent().path) {
        case .idle, .copying:
            let bar = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 96, height: 12))
            bar.style = .bar
            bar.isIndeterminate = true
            bar.controlSize = .small
            if !Self.previewing { bar.startAnimation(nil) }
            place(SetupCard(width: w, symbol: "shippingbox.fill", tint: Palette.body, title: txt.setupInstalling,
                            body: txt.setupInstallWhere, accessory: bar), 0)
        case .done(let dir):
            let home = NSHomeDirectory()
            let shown = dir.hasPrefix(home) ? "~" + dir.dropFirst(home.count) : dir
            place(SetupCard(width: w, symbol: "checkmark.circle.fill", tint: .systemGreen, title: txt.setupInstalledIn(shown),
                            body: needsCopy ? txt.setupHandoff : txt.setupInstalledBody, accessory: SetupStatus(txt.setupInstalledTag)), 0)
        case .failed:
            place(SetupCard(width: w, symbol: "exclamationmark.triangle.fill", tint: .systemRed, title: txt.setupInstallTitle,
                            body: txt.setupInstallFailed, accessory: nil, alert: true), 0)
        }
    }

    /// Copies the app to Applications (a running Bip is quit first), then hands over to that copy.
    private func runInstall() {
        if case .copying = install { return }
        install = .copying
        if !Self.previewing && !updating { defaults.set(false, forKey: "setupDone") }   // the copy carries on with the steps
        build(animated: true)
        let source = Bundle.main.bundleURL
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != me }
        others.forEach { $0.terminate() }
        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            for _ in 0..<30 where others.contains(where: { !$0.isTerminated }) { Thread.sleep(forTimeInterval: 0.1) }
            others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
            let dest = Self.copyToApplications(source)
            // At least a moment on screen: a step that flashes by reads as a glitch.
            let wait = max(0, 1.1 - Date().timeIntervalSince(started))
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self else { return }
                guard let dest else {
                    self.install = .failed
                    self.build(animated: true)
                    return
                }
                self.install = .done(dest.deletingLastPathComponent().path)
                self.build(animated: true)
                self.handOver(to: dest)
            }
        }
    }

    /// /Applications/Botsitter.app, else ~/Applications/Botsitter.app (an account that may not write /Applications);
    /// « Botsitter Debug.app » for the debug build.
    /// Where it already is, if it is installed (never two of them), even under its old name: « Bip.app », until 1.33.
    /// Copied beside it first, then swapped in: a failed copy leaves the old one whole.
    private static func copyToApplications(_ source: URL) -> URL? {
        let fm = FileManager.default
        let name = Variant.name + ".app"
        func old(_ dir: String) -> URL? {
            let app = URL(fileURLWithPath: dir).appendingPathComponent(Variant.oldName + ".app")
            return Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier ? app : nil
        }
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications"], has = { (d: String) in fm.fileExists(atPath: d + "/" + name) || old(d) != nil }
        for dir in dirs.filter(has) + dirs.filter({ !has($0) }) {
            let folder = URL(fileURLWithPath: dir)
            let dest = folder.appendingPathComponent(name)
            let temp = folder.appendingPathComponent(".Botsitter-\(UUID().uuidString).app")
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try fm.copyItem(at: source, to: temp)
                clearDownloadMark(temp)
                if fm.fileExists(atPath: dest.path) {
                    _ = try fm.replaceItemAt(dest, withItemAt: temp)
                } else {
                    try fm.moveItem(at: temp, to: dest)
                }
                if let before = old(dir) { try? fm.removeItem(at: before) }
                return dest
            } catch {
                try? fm.removeItem(at: temp)
            }
        }
        return nil
    }

    /// A downloaded disk image passes its "from the Internet" mark on to the copy, and macOS could refuse that one too,
    /// right after you agreed to open this very app. Only on the copy made here.
    private static func clearDownloadMark(_ app: URL) {
        let inside = FileManager.default.enumerator(atPath: app.path)?.compactMap { $0 as? String } ?? []
        for p in [app.path] + inside.map({ app.path + "/" + $0 }) { removexattr(p, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    /// Opens the installed copy on the next step, in this window's spot; this one quits once that window shows.
    /// An update has no step left: that copy is Bip himself, as he was, and he quits this one (Variant.takeOver).
    private func handOver(to dest: URL) {
        launched = true                         // the installed copy has the spot now
        if updating {
            defaults.set(true, forKey: "justInstalled")
            defaults.removeObject(forKey: "setupStep")
        } else {
            defaults.set(NSStringFromRect(window.frame), forKey: "setupFrame")
            defaults.set(Step.claude.rawValue, forKey: "setupStep")
        }
        if Bundle.main.bundlePath.hasPrefix("/Volumes/"),
           let volume = try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeURLKey]).volume {
            defaults.set(volume.path, forKey: "setupEject")
        }
        defaults.synchronize()
        DistributedNotificationCenter.default().addObserver(forName: Self.shownNote, object: nil, queue: .main) { _ in
            NSApp.terminate(nil)
        }
        let conf = NSWorkspace.OpenConfiguration()
        conf.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: dest, configuration: conf) { app, _ in
            DispatchQueue.main.async { [weak self] in
                guard app == nil, let self else { return }
                self.launched = false
                self.install = .failed
                self.defaults.set(Step.install.rawValue, forKey: "setupStep")
                self.build(animated: true)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { if NSApp.windows.contains(where: \.isVisible) { NSApp.terminate(nil) } }
    }

    /// The installed copy ejects the disk image it came from, once the copy that ran from it has quit.
    static func ejectDiskImageLater() {
        let defaults = UserDefaults.standard
        guard let path = defaults.string(forKey: "setupEject") else { return }
        defaults.removeObject(forKey: "setupEject")
        guard path.hasPrefix("/Volumes/"), !Bundle.main.bundlePath.hasPrefix("/Volumes/") else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        func attempt(_ n: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
                    .filter { $0.processIdentifier != me }
                if !others.isEmpty && n < 8 { return attempt(n + 1) }
                DispatchQueue.global(qos: .utility).async {
                    try? NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: path))
                }
            }
        }
        attempt(0)
    }

    // MARK: Claude Code

    private func buildClaude(_ place: (NSView, CGFloat) -> Void) {
        let w = panel.bounds.width
        let state = ClaudeHook.app.state
        let connected = state.hooked && !state.needsUpdate && !previewNothing
        let status: String
        if connected {
            status = txt.setupClaudeOn
        } else {
            let hasClaude = FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.claude")
            status = state.needsUpdate && !previewNothing ? txt.setupClaudeOld : hasClaude ? txt.setupClaudeOff : txt.setupClaudeMissing
        }
        place(SetupCard(width: w, symbol: "sparkles", tint: Palette.body, title: "Claude Code", body: claudeError ?? status,
                        accessory: connected ? SetupStatus(txt.setupConnected) : nil, alert: claudeError != nil), 0)
        place(SetupStyle.label(txt.setupClaudeFine, font: .systemFont(ofSize: 11.5), color: .tertiaryLabelColor, width: w,
                               lineSpacing: 1.5), 12)
    }

    private var claudeConnected: Bool {
        let s = ClaudeHook.app.state
        return s.hooked && !s.needsUpdate && !previewNothing
    }

    private func connect() {
        do {
            try ClaudeHook.app.install()
            claudeError = nil
        } catch {
            claudeError = AppDelegate.hookErrorText(error)
        }
        build(animated: true)
    }

    // MARK: Permissions

    private struct Permission {
        let pane: String
        let request: () -> Void
        let settings: URL
    }

    private func permission(_ s: Step) -> Permission? {
        switch s {
        case .swipes:
            return Permission(pane: txt.setupPaneSwipes, request: { _ = CGRequestListenEventAccess() }, settings: SwipeTracker.settingsURL)
        case .screen:
            return Permission(pane: txt.setupPaneScreen, request: { ContentWatch.request() }, settings: ContentWatch.settingsURL)
        default:
            return nil
        }
    }

    private func granted(_ s: Step) -> Bool {
        if previewNothing { return false }
        switch s {
        case .swipes: return access.listen
        case .screen: return access.screen
        default: return true
        }
    }

    /// A picture of the very switch to turn on, and how it goes; the footer opens Settings. No way past it
    /// without the switch on.
    private func buildPermission(_ place: (NSView, CGFloat) -> Void) {
        guard let p = permission(step) else { return }
        let w = panel.bounds.width
        let ok = granted(step)
        place(SetupSettingsMock(width: w, pane: p.pane, granted: ok, animated: !ok && !Self.previewing), 0)
        let small = NSFont.systemFont(ofSize: 11.5)
        if ok {
            place(SetupStyle.label(txt.setupPermDone, font: small, color: .secondaryLabelColor, width: w, lineSpacing: 1.5), 12)
        } else {
            place(SetupStyle.label(txt.setupHow, font: small, color: .secondaryLabelColor, width: w, lineSpacing: 1.5), 12)
            place(SetupStyle.label(txt.setupQuitLater, font: small, color: .tertiaryLabelColor, width: w, lineSpacing: 1.5), 6)
        }
        guard !ok, !Self.previewing else { return }
        // Once a second while waiting: a grant shows at once, and the small card follows the Settings window.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }

    private func tick() {
        refreshAccess()
        if compact != nil { placeCompact(animated: false) }
    }

    /// Asks a fresh copy of the binary which permissions macOS grants now; on a change, the page follows.
    private func refreshAccess() {
        guard !probing, !Self.previewing else { return }
        probing = true
        let before = access
        AccessProbe.check { [weak self] listen, screen in
            guard let self else { return }
            self.probing = false
            self.access = (listen, screen)
            guard self.access != before, self.permission(self.step) != nil else { return }
            if self.granted(self.step) { self.growBack() }
            self.build(animated: true)
        }
    }

    /// Adds Bip to Settings' list (macOS may ask with its own small window too), opens the right page, and
    /// tucks this window beside it.
    private func openSettings() {
        guard let p = permission(step) else { return }
        watchSettings()
        p.request()
        NSWorkspace.shared.open(p.settings)
        shrinkBesideSettings()
    }

    /// Settings coming forward (now, or once its window is up): the small card takes its place beside it.
    private func watchSettings() {
        guard appObserver == nil else { return }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let self, self.compact != nil, app?.bundleIdentifier == Self.settingsID else { return }
            self.placeCompact(animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.placeCompact(animated: true) }
        }
    }

    // MARK: The small card beside Settings

    static let settingsID = "com.apple.systempreferences"

    private func shrinkBesideSettings() {
        guard compact == nil, let p = permission(step) else { return }
        fullFrame = window.frame
        let card = SetupCompactView(pane: p.pane, reopen: { [weak self] in
            guard let self, let p = self.permission(self.step) else { return }
            NSWorkspace.shared.open(p.settings)
        }, back: { [weak self] in self?.growBack() })
        compact = card
        window.level = .floating
        let (frame, side) = compactFrame(for: card.frame.size)
        card.point(towards: side)
        settingsSeen = Self.settingsFrame()
        morph(to: card, frame: frame)
    }

    private func growBack() {
        guard compact != nil else { return }
        compact = nil
        settingsSeen = nil
        window.level = .normal
        let size = NSSize(width: SetupStyle.width, height: SetupStyle.height)
        let frame = fullFrame.map { NSRect(origin: $0.origin, size: size) }
            ?? NSRect(origin: .zero, size: size).offsetBy(dx: window.frame.midX - size.width / 2, dy: window.frame.midY - size.height / 2)
        fullFrame = nil
        morph(to: root, frame: window.constrainFrameRect(frame, to: window.screen))
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// A quick fade between the full window and the small card: the window changes, it never goes away.
    private func morph(to content: NSView, frame: NSRect) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            window.animator().alphaValue = 0.15
        }, completionHandler: { [weak self] in
            guard let self else { return }
            self.window.contentView = content
            self.window.setFrame(frame, display: true)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                self.window.animator().alphaValue = 1
            }
        })
    }

    /// Beside Settings again once its window moved (or came up). Left alone otherwise: it may be dragged.
    private func placeCompact(animated: Bool) {
        guard let card = compact else { return }
        let settings = Self.settingsFrame()
        guard settings != settingsSeen else { return }
        settingsSeen = settings
        let (f, side) = compactFrame(for: card.frame.size)
        card.point(towards: side)
        guard abs(f.minX - window.frame.minX) > 2 || abs(f.minY - window.frame.minY) > 2 else { return }
        window.setFrame(f, display: true, animate: animated)
    }

    /// Next to the Settings window: on its right if there is room, else its left, else over its bottom corner.
    /// Also which way Bip points to it (-1 left, 1 right).
    private func compactFrame(for size: NSSize) -> (NSRect, CGFloat) {
        let settings = Self.settingsFrame()
        let screen = settings.flatMap { f in NSScreen.screens.first { $0.frame.intersects(f) } } ?? window.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        var origin: NSPoint
        var side: CGFloat = -1
        if let f = settings {
            let y = f.maxY - size.height - 56
            if f.maxX + 12 + size.width <= visible.maxX {
                origin = NSPoint(x: f.maxX + 12, y: y)
            } else if f.minX - 12 - size.width >= visible.minX {
                origin = NSPoint(x: f.minX - 12 - size.width, y: y)
                side = 1
            } else {
                origin = NSPoint(x: f.maxX - size.width - 16, y: f.minY + 16)
            }
        } else {
            origin = NSPoint(x: visible.maxX - size.width - 24, y: visible.midY - size.height / 2)
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        return (NSRect(origin: origin, size: size), side)
    }

    /// System Settings' main window, in screen coordinates (window frames need no permission, unlike their titles).
    static func settingsFrame() -> NSRect? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: settingsID).first?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let frames = list.compactMap { w -> CGRect? in
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b), r.width > 300, r.height > 300 else { return nil }
            return r
        }
        guard let r = frames.max(by: { $0.width * $0.height < $1.width * $1.height }),
              let primary = NSScreen.screens.first?.frame.height else { return nil }
        return NSRect(x: r.minX, y: primary - r.maxY, width: r.width, height: r.height)   // top-left → bottom-left origin
    }

    // MARK: Preferences, launch

    private func buildPrefs(_ place: (NSView, CGFloat) -> Void) {
        let w = panel.bounds.width
        let units = [5.0, 8.0, 11.0, 16.0]
        let unit = defaults.double(forKey: "unit")
        place(SetupRow(width: w, title: txt.size, control: SetupStyle.segmented(txt.sizes,
            selected: units.firstIndex { abs(unit - $0) < 0.1 } ?? 1, width: 220) { [weak self] i in
                self?.save(units[i], "unit")
            }), 0)
        let styles: [Bot.Style] = [.threeD, .pixel]
        let style = Bot.Style(rawValue: defaults.string(forKey: "style") ?? "") ?? .threeD
        place(SetupRow(width: w, title: txt.style, control: SetupStyle.segmented(["3D", "Pixel"],
            selected: styles.firstIndex(of: style) ?? 0, width: 220) { [weak self] i in
                self?.save(styles[i].rawValue, "style")
            }), 6)
        place(SetupRow(width: w, title: txt.setupLogin, control: SetupStyle.toggle(loginWanted) { [weak self] on in
            self?.save(on, "loginWanted")
        }), 10)
        place(SetupRow(width: w, title: txt.sound, control: SetupStyle.toggle(defaults.bool(forKey: "sound")) { [weak self] on in
            self?.save(on, "sound")
        }), 2)
        place(SetupRow(width: w, title: txt.talks(Hero.bip.name), control: SetupStyle.toggle(defaults.bool(forKey: "bubbles")) { [weak self] on in
            self?.save(on, "bubbles")
        }), 2)
    }

    private var loginWanted: Bool { defaults.object(forKey: "loginWanted") as? Bool ?? true }

    private func save(_ value: Any, _ key: String) {
        if !Self.previewing { defaults.set(value, forKey: key) }
        side.cheer()
    }

    private func buildLaunch(_ place: (NSView, CGFloat) -> Void) {
        let w = panel.bounds.width
        let symbols = ["cursorarrow.click.2", "hand.point.up.left.fill", "bubble.left.and.bubble.right.fill", "checkmark.seal.fill"]
        for (i, tip) in txt.setupTips.enumerated() {
            place(SetupTip(width: w, symbol: symbols[i % symbols.count], text: tip), i == 0 ? 0 : 10)
        }
    }

    /// Done: Bip starts for the first time, as himself (a new process, with every grant in effect).
    private func launch() {
        guard Self.installed else { return go(.install) }
        launched = true
        defaults.set(true, forKey: "setupDone")
        defaults.set(true, forKey: "justInstalled")
        defaults.removeObject(forKey: "setupStep")
        defaults.removeObject(forKey: "setupFrame")
        if loginWanted { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        defaults.set(true, forKey: "loginRenamed")      // already under this name (AppDelegate.keepLogin)
        defaults.synchronize()
        let conf = NSWorkspace.OpenConfiguration()
        conf.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: conf) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    // MARK: Footer

    /// Back on the left; on the right the one button that moves on (greyed until its step is done).
    private func buildFooter() {
        let w = panel.bounds.width, y = SetupStyle.height - 62
        let primary: SetupPill
        var extra: SetupPill?
        switch step {
        case .welcome:
            primary = SetupPill(updating ? txt.setupUpdate : txt.setupStart, kind: .primary) { [weak self] in self?.next() }
        case .install:
            if needsCopy {
                if case .failed = install {
                    primary = SetupPill(txt.setupRetry, kind: .primary) { [weak self] in self?.runInstall() }
                } else {
                    primary = SetupPill(txt.setupNext, kind: .primary) {}
                    primary.isEnabled = false
                    primary.alphaValue = 0.45
                }
            } else {
                primary = SetupPill(txt.setupNext, kind: .primary) { [weak self] in self?.next() }
            }
        case .claude:
            if claudeConnected {
                primary = SetupPill(txt.setupNext, kind: .primary) { [weak self] in self?.next() }
            } else {
                primary = SetupPill(ClaudeHook.app.state.needsUpdate ? txt.setupUpdate : txt.setupConnect, kind: .primary) { [weak self] in
                    self?.connect()
                }
                extra = SetupPill(claudeError != nil ? txt.setupContinueWithout : txt.setupLater, kind: .plain) { [weak self] in
                    self?.next()
                }
            }
        case .swipes, .screen:
            if granted(step) {
                primary = SetupPill(txt.setupNext, kind: .primary) { [weak self] in self?.next() }
            } else {
                primary = SetupPill(txt.setupOpenSettings, kind: .primary) { [weak self] in self?.openSettings() }
            }
        case .prefs:
            primary = SetupPill(txt.setupNext, kind: .primary) { [weak self] in self?.next() }
        case .launch:
            primary = SetupPill(txt.setupLaunch, kind: .primary) { [weak self] in self?.launch() }
        }
        primary.keyEquivalent = "\r"
        primary.frame.origin = NSPoint(x: w - primary.frame.width, y: y)
        panel.addSubview(primary)
        if let extra {
            extra.frame.origin = NSPoint(x: primary.frame.minX - extra.frame.width - 6, y: y + (primary.frame.height - extra.frame.height) / 2)
            panel.addSubview(extra)
        }
        // Back everywhere but the first page, and during the copy.
        if step != .welcome && !(step == .install && needsCopy) {
            let b = SetupPill(txt.setupBack, kind: .plain) { [weak self] in self?.back() }
            b.frame.origin = NSPoint(x: -10, y: y + (primary.frame.height - b.frame.height) / 2)
            panel.addSubview(b)
        }
    }

    // MARK: Closing

    func windowWillClose(_ notification: Notification) {
        poll?.invalidate()
        poll = nil
        if let o = appObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        appObserver = nil
        saveSpot()
    }

    /// Quit before the end (closed, or macOS reopening it after a permission): the next opening is here again.
    private func saveSpot() {
        guard !Self.previewing, !launched, window.isVisible || compact != nil else { return }
        defaults.set(NSStringFromRect(fullFrame ?? window.frame), forKey: "setupFrame")
    }
}

/// Which permissions macOS grants right now, asked of a fresh copy of the binary (`Bip --check-access`):
/// a running app may only learn of a grant once relaunched. Runs off the main thread; about 30 ms.
enum AccessProbe {
    static func check(_ done: @escaping (_ listen: Bool, _ screen: Bool) -> Void) {
        let here = (SwipeTracker.allowed, ContentWatch.allowed)
        DispatchQueue.global(qos: .utility).async {
            var listen = here.0, screen = here.1
            let p = Process()
            p.executableURL = Bundle.main.executableURL
            p.arguments = ["--check-access"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil {
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let parts = String(decoding: data, as: UTF8.self).split(separator: " ")
                if parts.count >= 2 {
                    listen = listen || parts[0].hasPrefix("1")
                    screen = screen || parts[1].hasPrefix("1")
                }
            }
            DispatchQueue.main.async { done(listen, screen) }
        }
    }

    /// The answer `--check-access` prints: "1 0" (input monitoring, screen recording).
    static var line: String { "\(CGPreflightListenEventAccess() ? 1 : 0) \(CGPreflightScreenCaptureAccess() ? 1 : 0)" }
}

// MARK: - Preview

extension SetupAssistant {
    /// `Bip --setup-preview <dir>`: every step, in each language, light and dark, as PNGs, plus the small card
    /// beside Settings. Nothing is saved, nothing is asked: the Claude Code and permission states are only read.
    static func preview(to dir: String) {
        previewing = true
        func write(_ v: NSView, _ appearance: NSAppearance, _ file: String) {
            v.appearance = appearance
            v.layoutSubtreeIfNeeded()
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            appearance.performAsCurrentDrawingAppearance {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file))
            }
        }
        for lang in Language.allCases {
            Language.preview(lang)
            for (name, look) in [("clair", NSAppearance.Name.aqua), ("sombre", .darkAqua)] {
                guard let appearance = NSAppearance(named: look) else { continue }
                for (n, s) in steps.enumerated() {
                    let a = SetupAssistant()
                    a.step = s
                    a.previewNothing = name == "sombre"
                    a.previewFromDisk = name == "sombre"     // the install step while copying, from the disk image
                    a.window.appearance = appearance
                    a.build(animated: false)
                    write(a.root, appearance, "\(lang.rawValue)-\(name)-\(n + 1).png")
                }
                let card = SetupCompactView(pane: name == "clair" ? txt.setupPaneSwipes : txt.setupPaneScreen, reopen: {}, back: {})
                write(card, appearance, "\(lang.rawValue)-\(name)-carte.png")
            }
        }
        Language.preview(Language.current)
    }
}

// MARK: - Look

enum SetupStyle {
    static let width: CGFloat = 720
    static let height: CGFloat = 500

    static func dynamic(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    static let background = dynamic(NSColor(srgbRed: 1.0, green: 0.984, blue: 0.97, alpha: 1),
                                    NSColor(srgbRed: 0.13, green: 0.12, blue: 0.115, alpha: 1))
    static let card = dynamic(NSColor.white, NSColor(white: 1, alpha: 0.06))
    static let cardEdge = dynamic(NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 0.16), NSColor(white: 1, alpha: 0.08))

    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let f = NSFont.systemFont(ofSize: size, weight: weight)
        return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? f
    }

    static func label(_ s: String, font: NSFont, color: NSColor, width: CGFloat, lineSpacing: CGFloat = 0,
                      kern: CGFloat = 0) -> NSTextField {
        let para = NSMutableParagraphStyle()
        para.lineSpacing = lineSpacing
        let f = NSTextField(wrappingLabelWithString: "")
        f.attributedStringValue = NSAttributedString(string: s, attributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: para, .kern: kern])
        f.isSelectable = false
        let h = f.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 1000)).height ?? 20
        f.frame = NSRect(x: 0, y: 0, width: width, height: ceil(h))
        return f
    }

    static func segmented(_ labels: [String], selected: Int, width: CGFloat, _ onChange: @escaping (Int) -> Void) -> NSView {
        let c = SetupSegmented(labels: labels, trackingMode: .selectOne, target: nil, action: nil)
        c.segmentDistribution = .fillEqually
        c.selectedSegment = selected
        c.selectedSegmentBezelColor = Palette.body
        c.onChange = onChange
        c.target = c
        c.action = #selector(SetupSegmented.changed)
        let fit = c.fittingSize
        c.frame = NSRect(x: 0, y: 0, width: max(width, fit.width), height: fit.height)
        return c
    }

    /// The warm wash of the left side: a gradient, a soft halo behind Bip, a few floating dots.
    static func drawWash(in r: NSRect, dark: Bool, haloAt c: NSPoint, haloRadius: CGFloat) {
        let top = dark ? NSColor(srgbRed: 0.24, green: 0.17, blue: 0.14, alpha: 1) : NSColor(srgbRed: 1.0, green: 0.90, blue: 0.84, alpha: 1)
        let bottom = dark ? NSColor(srgbRed: 0.17, green: 0.13, blue: 0.12, alpha: 1) : NSColor(srgbRed: 0.99, green: 0.80, blue: 0.70, alpha: 1)
        NSGradient(starting: top, ending: bottom)?.draw(in: r, angle: 90)
        let halo = NSGradient(colors: [NSColor.white.withAlphaComponent(dark ? 0.10 : 0.55), NSColor.white.withAlphaComponent(0)])
        halo?.draw(fromCenter: c, radius: 0, toCenter: c, radius: haloRadius, options: [])
        NSColor.white.withAlphaComponent(dark ? 0.12 : 0.6).setFill()
        for (x, y, d) in [(0.14, 0.09, 6.0), (0.86, 0.14, 4.5), (0.9, 0.46, 6.5), (0.1, 0.42, 4.0)] as [(CGFloat, CGFloat, CGFloat)] {
            NSBezierPath(ovalIn: NSRect(x: r.minX + r.width * x - d, y: r.minY + r.height * y - d, width: 2 * d, height: 2 * d)).fill()
        }
    }

    static func toggle(_ on: Bool, _ onChange: @escaping (Bool) -> Void) -> NSView {
        let s = SetupSwitch()
        s.state = on ? .on : .off
        s.onChange = onChange
        s.target = s
        s.action = #selector(SetupSwitch.changed)
        s.frame.size = s.fittingSize
        return s
    }
}

class SetupFlipped: NSView {
    override var isFlipped: Bool { true }
}

/// The window's warm paper.
final class SetupBackground: SetupFlipped {
    override func draw(_ dirtyRect: NSRect) {
        SetupStyle.background.setFill()
        dirtyRect.fill()
    }
}

final class SetupSegmented: NSSegmentedControl {
    var onChange: ((Int) -> Void)?
    @objc func changed() { onChange?(selectedSegment) }
}

final class SetupSwitch: NSSwitch {
    var onChange: ((Bool) -> Void)?
    @objc func changed() { onChange?(state == .on) }
}

/// The left side: a warm wash, Bip himself moving with the page, and the steps down below, like the Mac's installer.
final class SetupSidePanel: SetupFlipped {
    private let live: SetupLiveBip?
    private let still = NSImageView()       // previews, and a Mac without Metal
    private var mood: SetupMood?
    private var steps: [String] = []
    private var current = 0
    private static let listTop: CGFloat = 268, row: CGFloat = 30
    private static let haloY: CGFloat = 150

    override init(frame: NSRect) {
        // Same place and size as the pictures were: feet 24 pt above the art's bottom edge, at 246.
        live = SetupAssistant.previewing ? nil : SetupLiveBip(frame: NSRect(x: 14, y: 4, width: frame.width - 28, height: 252),
                                                             unit: 10, feetPad: 34)
        super.init(frame: frame)
        clipsToBounds = true                 // the halo stays on this side
        if let live {
            addSubview(live)
        } else {
            still.imageScaling = .scaleProportionallyUpOrDown
            still.frame = NSRect(x: 34, y: 34, width: frame.width - 68, height: frame.width - 68)
            addSubview(still)
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ m: SetupMood, steps: [String], current: Int, animated: Bool) {
        self.steps = steps
        self.current = current
        needsDisplay = true
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel(steps.enumerated().map { $0.offset == current ? "▶ \($0.element)" : $0.element }.joined(separator: ", "))
        let changed = m != mood
        mood = m
        if let live {
            live.set(m, hop: animated && changed)
        } else if changed {
            still.image = m.art.image ?? Self.pixelBip
        }
    }

    /// He runs in from the left (the very first opening).
    func enter() { live?.enter() }

    /// A little hop: something was chosen.
    func cheer() { live?.hop() }

    /// No 3D at all on this Mac: the pixel Bip, big.
    static let pixelBip = NSImage(size: NSSize(width: 260, height: 260), flipped: true) { _ in
        Sprite.draw(Pose(), at: CGPoint(x: 18, y: 76), unit: 16)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        SetupStyle.drawWash(in: bounds, dark: dark, haloAt: NSPoint(x: bounds.midX, y: Self.haloY), haloRadius: 125)
        drawSteps(dark: dark)
    }

    /// One dot per step on a thread: done ones filled with a check, the current one ringed, the rest faint.
    private func drawSteps(dark: Bool) {
        let x: CGFloat = 46, r: CGFloat = 8.5
        let faint = NSColor.labelColor.withAlphaComponent(dark ? 0.22 : 0.16)
        let orange = Palette.body
        func cy(_ i: Int) -> CGFloat { Self.listTop + CGFloat(i) * Self.row + Self.row / 2 }
        for i in 0..<max(steps.count - 1, 0) {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: x, y: cy(i) + r + 2))
            line.line(to: NSPoint(x: x, y: cy(i + 1) - r - 2))
            line.lineWidth = 2
            line.lineCapStyle = .round
            (i < current ? orange.withAlphaComponent(0.7) : faint).setStroke()
            line.stroke()
        }
        for (i, title) in steps.enumerated() {
            let dot = NSRect(x: x - r, y: cy(i) - r, width: 2 * r, height: 2 * r)
            if i < current {
                orange.setFill()
                NSBezierPath(ovalIn: dot).fill()
                let check = NSBezierPath()
                check.move(to: NSPoint(x: x - 3.6, y: cy(i) + 0.2))
                check.line(to: NSPoint(x: x - 1, y: cy(i) + 2.8))
                check.line(to: NSPoint(x: x + 3.8, y: cy(i) - 2.6))
                check.lineWidth = 2
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                NSColor.white.setStroke()
                check.stroke()
            } else if i == current {
                (dark ? NSColor(white: 0.18, alpha: 1) : .white).setFill()
                NSBezierPath(ovalIn: dot).fill()
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 1.25, dy: 1.25))
                ring.lineWidth = 2.5
                orange.setStroke()
                ring.stroke()
                orange.setFill()
                NSBezierPath(ovalIn: NSRect(x: x - 3.2, y: cy(i) - 3.2, width: 6.4, height: 6.4)).fill()
            } else {
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 1, dy: 1))
                ring.lineWidth = 2
                faint.setStroke()
                ring.stroke()
            }
            let font = i == current ? SetupStyle.rounded(14, .semibold) : NSFont.systemFont(ofSize: 13)
            let color: NSColor = i == current ? .labelColor : i < current ? .secondaryLabelColor : .tertiaryLabelColor
            let s = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: color])
            s.draw(at: NSPoint(x: x + 20, y: cy(i) - s.size().height / 2))
        }
    }
}

/// A little System Settings window with Bip's switch in it: what the permission page asks for, in a picture.
/// While waiting, a pointer flips the switch on, over and over (Core Animation: drawn by the GPU, not by Bip's
/// code; still, when "Reduce motion" is on). Granted: the switch stays on, with a green "Allowed".
final class SetupSettingsMock: NSView {
    private let pane: String
    private let granted: Bool
    private let animated: Bool
    private static let height: CGFloat = 146
    private static let toggleSize = NSSize(width: 30, height: 18)

    init(width: CGFloat, pane: String, granted: Bool, animated: Bool) {
        self.pane = pane
        self.granted = granted
        self.animated = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.height))
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("\(pane) › \(Variant.name)")
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    // Geometry, y from the top.
    private var rowsBox: NSRect { NSRect(x: 12, y: 66, width: bounds.width - 24, height: 68) }
    private func rowMid(_ i: Int) -> CGFloat { rowsBox.minY + 11 + CGFloat(i) * 23 }
    private var toggleFrame: NSRect {
        NSRect(x: rowsBox.maxX - 12 - Self.toggleSize.width, y: rowMid(1) - Self.toggleSize.height / 2,
               width: Self.toggleSize.width, height: Self.toggleSize.height)
    }
    /// Top-down rect → this (bottom-up) view.
    private func up(_ r: NSRect) -> NSRect { NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height) }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor.white).setFill()
        card.fill()
        SetupStyle.cardEdge.setStroke()
        card.lineWidth = 1
        card.stroke()

        // Title bar: the three lights, "‹ Privacy & Security".
        for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            c.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: up(NSRect(x: 14 + CGFloat(i) * 13, y: 10, width: 9, height: 9))).fill()
        }
        text("‹  " + txt.setupPrivacy, .systemFont(ofSize: 11, weight: .medium), .secondaryLabelColor, x: 64, midY: 14.5)
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        up(NSRect(x: 0, y: 28, width: bounds.width, height: 1)).fill()
        if granted {
            let badge = SetupStatus(txt.setupAllowed)
            let r = up(NSRect(x: bounds.width - badge.frame.width - 10, y: 5, width: badge.frame.width, height: 19))
            NSColor.systemGreen.withAlphaComponent(0.16).setFill()
            NSBezierPath(roundedRect: r, xRadius: 9.5, yRadius: 9.5).fill()
            text("✓ " + txt.setupAllowed, .systemFont(ofSize: 11, weight: .semibold), .systemGreen, x: r.minX + 10, midY: 14.5)
        }

        // The pane's name, then its list: someone else, Bip, someone else.
        text(pane, SetupStyle.rounded(13.5, .bold), .labelColor, x: 16, midY: 47)
        let box = NSBezierPath(roundedRect: up(rowsBox), xRadius: 8, yRadius: 8)
        NSColor.labelColor.withAlphaComponent(dark ? 0.06 : 0.035).setFill()
        box.fill()
        for i in [0, 2] {
            NSColor.labelColor.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: up(NSRect(x: rowsBox.minX + 12, y: rowMid(i) - 7, width: 14, height: 14)), xRadius: 3.5, yRadius: 3.5).fill()
            NSColor.labelColor.withAlphaComponent(0.09).setFill()
            NSBezierPath(roundedRect: up(NSRect(x: rowsBox.minX + 34, y: rowMid(i) - 3, width: i == 0 ? 74 : 56, height: 6)), xRadius: 3, yRadius: 3).fill()
            drawToggle(up(NSRect(x: toggleFrame.minX, y: rowMid(i) - 9, width: 30, height: 18)), on: false, dim: true)
        }
        for i in 0..<2 {
            NSColor.labelColor.withAlphaComponent(0.07).setFill()
            up(NSRect(x: rowsBox.minX + 10, y: rowsBox.minY + 22.5 + CGFloat(i) * 23, width: rowsBox.width - 20, height: 1)).fill()
        }
        // Bip's own row: his real icon and name.
        NSApp.applicationIconImage?.draw(in: up(NSRect(x: rowsBox.minX + 9, y: rowMid(1) - 10, width: 20, height: 20)))
        text(Variant.name, .systemFont(ofSize: 12.5, weight: .semibold), .labelColor, x: rowsBox.minX + 34, midY: rowMid(1))
        if !animated {
            drawToggle(up(toggleFrame), on: true, dim: false)
            if !granted, let arrow = NSCursor.arrow.image as NSImage? {
                arrow.draw(in: up(NSRect(x: toggleFrame.midX - 2, y: toggleFrame.midY - 2, width: arrow.size.width, height: arrow.size.height)))
            }
        }
    }

    private func text(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, midY: CGFloat) {
        let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        a.draw(at: NSPoint(x: x, y: bounds.height - midY - a.size().height / 2))
    }

    private func drawToggle(_ r: NSRect, on: Bool, dim: Bool) {
        (on ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(dim ? 0.1 : 0.18)).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        let k = r.height - 4
        NSColor.white.withAlphaComponent(dim ? 0.9 : 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: on ? r.maxX - k - 2 : r.minX + 2, y: r.minY + 2, width: k, height: k)).fill()
    }

    // MARK: The moving pointer and switch

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard animated, window != nil, let root = layer, root.sublayers?.isEmpty ?? true else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance { self.addAnimation(to: root) }
    }

    private func addAnimation(to root: CALayer) {
        let t = up(toggleFrame)
        let k = t.height - 4
        let off = CGPoint(x: t.minX + 2 + k / 2, y: t.midY), on = CGPoint(x: t.maxX - 2 - k / 2, y: t.midY)
        let offColor = NSColor.labelColor.withAlphaComponent(0.18).cgColor, onColor = NSColor.controlAccentColor.cgColor
        let duration = 3.4
        let times: [NSNumber] = [0, 0.4, 0.47, 0.86, 0.94, 1]

        let track = CALayer()
        track.frame = t
        track.cornerRadius = t.height / 2
        track.backgroundColor = offColor
        let trackAnim = CAKeyframeAnimation(keyPath: "backgroundColor")
        trackAnim.values = [offColor, offColor, onColor, onColor, offColor, offColor]
        let knob = CALayer()
        knob.bounds = CGRect(x: 0, y: 0, width: k, height: k)
        knob.cornerRadius = k / 2
        knob.backgroundColor = NSColor.white.cgColor
        knob.shadowOpacity = 0.25
        knob.shadowRadius = 1
        knob.shadowOffset = CGSize(width: 0, height: -0.5)
        knob.position = off
        let knobAnim = CAKeyframeAnimation(keyPath: "position")
        knobAnim.values = [off, off, on, on, off, off].map { NSValue(point: $0) }

        let cursor = CALayer()
        let arrow = NSCursor.arrow.image
        cursor.contents = arrow
        cursor.bounds = CGRect(origin: .zero, size: arrow.size)
        cursor.anchorPoint = CGPoint(x: 0.18, y: 0.88)      // the arrow's tip
        let rest = CGPoint(x: t.minX - 120, y: 18), tip = CGPoint(x: t.midX + 2, y: t.midY - 1)
        cursor.position = rest
        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = [rest, tip, tip, tip, rest, rest].map { NSValue(point: $0) }
        move.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), .init(name: .linear), .init(name: .linear),
                                .init(name: .easeInEaseOut), .init(name: .linear)]
        let press = CAKeyframeAnimation(keyPath: "transform.scale")
        press.values = [1, 1, 0.82, 1, 1]
        press.keyTimes = [0, 0.4, 0.44, 0.49, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 1, 0, 0]

        for (a, layer) in [(trackAnim, track), (knobAnim, knob), (move, cursor), (fade, cursor)] as [(CAKeyframeAnimation, CALayer)] {
            a.keyTimes = times
            a.duration = duration
            a.repeatCount = .infinity
            layer.add(a, forKey: a.keyPath)
        }
        press.duration = duration
        press.repeatCount = .infinity
        cursor.add(press, forKey: "press")
        root.addSublayer(track)
        root.addSublayer(knob)
        root.addSublayer(cursor)
    }
}

/// The installer while System Settings is open: the same window, small, beside Settings and above it, so it
/// never goes away. Bip with a hand up towards Settings, what to turn on, his icon to drag into the list if he
/// isn't in it, and the way back to the full window.
final class SetupCompactView: SetupFlipped {
    private static let width: CGFloat = 372, column: CGFloat = 118
    private let bip: SetupLiveBip?

    init(pane: String, reopen: @escaping () -> Void, back: @escaping () -> Void) {
        let bipBox = NSRect(x: 4, y: 30, width: Self.column - 8, height: 124)
        bip = SetupAssistant.previewing ? nil : SetupLiveBip(frame: bipBox, unit: 7.2, feetPad: 16)
        let textX = Self.column + 16, textW = Self.width - textX - 18
        let title = SetupStyle.label(txt.setupGuideTitle, font: SetupStyle.rounded(16, .bold), color: .labelColor, width: textW)
        let body = SetupStyle.label(txt.setupGuideBody(pane), font: .systemFont(ofSize: 12.5), color: .secondaryLabelColor,
                                    width: textW, lineSpacing: 1.5)
        let icon = SetupDragIcon(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        let tip = SetupStyle.label(txt.setupGuideDrag, font: .systemFont(ofSize: 11.5), color: .tertiaryLabelColor,
                                   width: textW - 50, lineSpacing: 1)
        let later = SetupStyle.label(txt.setupQuitLater, font: .systemFont(ofSize: 11), color: .tertiaryLabelColor,
                                     width: textW, lineSpacing: 1)
        let open = SetupPill(txt.setupReopenSettings, kind: .secondary, small: true, onClick: reopen)
        let full = SetupPill(txt.setupBackToInstaller, kind: .plain, small: true, onClick: back)

        var y: CGFloat = 20
        title.frame.origin = NSPoint(x: textX, y: y)
        y = title.frame.maxY + 4
        body.frame.origin = NSPoint(x: textX, y: y)
        y = body.frame.maxY + 12
        let rowH = max(icon.frame.height, tip.frame.height)
        icon.frame.origin = NSPoint(x: textX, y: y + (rowH - icon.frame.height) / 2)
        tip.frame.origin = NSPoint(x: textX + 50, y: y + (rowH - tip.frame.height) / 2)
        y += rowH + 10
        later.frame.origin = NSPoint(x: textX, y: y)
        y = later.frame.maxY + 14
        open.frame.origin = NSPoint(x: textX, y: y)
        full.frame.origin = NSPoint(x: open.frame.maxX + 6, y: y)
        y = open.frame.maxY + 18

        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: max(y, bipBox.maxY + 18)))
        if let bip {
            addSubview(bip)
            bip.set(.asking(-1), hop: false)
        } else {
            let still = NSImageView(frame: bipBox.insetBy(dx: 4, dy: 8))
            still.image = SetupArt.ask.image ?? SetupSidePanel.pixelBip
            still.imageScaling = .scaleProportionallyUpOrDown
            addSubview(still)
        }
        [title, body, icon, tip, later, open, full].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Bip's raised hand goes towards Settings: -1 on the left, 1 on the right.
    func point(towards side: CGFloat) {
        bip?.set(.asking(side), hop: false)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        SetupStyle.background.setFill()
        bounds.fill()
        let wash = NSRect(x: 0, y: 0, width: Self.column, height: bounds.height)
        SetupStyle.drawWash(in: wash, dark: dark, haloAt: NSPoint(x: wash.midX, y: 104), haloRadius: 62)
    }
}

/// Bip's icon, which can be dragged (as the app itself) into a list of System Settings, even from the small
/// card while Settings is in front.
final class SetupDragIcon: NSImageView, NSDraggingSource {
    override init(frame: NSRect) {
        super.init(frame: frame)
        image = NSApp.applicationIconImage
        imageScaling = .scaleProportionallyUpOrDown
        setAccessibilityLabel(Variant.name + ".app")
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

final class SetupPill: NSButton {
    enum Kind { case primary, secondary, plain }
    private let kind: Kind
    private let onClick: () -> Void
    private var hover = false { didSet { needsDisplay = true } }

    init(_ title: String, kind: Kind, small: Bool = false, onClick: @escaping () -> Void) {
        self.kind = kind
        self.onClick = onClick
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        target = self
        action = #selector(fire)
        font = SetupStyle.rounded(small ? 12.5 : 14, .semibold)
        let textW = ceil((title as NSString).size(withAttributes: [.font: font!]).width)
        let h: CGFloat = small ? 28 : kind == .plain ? 30 : 36
        let minW: CGFloat = kind == .plain || small ? 0 : 132
        frame.size = NSSize(width: max(minW, textW + (kind == .plain ? 20 : small ? 26 : 40)), height: h)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { onClick() }

    /// The small card beside Settings answers the first click, even while Settings is in front.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        let pressed = isHighlighted
        let fg: NSColor
        switch kind {
        case .primary:
            let base = Palette.body
            (pressed ? base.blended(withFraction: 0.18, of: .black) : hover ? base.blended(withFraction: 0.1, of: .white) : base)?.setFill()
            path.fill()
            fg = .white
        case .secondary:
            Palette.body.withAlphaComponent(pressed ? 0.26 : hover ? 0.2 : 0.14).setFill()
            path.fill()
            fg = SetupStyle.dynamic(Palette.body.blended(withFraction: 0.25, of: .black) ?? Palette.body,
                                    Palette.body.blended(withFraction: 0.3, of: .white) ?? Palette.body)
        case .plain:
            if hover || pressed { NSColor.labelColor.withAlphaComponent(pressed ? 0.1 : 0.06).setFill(); path.fill() }
            fg = .secondaryLabelColor
        }
        let s = NSAttributedString(string: title, attributes: [.font: font!, .foregroundColor: fg])
        let size = s.size()
        s.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

/// "Allowed", "Connected": a small green capsule with a check.
final class SetupStatus: NSView {
    private let text: String
    private static let font = NSFont.systemFont(ofSize: 12, weight: .semibold)

    init(_ text: String) {
        self.text = text
        super.init(frame: .zero)
        frame.size = NSSize(width: ceil((text as NSString).size(withAttributes: [.font: Self.font]).width) + 40, height: 26)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(text)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let green = NSColor.systemGreen
        green.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        if let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .bold).applying(.init(paletteColors: [green]))) {
            check.draw(in: NSRect(x: 11, y: (bounds.height - check.size.height) / 2, width: check.size.width, height: check.size.height))
        }
        let s = NSAttributedString(string: text, attributes: [.font: Self.font, .foregroundColor: green])
        s.draw(at: NSPoint(x: 28, y: (bounds.height - s.size().height) / 2))
    }
}

/// A card: a tinted round icon, a title, a few words, and on the right a button or a status
/// (or a button below, when the words need the room).
final class SetupCard: SetupFlipped {
    private let alert: Bool

    init(width: CGFloat, symbol: String, tint: NSColor, title: String, body: String, accessory: NSView?,
         below: NSView? = nil, alert: Bool = false) {
        self.alert = alert
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 60))
        let pad: CGFloat = 14, iconSize: CGFloat = 34, textX = pad + iconSize + 12
        let accW = accessory.map { $0.frame.width + 12 } ?? 0
        let textW = width - textX - pad - accW

        let icon = SetupIcon(symbol: symbol, tint: tint)
        icon.frame = NSRect(x: pad, y: pad, width: iconSize, height: iconSize)
        addSubview(icon)
        let t = SetupStyle.label(title, font: SetupStyle.rounded(14, .semibold), color: .labelColor, width: textW)
        t.frame.origin = NSPoint(x: textX, y: pad - 1)
        addSubview(t)
        let b = SetupStyle.label(body, font: .systemFont(ofSize: 12), color: alert ? .systemRed : .secondaryLabelColor,
                                 width: textW, lineSpacing: 1.5)
        b.frame.origin = NSPoint(x: textX, y: t.frame.maxY + 2)
        addSubview(b)
        var h = max(pad + iconSize + pad, b.frame.maxY + pad)
        if let below {
            below.frame.origin = NSPoint(x: textX, y: b.frame.maxY + 10)
            addSubview(below)
            h = below.frame.maxY + pad
        }
        frame.size.height = h
        if let accessory {
            accessory.frame.origin = NSPoint(x: width - pad - accessory.frame.width, y: (h - accessory.frame.height) / 2)
            addSubview(accessory)
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        SetupStyle.card.setFill()
        path.fill()
        (alert ? NSColor.systemRed.withAlphaComponent(0.4) : SetupStyle.cardEdge).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

/// A round, softly tinted icon.
final class SetupIcon: NSView {
    private let symbol: String
    private let tint: NSColor

    init(symbol: String, tint: NSColor) {
        self.symbol = symbol
        self.tint = tint
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        tint.withAlphaComponent(0.16).setFill()
        NSBezierPath(ovalIn: bounds).fill()
        guard let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: bounds.height * 0.42, weight: .semibold).applying(.init(paletteColors: [tint])))
        else { return }
        img.draw(in: NSRect(x: (bounds.width - img.size.width) / 2, y: (bounds.height - img.size.height) / 2,
                            width: img.size.width, height: img.size.height))
    }
}

/// A label on the left, a control on the right.
final class SetupRow: SetupFlipped {
    init(width: CGFloat, title: String, control: NSView) {
        let h = max(30, control.frame.height + 6)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: h))
        let l = SetupStyle.label(title, font: .systemFont(ofSize: 13.5), color: .labelColor, width: width - control.frame.width - 16)
        l.frame.origin = NSPoint(x: 0, y: (h - l.frame.height) / 2)
        addSubview(l)
        control.frame.origin = NSPoint(x: width - control.frame.width, y: (h - control.frame.height) / 2)
        addSubview(control)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
}

/// One tip on the last step: an icon and a line.
final class SetupTip: SetupFlipped {
    init(width: CGFloat, symbol: String, text: String) {
        let icon = SetupIcon(symbol: symbol, tint: Palette.body)
        let l = SetupStyle.label(text, font: .systemFont(ofSize: 13.5), color: .labelColor, width: width - 44)
        let h = max(30, l.frame.height)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: h))
        icon.frame = NSRect(x: 0, y: (h - 30) / 2, width: 30, height: 30)
        addSubview(icon)
        l.frame.origin = NSPoint(x: 44, y: (h - l.frame.height) / 2)
        addSubview(l)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
}
