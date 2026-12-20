import AppKit

/// One of Claude's questions, as a card asks it.
struct CardQuestion: Equatable {
    let text: String
    let options: [String]
    let notes: [String]         // what each option means (its description, "" if none)
    let several: Bool           // it takes several answers: boxes to tick
}

/// Your answer to it: what you picked, and your own words.
struct CardReply: Equatable {
    var picked: Set<Int> = []
    var typed = ""
    var words: String { String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000)) }

    /// One option or your own words; for a question that takes several, at least one of them.
    func answers(_ q: CardQuestion) -> Bool {
        let n = picked.count + (words.isEmpty ? 0 : 1)
        return picked.allSatisfy(q.options.indices.contains) && (q.several ? n > 0 : n == 1)
    }
}

/// Where you are in Claude's questions, on one card. Nothing goes to Claude before the last one is answered.
struct CardForm {
    let ask: UUID
    var step = 0
    var replies: [CardReply]
    var typing = false          // the field is open, in the place of the options
    var drafts: [Int: String] = [:]     // what you typed and haven't sent: still there when you come back

    init(_ ask: UUID, _ questions: Int) {
        self.ask = ask
        replies = Array(repeating: CardReply(), count: questions)
    }
}

/// Where you type your own answer, over the card. A window of its own, there only while you type: Bip's never takes
/// the keyboard, so no key can ever press Allow. It takes it without bringing Bip forward (your app stays the active
/// one), and once it is gone your app has it back.
final class AnswerField: NSPanel, NSTextViewDelegate {
    /// Just shown (true), about to go (false): Bot keeps it in the same layer as his own window.
    static var onWindow: ((NSWindow, Bool) -> Void)?

    private let box = Box()
    private let text = NSTextView()
    private let hint = NSTextField(labelWithString: "")
    private var shift = false
    var onChange: ((String) -> Void)?
    /// Return.
    var onSend: (() -> Void)?
    /// Escape.
    var onBack: (() -> Void)?
    /// A click in it.
    var onTouch: (() -> Void)?

    init(over host: NSWindow, _ draft: String) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: host.level.rawValue + 1)
        collectionBehavior = host.collectionBehavior
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        text.delegate = self
        text.isRichText = false
        text.allowsUndo = true
        text.drawsBackground = false
        text.font = .systemFont(ofSize: 12)
        text.textColor = .labelColor
        text.textContainerInset = NSSize(width: 4, height: 6)
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.textContainer?.widthTracksTextView = true
        text.string = draft
        text.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))
        text.setAccessibilityLabel(txt.otherAnswer)
        let scroll = NSScrollView(frame: box.bounds.insetBy(dx: 2, dy: 2))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.autoresizingMask = [.width, .height]
        text.frame = scroll.bounds
        scroll.documentView = text
        hint.stringValue = txt.typeAnswer
        hint.font = text.font
        hint.textColor = .placeholderTextColor
        hint.isHidden = !draft.isEmpty
        hint.sizeToFit()
        hint.setFrameOrigin(NSPoint(x: 9, y: box.bounds.maxY - 8 - hint.frame.height))
        hint.autoresizingMask = .minYMargin
        box.addSubview(hint)
        box.addSubview(scroll)
        contentView = box
        initialFirstResponder = text
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func becomeKey() { super.becomeKey(); box.lit = true }
    override func resignKey() { super.resignKey(); box.lit = false }

    func open(_ frame: NSRect) {
        setFrame(frame, display: true)
        orderFrontRegardless()
        Self.onWindow?(self, true)
        makeFirstResponder(text)
        makeKey()
    }

    override func sendEvent(_ event: NSEvent) {
        let click = event.type == .leftMouseDown || event.type == .rightMouseDown
        if click { onTouch?() }
        if event.type == .keyDown { shift = event.modifierFlags.contains(.shift) }
        super.sendEvent(event)
        if click || event.type == .leftMouseUp { onTouch?() }       // the text follows the mouse until it is released
    }

    func textDidChange(_ notification: Notification) {
        hint.isHidden = !text.string.isEmpty
        onChange?(text.string)
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)):
            // With Shift, a new line (Option already does it).
            if shift { text.insertNewlineIgnoringFieldEditor(nil) } else { onSend?() }
        case #selector(cancelOperation(_:)): onBack?()
        case #selector(insertTab(_:)), #selector(insertBacktab(_:)): break
        default: return false
        }
        return true
    }

    /// Bip has no Edit menu, which is where an app gets these from.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let keys = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (event.charactersIgnoringModifiers?.lowercased(), keys) {
        case ("v", .command): text.pasteAsPlainText(nil)
        case ("c", .command): text.copy(nil)
        case ("x", .command): text.cut(nil)
        case ("a", .command): text.selectAll(nil)
        case ("z", .command): text.undoManager?.undo()
        case ("z", [.command, .shift]): text.undoManager?.redo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    /// The field as drawn: a hollow in the card, with the accent color around it while it has the keyboard.
    private final class Box: NSView {
        var lit = false { didSet { if lit != oldValue { needsDisplay = true } } }
        init() { super.init(frame: NSRect(x: 0, y: 0, width: 200, height: 60)) }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func draw(_ dirtyRect: NSRect) {
            let line: CGFloat = lit ? 2 : 1
            let p = NSBezierPath(roundedRect: bounds.insetBy(dx: line / 2, dy: line / 2), xRadius: 8, yRadius: 8)
            p.lineWidth = line
            NSColor.textBackgroundColor.withAlphaComponent(0.72).setFill()
            p.fill()
            (lit ? NSColor.controlAccentColor : .separatorColor).setStroke()
            p.stroke()
        }
    }
}
