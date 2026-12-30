// Ce que les essais lisent et commandent dans Bip. preparer.py colle chaque partie à la fin du fichier nommé
// (« //// Bot.swift ») : elles voient ainsi ce qui y est privé, sans que Bip lui-même n'expose rien.

//// App.swift
extension AppDelegate {
    var tBot: Bot { bot }
    var tLink: ClaudeLink { link }
    func tMenu() -> NSMenu { let m = NSMenu(); populate(m); return m }
    /// La fenêtre de Claude Duet, comme le veilleur la lirait (rien : fermée).
    func tDuet(_ window: DuetWatch.Node?) { link.duetWatch.feed(window) }
}

//// Bot.swift
// La souris des essais, jamais la vraie ; sauf si l'essai le demande (commande « souris »).
var tReal = false, tSham = (at: CGPoint(x: -5000, y: -5000), held: 0)
var tMouse: CGPoint { get { tReal ? NSEvent.mouseLocation : tSham.at } set { tSham.at = newValue } }
var tPressed: Int { get { tReal ? NSEvent.pressedMouseButtons : tSham.held } set { tSham.held = newValue } }
var tClicked = -1e6                                         // quand le dernier clic a eu lieu
var tTyped = -1e6                                           // jusqu'à quand l'essai tape au clavier
var tDock = (side: "bottom", hides: true)                   // le Dock des essais : où il est, et s'il se cache
func tIdle(_ s: CGEventSourceStateID, eventType: CGEventType) -> Double {
    switch eventType {
    case .keyDown: return max(0, CACurrentMediaTime() - tTyped)
    case .leftMouseDown, .rightMouseDown, .leftMouseUp, .rightMouseUp: return CACurrentMediaTime() - tClicked
    default: return 0
    }
}
extension Bot {
    var tWindow: NSWindow { window }
    var tStack: BubbleStack { stack }
    var tHeld: Bool { isDragging || mouseIsDown }
    var tTeamWindow: NSWindow { team.window }
    var tPos: CGPoint { pos }
    var tJump: Double { Double(jumpH) }
    var tAlpha: Double { Double(window.alphaValue) }
    var tPeek: Bool { peekOut }
    var tHiding: Bool { act == .peek }
    var tMark: VideoMark? { videoMark?.isVisible == true ? videoMark : nil }
    var tShrink: Double { Double(shrink) }
    var tEar: Double { ear.isOpen ? Double(ear.window.frame.maxX) : 0 }
    var tBody: Double { Double(view.alphaValue) }
    var tBeam: Bool { beam != nil }
    var tStage: Bool { beam?.stage?.isVisible == true }
    /// L'encoche ouverte : sa place, et chacun de l'équipe.
    var tTeam: [String: Any] {
        func r(_ f: NSRect) -> [Double] { [f.minX, f.minY, f.maxX, f.maxY].map(Double.init) }
        return ["ouverte": opened != nil, "toute": opened?.all ?? false, "choisi": opened?.chosen ?? "", "cadre": r(team.frame), "fenetre": team.window.isVisible,
                "prend": !team.window.ignoresMouseEvents, "jauges": opened.map { $0.all ? figures($0.chosen).map { [$0.name, $0.value] } : [] } ?? [],
                "plus": team.more.isHidden ? "" : team.more.content.subviews.compactMap { ($0 as? NSTextField)?.stringValue }.first ?? "",
                "equipe": team.cells.mapValues { c in
                    ["perso": c.member?.hero.rawValue ?? "", "scene": c.member?.scene.rawValue ?? "", "nom": c.member?.name ?? "", "ligne": c.member?.line ?? "", "joue": c.playing,
                     "place": r(c.window?.convertToScreen(c.convert(c.bounds, to: nil)) ?? .zero),
                     // Lui seul : ce qu'il fait (asleep, waking, standing, walking, sitting, waving), et où sont ses pieds à l'écran.
                     "roam": c.roaming?.rawValue ?? "", "pieds": Double(c.window?.convertToScreen(c.convert(NSRect(x: c.feetX, y: 0, width: 0, height: 0), to: nil)).minX ?? 0)] as [String: Any] }]
    }
    /// Le noir tel qu'il est à cet instant, en pleine ouverture : l'heure, sa largeur, sa hauteur, et ce qu'on voit de la carte (0 à 1).
    var tBlack: [Double] {
        let b = team.tPath?.boundingBoxOfPath ?? .zero, c = stack.solo.flatMap { stack.tBubble($0) }
        let seen = c.map { !$0.placed || $0.isHidden || stack.isHidden ? 0 : stack.layer?.presentation()?.opacity ?? 1 } ?? 0
        return [CACurrentMediaTime(), opened == nil ? 0 : Double(b.width), opened == nil ? 0 : Double(b.height), Double(seen)]
    }
    func tCell(_ id: String) -> TeamCell? { team.cells[id == "seul" ? "" : id] }
    var tMore2: MorePill { team.more }
    func tReduce(_ on: Bool) { setReduceMotion(on) }
    func tFull(_ app: String?) { fullScreenApp = app }
    func tLookBeside() { lookBeside(after: 0) }
    func tPeekaboo() { nextPeekaboo = 0 }           // l'heure de la cache-cache est venue
    func tLater(_ s: Double) { limitNews.forget(Date() + s) }
    func tLookLimits() { ClaudeUsage.shared.tForget(); limitsAt = 0 }
    func tVideo(_ on: Bool) { video.tSet(on) }
    func tUnseen(_ on: Bool) { setUnseen("essai", on) }
    /// Écran verrouillé, l'heure et le champ du mot de passe qui s'affichent, écrans en veille : ce que macOS annoncerait.
    func tLock(_ what: String, _ on: Bool) {
        if what == "heure" { lockScene?.someoneIsBack(); return }
        let why = what == "veille" ? "écrans en veille" : Self.lockedWhy
        if on { unseenWhy.insert(why) } else { unseenWhy.remove(why) }
        setUnseen("essai", false)        // (recompte ce qui reste)
        followLock()
    }
    var tLockInfo: [String: Any] { lockState.merging(lockScene?.tInfo ?? [:]) { a, _ in a } }
    /// Son espace à lui (et celui de l'écran verrouillé, s'il a servi) : son numéro, combien de fois il a été refait, si sa
    /// fenêtre y est, et si macOS la dit à l'écran.
    var tSpace: [String: Any] {
        let seen = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber)) as? [[String: Any]])?
            .first?[kCGWindowIsOnscreen as String] as? Bool ?? false
        return ["id": fixedSpace.map { String($0.tID) } ?? "", "refait": fixedSpace?.renewals ?? -1, "dedans": fixedSpace?.contains(window) ?? false,
                "a_l_ecran": seen, "verrou_id": lockScene.map { String($0.tSpaceID) } ?? "", "verrou_refait": lockScene?.tSpaceRenewals ?? -1]
    }
    /// Sa fenêtre : son numéro, sa place, combien de fois elle a été refaite, si elle est à l'écran et dans son espace,
    /// s'il y est bien (sa vue et ses bulles), combien de fenêtres de cette taille sont à l'écran, et l'écran où elle est.
    var tWindowInfo: [String: Any] {
        let f = window.frame, me = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let same = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == me
            && CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary)?.size == f.size }
        let s = screen(for: CGPoint(x: f.midX, y: max(f.minY, 1))).frame
        return ["numero": window.windowNumber, "cadre": [f.minX, f.minY, f.maxX, f.maxY].map(Double.init), "refaite": windowRenewals,
                "a_l_ecran": same.contains { ($0[kCGWindowNumber as String] as? Int) == window.windowNumber },
                "dedans": fixedSpace?.contains(window) ?? false, "lui": window.contentView === container && view.window === window,
                "pareilles": same.count, "ecran": [s.minX, s.minY, s.maxX, s.maxY].map(Double.init)]
    }
    /// Tout ce que ce personnage peut dire, par moment.
    var tVoice: [String: [String]] {
        Dictionary(uniqueKeysWithValues: Mirror(reflecting: voice).children.map { ($0.label!, $0.value as? [String] ?? [$0.value as! String]) })
    }
    var tInfo: [String: Any] {
        let v = screen(for: pos).visible
        let b = footprint(pos)
        return ["act": "\(act)", "perso": hero.rawValue, "style": style.rawValue, "corps": [b.minX, b.minY, b.maxX, b.maxY].map(Double.init), "x": Double(pos.x), "y": Double(pos.y), "parole": bubble?.text ?? "", "alpha": tAlpha,
                "coin": inNotch ? "" : cornerName, "haut": Double(screen(for: pos).frame.maxY), "cache": tHiding, "pastille": tMark != nil, "son": alertSound, "emotion": feeling != nil,
                "confettis": face3D(CACurrentMediaTime()).confetti, "souris_prise": !window.ignoresMouseEvents,
                "bornes": [v.minX, v.minY, v.maxX, v.maxY].map(Double.init)]
    }
}

