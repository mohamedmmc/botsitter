import AppKit

/// What one Claude Code session shows next to Bip.
struct BubbleModel: Equatable {
    enum State: Equatable { case working, waiting, done, error }
    let id: String
    var title: String       // the session's name in Claude (or its worktree task, or project)
    var subtitle: String    // its project
    var state: State
    var line: String        // current activity, question, summary, or what went wrong
    var since: Date         // when this round of work started
    var ask: UUID? = nil    // a permission request you can answer right here (Allow / Deny)
    var options: [String] = []   // Claude's question: its options, one button each, instead of Allow / Deny
    var optionNotes: [String] = []   // what each option means (its description), shown while you hover its button
    var detail: String? = nil    // shown while you hover the card: a long command, the plan, the questions and their options
    var detailIsCode = false     // the detail is code, already cut into rows (`ClaudeLink.codeExcerpt`): monospaced
    var agents = 0               // subagents at work, shown while you hover the bubble
    var always: String? = nil    // "Always allow" button: its title, the exact rule in it (`AlwaysAllow`); nil: no button
}

/// How often the bubbles really changed something on their glass (`/state` → `verre`): each change makes the
/// window server render the glass again. Events on a session shown as an orb leave these counts where they are.
enum GlassTouches {
    static var tint = 0, radius = 0, text = 0, icon = 0, layout = 0, material = 0
    static var state: [String: Int] { ["matiere": material, "teinte": tint, "rayon": radius, "texte": text, "icone": icon, "mises_en_page": layout] }
}

/// Allow / Deny on a card. Clicks go through even though Bip's window never becomes active.
final class CardButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A piece of glass: Apple's Liquid Glass on macOS 26, a blurred material before, and for what stays on screen all
/// day (`plain`: the orbs, "+2"). Liquid Glass follows what is under it from inside Bip himself: over a video or a
/// page that scrolls, three orbs took 2.6 to 4.2 % of a core, twice what Bip takes; the material, which the window
/// server blurs alone, 0.2 %. What opens for a moment (a card, a capsule, his words) keeps the Liquid Glass.
class GlassPill: NSView {
    private var glass: NSView
    private var blur: NSVisualEffectView?       // `plain`: made once, kept
    private var liquid: NSView?
    /// Over the material, which has no tint of its own, and unlike Liquid Glass doesn't turn light or dark with
    /// what is under it: a base in the theme's own tone keeps its signs readable on any page, the tint over it.
    private let wash = CALayer(), stain = CALayer()
    let content = NSView()
    private var radius: CGFloat
    private var tint: NSColor?

    init(radius: CGFloat, plain: Bool = false) {
        self.radius = radius
        glass = NSView()
        super.init(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        wantsLayer = true
        for l in [wash, stain] { l.actions = ["backgroundColor": NSNull(), "bounds": NSNull(), "position": NSNull()] }
        wash.addSublayer(stain)
        install(plain: plain)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Liquid Glass, or the plain material. Nothing happens unless it changes.
    func setPlain(_ plain: Bool) {
        guard #available(macOS 26.0, *), plain != (glass === blur) else { return }
        GlassTouches.material += 1
        install(plain: plain)
        needsLayout = true
    }

    private func install(plain: Bool) {
        glass.removeFromSuperview()
        content.removeFromSuperview()
        if #available(macOS 26.0, *), !plain {
            let g = liquid as? NSGlassEffectView ?? NSGlassEffectView()
            liquid = g
            g.contentView = content
            if g.cornerRadius != radius { g.cornerRadius = radius }
            if g.tintColor != tint { g.tintColor = tint }
            glass = g
        } else {
            if #available(macOS 26.0, *) { (liquid as? NSGlassEffectView)?.contentView = nil }
            let v = blur ?? Self.material()
            blur = v
            v.layer?.cornerRadius = radius
            if wash.superlayer == nil { v.layer?.addSublayer(wash) }
            v.addSubview(content)
            glass = v
            paintWash()
        }
        glass.frame = bounds
        addSubview(glass)
    }

    private static func material() -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .menu
        v.blendingMode = .behindWindow
        v.state = .active
        v.wantsLayer = true
        v.layer?.cornerCurve = .continuous
        v.layer?.masksToBounds = true
        return v
    }

    private static let base: CGFloat = 0.5
    private func paintWash() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        effectiveAppearance.performAsCurrentDrawingAppearance {
            wash.backgroundColor = CGColor(gray: dark ? 0 : 1, alpha: Self.base)
            stain.backgroundColor = tint?.cgColor
            // The edge of the glass: a hair of light, or of shade on a light one (it would be lost on a white page).
            blur?.layer?.borderWidth = 0.5
            blur?.layer?.borderColor = CGColor(gray: dark ? 1 : 0, alpha: dark ? 0.22 : 0.12)
        }
    }

    /// The theme changed: the base and the tint with it.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if glass === blur { paintWash() }
    }

    /// The radius and the tint are only given to the glass when they change: each time, it is rendered again.
    func setRadius(_ r: CGFloat) {
        guard r != radius else { return }
        radius = r
        GlassTouches.radius += 1
        if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView { g.cornerRadius = r } else { glass.layer?.cornerRadius = r }
    }

    func setTint(_ c: NSColor?) {
        guard c != tint else { return }
        tint = c
        GlassTouches.tint += 1
        if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView { g.tintColor = c } else { paintWash() }
    }

    override func layout() {
        super.layout()
        GlassTouches.layout += 1
        if glass.frame != bounds { glass.frame = bounds }
        if content.frame != glass.bounds { content.frame = glass.bounds }
        if glass === blur, wash.frame != glass.bounds { wash.frame = glass.bounds; stain.frame = glass.bounds }
        layoutContent()
    }

    /// A label's text, set only when it changes (true if it did).
    @discardableResult
    static func setText(_ f: NSTextField, _ s: String) -> Bool {
        guard f.stringValue != s else { return false }
        f.stringValue = s
        GlassTouches.text += 1
        return true
    }

    /// Shown or hidden, only when that changes (true if it did).
    @discardableResult
    static func show(_ v: NSView, _ on: Bool) -> Bool {
        guard v.isHidden == on else { return false }
        v.isHidden = !on
        return true
    }

    static func fade(_ v: NSView, _ a: CGFloat) { if v.alphaValue != a { v.alphaValue = a } }

    func layoutContent() {}
}

/// "Working": three Claude-orange dots, still. Anything that moves over Liquid Glass makes the window server
/// render the glass again: continuously, 120 times a second (about 25 % of a core); even a dot stepping along
/// twice a second did it twice a second for every working session, shown or not, Bip hidden or not.
final class WorkDots: NSView {
    static let orange = NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1)
    private let dots = (0..<3).map { _ in CALayer() }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for d in dots {
            d.backgroundColor = Self.orange.cgColor
            d.cornerRadius = 2.25
            layer?.addSublayer(d)
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, d) in dots.enumerated() {
            d.frame = CGRect(x: bounds.midX - 8.25 + CGFloat(i) * 6, y: bounds.midY - 2.25, width: 4.5, height: 4.5)
        }
        CATransaction.commit()
    }
}

/// Bip's own words (greetings, reactions to a click), in a small glass capsule.
class SpeechPill: GlassPill {
    fileprivate let label = NSTextField(wrappingLabelWithString: "")
    private static let measure = NSTextField(wrappingLabelWithString: "")
    private static let font = NSFont.systemFont(ofSize: 12, weight: .medium)

