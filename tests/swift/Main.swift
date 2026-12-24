import AppKit

// Le Bip d'essai : le vrai code de Bip, conduit par les scripts de tests/ (une commande JSON par ligne, une réponse).
setvbuf(stdout, nil, _IOLBF, 0)
// Jamais dans le vrai dossier personnel : ni ~/.claude, ni ~/.bip, ni les réglages de Bip.
for home in [NSHomeDirectory(), FileManager.default.homeDirectoryForCurrentUser.path] where !home.contains("/bip-essais") {
    fatalError("dossier personnel inattendu : \(home)")
}

var opened: [String] = []
func tReveal(bundleID: String?, tty: String?) { opened.append("\(bundleID ?? "?") \(tty ?? "-")") }
var launched: [String] = []
func tLaunch(_ app: URL, _ conf: NSWorkspace.OpenConfiguration, _ then: @escaping (Bool) -> Void) { launched.append(app.path); then(ProcessInfo.processInfo.environment["LANCEMENT"] != "raté") }
@discardableResult func tOpen(_ url: URL) -> Bool { opened.append(url.absoluteString); return true }

let d = TestDefaults.shared
d.set(true, forKey: "setupDone"); d.set(false, forKey: "sound"); d.set(false, forKey: "dodge"); d.set(true, forKey: "claudeCodeOffered")
if let t = ProcessInfo.processInfo.environment["DITES"] { d.set(Data(t.utf8), forKey: "limitsTold") }        // les limites déjà annoncées au lancement d'avant
if let t = ProcessInfo.processInfo.environment["REVENU"] { d.set("1.31", forKey: "updatedTo"); d.set(t, forKey: "updateOld") }     // il sort d'une mise à jour, l'ancienne app est là
d.set(60.0, forKey: "homeX"); d.set(60.0, forKey: "homeY")
if ProcessInfo.processInfo.environment["ENCOCHE"] == "dedans" || ProcessInfo.processInfo.environment["DEDANS"] != nil { d.set(true, forKey: "inNotch") }
Language.choice = .french
let app = NSApplication.shared, delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)

func spin(_ t: Double, until ok: () -> Bool = { false }) -> Bool {
    let end = Date().addingTimeInterval(t)
    while Date() < end {
        if ok() { return true }
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
    }
    return ok()
}

func event(_ t: NSEvent.EventType, _ p: NSPoint, _ w: NSWindow, clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
}

/// Un clic dans la fenêtre de Bip, comme AppKit le donnerait : la souris posée dessus, la fenêtre doit la prendre,
/// le bouton doit être actif, et la vue touchée doit être la bonne.
func click(_ v: NSView, _ r: NSRect) -> String {
    guard let w = v.window else { return "pas de fenêtre" }
    let at = { v.convert(NSPoint(x: r.midX, y: r.midY), to: nil) }
    // Ce que la souris toucherait là. Une bulle qui vient de naître reste cachée, dans un coin de la fenêtre, jusqu'au
    // passage suivant de Bip : personne ne peut cliquer dessus, et le clic s'y perdrait.
    let under = { w.contentView!.hitTest(w.contentView!.superview!.convert(at(), from: nil)) }
    func touched() -> Bool {
        guard !v.isHiddenOrHasHiddenAncestor, let hit = under() else { return false }
        return hit === v || (hit !== w.contentView && v.isDescendant(of: hit))
    }
    func takesMouse() -> Bool { !w.ignoresMouseEvents && ((v as? NSButton)?.isEnabled ?? true) }
    let ready = spin(4) { tMouse = w.convertPoint(toScreen: at()); return takesMouse() && touched() }
    guard ready else {
        if v.isHiddenOrHasHiddenAncestor { return "pas affiché" }
        return takesMouse() ? "touche \(under().map { "\(type(of: $0))" } ?? "rien")" : "la fenêtre ne prend pas la souris, ou bouton inactif"
    }
    let p = at()
    tClicked = CACurrentMediaTime()
    if v is NSButton {          // un bouton attend lui-même que la souris se relève : un dixième de seconde, comme un doigt
        tPressed = 1
        defer { tPressed = 0; tClicked = CACurrentMediaTime() }
        RunLoop.main.add(Timer(timeInterval: 0.1, repeats: false) { _ in app.postEvent(event(.leftMouseUp, p, w), atStart: false) }, forMode: .common)
        w.sendEvent(event(.leftMouseDown, p, w))
    } else {
        w.sendEvent(event(.leftMouseDown, p, w))
        w.sendEvent(event(.leftMouseUp, p, w))
    }
    return "ok"
}