//// ClaudeLink.swift
extension ClaudeLink {
    /// Ce que Bip sait de cette session.
    func tSession(_ id: String) -> [String: Any] {
        guard let s = sessions[id] else { return [:] }
        return ["etat": "\(s.state)", "ligne": Self.line(s), "resume": s.summary ?? "", "depuis": Date().timeIntervalSince(s.workStart)]
    }
    /// Ce temps a passé pour ses sessions, puis son regard de toutes les 30 s.
    func tPass(_ t: TimeInterval) {
        for s in sessions.values {
            s.workStart -= t; s.lastEvent -= t
            s.agentHeardAt? -= t; s.endedAt? -= t; s.doneAt? -= t; s.seenFrom? -= t; s.noticedAt? -= t
            for i in s.tasks.indices { s.tasks[i].since -= t }
        }
        sweep()
    }
}

//// Bubbles.swift
extension BubbleStack {
    var tRows: [String: SessionBubble] { bubbles }
    var tMore: MorePill { overflow }
    /// La ligne ouverte au-delà de l'arc, quand il est caché.
    var tLabel: SessionBubble? { labelled == nil ? nil : label }
    func tBubble(_ n: String) -> SessionBubble? { n == "mot" ? tLabel : bubbles[n] }
}
extension SessionBubble {
    func tTarget(_ n: String) -> (NSView, NSRect)? {
        let b: NSView?
        switch n {
        case "allow": b = allowButton
        case "deny": b = denyButton
        case "always": b = alwaysButton
        case "other": b = otherButton
        case "send": b = sendButton
        case "back": b = backButton
        case "step": return stepField.isHidden ? nil : (content, stepField.frame)
        case "gap": return (content, NSRect(x: 14, y: buttonsY(height: bounds.height) + 24, width: 252, height: 6))     // entre deux boutons
        case "fold": return mode == .card ? (content, foldMark.frame) : nil
        case "close": return closeMark.isHidden ? nil : (content, closeMark.frame)
        case "card": return (self, mode == .orb ? bounds : NSRect(x: 14, y: bounds.maxY - 24, width: 60, height: 14))
        default: b = n.hasPrefix("option") ? optionButtons[Int(n.dropFirst(6))!] : nil
        }
        guard let b, !b.isHidden else { return nil }
        return (b, b.bounds)
    }
    var tInfo: [String: Any] {
        ["mode": "\(mode)", "vague": spinner.wave && !spinner.isHidden, "anneau": (content.layer?.borderWidth ?? 0) > 0, "titre": titleField.stringValue, "corps": bodyField.stringValue,
         "allow": allowButton.isHidden ? "" : allowButton.title, "allow_on": allowButton.isEnabled && !allowButton.isHidden,
         "always": alwaysButton.isHidden ? "" : alwaysButton.title, "options": optionButtons.filter { !$0.isHidden }.map(\.title),
         "options_on": optionButtons.contains { !$0.isHidden && $0.isEnabled }, "prises": form.map { $0.replies[$0.step].picked.sorted() } ?? [],
         "autre": otherButton.isHidden ? "" : otherButton.title, "envoyer": sendButton.isHidden ? "" : sendButton.title, "envoyer_on": sendButton.isEnabled,
         "etape": stepField.isHidden ? "" : stepField.stringValue, "croix": closeMark.isHidden ? [] : tPlace(closeMark.frame, content), "note": detailField.isHidden ? "" : detailField.stringValue,
         "place": tPlace(frame, superview), "champ": field.map { [$0.frame.minX, $0.frame.minY, $0.frame.maxX, $0.frame.maxY].map(Double.init) } ?? [],
         "ecrit": field?.tText.string ?? "", "clavier": field?.isKeyWindow ?? false]
    }
    var tField: AnswerField? { field }
    private func tPlace(_ r: NSRect, _ v: NSView?) -> [Double] {
        guard let v, let w = v.window else { return [] }
        let f = w.convertToScreen(v.convert(r, to: nil))
        return [f.minX, f.minY, f.maxX, f.maxY].map(Double.init)
    }
}

