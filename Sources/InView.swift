import AppKit

/// Whether you have a session before your eyes: what it asks is there already, and Bip has nothing to add.
enum InView {
    case no
    /// Its app is in front and you wrote to it last there, but nothing says which session it shows: maybe another tab.
    case maybe
    case yes

    /// `title`: the session's name. `last`: it is the one you wrote to last in its app. `alone`: no other session has that
    /// name.
    static func of(_ title: String?, app: String, last: Bool, alone: Bool) -> InView {
        let guess: InView = last ? .maybe : .no
        guard app == DesktopSession.app, let title, let shown = shownInClaude() else { return guess }
        guard ClaudeLink.clipTitle(plain(shown)) == ClaudeLink.clipTitle(plain(title)) else { return .no }
        return alone ? .yes : guess
    }

    /// The name of the conversation the Claude app shows, which its window's title gives ("Fix login bug — Claude"). Half a
    /// millisecond. Nil: it doesn't say (macOS hides titles without the screen recording permission).
    private static func shownInClaude() -> String? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        // The first that has a title: in full screen, a strip without one lies over the window.
        let title = list.lazy.filter { ($0[kCGWindowOwnerPID as String] as? Int) == Int(pid) && ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap { $0[kCGWindowName as String] as? String }.first { !$0.isEmpty }
        return title.flatMap(name(inTitle:))
    }

    static func name(inTitle t: String) -> String? {
        let end = " — Claude"
        return t.hasSuffix(end) && t.count > end.count ? String(t.dropLast(end.count)) : nil
    }

    /// The app writes the name on one line, its spaces made one.
    private static func plain(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}