/// Les lignes du menu que `body` ouvre (refermé aussitôt), -1 s'il n'en ouvre pas.
func menuOpened(_ body: () -> Void) -> Int {
    var items = -1
    let o = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in
        guard let m = n.object as? NSMenu else { return }
        items = m.items.count
        RunLoop.main.add(Timer(timeInterval: 0.25, repeats: false) { _ in m.cancelTrackingWithoutAnimation() }, forMode: .common)
    }
    body()
    _ = spin(0.5) { items >= 0 }
    NotificationCenter.default.removeObserver(o)
    return items
}

func dump(_ m: NSMenu) -> [[String: Any]] {
    m.items.filter { !$0.isSeparatorItem }.map { i in
        var o: [String: Any] = ["titre": i.title, "on": i.state == .on, "actif": i.isEnabled, "bulle": i.toolTip ?? ""]
        if #available(macOS 14.4, *) { o["sous"] = i.subtitle ?? "" }
        if let s = i.submenu { o["menu"] = dump(s) }
        return o
    }
}

func perform(_ title: String, in m: NSMenu) -> Bool {
    for (n, i) in m.items.enumerated() {
        if i.title == title, i.action != nil, i.isEnabled { m.performActionForItem(at: n); return true }
        if let s = i.submenu, perform(title, in: s) { return true }
    }
    return false
}

