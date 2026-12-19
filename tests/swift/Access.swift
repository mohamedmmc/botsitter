// Ce que les essais lisent et commandent dans Bip. preparer.py colle chaque partie à la fin du fichier nommé
// (« //// Bot.swift ») : elles voient ainsi ce qui y est privé, sans que Bip lui-même n'expose rien.

//// App.swift
extension AppDelegate {
    var tBot: Bot { bot }
    func tMenu() -> NSMenu { let m = NSMenu(); populate(m); return m }
}

//// Bot.swift
var tMouse = CGPoint(x: -5000, y: -5000), tPressed = 0      // la souris des essais, jamais la vraie
var tClicked = -1e6                                         // quand le dernier clic a eu lieu
func tIdle(_ s: CGEventSourceStateID, eventType: CGEventType) -> Double {
    switch eventType {
    case .keyDown: return 1e5
    case .leftMouseDown, .rightMouseDown, .leftMouseUp, .rightMouseUp: return CACurrentMediaTime() - tClicked
    default: return 0
    }
}
extension Bot {
    var tWindow: NSWindow { window }
    var tStack: BubbleStack { stack }
    var tPos: CGPoint { pos }
    var tJump: Double { Double(jumpH) }
    var tAlpha: Double { Double(window.alphaValue) }
    var tPeek: Bool { peekOut }
    var tHiding: Bool { act == .peek }
    var tMark: VideoMark? { videoMark?.isVisible == true ? videoMark : nil }
    func tReduce(_ on: Bool) { setReduceMotion(on) }
    func tFull(_ app: String?) { fullScreenApp = app }
    func tVideo(_ on: Bool) { video.tSet(on) }
    func tUnseen(_ on: Bool) { setUnseen("essai", on) }
    /// Tout ce que ce personnage peut dire, par moment.
    var tVoice: [String: [String]] {
        Dictionary(uniqueKeysWithValues: Mirror(reflecting: voice).children.map { ($0.label!, $0.value as? [String] ?? [$0.value as! String]) })
    }
    var tInfo: [String: Any] {
        let v = screen(for: pos).visible
        let b = footprint(pos)
        return ["act": "\(act)", "perso": hero.rawValue, "style": style.rawValue, "corps": [b.minX, b.minY, b.maxX, b.maxY].map(Double.init), "x": Double(pos.x), "y": Double(pos.y), "parole": bubble?.text ?? "", "alpha": tAlpha,
                "coin": cornerName, "cache": tHiding, "pastille": tMark != nil, "son": alertSound,
                "confettis": face3D(CACurrentMediaTime()).confetti, "souris_prise": !window.ignoresMouseEvents,
                "bornes": [v.minX, v.minY, v.maxX, v.maxY].map(Double.init)]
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
        case "fold": return mode == .card ? (content, foldMark.frame) : nil
        case "card": return (self, mode == .orb ? bounds : NSRect(x: 14, y: bounds.maxY - 24, width: 60, height: 14))
        default: b = n.hasPrefix("option") ? optionButtons[Int(n.dropFirst(6))!] : nil
        }
        guard let b, !b.isHidden else { return nil }
        return (b, b.bounds)
    }
    var tInfo: [String: Any] {
        ["mode": "\(mode)", "titre": titleField.stringValue, "corps": bodyField.stringValue,
         "allow": allowButton.isHidden ? "" : allowButton.title, "allow_on": allowButton.isEnabled && !allowButton.isHidden,
         "always": alwaysButton.isHidden ? "" : alwaysButton.title, "options": optionButtons.filter { !$0.isHidden }.map(\.title)]
    }
}

//// VideoWatch.swift
extension VideoWatch { func tSet(_ on: Bool) { set(on, essai: true) } }
extension VideoMark { var tDisc: NSView { contentView! } }
