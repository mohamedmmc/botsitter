import AppKit

/// Claude Duet, watched from outside. Its tasks run on Anthropic's computers: no hook tells Bip anything. So, when you
/// turn it on (off by default), Bip reads the structure of its window through Accessibility, once a second: a Stop button
/// or a task that says it is working (it works), a task that needs input (it waits for you). He reads; he clicks only when you do, on the
/// answer you picked on his card. Nothing is typed, nothing is kept. Its window closed, there is nothing to read.
final class DuetWatch {
    static let app = "com.anthropic.aibo.macOS"
    static var installed: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil }
    static var allowed: Bool { AXIsProcessTrusted() }
    /// Asks macOS to list Botsitter under Accessibility, with its own alert.
    static func ask() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    /// One element of its window.
    struct Node {
        var role = "", id = "", label = "", value = "", title = ""
        var children: [Node] = []
    }

    /// The question it asks you, with its answers: the buttons of the card in its chat.
    struct Card: Equatable {
        var question: String
        var options: [String]       // as they read, without "Answer: "
    }

    struct Reading: Equatable {
        var card: Card?
        var working = false
        var waiting = false
        var task: String?       // the task that waits, when Duet names it
        var chat = ""           // the window's title: another chat on screen is not the end of this one's work
    }

    /// Duet's words are the only sign of a task, working or waiting (the chat's Stop button has an identifier, a task has
    /// none): English for now.
    private static let needsPrefix = "Needs input, ", answerPrefix = "Answer: ", needs = "Needs input"
    private static let workingPrefix = "Working on it, ", working = "Working"

    static func read(_ window: Node) -> Reading {
        var r = Reading(chat: window.title)
        func walk(_ n: Node) {
            if n.role == "AXButton", n.id == "Stop" { r.working = true }
            if n.role == "AXLink", n.label.hasPrefix(needsPrefix) {
                r.waiting = true
                r.task = r.task ?? String(n.label.dropFirst(needsPrefix.count))
            }
            if n.role == "AXButton", n.label.hasPrefix(answerPrefix) { r.waiting = true }
            // A task's status: in its pane, over the window, and on its link in the chat.
            if n.role == "AXStaticText" || n.role == "AXHeading" {
                if n.value == needs { r.waiting = true }
                if n.value == working { r.working = true }
            }
            if n.role == "AXLink", n.label.hasPrefix(workingPrefix) { r.working = true }
            if r.card == nil { r.card = card(n)?.card }
            n.children.forEach(walk)
        }
        walk(window)
        return r
    }

    static let maxText = 400        // a longer question can't show whole on his card: answered in Duet

    /// The question card, if `n` is one: a heading, then the answers. Its first button, above the heading, closes it
    /// and is not an answer. Nil when it can't show whole, or two answers read the same.
    static func card(_ n: Node) -> (card: Card, buttons: [Int])? {
        guard let h = n.children.firstIndex(where: { $0.role == "AXHeading" }),
              n.children.contains(where: { $0.role == "AXButton" && $0.label.hasPrefix(answerPrefix) }) else { return nil }
        var texts: [String] = [], options: [String] = [], buttons: [Int] = []
        for (i, c) in n.children.enumerated() where i >= h {
            let text = [c.label, c.value, c.title].first { !$0.isEmpty } ?? ""
            if c.role != "AXButton" { if !text.isEmpty { texts.append(text) }; continue }
            options.append(text.hasPrefix(answerPrefix) ? String(text.dropFirst(answerPrefix.count)) : text)
            buttons.append(i)
        }
        let question = texts.joined(separator: "\n")
        guard !question.isEmpty, question.count <= maxText, (1...SessionBubble.maxOptions).contains(options.count),
              Set(options).count == options.count, !options.contains("") else { return nil }
        return (Card(question: question, options: options), buttons)
    }

    /// Your answer, clicked in Duet: its window is read again, and the button pressed only if the same question still
    /// shows. `done(false)`: nothing was pressed.
    func press(_ option: String, of card: Card, done: @escaping (Bool) -> Void) {
        guard Self.allowed, let duet = NSRunningApplication.runningApplications(withBundleIdentifier: Self.app).first else { return done(false) }
        let pid = duet.processIdentifier
        queue.async {
            var target: AXUIElement?
            func find(_ n: Node, _ e: AXUIElement) {
                if target != nil { return }
                let elements = Self.children(e)
                if let found = Self.card(n), found.card == card, let k = card.options.firstIndex(of: option), found.buttons[k] < elements.count {
                    // Asked again of the button itself: its window may have changed since it was read.
                    var v: CFTypeRef?
                    AXUIElementCopyAttributeValue(elements[found.buttons[k]], kAXDescriptionAttribute as CFString, &v)
                    let label = n.children[found.buttons[k]].label
                    if (v as? String ?? "") == label { target = elements[found.buttons[k]] }
                    return
                }
                for (c, ce) in zip(n.children, elements) { find(c, ce) }
            }
            if let (window, element) = Self.window(of: pid) { find(window, element) }
            let pressed = target.map { AXUIElementPerformAction($0, kAXPressAction as CFString) == .success } ?? false
            DispatchQueue.main.async { done(pressed) }
        }
    }

    /// What it shows now; nil: no window to read (closed, or Duet quit).
    var onReading: ((Reading?) -> Void)?
    private var timer: Timer?
    private var reading = false
    private var calm = 0
    private let queue = DispatchQueue(label: "local.bip.duet", qos: .utility)

    var on = false {
        didSet {
            guard on != oldValue else { return }
            timer?.invalidate()
            timer = nil
            calm = 0
            if on { start() } else { onReading?(nil) }
        }
    }

    private func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        timer?.tolerance = 0.2
    }

    private func poll() {
        guard !reading else { return }
        guard Self.allowed, let duet = NSRunningApplication.runningApplications(withBundleIdentifier: Self.app).first else { return feed(nil) }
        reading = true
        let pid = duet.processIdentifier
        queue.async { [weak self] in
            let window = Self.window(of: pid)?.node
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                if self.on { self.feed(window) }
            }
        }
    }

    /// Between two of its steps it may show neither sign for a moment: calm is believed the second time in a row.
    func feed(_ window: Node?) {
        guard let window else { calm = 0; onReading?(nil); return }
        let r = Self.read(window)
        if !r.working && !r.waiting {
            calm += 1
            guard calm >= 2 else { return }
        } else {
            calm = 0
        }
        onReading?(r)
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v)
        return v as? [AXUIElement] ?? []
    }

    private static func window(of pid: pid_t) -> (node: Node, element: AXUIElement)? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)        // a Duet that hangs doesn't hold Bip
        var left = 2000                                  // a long chat is read up to there
        func value(_ e: AXUIElement, _ name: String) -> Any? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
        }
        func node(_ e: AXUIElement, _ depth: Int) -> Node {
            left -= 1
            var n = Node()
            n.role = value(e, kAXRoleAttribute) as? String ?? ""
            n.id = value(e, kAXIdentifierAttribute) as? String ?? ""
            n.label = value(e, kAXDescriptionAttribute) as? String ?? ""
            n.value = value(e, kAXValueAttribute) as? String ?? ""
            n.title = value(e, kAXTitleAttribute) as? String ?? ""
            for child in children(e) where depth < 40 && left > 0 {
                n.children.append(node(child, depth + 1))
            }
            return n
        }
        return (value(app, kAXWindowsAttribute) as? [AXUIElement])?.first.map { (node($0, 0), $0) }
    }
}