func run(_ c: [String]) -> Any {
    let bot = delegate.tBot, stack = bot.tStack
    let onHim = NSPoint(x: bot.tPos.x, y: bot.tPos.y + (bot.inNotch ? 12 : 30)), w = bot.tWindow
    func over() -> Bool { spin(4) { tMouse = onHim; return !w.ignoresMouseEvents } }
    switch c[0] {
    case "bot": return bot.tInfo
    case "rows": return ["ordre": stack.order, "plus": stack.tMore.isHidden ? "" : "+", "rangs": stack.tRows.mapValues(\.tInfo),
                        "arc": stack.gathered, "mot": stack.tLabel.map { l in l.tInfo.merging(["id": l.model.id]) { $1 } } ?? [:]] as [String: Any]
    // MARK: la souris
    case "mouse": tMouse = CGPoint(x: Double(c[1])!, y: Double(c[2])!); return "ok"
    case "press": tPressed = Int(c[1])!; return "ok"        // le bouton de la souris, tenu ou relâché
    case "hover":
        if let b = stack.tBubble(c[1]) { tMouse = b.window!.convertPoint(toScreen: b.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), to: nil)) }
        return "ok"
    case "click":
        if c[1] == "more" { var r = ""; let n = menuOpened { r = click(stack.tMore, stack.tMore.bounds) }; return "\(r), menu de \(n) lignes" }
        guard let b = stack.tBubble(c[2]), let (v, r) = b.tTarget(c[1]) else { return "absent" }
        return click(v, r)
    case "type":                // du texte, ou une touche : « retour », « retour+maj », « échap », « cmd+v »…
        guard let f = stack.tBubble(c[1])?.tField else { return "pas de champ" }
        func key(_ s: String, _ code: UInt16 = 0, _ m: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber,
                             context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!
        }
        if c[2] == "touche" {
            switch c[3] {
            case "retour": f.sendEvent(key("\r", 36))
            case "retour+maj": f.sendEvent(key("\r", 36, .shift))
            case "échap": f.sendEvent(key("\u{1b}", 53))
            default: return f.performKeyEquivalent(with: key(String(c[3].last!), 0, .command)) ? "ok" : "ignorée"
            }
        } else { for ch in c[2] { f.sendEvent(key(String(ch))) } }
        return "ok"
    case "keyboard":            // à qui va le clavier : F19, que personne n'utilise, arrive-t-elle au champ ?
        while app.nextEvent(matching: [.keyDown, .keyUp], until: nil, inMode: .default, dequeue: true) != nil {}
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 80, keyDown: down)?.post(tap: .cghidEventTap) }
        let got = app.nextEvent(matching: .keyDown, until: Date().addingTimeInterval(0.5), inMode: .default, dequeue: true)?.keyCode == 80
        return ["recue": got, "peut_taper": CGPreflightPostEventAccess(), "fenetre": app.keyWindow != nil,
                "devant": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""] as [String: Any]
    case "clickmark": guard let m = bot.tMark else { return "absente" }; return click(m.tDisc, m.tDisc.bounds)
    case "clickat": tMouse = CGPoint(x: Double(c[1])!, y: Double(c[2])!); tClicked = CACurrentMediaTime(); return "ok"     // un clic ailleurs que sur lui
    case "pet":
        guard over() else { return "ne prend pas la souris" }
        tClicked = CACurrentMediaTime()
        w.sendEvent(event(.leftMouseDown, w.convertPoint(fromScreen: onHim), w))
        w.sendEvent(event(.leftMouseUp, w.convertPoint(fromScreen: onHim), w))
        return "ok"
    case "rightclick":
        guard over() else { return "ne prend pas la souris" }
        return "menu de \(menuOpened { w.sendEvent(event(.rightMouseDown, w.convertPoint(fromScreen: onHim), w)) }) lignes"
    case "drag":                // pris là où il est, mené en c[3] secondes jusqu'en c[1], c[2], puis lâché (c[4] : « garder » en main, « lancer » lâché en pleine course)
        guard over() else { return "ne prend pas la souris" }
        let from = onHim, to = CGPoint(x: Double(c[1])!, y: Double(c[2])!), long = Double(c[3])!, t0 = CACurrentMediaTime()
        func send(_ t: NSEvent.EventType) { w.sendEvent(event(t, w.convertPoint(fromScreen: tMouse), w)) }
        var r: [[Double]] = []
        tPressed = 1; tClicked = t0
        send(.leftMouseDown)
        while true {
            let k = min(1, (CACurrentMediaTime() - t0) / long)
            tMouse = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
            send(.leftMouseDragged)
            _ = spin(1 / 60.0)
            r.append([k, bot.tShrink, bot.tEar, hypot(bot.tPos.x - tMouse.x, bot.tPos.y - tMouse.y)])
            if k >= 1 { break }
        }
        if c.count > 4, c[4] != "lancer" { return r }
        if c.count <= 4 { _ = spin(0.15) }          // posé, pas lancé
        send(.leftMouseUp)
        tPressed = 0; tClicked = CACurrentMediaTime()
        return r
    case "drop": tPressed = 0; tClicked = CACurrentMediaTime(); w.sendEvent(event(.leftMouseUp, w.convertPoint(fromScreen: tMouse), w)); return "ok"
    case "notch": return bot.notchState.merging(["tenu": bot.tHeld, "taille": bot.tShrink, "oreille": bot.tEar, "bulles": !stack.isHidden, "niveau": w.level.rawValue, "alpha": bot.tBody]) { $1 }
    case "plustard": bot.tLater(Double(c[1])!); return "ok"                       // c[1] secondes ont passé : des limites sont reparties à zéro
    case "dixminutes": _ = spin(5) { !ClaudeUsage.shared.tBusy }; bot.tLookLimits(); return "ok"      // dix minutes ont passé depuis qu'il a regardé les limites (la réponse d'avant est donc là)
    case "tape": tTyped = CACurrentMediaTime() + Double(c[1])!; return "ok"      // tu tapes au clavier, encore c[1] secondes
    case "titre": return InView.name(inTitle: c[1]) ?? ""
    case "devant":              // la session que tu as sous les yeux (« peut-être » : son app est devant, sans dire laquelle elle montre), ou aucune
        let who = c.count > 1 ? c[1] : "", sure = c.count < 3
        bot.inView = { $0 == who ? sure ? .yes : .maybe : .no }; return "ok"
    case "barre":               // les points libres à droite, puis à gauche de l'encoche (-1 : on ne sait pas ; « cachée » : pas de barre), comme si tu changeais d'app
        tFree = c[1] == "cachée" ? nil : .init(right: CGFloat(Double(c[1])!), left: c[2] == "-1" ? nil : CGFloat(Double(c[2])!))
        bot.tLookBeside()
        return tLooks
    case "cachecache": bot.tPeekaboo(); return "ok"       // l'heure d'une cache-cache derrière la caméra
    case "cote":                // le choix c[1] de la rangée « Côté de l'encoche », nil s'il n'y en a pas
        guard let r = SettingsWindow.tOpen(1, delegate).tRows.first(where: { $0.title == "Côté de l'encoche" }), let s = r.control as? NSSegmentedControl else { return "absente" }
        s.selectedSegment = Int(c[1])!
        _ = s.sendAction(s.action, to: s.target)
        return "ok"
    case "session": return delegate.tLink.tSession(c[1])
    case "passe": delegate.tLink.tPass(Double(c[1])!); return "ok"      // c[1] secondes ont passé pour les sessions
    case "serveur": return BackgroundTask.isServer(c[1])
    case "limits": ClaudeUsage.shared.pretend(c[1]); return ClaudeUsage.shared.limits.count      // celles-ci, sans demander à personne
    case "team": return bot.tTeam
    case "noir": return bot.tBlack
    case "teamhover":           // la souris sur l'un d'eux (« seul » : lui, sans session)
        guard let c = bot.tCell(c[1]) else { return "absent" }
        tMouse = c.window!.convertPoint(toScreen: c.convert(NSPoint(x: c.bounds.midX, y: 60), to: nil)); return "ok"
    case "teamclick":
        if c[1] == "more" { return click(bot.tMore2, bot.tMore2.bounds) }
        guard let v = bot.tCell(c[1]) else { return "absent" }; return click(v, NSRect(x: 40, y: 40, width: 30, height: 30))
    case "teamdrag":            // pris dans l'encoche ouverte, mené jusqu'en c[2], c[3], puis lâché : le menait-on ?
        guard let v = bot.tCell(c[1]), let vw = v.window else { return "absent" }
        let from = vw.convertPoint(toScreen: v.convert(NSPoint(x: v.bounds.midX, y: 60), to: nil)), to = CGPoint(x: Double(c[2])!, y: Double(c[3])!)
        func send(_ t: NSEvent.EventType) { vw.sendEvent(event(t, vw.convertPoint(fromScreen: tMouse), vw)) }
        tMouse = from
        guard spin(2, until: { !vw.ignoresMouseEvents }) else { return "ne prend pas la souris" }
        tPressed = 1; tClicked = CACurrentMediaTime(); send(.leftMouseDown)
        var held = 0.0
        for i in 1...40 {
            tMouse = CGPoint(x: from.x + (to.x - from.x) * Double(i) / 40, y: from.y + (to.y - from.y) * Double(i) / 40)
            send(.leftMouseDragged); _ = spin(1 / 60.0)
            held = hypot(bot.tPos.x - tMouse.x, bot.tPos.y - tMouse.y)
        }
        let was = bot.inNotch
        _ = spin(0.15); send(.leftMouseUp); tPressed = 0; tClicked = CACurrentMediaTime()
        return was ? "resté" : held
    case "geste":               // un appui sur l'un d'eux, glissé de c[2], c[3] points ; c[4] : « perdu » (relâché, mais macOS ne le dit pas), « double » (le second clic)
        guard let v = bot.tCell(c[1]), let vw = v.window else { return "absent" }
        let from = vw.convertPoint(toScreen: v.convert(NSPoint(x: v.bounds.midX, y: 60), to: nil)), by = CGPoint(x: Double(c[2])!, y: Double(c[3])!)
        let how = c.count > 4 ? c[4] : ""
        tMouse = from
        guard spin(2, until: { !vw.ignoresMouseEvents }) else { return "ne prend pas la souris" }
        func send(_ t: NSEvent.EventType, _ clicks: Int) { vw.sendEvent(event(t, vw.convertPoint(fromScreen: tMouse), vw, clicks: clicks)) }
        for n in how == "double" ? [1, 2] : [1] {
            tPressed = 1; tClicked = CACurrentMediaTime(); send(.leftMouseDown, n)
            if n == 1, how == "double" { send(.leftMouseUp, n); tPressed = 0; _ = spin(0.12); continue }
            for i in 1...6 {
                tMouse = CGPoint(x: from.x + by.x * Double(i) / 6, y: from.y + by.y * Double(i) / 6)
                send(.leftMouseDragged, n); _ = spin(1 / 60.0)
            }
            if how != "perdu" { send(.leftMouseUp, n) }
            tPressed = 0; tClicked = CACurrentMediaTime()
        }
        return "ok"
    case "souris":              // la même chose avec la vraie souris du Mac (seulement chez GitHub, ou si on le demande) : ce que chaque fenêtre reçoit
        guard CGPreflightPostEventAccess() else { return "ne peut pas" }
        let top = NSScreen.screens[0].frame.maxY, by = CGPoint(x: Double(c[2])!, y: Double(c[3])!), double = c.count > 4 && c[4] == "double", deaf = c.count > 4 && c[4] == "sourde"
        var seen: [String] = []
        func pump(_ t: Double, until ok: () -> Bool = { false }) -> Bool {
            let end = Date().addingTimeInterval(t)
            while Date() < end {
                if ok() { return true }
                guard let e = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) else { continue }
                if [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(e.type) {
                    let who = e.window === bot.tTeamWindow ? "equipe" : e.window === w ? "lui" : "ailleurs"
                    seen.append("\(e.type == .leftMouseDown ? "appui" : e.type == .leftMouseUp ? "relâché" : "glisse") \(who)")
                }
                app.sendEvent(e)
            }
            return ok()
        }
        func post(_ t: CGEventType, _ p: CGPoint, _ clicks: Int = 0) {
            let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: p.x, y: top - p.y), mouseButton: .left)
            if clicks > 0 { e?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
            e?.post(tap: .cghidEventTap)
        }
        tReal = true
        defer { tReal = false }
        post(.mouseMoved, onHim)
        guard pump(4, until: { bot.tCell(c[1]) != nil && !bot.tTeamWindow.ignoresMouseEvents }), let v = bot.tCell(c[1]) else { return "fermée" }
        _ = pump(0.6)
        let from = v.window!.convertPoint(toScreen: v.convert(NSPoint(x: v.bounds.midX, y: 60), to: nil))
        post(.mouseMoved, from)
        _ = pump(0.4)
        for n in double ? [1, 2] : [1] {
            post(.leftMouseDown, from, n); _ = pump(0.05)
            if n == 1, double { post(.leftMouseUp, from, n); _ = pump(0.12); continue }
            for i in 1...12 { if deaf, i > 8 { bot.tTeamWindow.ignoresMouseEvents = true }; post(.leftMouseDragged, CGPoint(x: from.x + by.x * Double(i) / 12, y: from.y + by.y * Double(i) / 12), n); _ = pump(1 / 60.0) }
            _ = pump(0.15)
            post(.leftMouseUp, CGPoint(x: from.x + by.x, y: from.y + by.y), n)
        }
        _ = pump(0.8)
        let r = ["recus": seen, "act": "\(bot.act)", "dedans": bot.inNotch, "tenu": bot.tHeld, "bouton": NSEvent.pressedMouseButtons, "x": Double(bot.tPos.x), "y": Double(bot.tPos.y)] as [String: Any]
        post(.mouseMoved, CGPoint(x: NSScreen.screens[0].frame.midX, y: 200)); _ = pump(0.2)
        return r
    case "voyage":              // pendant c[1] secondes : [t, en téléportation, dans l'encoche, oreille, lui visible, son image visible]
        var r: [[Double]] = []
        let t0 = CACurrentMediaTime()
        while CACurrentMediaTime() - t0 < Double(c[1])! {
            _ = spin(1 / 120.0)
            r.append([CACurrentMediaTime() - t0, bot.tBeam ? 1 : 0, bot.inNotch ? 1 : 0, bot.tEar, bot.tBody, bot.tStage ? 1 : 0])
        }
        return r
    // MARK: son menu
    case "menu": return dump(delegate.tMenu())
    case "item": return perform(c[1], in: delegate.tMenu()) ? "ok" : "absent"
    case "tile":                // une case ronde du menu, dans une fenêtre d'essai hors de l'écran
        guard let row = delegate.tMenu().items.compactMap(\.view).first(where: { $0 is ActionRowView }) else { return "absent" }
        let off = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 320, height: 80), styleMask: .borderless, backing: .buffered, defer: false)
        off.isReleasedWhenClosed = false
        row.enclosingMenuItem?.view = nil
        off.contentView!.addSubview(row)
        off.orderFrontRegardless()
        defer { off.orderOut(nil) }
        let t = row.subviews[Int(c[1])!], p = t.convert(NSPoint(x: t.bounds.midX, y: t.bounds.midY), to: nil)
        off.sendEvent(event(.leftMouseDown, p, off)); off.sendEvent(event(.leftMouseUp, p, off))
        _ = spin(0.1)
        return "ok"
    case "tiles":               // ce que disent les cases rondes
        guard let row = delegate.tMenu().items.compactMap(\.view).first(where: { $0 is ActionRowView }) else { return [] as [String] }
        return row.subviews.map { $0.accessibilityLabel() ?? "" }
    case "over": _ = over(); return "ok"
    case "menusize": let m = delegate.tMenu(); return [Double(m.size.width), Double(m.size.height)]
    // MARK: ses réglages
    case "page": return SettingsWindow.tOpen(Int(c[1])!, delegate).tInfo
    case "pageclose": SettingsWindow.shown?.tWindow.performClose(nil); _ = spin(0.2); return SettingsWindow.shown == nil
    case "escape": SettingsWindow.shown?.tWindow.cancelOperation(nil); _ = spin(0.2); return SettingsWindow.shown == nil
    case "pages": return SettingsWindow.shown.map { [$0.tInfo] } ?? []     // sans l'ouvrir
    case "pill":                // un bouton de la page c[1]
        guard let b = SettingsWindow.tOpen(Int(c[1])!, delegate).tViews.compactMap({ $0 as? SetupPill }).first(where: { $0.title == c[2] }) else { return "absent" }
        b.performClick(nil)
        return "ok"
    case "switch":              // un interrupteur, sur la page où il est
        for n in 0..<SettingsWindow.Page.allCases.count {
            guard let s = SettingsWindow.tOpen(n, delegate).tRows.first(where: { $0.title == c[1] })?.control as? SettingsSwitch else { continue }
            guard s.isEnabled else { return "grisé" }
            s.performClick(nil)
            _ = spin(0.35)      // la page se refait une fois l'interrupteur arrivé
            return "ok"
        }
        return "absent"
    case "language":            // Automatique, English, Français
        let s = SettingsWindow.tOpen(4, delegate).tRows[0].control as! NSSegmentedControl
        s.selectedSegment = Int(c[1])!
        _ = s.sendAction(s.action, to: s.target)
        return "ok"
    case "spot":                // un coin de son écran en petit
        SettingsWindow.tOpen(1, delegate).tCorners[Int(c[1])!].performClick(nil)
        return "ok"
    case "segment":             // le choix c[1] de la rangée c[2] : personnage, taille, style
        let w = SettingsWindow.tOpen(0, delegate), n = Int(c[1])!
        if c[2] == "0" { w.tHeroes[n].performClick(nil); return "ok" }
        let s = w.tRows[Int(c[2])! - 1].control as! NSSegmentedControl
        guard s.isEnabled else { return "grisé" }
        s.selectedSegment = n
        _ = s.sendAction(s.action, to: s.target)
        return "ok"
    case "choices":             // ce que ces rangées proposent, et ce qui est choisi
        let w = SettingsWindow.tOpen(0, delegate), h = w.tHeroes
        return [["choix": h.map { $0.accessibilityLabel() ?? "" }, "pris": h.firstIndex { $0.selected } ?? -1, "actif": true, "bulle": ""] as [String: Any]]
            + w.tRows.map { r in
                let s = r.control as! NSSegmentedControl
                return ["choix": (0..<s.segmentCount).map { s.label(forSegment: $0) ?? "" }, "pris": s.selectedSegment, "actif": s.isEnabled, "bulle": r.tNote]
            }
    case "voice": return bot.tVoice
    case "dites": return String(decoding: d.data(forKey: "limitsTold") ?? Data(), as: UTF8.self)
    case "saved": return TestDefaults.shared.object(forKey: c[1]).map { "\($0)" } ?? ""
    case "menulive":            // le vrai menu, laissé ouvert : ses lignes à l'ouverture, puis après c[1] secondes
        let menu = delegate.tMenu()
        var seen: [[String]] = []
        for (n, t) in [0.05, Double(c[1])!].enumerated() {
            RunLoop.main.add(Timer(timeInterval: t, repeats: false) { _ in
                seen.append(menu.items.filter { !$0.isHidden && !$0.isSeparatorItem }.map(\.title))
                if n == 1 { menu.cancelTrackingWithoutAnimation() }
            }, forMode: .common)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 80, y: 600), in: nil)
        return seen
    case "maj": return ["raté": SelfUpdate.shared.trouble ?? "", "en_cours": SelfUpdate.shared.running, "lancé": launched] as [String: Any]
    case "duet":                // sa fenêtre en JSON ({role, id, label, value, title, children}), « off » : on ne le suit plus, ou rien : fermée
        if c.count > 1, c[1] == "off" { delegate.setWatchDuet(false); _ = spin(0.3); return "ok" }
        func node(_ o: [String: Any]) -> DuetWatch.Node {
            func s(_ k: String) -> String { o[k] as? String ?? "" }
            return .init(role: s("role"), id: s("id"), label: s("label"), value: s("value"), title: s("title"),
                         children: (o["children"] as? [[String: Any]] ?? []).map(node))
        }
        delegate.tDuet((c.count > 1 ? try? JSONSerialization.jsonObject(with: Data(c[1].utf8)) as? [String: Any] : nil).map(node))
        _ = spin(0.3)
        return "\(delegate.tBot.claudeMode)"       // ce que Bip lui-même en retient
    case "opened": defer { opened = [] }; return opened      // ce que Bip aurait ouvert (terminal, page web)
    // MARK: ce que macOS lui dirait
    case "reduce": bot.tReduce(c[1] == "1"); return "ok"
    case "full": bot.tFull(c[1] == "0" ? nil : c[1]); return "ok"
    case "unseen": bot.tUnseen(c[1] == "1"); return "ok"
    case "lock": bot.tLock(c[1], c[2] == "1"); return "ok"     // verrou, heure (elle s’affiche) ou veille
    case "locked": return bot.tLockInfo
    case "ecrans":              // les écrans changent c[1] fois de suite, comme quand on change un câble
        for _ in 0..<Int(c[1])! { NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp) }
        return "ok"
    case "espace": return bot.tSpace
    case "dock": tDock = (c[1], c[2] == "1"); return "ok"     // où est le Dock (bottom, left, right), et s'il se cache
    case "fenetre": return bot.tWindowInfo
    case "lockstill": tStill = c[1] == "1"; return "ok"
    case "video": bot.tVideo(c[1] == "1"); return "ok"
    case "foreign":             // ces connexions (« port local:port distant ») viennent-elles de ton compte ?
        let keep = EventServer.port
        defer { EventServer.port = keep }
        return c.dropFirst().map { p -> Bool in
            let x = p.split(separator: ":")
            EventServer.port = UInt16(x[1])!
            return EventServer.isYours(port: UInt16(x[0])!)
        }
    // MARK: sa place, image par image
    case "hide": bot.testHide(c.count > 1 ? c[1] : nil); return "ok"
    case "corner": bot.testCorner(c[1]); return "ok"
    case "back": bot.dodgeEnabled = true; bot.dodgeEnabled = false; return "ok"     // l'option décochée : il rentre
    case "track":               // pendant c[1] secondes (avec c[2] : jusqu'à ce qu'il s'arrête, une fois parti)
        var r: [[Double]] = [], moved = false, still = 0
        let t0 = CACurrentMediaTime()
        while CACurrentMediaTime() - t0 < Double(c[1])! {
            _ = spin(1 / 60.0)
            let p = bot.tPos, last = r.last
            let bubbles = !stack.isHidden && stack.alphaValue > 0.05 && stack.tRows.values.contains { !$0.isHidden && $0.alphaValue > 0.05 }
            r.append([CACurrentMediaTime() - t0, p.x, p.y, bot.tJump, bubbles ? 1 : 0, bot.act == .walk ? 1 : 0])
            if let last { if hypot(last[1] - p.x, last[2] - p.y) > 0.3 { moved = true; still = 0 } else { still += 1 } }
            if c.count > 2, moved, still > 40 { break }
        }
        return r
    case "follow":              // sa place et celle de chaque bulle à l'écran, pendant c[1] secondes
        var r: [[String: Any]] = []
        let t0 = CACurrentMediaTime()
        while CACurrentMediaTime() - t0 < Double(c[1])! {
            _ = spin(1 / 60.0)
            func place(_ v: NSView) -> [Double] {
                let f = v.window!.convertToScreen(v.superview!.convert(v.frame, to: nil))
                return [f.minX, f.minY, f.maxX, f.maxY].map(Double.init)
            }
            let b = stack.tRows.mapValues(place), more = stack.tMore.isHidden ? [] : place(stack.tMore)
            r.append(["t": CACurrentMediaTime() - t0, "x": bot.tPos.x, "y": bot.tPos.y, "oeil": bot.tPeek, "cache": bot.tHiding, "alpha": bot.tAlpha,
                      "b": b, "plus": more, "mot": stack.tLabel.map(place) ?? [], "on": stack.tRows.filter { $0.value.tInfo["allow_on"] as? Bool == true }.map(\.key)])
        }
        return r
    case "markframe": guard let f = bot.tMark?.frame else { return [] as [Double] }; return [f.minX, f.minY, f.width, f.height].map(Double.init)
    default: return "commande inconnue"
    }
}

NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: nil) { _ in
    precondition(!SetupAssistant.installerMode, Bundle.main.bundlePath)
    Thread.detachNewThread {
        while let l = readLine() {
            let c = (try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String]) ?? ["?"]
            RunLoop.main.perform(inModes: [.default]) {
                let r = run(c)
                print(String(data: try! JSONSerialization.data(withJSONObject: ["r": r]), encoding: .utf8)!)
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        DispatchQueue.main.async { app.terminate(nil) }
    }
}
app.run()