    init(plain: Bool = false) {
        super.init(radius: 14, plain: plain)
        Self.style(label, lines: 4)
        label.alignment = .center
        label.textColor = .labelColor
        content.addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private static func style(_ f: NSTextField, lines: Int) {
        f.font = font
        f.maximumNumberOfLines = lines
        f.lineBreakMode = .byWordWrapping
        f.cell?.truncatesLastVisibleLine = true        // longer still: "…" at the end of the fourth line
    }

    /// Sets the text and returns the size the capsule needs.
    @discardableResult
    func setText(_ s: String) -> NSSize {
        Self.setText(label, s)
        return Self.size(s)
    }

    /// The capsule for `s`: 200 points wide, 240 for a long text (where to allow him in Settings, what happened
    /// while you were away), 4 lines at most.
    static func size(_ s: String) -> NSSize { size(s, within: s.count > 90 ? 240 : 200, lines: 4) }

    /// What a field needs beyond the width it measures to draw its text on as many lines: without it, about half
    /// of his sentences on two lines or more lost their last word to a "…".
    private static let slack: CGFloat = 4

    private static func size(_ s: String, within w: CGFloat, lines: Int) -> NSSize {
        style(measure, lines: lines)
        measure.stringValue = s
        let fit = measure.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: 1000)) ?? .zero
        return NSSize(width: ceil(min(w, fit.width)) + slack + 26, height: ceil(fit.height) + 14)
    }

    /// The capsule for `s` no wider than `width`, if it can be read whole there: no word cut in two, 4 lines at most.
    static func narrow(_ s: String, _ width: CGFloat) -> NSSize? {
        let w = width - 26 - slack
        guard w >= 60, s.split(whereSeparator: \.isWhitespace).allSatisfy({
            (String($0) as NSString).size(withAttributes: [.font: font]).width <= w - 4
        }) else { return nil }
        let short = size(s, within: w, lines: 4)
        return size(s, within: w, lines: 0).height <= short.height ? short : nil
    }

    /// How long a line of Bip's stays up so it can be read: 5 s, more for a long one, 9 s at most.
    static func readingTime(_ s: String) -> Double { min(9, max(5, 1.5 + Double(s.count) / 18)) }

    override func layoutContent() { label.frame = bounds.insetBy(dx: 13, dy: 7) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// "+2": the sessions the column has no room for. A click opens Bip's menu, which lists them all.
final class MorePill: SpeechPill {
    var onClick: (() -> Void)?
    /// Its width in the arc around him: a disc like the others, unless the number is long.
    var beadWidth: CGFloat { max(Perch.bead, ceil(label.cell?.cellSize.width ?? 0) + 2) }
    /// As small as a disc, the text takes the whole width.
    override func layoutContent() {
        if bounds.width >= 40 { super.layoutContent() } else { label.frame = NSRect(x: 0, y: ((bounds.height - 16) / 2).rounded(), width: bounds.width, height: 16) }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { onClick?() }
}

/// The height texts take on a card, each measured once: a card open in a top corner asks for its request's on
/// every tick (see `SessionBubble.guardButtons`).
enum TextHeight {
    /// The request or the summary, 3 lines at most; a detail, 14 at most; code, already cut into rows.
    enum Kind { case body, detail, code }
    private struct Key: Hashable { let kind: Kind, text: String }
    private static var known: [Key: CGFloat] = [:]
    private(set) static var measured = 0

    static func of(_ text: String, _ kind: Kind) -> CGFloat {
        let key = Key(kind: kind, text: text)
        if let h = known[key] { return h }
        if known.count >= 64 { known.removeAll() }
        measured += 1
        let f = kind == .body ? body : kind == .detail ? detail : code
        f.stringValue = text
        let h = ceil(f.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: SessionBubble.cardWidth - 28,
                                                        height: kind == .body ? 200 : 480)).height ?? 16)
        known[key] = h
        return h
    }

    private static let body = style(field(), .body), detail = style(field(), .detail), code = style(field(), .code)
    private static func field() -> NSTextField { NSTextField(wrappingLabelWithString: "") }

    /// How a card's field is set for that kind of text: the one measured and the one shown are set alike.
    @discardableResult
    static func style(_ f: NSTextField, _ kind: Kind) -> NSTextField {
        f.font = kind == .body ? .systemFont(ofSize: 12) : kind == .code ? SessionBubble.codeFont : .systemFont(ofSize: 11)
        f.maximumNumberOfLines = kind == .body ? 3 : kind == .code ? 0 : 14     // code comes bounded (its end always shows)
        f.lineBreakMode = kind == .code ? .byCharWrapping : .byWordWrapping
        f.cell?.truncatesLastVisibleLine = true
        return f
    }
}

/// One session: a small glass orb that stretches into a capsule (hover, just finished), a note (what it finished
/// with, or the error it stopped on, when a line is too short for it) or a card (Claude needs you).
final class SessionBubble: GlassPill {
    enum Mode { case orb, capsule, note, card }
    private(set) var model: BubbleModel
    var mode: Mode = .orb { didSet { if mode != oldValue { refresh(relayout: true) } } }
    var announceUntil: Date?

    /// Where the column wants it (see `place`).
    var target = NSRect.zero
    var placed = false