//// ClaudeUsage.swift
extension ClaudeUsage {
    func tForget() { readAt = nil }     // il peut redemander tout de suite
    var tBusy: Bool { busy }
}

//// MenuBarRoom.swift
var tFree: MenuBarRoom.Free?, tLooks = 0        // ce que l'essai dit de la barre des menus, et combien de fois Bip a regardé

//// CardReply.swift
extension AnswerField { var tText: NSTextView { text } }

//// LockScreen.swift
var tStill = false
extension LockScene {
    var tSpaceID: UInt64 { space.tID }
    var tSpaceRenewals: Int { space.renewals }
    private static func all(_ v: NSView) -> [NSView] { v.subviews.flatMap { [$0] + all($0) } }
    var tInfo: [String: Any] {
        let f = window.frame, views = window.contentView.map(Self.all) ?? []
        return ["visible": window.isVisible, "cadre": [f.minX, f.minY, f.maxX, f.maxY].map(Double.init), "clics_au_travers": window.ignoresMouseEvents, "clavier": window.canBecomeKey,
                "mots": views.compactMap { ($0 as? NSTextField).flatMap { $0.isHiddenOrHasHiddenAncestor ? nil : $0.stringValue } }, "en_3d": views.contains { $0 is SetupLiveBip },
                "oreille": ear.isOpen && ear.window.isVisible ? [ear.window.frame.minX, ear.window.frame.maxX].map(Double.init) : [], "points": ear.isOpen ? ear.marks.dots.map(\.rawValue) : [],
                "fenetres": [window, ear.window, tongue.window].filter(\.isVisible).count, "sous_les_clics": [window, ear.window, tongue.window].allSatisfy(\.ignoresMouseEvents)]
    }
}