    private let icon = NSImageView()
    private let spinner = WorkDots(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
    private let titleField = NSTextField(labelWithString: "")
    private let bodyField = NSTextField(wrappingLabelWithString: "")
    private let hintField = NSTextField(labelWithString: "")
    private let detailField = NSTextField(wrappingLabelWithString: "")
    private let allowButton = CardButton(title: "", target: nil, action: nil)
    private let denyButton = CardButton(title: "", target: nil, action: nil)
    private let alwaysButton = CardButton(title: "", target: nil, action: nil)
    private let optionButtons = (0..<4).map { _ in CardButton(title: "", target: nil, action: nil) }
    /// "–", at the card's top right: puts it away (see `BubbleStack.putAway`).
    private let foldMark = NSImageView()
    private var foldPressed = false
    private var armedAsk: UUID?
    private var answeredAsk: UUID?       // clicked: its buttons never come back on
    private var armToken = 0
    private var armedAt: NSRect?         // where the buttons were on screen when they were last armed
    private var shownMinutes = -1
    private var shownState: BubbleModel.State?    // the state its tint and icon show
    private var shownTitle: NSAttributedString?   // what its title says (capsule line or card title)
    private var detailCode = false                // the detail field is set for a command (monospaced)
    /// It finished, or stopped on an error, with more to say than a capsule holds: it opens into a note.
    private(set) var wordy = false
    var onClick: ((String) -> Void)?
    /// A click on the card's "–".
    var onFold: ((String) -> Void)?
    /// Session, request, allowed?
    var onAnswer: ((String, UUID, Bool) -> Void)?
    /// Session, request, option picked.
    var onChoose: ((String, UUID, Int) -> Void)?
    /// Session, request: allowed, and its rule kept.
    var onAlways: ((String, UUID) -> Void)?
    /// The pointer is on the card: it shows its detail (the whole command, the plan, the questions).
    var expanded = false { didSet { if expanded != oldValue { refresh(relayout: true) } } }
    /// The option button under the pointer, when it has a description: the card shows it.
    var hoveredOption: Int? { didSet { if hoveredOption != oldValue { refresh(relayout: true) } } }
    /// The column runs down from its top (Bip in a top corner): the card keeps its top, so what it gains in
    /// height goes under its buttons, which stay where they are.
    var growsDown = false { didSet { if growsDown != oldValue { refresh(relayout: true) } } }

    static let orbSize: CGFloat = 32
    static let cardWidth: CGFloat = 280
    static let capsuleMax: CGFloat = 330
    static let codeFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    /// Characters of code on one line of a card's detail: code comes cut into rows this wide, so that each row
    /// is one line on the card and none is wrapped again (its width, less the field's own margins).
    static let codeColumns: Int = {
        let w = ("0" as NSString).size(withAttributes: [.font: codeFont]).width
        return max(20, Int((cardWidth - 28 - 6) / max(1, w)))
    }()

    init(_ m: BubbleModel) {
        model = m
        super.init(radius: Self.orbSize / 2, plain: true)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        TextHeight.style(bodyField, .body)
        bodyField.textColor = .labelColor
        hintField.font = .systemFont(ofSize: 11)
        hintField.textColor = .secondaryLabelColor
        TextHeight.style(detailField, .detail)          // code: monospaced (`detailCode`)
        detailField.textColor = .secondaryLabelColor
        detailField.isHidden = true
        foldMark.image = NSImage(systemSymbolName: "minus", accessibilityDescription: txt.foldCard)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        foldMark.contentTintColor = .secondaryLabelColor
        foldMark.isHidden = true
        for (b, allow) in [(denyButton, false), (allowButton, true)] {
            b.bezelStyle = .push
            b.controlSize = .regular
            b.font = .systemFont(ofSize: 12, weight: allow ? .semibold : .regular)
            if allow { b.bezelColor = .controlAccentColor }
            b.target = self
            b.action = #selector(buttonClicked(_:))
            b.isHidden = true
        }
        alwaysButton.bezelStyle = .push
        alwaysButton.controlSize = .regular
        alwaysButton.font = Self.alwaysFont
        alwaysButton.target = self
        alwaysButton.action = #selector(alwaysClicked(_:))
        alwaysButton.isHidden = true
        for (i, b) in optionButtons.enumerated() {
            b.bezelStyle = .push
            b.controlSize = .regular
            b.font = .systemFont(ofSize: 12)
            b.tag = i
            (b.cell as? NSButtonCell)?.lineBreakMode = .byTruncatingTail
            b.target = self
            b.action = #selector(optionClicked(_:))
            b.isHidden = true
        }
        for v in [icon, spinner, titleField, foldMark, bodyField, hintField, detailField, denyButton, allowButton, alwaysButton] + optionButtons as [NSView] {
            content.addSubview(v)
        }
        isHidden = true             // until it has its place
        wordy = Self.overflows(m)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// A new model for this session. True when its size may change (an orb's never does: it shows no text).
    @discardableResult
    func apply(_ m: BubbleModel) -> Bool {
        let old = model
        model = m
        if (m.state == .done || m.state == .error) && (old.state != m.state || old.line != m.line) {
            announceUntil = Date().addingTimeInterval(6)
        }
        guard m != old else { return false }
        wordy = Self.overflows(m)
        refresh()
        return mode != .orb
    }

    /// The language changed: Bip's words on it (buttons, durations, "needs you") are written again. Its
    /// line comes with its new model.
    func relocalize() {
        shownTitle = nil
        refresh(relayout: true)
    }

    /// What a row of the column shows: how the bubble is open, its detail, the description of an option.
    struct Look: Equatable {
        var mode: Mode
        var expanded = false
        var option: Int?
    }
    var look: Look { Look(mode: mode, expanded: expanded, option: hoveredOption) }

    /// The size this bubble wants as it is now.
    var wantedSize: NSSize {
        let h = height(look)
        switch mode {
        case .orb:
            return NSSize(width: Self.orbSize, height: h)
        case .capsule:
            let w = titleField.cell?.cellSize.width ?? titleField.attributedStringValue.size().width + 6
            return NSSize(width: min(Self.capsuleMax, ceil(w) + 46), height: h)
        case .note, .card:
            return NSSize(width: Self.cardWidth, height: h)
        }
    }

    /// The height it takes, or would take, as `l` says: the column is planned before anything opens in it.
    func height(_ l: Look) -> CGFloat {
        switch l.mode {
        case .orb, .capsule:
            return Self.orbSize
        case .note:
            return 12 + 16 + 4 + bodyHeight + 12
        case .card:
            let more = extra(l).map { TextHeight.of($0.text, $0.code ? .code : .detail) + 8 } ?? 0
            return Self.restingCardHeight(model) + more
        }
    }

    /// The height of the card `m` opens into, not hovered (title, request on 3 lines at most, a row per button,
    /// the link).
    static func restingCardHeight(_ m: BubbleModel) -> CGFloat {
        let buttons = CGFloat(buttonRows(m)) * (24 + 6)
        return 12 + 16 + 6 + TextHeight.of(m.line, .body) + 8 + buttons + 14 + 11
    }

    /// Rows of buttons: one per option of a question; else "Always allow" if offered, above Deny and Allow.
    private static func buttonRows(_ m: BubbleModel) -> Int {
        m.ask == nil ? 0 : !m.options.isEmpty ? m.options.count : m.always != nil ? 2 : 1
    }

    private static let alwaysFont = NSFont.systemFont(ofSize: 11)
    /// The "Always allow" button's title, with its whole rule and where it is kept; nil (no button) when that
    /// doesn't fit on it: nothing of what you allow for good is ever cut.
    static func alwaysTitle(_ o: AlwaysAllow.Offer) -> String? {
        let title = o.folder.map(txt.openFolder) ?? txt.always(o.rules.joined(separator: ", "), session: o.session)
        return ceil((title as NSString).size(withAttributes: [.font: alwaysFont]).width) <= cardWidth - 28 - 24 ? title : nil
    }

    /// Where a hovered card puts what it shows besides its request, so that its buttons never move: just above
    /// the buttons (a column running up keeps each card's bottom, where the buttons are: the card grows up), or
    /// under them (a column running down keeps each card's top: it grows down). The request itself stays.
    enum ExtraPlace { case above, below }

    /// What the card shows while hovered, and where: the description of the option under the pointer, or the
    /// card's detail (the whole command, the plan, the questions and their options).
    private var extra: (text: String, place: ExtraPlace, code: Bool)? { extra(look) }
    private func extra(_ l: Look) -> (text: String, place: ExtraPlace, code: Bool)? {
        guard l.mode == .card else { return nil }
        if let i = l.option, model.optionNotes.indices.contains(i), !model.optionNotes[i].isEmpty {
            return (model.optionNotes[i], growsDown ? .below : .above, false)
        }
        guard l.expanded, let d = model.detail else { return nil }
        // With buttons, a column running up shows it between the request and the buttons (the card grows up
        // from a bottom that doesn't move). Running down, or without buttons, it goes under the request.
        return (d, !growsDown && model.ask != nil ? .above : .below, model.detailIsCode)
    }

    /// The height the request's text takes above the buttons (3 lines at most).
    private var bodyHeight: CGFloat { TextHeight.of(model.line, .body) }

    /// The room the detail field takes, gap included, just above the buttons or under them (0 elsewhere). Code
    /// comes already bounded (20 rows: `ClaudeLink.codeExcerpt`), a plan 14 lines: the room never cuts it.
    private var aboveHeight: CGFloat { detailHeight(.above) }
    private var belowHeight: CGFloat { detailHeight(.below) }
    private func detailHeight(_ place: ExtraPlace) -> CGFloat {
        guard let e = extra, e.place == place else { return 0 }
        return TextHeight.of(e.text, e.code ? .code : .detail) + 8
    }

    /// The bottom of the lowest row of buttons, from the card's bottom, for a card `h` high. A column running up
    /// keeps each card's bottom where it is: the buttons sit just above the link, and what a hovered card adds
    /// goes above them. A column running down keeps its top: they sit under the title and the request, measured
    /// from the top, and what a hovered card adds goes under them. Either way, a card that grows or shrinks (on
    /// its way to its new size, too) never moves its own buttons. (Under the request of a card without buttons,
    /// in a column running up, the detail lifts the row where buttons would be: there are none.)
    private func buttonsY(height h: CGFloat) -> CGFloat {
        guard growsDown else { return 11 + 14 + 6 + belowHeight }
        return h - 12 - 16 - 6 - bodyHeight - 8 - aboveHeight - buttonsHeight + 6
    }

    /// The option whose button (or the half gap around it) is under `p`, in the column's coordinates, if it has a
    /// description. Worked out from the card's frame the way its buttons are laid out, which the description
    /// it brings up never changes.
    func noteOption(at p: NSPoint) -> Int? {
        let n = model.options.count
        guard mode == .card, model.ask != nil, n > 0, frame.width > Self.cardWidth * 0.8,
              p.x >= frame.minX + 14, p.x <= frame.maxX - 14 else { return nil }
        let k = Int(floor((p.y - frame.minY - buttonsY(height: frame.height) + 3) / 30))
        guard (0..<n).contains(k) else { return nil }
        let i = n - 1 - k                    // the first option is on top
        return model.optionNotes.indices.contains(i) && !model.optionNotes[i].isEmpty ? i : nil
    }

    /// Red for a session that waits for you, as in the menu bar: orange means Claude works.
    private static let waitingTint = NSColor.systemRed.withAlphaComponent(0.20)
    private static let doneTint = NSColor.systemGreen.withAlphaComponent(0.18)
    private static let errorTint = NSColor.systemYellow.withAlphaComponent(0.22)

    /// Brings what the bubble shows up to date, touching only what changed: an event on a session shown as an orb
    /// (a new tool, its end) changes nothing on screen, so nothing is given to the glass.
    private func refresh(relayout: Bool = false) {
        let m = model
        var changed = relayout
        setPlain(mode == .orb)
        if shownState != m.state {
            shownState = m.state
            changed = true
            switch m.state {
            case .working:
                setTint(nil)
            case .waiting:
                setTint(Self.waitingTint)
                setIcon("questionmark", .systemRed)
            case .done:
                setTint(Self.doneTint)
                setIcon("checkmark", .systemGreen)
            case .error:
                // Yellow, as in the menu: not the alarm of a session waiting for you.
                setTint(Self.errorTint)
                setIcon("exclamationmark", Self.errorYellow)
            }
            Self.show(icon, m.state != .working)
            Self.show(spinner, m.state == .working)
        }
        let answerable = mode == .card && m.ask != nil
        let choosing = answerable && !m.options.isEmpty
        if Self.show(foldMark, mode == .card) { changed = true }
        if Self.show(allowButton, answerable && !choosing) { changed = true }
        if Self.show(denyButton, answerable && !choosing) { changed = true }
        if Self.show(alwaysButton, answerable && !choosing && m.always != nil) { changed = true }
        if let title = m.always, alwaysButton.title != title { alwaysButton.title = title; GlassTouches.text += 1 }
        for (i, b) in optionButtons.enumerated() {
            let on = choosing && i < m.options.count
            if Self.show(b, on) { changed = true }
            if on, b.title != m.options[i] {
                b.title = m.options[i]
                GlassTouches.text += 1
            }
        }
        if answerable, armedAsk != m.ask {
            // A new request: the buttons wait a moment, so a click meant for something else can't answer it.
            armedAsk = m.ask
            armedAt = nil
            rearm()
        } else if !answerable {
            armedAsk = nil
            armedAt = nil
        }
        // The detail field: above or under the buttons, while hovered.
        let field = self.extra
        if Self.show(detailField, field != nil) { changed = true }
        if let field, field.code != detailCode {
            detailCode = field.code
            TextHeight.style(detailField, field.code ? .code : .detail)
            changed = true
        }
        if Self.setText(detailField, field?.text ?? "") { changed = true }
        switch mode {
        case .card:
            for (b, title) in [(allowButton, txt.allowButton), (denyButton, txt.denyButton)] where b.title != title {
                b.title = title
                GlassTouches.text += 1
            }
            Self.setText(hintField, txt.openSessionLink)
            // The session's name alone: cut short, "… needs you" lost the name's end and said nothing the
            // red "?" doesn't already say.
            setTitle(Self.nameText(m.title))
            if Self.setText(bodyField, m.line) { changed = true }
        case .note:
            setTitle(Self.nameText(m.title))
            if Self.setText(bodyField, m.line) { changed = true }
        case .capsule:
            setCapsuleTitle()
        case .orb:
            break        // no text: its line is written when it opens into a capsule
        }
        if changed { needsLayout = true }
    }

    private func setIcon(_ name: String, _ color: NSColor) {
        icon.image = Self.symbol(name, color)
        GlassTouches.icon += 1
    }

    /// The title line (a capsule's or a card's), set only when it changes.
    private func setTitle(_ t: NSAttributedString) {
        if let s = shownTitle, s.isEqual(to: t) { return }
        shownTitle = t
        titleField.attributedStringValue = t
        GlassTouches.text += 1
    }

    /// The buttons wait `armDelay` before they answer: for a new request, and again each time they move.
    private func rearm() {
        armToken += 1
        let token = armToken
        for b in answerButtons { b.isEnabled = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.armDelay) { [weak self] in
            guard let self, self.armToken == token, let ask = self.armedAsk, ask != self.answeredAsk else { return }
            for b in self.answerButtons { b.isEnabled = true }
        }
    }

    /// A button never comes under the pointer ready to answer: buttons that moved on screen more than 2 points
    /// since they were armed (the card or one above it grew or shrank, the column or Bip's window moved) wait
    /// `armDelay` again, from their last move. Looked at on each of Bip's ticks; nothing to do without buttons.
    /// The zone is worked out from the card's frame as just set, not from the buttons themselves (laid out only
    /// at the next display): the move is seen before it is drawn, so no click can reach a moved button in between.
    func guardButtons() {
        guard armedAsk != nil, let w = window, let column = superview else { armedAt = nil; return }
        let zone = NSRect(x: frame.minX + 14, y: frame.minY + buttonsY(height: frame.height),
                          width: frame.width - 28, height: buttonsHeight - 6)
        let r = w.convertToScreen(column.convert(zone, to: nil))
        if let a = armedAt, abs(a.minX - r.minX) <= 2, abs(a.minY - r.minY) <= 2, abs(a.maxX - r.maxX) <= 2, abs(a.maxY - r.maxY) <= 2 {
            return
        }
        if armedAt != nil { rearm() }
        armedAt = r
    }

    /// The screen is seen again (unlocked, awake): buttons already armed wait `armDelay` once more, as for a new
    /// request. One that came, or moved, while nobody could see it is never ready for the first click after.
    func rearmInView() {
        guard armedAsk != nil else { return }
        armedAt = nil
        rearm()
    }

    private static let nameFont = NSFont.systemFont(ofSize: 12, weight: .semibold), lineFont = NSFont.systemFont(ofSize: 12)
    private static func nameText(_ s: String) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: nameFont, .foregroundColor: NSColor.labelColor])
    }
    private static func width(_ s: String, _ f: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: f]).width }
    /// The room for its text in the widest capsule (the icon and the margins, 42, then the field's own, 4).
    private static let lineRoom = capsuleMax - 46

    /// A finish or an error that a capsule would cut.
    private static func overflows(_ m: BubbleModel) -> Bool {
        guard m.state == .done || m.state == .error else { return false }
        return width(m.title, nameFont) + width(" · " + m.line, lineFont) > lineRoom
    }

    /// "Name · what it does · 3 min · 2 subagents": the line of the capsule. Too long for the widest one, the
    /// duration and the subagents always show: the name is cut in its middle ("Menu flott…ultilingue"), then what
    /// it does at its end.
    private func setCapsuleTitle() {
        let m = model
        shownMinutes = m.state == .working ? Int(Date().timeIntervalSince(m.since) / 60) : -1
        var tail = shownMinutes >= 1 ? " · " + txt.minutes(shownMinutes) : ""
        if m.agents > 0 { tail += " · " + txt.subagents(m.agents) }
        var name = m.title, line = m.line.isEmpty ? "" : " · " + m.line
        let room = Self.lineRoom - Self.width(tail, Self.lineFont), lineWidth = Self.width(line, Self.lineFont)
        if Self.width(name, Self.nameFont) + lineWidth > room {
            name = Self.cut(name, to: max(room * 0.55, room - lineWidth), Self.nameFont, middle: true)
            line = Self.cut(line, to: room - Self.width(name, Self.nameFont), Self.lineFont, middle: false)
        }
        let t = NSMutableAttributedString(attributedString: Self.nameText(name))
        t.append(NSAttributedString(string: line + tail, attributes: [
            .font: Self.lineFont, .foregroundColor: NSColor.secondaryLabelColor]))
        setTitle(t)
    }

    /// `s` at most `w` points wide, "…" where it is cut: in its middle, or at its end.
    private static func cut(_ s: String, to w: CGFloat, _ font: NSFont, middle: Bool) -> String {
        guard width(s, font) > w else { return s }
        let all = Array(s)
        func keep(_ n: Int) -> String {
            middle ? String(all.prefix((n + 1) / 2)) + "…" + String(all.suffix(n / 2)) : String(all.prefix(n)) + "…"
        }
        var low = 0, high = all.count
        while low < high {
            let n = (low + high + 1) / 2
            if width(keep(n), font) <= w { low = n } else { high = n - 1 }
        }
        return keep(low)
    }

    /// Once a minute while it works and shows its line: the duration moves on. Only the text changes; true
    /// when the capsule's width may have to follow. An orb shows no text: it is brought up to date when it opens.
    func tickClock(_ now: Date) -> Bool {
        guard model.state == .working, mode == .capsule, Int(now.timeIntervalSince(model.since) / 60) != shownMinutes else { return false }
        setCapsuleTitle()
        return true
    }

    override func layoutContent() {
        let b = bounds
        let open = b.width > Self.orbSize + 24
        switch mode {
        case .orb, .capsule:
            let ix = open ? 9 : (b.width - 16) / 2
            icon.frame = NSRect(x: ix, y: (b.height - 16) / 2, width: 16, height: 16)
            spinner.frame = icon.frame
            titleField.frame = NSRect(x: 31, y: (b.height - 16) / 2, width: max(0, b.width - 42), height: 16)
            Self.fade(titleField, mode == .capsule && open ? 1 : 0)
            for v in [bodyField, hintField, detailField] { Self.fade(v, 0) }
        case .note:
            let top = b.height - 12
            icon.frame = NSRect(x: 12, y: top - 16, width: 16, height: 16)
            spinner.frame = icon.frame
            titleField.frame = NSRect(x: 34, y: top - 16, width: max(0, b.width - 46), height: 16)
            bodyField.frame = NSRect(x: 14, y: 12, width: max(0, b.width - 28), height: max(0, top - 16 - 4 - 12))
            for v in [titleField, bodyField] { Self.fade(v, 1) }
            for v in [hintField, detailField] { Self.fade(v, 0) }
        case .card:
            let top = b.height - 12
            icon.frame = NSRect(x: 12, y: top - 16, width: 16, height: 16)
            spinner.frame = icon.frame
            titleField.frame = NSRect(x: 34, y: top - 16, width: max(0, b.width - 46 - 24), height: 16)
            foldMark.frame = NSRect(x: b.width - 12 - 16, y: top - 16, width: 16, height: 16)
            let buttons = buttonsHeight
            let row = buttonsY(height: b.height)
            let above = aboveHeight
            let over = row - 6 + buttons + 8          // just above the top row of buttons (or where they would be)
            let bodyY = over + above
            bodyField.frame = NSRect(x: 14, y: bodyY, width: max(0, b.width - 28), height: max(0, top - 16 - 6 - bodyY))
            hintField.frame = NSRect(x: 14, y: 11, width: max(0, b.width - 28), height: 14)
            if above > 0 {
                // The description of the option under the pointer, or the detail, between the request and the buttons.
                detailField.frame = NSRect(x: 14, y: over, width: max(0, b.width - 28), height: above - 8)
            } else {
                // The detail between the link and the buttons (or the request).
                detailField.frame = NSRect(x: 14, y: 11 + 14 + 6, width: max(0, b.width - 28), height: max(0, row - 8 - 31))
            }
            // Deny on the left, Allow on the right, as in macOS dialogs.
            let w = (b.width - 28 - 8) / 2
            denyButton.frame = NSRect(x: 14, y: row, width: max(0, w), height: 24)
            allowButton.frame = NSRect(x: 14 + w + 8, y: row, width: max(0, w), height: 24)
            alwaysButton.frame = NSRect(x: 14, y: row + 30, width: max(0, b.width - 28), height: 24)
            // Claude's question: one option per row, the first on top.
            let n = model.options.count
            for (i, o) in optionButtons.enumerated() where i < n {
                o.frame = NSRect(x: 14, y: row + CGFloat(n - 1 - i) * 30, width: max(0, b.width - 28), height: 24)
            }
            let shown: CGFloat = b.width > Self.cardWidth * 0.8 && b.height > 60 ? 1 : 0
            for v in [titleField, bodyField, hintField, detailField, denyButton, allowButton, alwaysButton] + optionButtons as [NSView] { Self.fade(v, shown) }
        }
        setRadius(mode == .card || mode == .note ? 18 : min(b.height, b.width) / 2)
    }

    /// Straight to `target`, in one step. A spring moved it there in 0.5 to 0.7 s (30 to 43 frames): each one
    /// made the window server render the glass again, and kept Bip's loop at 60 Hz meanwhile. In one step the
    /// glass is rendered once, and its buttons move once (see `guardButtons`).
    /// `off`: still that far from it, for the quarter of a second the bubbles take to gather around him or to leave
    /// (his window moves at each of those frames anyway).
    func place(off: CGPoint = .zero) {
        let f = target.offsetBy(dx: off.x, dy: off.y)
        if frame != f { frame = f }
        if !placed {
            placed = true
            isHidden = false
        }
    }

    /// Where Deny and Allow are, in window coordinates (nil without buttons). For `/state`.
    var answerFrames: (deny: NSRect, allow: NSRect)? {
        guard !allowButton.isHidden, allowButton.alphaValue > 0.5 else { return nil }
        return (denyButton.convert(denyButton.bounds, to: nil), allowButton.convert(allowButton.bounds, to: nil))
    }
    /// The option buttons of a question card, in the window.
    var choiceFrames: [NSRect] {
        optionButtons.filter { !$0.isHidden && $0.alphaValue > 0.5 }.map { $0.convert($0.bounds, to: nil) }
    }

    /// The "Always allow" button, in the window (nil without it). For `/state`.
    var alwaysFrame: NSRect? {
        alwaysButton.isHidden || alwaysButton.alphaValue <= 0.5 ? nil : alwaysButton.convert(alwaysButton.bounds, to: nil)
    }

    private var buttonsHeight: CGFloat { mode == .card ? CGFloat(Self.buttonRows(model)) * (24 + 6) : 0 }
    static let armDelay: TimeInterval = 0.6
    private var answerButtons: [NSButton] { [allowButton, denyButton, alwaysButton] + optionButtons }

    @objc private func buttonClicked(_ sender: NSButton) {
        guard let ask = model.ask, ask == armedAsk, model.options.isEmpty, sender.isEnabled, sender.alphaValue > 0.5 else { return }
        answeredAsk = ask
        for b in answerButtons { b.isEnabled = false }
        onAnswer?(model.id, ask, sender === allowButton)
    }

    /// "Always allow": the same delay before it can be clicked, the same signed answer.
    @objc private func alwaysClicked(_ sender: NSButton) {
        guard let ask = model.ask, ask == armedAsk, model.options.isEmpty, model.always == sender.title,
              sender.isEnabled, !sender.isHidden, sender.alphaValue > 0.5 else { return }
        answeredAsk = ask
        for b in answerButtons { b.isEnabled = false }
        onAlways?(model.id, ask)
    }

    /// One of the options of Claude's question: the same delay before it can be clicked, the same signed answer.
    @objc private func optionClicked(_ sender: NSButton) {
        guard let ask = model.ask, ask == armedAsk, model.options.indices.contains(sender.tag),
              sender.isEnabled, !sender.isHidden, sender.alphaValue > 0.5 else { return }
        answeredAsk = ask
        for b in answerButtons { b.isEnabled = false }
        onChoose?(model.id, ask, sender.tag)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        // The buttons take their own clicks; anywhere else on the card opens the session.
        let p = content.convert(point, from: superview)
        for b in answerButtons where !b.isHidden && b.frame.contains(p) { return b }
        return self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Its "–" puts the card away: nothing is decided, nothing is sent to Claude. Anywhere else (the buttons take
    /// their own clicks), a click opens the session, or the card of a folded one. Not the second click of a
    /// double one: it would undo what the first did.
    override func mouseDown(with event: NSEvent) { foldPressed = foldZone(event) }
    override func mouseUp(with event: NSEvent) {
        let pressed = foldPressed
        foldPressed = false
        guard event.clickCount < 2, pressed == foldZone(event) else { return }
        if pressed { onFold?(model.id) } else { onClick?(model.id) }
    }
    private func foldZone(_ e: NSEvent) -> Bool {
        guard mode == .card else { return false }
        return foldMark.frame.insetBy(dx: -9, dy: -9).contains(content.convert(e.locationInWindow, from: nil))
    }

    /// systemYellow, a little darker on a light background so the mark stays readable on the glass.
    static let errorYellow = NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemYellow : NSColor.systemYellow.blended(withFraction: 0.3, of: .black) ?? .systemYellow
    }

    private static func symbol(_ name: String, _ color: NSColor) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }
}

/// Which sessions the column shows, and in what order: those waiting for you nearest Bip, then those at work,
/// then those finished; among each, the one that has been there longest comes first. An event on a session
/// (a tool, its end) never changes its place.
struct ColumnOrder {
    private var entries: [String: (rank: Int, turn: Int)] = [:]
    private var turns = 0
    private(set) var shown: [String] = []

    private static func rank(_ s: BubbleModel.State) -> Int {
        switch s {
        case .waiting: return 0
        case .working: return 1
        case .done, .error: return 2
        }
    }

    /// More sessions than `max`: those shown stay, so that one that finishes is not gone with its ✓. One that
    /// starts waiting for you always gets a place, and one that goes back to work or finishes takes the oldest
    /// ✓'s, if there is one. `busy`: those you are reading (announced, under the pointer), not to be taken away
    /// as long as another can be.
    mutating func update(_ models: [BubbleModel], max limit: Int, busy: Set<String> = []) -> [String] {
        var now: [String: (rank: Int, turn: Int)] = [:]
        var moved: Set<String> = []
        for m in models {
            let r = Self.rank(m.state)
            if let e = entries[m.id], e.rank == r {
                now[m.id] = e
            } else {
                turns += 1
                now[m.id] = (r, turns)
                moved.insert(m.id)
            }
        }
        entries = now
        func rank(_ id: String) -> Int { now[id]?.rank ?? 3 }
        let all = models.map(\.id).sorted { (rank($0), now[$0]?.turn ?? 0) < (rank($1), now[$1]?.turn ?? 0) }
        let before = Set(shown)
        var list = all.filter(before.contains)
        for id in all where !before.contains(id) && (rank(id) == 0 || moved.contains(id)) {
            if list.count >= limit {
                // The oldest ✓ first; for a session that waits for you, then the last one that went to work.
                let others = list.filter { rank($0) > 0 && (rank(id) == 0 || (rank($0) == 2 && !busy.contains($0))) }
                let free = others.filter { !busy.contains($0) }
                let from = free.isEmpty ? others : free
                guard let out = from.first(where: { rank($0) == 2 }) ?? from.last else { continue }
                list.removeAll { $0 == out }
            }
            list.append(id)
        }
        for id in all where list.count < limit && !list.contains(id) { list.append(id) }
        shown = all.filter(Set(list.prefix(limit)).contains)
        return shown
    }
}