//// Settings.swift
extension SettingsWindow {
    /// La page `n` de ses réglages, ouverte pour de vrai (hors de l'écran, voir preparer.py).
    static func tOpen(_ n: Int, _ app: AppDelegate) -> SettingsWindow { show(Page(rawValue: n)!, for: app); return shown! }
    private static func all(_ v: NSView) -> [NSView] { v.subviews.flatMap { [$0] + all($0) } }
    var tViews: [NSView] { Self.all(root) }
    var tRows: [SettingsRow] { tViews.compactMap { $0 as? SettingsRow } }
    var tHeroes: [SettingsButton] { panel.subviews.first { $0.subviews.first is SettingsButton && !($0 is SettingsMap) }?.subviews.compactMap { $0 as? SettingsButton } ?? [] }
    var tCorners: [SettingsButton] { tViews.compactMap { $0 as? SettingsMap }.first?.subviews.compactMap { $0 as? SettingsButton } ?? [] }
    var tWindow: NSWindow { window }
    var tInfo: [String: Any] {
        let words = Self.all(panel).compactMap { ($0 as? NSTextField)?.stringValue }, low = panel.subviews.map(\.frame.maxY).max() ?? 0
        return ["page": page.title, "mots": words, "boutons": tViews.compactMap { ($0 as? SetupPill)?.title }, "visible": window.isVisible,
                "deborde": Double(max(0, low - panel.bounds.height)), "marge": Double(panel.bounds.height - low), "3d": tViews.contains { $0 is SetupLiveBip },
                "interrupteurs": Dictionary(tRows.compactMap { r in (r.control as? SettingsSwitch).map { (r.title, ["on": $0.state == .on, "actif": $0.isEnabled]) } }) { a, _ in a }]
    }
}
extension SettingsRow { var tNote: String { subviews.compactMap { ($0 as? NSTextField)?.stringValue }.dropFirst().first ?? "" } }

//// VideoWatch.swift
extension VideoWatch { func tSet(_ on: Bool) { set(on, essai: true) } }
extension VideoMark { var tDisc: NSView { contentView! } }

//// Team.swift
extension NotchTeam { var tPath: CGPath? { (shape.presentation() ?? shape).path } }

//// Spaces.swift
extension FixedSpace { var tID: UInt64 { id } }