/// The column of session bubbles floating beside Bip. It lets clicks through everywhere else.
///
/// While the pointer is in it, and until `leaveDelay` after it has left, the column is held: no row comes
/// closer to Bip, and the one under the pointer does not move at all. A card answered leaves a gap, a new
/// session goes to the end, a detail or a note that opened stays open. Once the pointer is gone, all of it
/// falls into place in one step. So no button ever slides under the pointer.
final class BubbleStack: NSView {
    var onClick: ((String) -> Void)?
    var onAnswer: ((String, UUID, Bool) -> Void)?
    /// An option picked on a question card: session, request, option. Set by ClaudeLink (there is one column).
    static var onChoose: ((String, UUID, Int) -> Void)?
    /// "Always allow" clicked: session, request. Set by ClaudeLink too.
    static var onAlways: ((String, UUID) -> Void)?
    /// -1: the column grows to the left of Bip, +1: to the right.
    var side: CGFloat = -1 { didSet { if side != oldValue { release(); moving = true } } }
    /// Edge of the column next to Bip (x) and bottom of the first row (y); top of it when `downward`.
    var anchor = NSPoint.zero { didSet { if anchor != oldValue { moving = true } } }
    /// Rows from the top down (Bip in a top corner: above him they would run under the menu bar).
    var downward = false { didSet { if downward != oldValue { release(); moving = true } } }
    /// How far the column may curve in towards his head (points), so that no row comes over the 3D layer.
    var inwardMax: CGFloat = .infinity { didSet { if inwardMax != oldValue { moving = true } } }
    private var bubbles: [String: SessionBubble] = [:]
    /// The rows as they stand, from Bip on; held, not yet as `sorted` has them.
    private(set) var order: [String] = []
    private var sorted: [String] = []
    private var ranks = ColumnOrder()
    private let overflow = MorePill(plain: true)
    private var overflowSize = NSSize.zero
    private var overflowPlace = NSRect.zero
    private var moving = false
    private var clockAt = Date.distantPast
    static let maxShown = 4
    /// Room for the column on screen, from its first row to the edge of the visible area (set by Bot). When
    /// its cards would not all fit, only one stays open; the others wait folded (see `folded`).
    var room: CGFloat = .greatestFiniteMagnitude { didSet { if abs(room - oldValue) > 1 { plan() } } }
    /// Sessions waiting for you shown as a capsule (name and request) rather than a card: the column has
    /// room for one card only. A click on one opens its card in place of the other; it opens by itself once
    /// there is room.
    private(set) var folded: Set<String> = []
    /// The card kept open while the others are folded: the one already open stays open.
    private var openCard: String?
    /// Each waiting session's card height at rest.
    private var cardHeights: [String: CGFloat] = [:]
    /// Cards you put away (their "–"): a red "?" beside Bip, until you click it or Claude asks for something
    /// else. With the request each was showing, to tell a new one.
    private var putAwayCards: [String: (ask: UUID?, line: String)] = [:]
    var putAway: [String] { putAwayCards.keys.sorted() }
    /// The sessions that wait for you, their card not put away.
    private var waitingCards: Set<String> { Set(cardHeights.keys.filter { putAwayCards[$0] == nil }) }
    var waitingShown: Bool { !waitingCards.isEmpty }
    /// A click on "+N".
    var onMore: (() -> Void)?

    // Held (see above).
    private(set) var held = false
    private static let leaveDelay: TimeInterval = 0.3
    private var leftAt: Date?
    private var hoveredRow: String?
    /// Where each row starts, from the anchor, and its step in the column's curve.
    private var places: [String: (y: CGFloat, step: Int)] = [:]
    /// Where the pointer counts as in the column: every place its rows have had meanwhile, from the anchor.
    private var zone: [NSRect] = []
    private static let more = "+"           // the row of `overflow`

    // Gathered around him (see `Perch`).
    /// Around what.
    private var perch: Perch?
    /// They have another arc to go to, around another side of him.
    private var turned = false
    /// They are in an arc around him, small discs, rather than in a column beside him.
    private(set) var gathered = false
    private var arcDue = false
    /// Gathered, those whose card stands beside him all the same: it waits for you.
    private(set) var aside: Set<String> = []
    /// The rows of the column: all of them, or only those cards.
    private var column: [String] { gathered ? order.filter(aside.contains) : order + (overflow.isHidden ? [] : [Self.more]) }
    /// On their way from the column to the arc, or back, or to another arc: where the middle of each one was.
    private var glide: (from: [String: NSPoint], start: CFTimeInterval, length: CFTimeInterval)?
    var gliding: Bool { glide != nil }
    /// What the disc under the pointer says, or the one that has just finished: its line opens past the arc, and no
    /// disc moves.
    private var label: SessionBubble?
    private var labelled: String? { label.flatMap { $0.isHidden ? nil : $0.model.id } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        overflow.isHidden = true
        overflow.onClick = { [weak self] in self?.onMore?() }
        addSubview(overflow)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ p: NSPoint) -> NSView? {
        let v = super.hitTest(p)
        return v === self ? nil : v
    }

    var isEmpty: Bool { order.isEmpty }
    /// Each card that shows buttons to answer, in window coordinates: Deny and Allow, or for Claude's question
    /// the area of its options (as both). Bip holds still while there is one (`Bot.cardHold`).
    /// `/state` lists the buttons themselves: `permissionButtons`, `choiceButtons`.
    var answerFrames: [(id: String, deny: NSRect, allow: NSRect)] {
        order.compactMap { id in
            guard let b = bubbles[id] else { return nil }
            if let f = b.answerFrames { return (id, f.deny, f.allow) }
            let options = b.choiceFrames.reduce(NSRect.null) { $0.union($1) }
            return options.isNull ? nil : (id, options, options)
        }
    }
    /// The column on screen, for `/state`.
    private(set) static weak var shown: BubbleStack?
    /// Deny and Allow on screen (top-left origin, points): `/state` → `boutons`, to check a click lands.
    var permissionButtons: [[String: Any]] {
        guard let w = window else { return [] }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        func rect(_ r: NSRect) -> [Int] {
            let s = w.convertToScreen(r)
            return [Int(s.minX.rounded()), Int((top - s.maxY).rounded()), Int(s.width.rounded()), Int(s.height.rounded())]
        }
        return order.compactMap { id in
            guard let b = bubbles[id], let f = b.answerFrames else { return nil }
            var d: [String: Any] = ["session": id, "refuser": rect(f.deny), "autoriser": rect(f.allow)]
            if let r = b.alwaysFrame { d["toujours"] = rect(r) }
            return d
        }
    }
    /// The option buttons on screen (top-left origin, points): `/state` → `boutons_choix`, to check a click lands.
    var choiceButtons: [[String: Any]] {
        guard let w = window else { return [] }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return order.compactMap { id in
            let rects = (bubbles[id]?.choiceFrames ?? []).map { r -> [Int] in
                let s = w.convertToScreen(r)
                return [Int(s.minX.rounded()), Int((top - s.maxY).rounded()), Int(s.width.rounded()), Int(s.height.rounded())]
            }
            return rects.isEmpty ? nil : ["session": id, "options": rects]
        }
    }
    /// What the pointer shows on the cards (`/state` → `survol`): a card's detail (`carte`), the description
    /// of one of its options (`choix`, from 0).
    var hoverState: [[String: Any]] {
        order.compactMap { id in
            guard let b = bubbles[id], b.expanded || b.hoveredOption != nil else { return nil }
            var d: [String: Any] = ["session": id, "carte": b.expanded]
            if let i = b.hoveredOption { d["choix"] = i }
            return d
        }
    }
    /// Bubbles come and go at once: a fade made the window server render the glass again at each of its frames.
    func update(_ models: [BubbleModel]) {
        Self.shown = self
        let now = Date()
        let busy = bubbles.filter { $0.key == hoveredRow || ($0.value.announceUntil.map { $0 > now } ?? false) }
        let ids = ranks.update(models, max: Self.maxShown, busy: Set(busy.keys))
        for (id, b) in bubbles where !ids.contains(id) {
            bubbles[id] = nil
            b.removeFromSuperview()
        }
        // Put away until something new is asked. A request the hook gave up on is the same one, without its id.
        for m in models {
            guard let f = putAwayCards[m.id] else { continue }
            if m.state != .waiting || (m.ask != nil ? m.ask != f.ask : m.line != f.line) { putAwayCards[m.id] = nil }
        }
        putAwayCards = putAwayCards.filter { f in models.contains { $0.id == f.key } }
        if let id = labelled, let m = models.first(where: { $0.id == id }), label?.apply(m) == true { moving = true }
        // The column is laid out again only if something in it may move: an event on a session shown as an orb
        // (a new tool, its end) moves nothing.
        let shown = models.filter { ids.contains($0.id) }
        var relayout = false
        for m in shown {
            if let b = bubbles[m.id] {
                if b.apply(m) { relayout = true }
            } else {
                let b = SessionBubble(m)
                b.onClick = { [weak self] id in self?.clicked(id) }
                b.onFold = { [weak self] id in self?.fold(id) }
                b.onAnswer = { [weak self] id, ask, allow in self?.onAnswer?(id, ask, allow) }
                b.onChoose = { id, ask, option in Self.onChoose?(id, ask, option) }
                b.onAlways = { id, ask in Self.onAlways?(id, ask) }
                addSubview(b)
                bubbles[m.id] = b
            }
        }
        sorted = ids
        let rows = held ? order.filter(ids.contains) + ids.filter { !order.contains($0) } : ids
        if rows != order { order = rows; relayout = true }
        let extra = models.count - shown.count
        if GlassPill.show(overflow, extra > 0) { relayout = true }
        if extra > 0 {
            let size = overflow.setText("+\(extra)")
            if size != overflowSize { overflowSize = size; relayout = true }
        }
        cardHeights = [:]
        for m in shown where m.state == .waiting { cardHeights[m.id] = SessionBubble.restingCardHeight(m) }
        plan()
        if relayout { moving = true }
    }

    /// A click on a bubble: its session, or the card of one folded, its buttons with their full delay.
    private func clicked(_ id: String) {
        guard let b = bubbles[id], b.model.state == .waiting, b.mode != .card else { onClick?(id); return }
        putAwayCards[id] = nil
        openCard = id
        plan()
        release()
        moving = true
    }

    /// A click on a card's "–": it is put away, with those already folded (the next one would open in its place).
    /// Claude is told nothing, and goes on waiting.
    private func fold(_ id: String) {
        for id in folded.union([id]) {
            if let m = bubbles[id]?.model { putAwayCards[id] = (m.ask, m.line) }
        }
        plan()
        moving = true
    }

    /// The language changed: every bubble written again, the column laid out for their new sizes.
    func relocalize() {
        for b in bubbles.values { b.relocalize() }
        label?.relocalize()
        moving = true
    }

    /// The bubbles are gathered around him, over his head or, hidden behind an edge, around what shows of him (`p`). A
    /// card that waits for you stands beside him, and joins them once you have answered; behind an edge, there is no
    /// room for both: they all go to the column with it. Nothing moves under your pointer: once it has gone (a card
    /// that comes meanwhile opens, unless the pointer is on that very bubble). `length`: how long they take (as he slips
    /// behind his edge, or comes out).
    func gather(around p: Perch, length: CFTimeInterval) {
        if p != perch {
            if gathered, let was = perch, p.turned(from: was) { turned = true }
            perch = p
            moving = true
        }
        let cards = waitingCards, whole = p.clear != nil, want = whole || cards.isEmpty
        if held {
            let late = cards.subtracting(aside).filter { $0 != hoveredRow && $0 != labelled }
            if gathered, whole, !late.isEmpty { aside.formUnion(late); plan(); moving = true }
            return
        }
        guard want != gathered || turned || aside != (whole ? cards : []) else { return }
        turned = false
        aside = whole ? cards : []
        var from: [String: NSPoint] = [:]
        for (id, b) in bubbles where b.placed { from[id] = NSPoint(x: b.frame.midX, y: b.frame.midY) }
        if !overflow.isHidden { from[Self.more] = NSPoint(x: overflow.frame.midX, y: overflow.frame.midY) }
        glide = length > 0 ? (from, CACurrentMediaTime(), length) : nil
        gathered = want
        arcDue = want
        plan()
        moving = true
    }

    /// Every card open if the column fits in `room`; otherwise one card open (the one already open, or the
    /// first) and the others folded into capsules. Worked out from the cards' heights at rest, so hovering a
    /// card never folds another one under the pointer.
    private func plan() {
        let waiting = order.filter { cardHeights[$0] != nil && putAwayCards[$0] == nil }, alone = perch?.clear != nil
        let rows = (alone ? waiting : order).map { putAwayCards[$0] == nil ? cardHeights[$0] ?? SessionBubble.orbSize : SessionBubble.orbSize }
        let full = rows.reduce(0, +) + 8 * CGFloat(max(0, rows.count - 1)) + (overflow.isHidden || alone ? 0 : 8 + 26)
        var fold: Set<String> = []
        if waiting.count > 1, full > room {
            let open = openCard.flatMap { waiting.contains($0) ? $0 : nil } ?? waiting[0]
            openCard = open
            fold = Set(waiting.filter { $0 != open })
        } else {
            openCard = waiting.first { $0 == openCard } ?? waiting.first
        }
        if fold != folded { folded = fold; moving = true }
    }

    /// On their way there or back, the discs stay on the screen (`r`, in this view) while he slips past its edge.
    func keepGliding(in r: NSRect) {
        guard gliding else { return }
        for v in bubbles.values.filter({ $0.mode == .orb && !$0.target.isEmpty }) as [NSView] + (overflow.isHidden ? [] : [overflow]) {
            let o = NSPoint(x: max(r.minX, min(v.frame.minX, r.maxX - v.frame.width)), y: max(r.minY, min(v.frame.minY, r.maxY - v.frame.height)))
            if o != v.frame.origin { v.setFrameOrigin(o) }
        }
    }

    /// How low their arc goes (nil: they are in a column, beside him): over his head, what he draws stops there
    /// (`Bip3D.ceiling`).
    var arcBottom: CGFloat? {
        let a = arc
        return a.isNull ? nil : a.minY
    }
    /// Their arc: the room it takes (null: they are in a column).
    private var arc: NSRect {
        guard gathered else { return .null }
        return order.compactMap { aside.contains($0) ? nil : bubbles[$0]?.target }.filter { !$0.isEmpty }
            .reduce(overflow.isHidden || overflowPlace.isEmpty ? .null : overflowPlace) { $0.union($1) }
    }

    /// How far the column reaches from `anchor` (up, or down when `downward`), bubbles not yet in their
    /// place included: Bip's window grows to hold it all.
    var reach: CGFloat {
        var r: CGFloat = 0
        for b in Array(bubbles.values) + (labelled == nil ? [] : [label!]) where !b.target.isEmpty {
            let f = b.placed ? b.frame.union(b.target) : b.target
            r = max(r, downward ? anchor.y - f.minY : f.maxY - anchor.y)
        }
        if !overflow.isHidden { r = max(r, downward ? anchor.y - overflow.frame.minY : overflow.frame.maxY - anchor.y) }
        return r
    }

    /// Bip's window grew or shrank below the column (a top corner): everything in it moves by `dy` in the
    /// window, and so stays exactly where it was on screen (a button that does not move needs no new delay).
    func shift(_ dy: CGFloat) {
        for v in subviews { v.setFrameOrigin(NSPoint(x: v.frame.minX, y: v.frame.minY + dy)) }
        for b in bubbles.values { b.target.origin.y += dy }
        label?.target.origin.y += dy
        overflowPlace.origin.y += dy
        if let g = glide { glide?.from = g.from.mapValues { NSPoint(x: $0.x, y: $0.y + dy) } }
        anchor.y += dy
    }

    /// The screen is seen again after `Bot.unseen` (while it lasts, `tick` doesn't run: modes, layout and the
    /// buttons' guard all catch up at the next tick). The cards' buttons wait `armDelay` from now.
    func backInView() {
        release()
        for b in bubbles.values { b.rearmInView() }
    }

    /// The pointer is no longer in the column: its rows may fall into place.
    private func release() {
        guard held else { return }
        held = false
        leftAt = nil
        hoveredRow = nil
        zone = []
        places = [:]
        order = sorted
        moving = true
    }

    /// Follows the pointer in and out of the column (`row`: the one it is on).
    private func hold(_ mouse: NSPoint, on row: String?, _ now: Date) {
        let p = NSPoint(x: mouse.x - anchor.x, y: mouse.y - anchor.y)
        if row != nil || (held && zone.contains { $0.contains(p) }) {
            leftAt = nil
            if !held { held = true; growZone() }
        } else if held {
            let since = leftAt ?? now
            leftAt = since
            if now.timeIntervalSince(since) >= Self.leaveDelay { release() }
        }
        hoveredRow = row
    }

    private func growZone() {
        for v in (order.compactMap { bubbles[$0].flatMap { $0.placed ? $0.target : nil } } + (overflow.isHidden ? [] : [overflow.frame])
            + (labelled == nil ? [] : [label!.target])) {
            // With the gaps between the rows.
            let r = v.offsetBy(dx: -anchor.x, dy: -anchor.y).insetBy(dx: -3, dy: -5)
            if !zone.contains(where: { $0.contains(r) }) { zone.append(r) }
        }
    }

    /// Hover, modes and layout. `mouse` is in this view's coordinates.
    /// Returns true when the pointer is over a bubble.
    func tick(mouse: NSPoint) -> Bool {
        let now = Date()
        // A bubble not yet in its place (its first tick, at the column's corner) is under no pointer.
        let onLabel = labelled.flatMap { bubbles[$0] != nil && label!.frame.contains(mouse) ? $0 : nil }
        // Gathered around him, only their discs count: the pointer between them and him is there for him. (A card beside
        // him counts whole.)
        func on(_ f: NSRect, _ margin: CGFloat, disc: Bool) -> Bool {
            disc ? hypot(mouse.x - f.midX, mouse.y - f.midY) <= f.width / 2 + 1 : f.insetBy(dx: -margin, dy: -margin).contains(mouse)
        }
        let hovered = onLabel ?? order.last { id in
            bubbles[id].map { $0.placed && on($0.frame, 3, disc: gathered && !aside.contains(id)) } ?? false
        }
        let onMore = !overflow.isHidden && on(overflow.frame, 0, disc: gathered)
        hold(mouse, on: hovered ?? (onMore ? Self.more : nil), now)
        if let h = hovered, bubbles[h]?.mode == .card { openCard = h }      // the one you read stays open
        var changed = false
        var looks: [String: SessionBubble.Look] = [:]
        for id in order {
            guard let b = bubbles[id] else { continue }
            if b.growsDown != downward { b.growsDown = downward; changed = true }
            looks[id] = wanted(b, over: hovered == id, mouse, now)
        }
        if !column.isEmpty, moving || changed || looks.contains(where: { bubbles[$0.key]?.look != $0.value }) { fit(&looks, hovered) }
        if openLabel(hovered, now) { changed = true }
        for (id, l) in looks {
            guard let b = bubbles[id], b.look != l else { continue }
            b.mode = l.mode
            b.expanded = l.expanded
            b.hoveredOption = l.option
            changed = true
        }
        // The minutes of the working bubbles, looked at once a second, changed once a minute.
        if now.timeIntervalSince(clockAt) >= 1 {
            clockAt = now
            for id in order where bubbles[id]?.tickClock(now) == true { changed = true }
            if labelled != nil, label?.tickClock(now) == true { changed = true }
        }
        if changed || moving {
            if gathered { layoutArc() }
            if !gathered || !aside.isEmpty { layoutColumn() }
            if gathered { placeLabel() }
        }
        let k = glide.map { min(1, (CACurrentMediaTime() - $0.start) / $0.length) } ?? 1
        func off(_ id: String, _ f: NSRect) -> CGPoint {
            guard k < 1, let p = glide?.from[id] else { return .zero }
            let left = 1 - CGFloat(k * k * (3 - 2 * k))             // as he slides
            return CGPoint(x: (p.x - f.midX) * left, y: (p.y - f.midY) * left)
        }
        for (id, b) in bubbles where !b.target.isEmpty {
            // (A card, or a line that opens, is in its place at once: its buttons move once.)
            b.place(off: b.mode == .orb ? off(id, b.target) : .zero)
            b.guardButtons()
        }
        if !overflow.isHidden, glide != nil {
            let o = off(Self.more, overflowPlace)
            overflow.setFrameOrigin(NSPoint(x: overflowPlace.minX + o.x, y: overflowPlace.minY + o.y))
        }
        if labelled != nil { label?.place() }
        if k >= 1 { glide = nil }
        moving = false
        return hovered != nil || onMore
    }

    /// How a bubble shows, the room in the column aside. A card shows its detail (the whole command, the plan,
    /// the questions) once the pointer has been on it, and the description of the option whose button is under
    /// the pointer: its buttons stay put.
    private func wanted(_ b: SessionBubble, over: Bool, _ mouse: NSPoint, _ now: Date) -> SessionBubble.Look {
        let id = b.model.id
        if gathered, !aside.contains(id) { return .init(mode: .orb) }         // its words open past the arc (`openLabel`)
        if b.model.state == .waiting {
            if putAwayCards[id] != nil { return .init(mode: over ? .capsule : .orb) }
            if folded.contains(id) { return .init(mode: .capsule) }
            let open = b.model.detail != nil && (over || (held && b.mode == .card && b.expanded))
            return .init(mode: .card, expanded: open, option: over ? b.noteOption(at: mouse) : nil)
        }
        if over || (b.announceUntil.map { $0 > now } ?? false) { return .init(mode: b.wordy ? .note : .capsule) }
        return .init(mode: held && b.mode == .note && b.wordy ? .note : .orb)
    }

    /// Gathered around him, one line at most is open, past the arc: that of the disc under the pointer (and it stays as
    /// long as the pointer is on it, or on its way there), or else of the session that finished last. True if the
    /// label changed.
    private func openLabel(_ hovered: String?, _ now: Date) -> Bool {
        let discs = order.filter { !aside.contains($0) }        // (a card says it all itself)
        let told = discs.filter { bubbles[$0]?.announceUntil.map { $0 > now } ?? false }
            .max { bubbles[$0]!.announceUntil! < bubbles[$1]!.announceUntil! }
        let on = hovered ?? (held ? labelled : nil)
        guard gathered, let id = on.flatMap({ discs.contains($0) ? $0 : nil }) ?? told, let b = bubbles[id] else {
            return label.map { GlassPill.show($0, false) } ?? false
        }
        let l = label ?? SessionBubble(b.model)
        if label == nil {
            l.onClick = { [weak self] id in self?.clicked(id) }
            addSubview(l)
            label = l
        }
        let was = (l.look, labelled)
        if l.model != b.model { l.apply(b.model) }
        l.mode = b.model.state != .waiting && b.wordy ? .note : .capsule
        GlassPill.show(l, true)
        return was.0 != l.look || was.1 != id
    }

    /// Nothing opens past the edge of the screen: a note then says what it can in one line. Held (a gap, another
    /// card's detail still open), a card or a detail that has no room yet waits until the pointer has left.
    private func fit(_ looks: inout [String: SessionBubble.Look], _ hovered: String?) {
        func full(_ l: [String: SessionBubble.Look]) -> Bool {
            arrange { id in bubbles[id].flatMap { b in l[id].map(b.height) } ?? Self.moreHeight }.reach > room
        }
        guard full(looks) else { return }
        for id in order.reversed() where looks[id]?.mode == .note {
            looks[id]?.mode = .capsule
            if !full(looks) { return }
        }
        guard held else { return }
        for id in order.reversed() where looks[id]?.mode == .card && bubbles[id]?.mode != .card {
            looks[id] = .init(mode: .capsule)
            if !full(looks) { return }
        }
        // With nothing else to fold back, a long detail opens all the same: a column of its own.
        if let h = hovered, let b = bubbles[h], looks[h]?.expanded == true, !b.expanded,
           (places[h]?.y ?? 0) > resting(before: h) || order.contains(where: { $0 != h && looks[$0]?.expanded == true }) {
            looks[h]?.expanded = false
        }
    }

    /// Where the row would start with every card before it at rest and no gap.
    private func resting(before row: String) -> CGFloat {
        column.prefix { $0 != row }.reduce(0) { y, id in
            let open = putAwayCards[id] == nil && !folded.contains(id)
            return y + (open ? cardHeights[id] ?? SessionBubble.orbSize : SessionBubble.orbSize) + Self.gap
        }
    }

    private static let gap: CGFloat = 8, moreHeight: CGFloat = 26

    /// Where each row starts, from the anchor on, given their heights, and how far the last one ends. Held, a row
    /// only ever moves away from Bip, pushed by one that opens; the one under the pointer does not move: what no
    /// longer fits before it goes after it.
    private func arrange(_ height: (String) -> CGFloat) -> (rows: [(id: String, y: CGFloat, step: Int)], reach: CGFloat) {
        var rows: [(id: String, y: CGFloat, step: Int)] = []
        var y: CGFloat = 0
        func start(_ id: String) -> CGFloat { max(y, held ? places[id]?.y ?? 0 : 0) }
        func put(_ id: String) {
            let at = start(id)
            rows.append((id, at, (held ? places[id]?.step : nil) ?? rows.count))
            y = at + height(id) + Self.gap
        }
        let ids = column
        if held, let row = hoveredRow, let limit = places[row]?.y, let k = ids.firstIndex(of: row) {
            var after: [String] = []
            for id in ids[..<k] {
                if start(id) + height(id) + Self.gap <= limit { put(id) } else { after.append(id) }
            }
            put(row)
            for id in after + ids[(k + 1)...] { put(id) }
        } else {
            for id in ids { put(id) }
        }
        return (rows, y - Self.gap)
    }

    /// Around him, as `Perch` says. Nothing moves while the pointer is there: a new session waits for it to leave.
    private func layoutArc() {
        guard let perch else { return }
        if arcDue || !held {
            arcDue = false
            let ids = order.filter { !aside.contains($0) } + (overflow.isHidden ? [] : [Self.more])
            for (id, c) in zip(ids, perch.places(ids.count)) {
                let w = id == Self.more ? overflow.beadWidth : Perch.bead
                let f = NSRect(x: c.x - (w / 2).rounded(), y: c.y - Perch.bead / 2, width: w, height: Perch.bead)
                if let b = bubbles[id] { b.target = f } else { overflowPlace = f; if overflow.frame != f { overflow.frame = f } }
            }
            places = [:]
        }
        if held { growZone() }
    }

    private func placeLabel() {
        guard let perch, let label, let id = labelled, let bead = bubbles[id]?.target else { return }
        let cards = column.compactMap { bubbles[$0]?.target }.reduce(NSRect.null) { $0.union($1) }
        label.target = perch.label(label.wantedSize, for: bead, past: arc, cards: cards)
        if held { growZone() }
    }

    /// Rows from the bottom up (or from the top down), next to Bip, curving slightly in towards his head. Cards alone,
    /// the others over his head: straight, and past their arc if it comes down as low.
    private func layoutColumn() {
        let (rows, _) = arrange { bubbles[$0]?.wantedSize.height ?? Self.moreHeight }
        places = [:]
        let arc = arc, low = !arc.isNull && (!downward || arc.minY < anchor.y)
        let start = !low ? anchor.x : side < 0 ? min(anchor.x, arc.minX - 6) : max(anchor.x, arc.maxX + 6)
        for r in rows {
            let b = bubbles[r.id]
            let s = b?.wantedSize ?? NSSize(width: max(overflowSize.width, 40), height: Self.moreHeight)
            let near = start - side * (gathered ? 0 : min(CGFloat(r.step) * 5, inwardMax))
            let f = NSRect(x: (side < 0 ? near - s.width : near).rounded(),
                           y: (downward ? anchor.y - r.y - s.height : anchor.y + r.y).rounded(), width: s.width, height: s.height)
            if let b { b.target = f } else { overflowPlace = f; if overflow.frame != f { overflow.frame = f } }
            places[r.id] = (r.y, r.step)
        }
        if held { growZone() }
    }

    /// The bubbles and the « +N » as they are, in this view's coordinates.
    var beads: [NSRect] {
        order.compactMap { bubbles[$0].map(\.target) }.filter { !$0.isEmpty } + (overflow.isHidden ? [] : [overflowPlace])
    }

    /// The same, with the line open past the arc: where Bip's words must not go.
    var rows: [NSRect] { beads + (labelled == nil ? [] : [label!.target]) }
}
