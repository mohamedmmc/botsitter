import AppKit

extension NSScreen {
    /// `visibleFrame`, remembered (see `ScreenGeometry`).
    var visible: NSRect { ScreenGeometry.visibleFrame(of: self) }
}

/// `NSScreen.visibleFrame` asks the window server every time (about 25 µs), and `NSScreen.screens` makes a new
/// array; Bip reads both several times a tick. Here they are kept, and asked again when the screens change, when
/// the Space changes (a full screen app hides the menu bar) and at least every second (the Dock moved or changed
/// size).
enum ScreenGeometry {
    private static var known: [(frame: NSRect, visible: NSRect)] = []
    private static var list: [(screen: NSScreen, frame: NSRect)] = []
    private static var since: CFTimeInterval = 0
    private static var watching = false
    private static let maxAge: CFTimeInterval = 1

    private static func refresh() {
        if !watching { watch() }
        let now = CACurrentMediaTime()
        if now - since > maxAge { forget(); since = now }
    }

    /// The screen `p` is on, nil if it is on none.
    static func screen(at p: CGPoint) -> NSScreen? {
        refresh()
        if list.isEmpty { list = NSScreen.screens.map { ($0, $0.frame) } }
        return list.first { $0.frame.contains(p) }?.screen
    }

    static func visibleFrame(of s: NSScreen) -> NSRect {
        refresh()
        let f = s.frame
        if let k = known.first(where: { $0.frame == f }) { return k.visible }
        let v = s.visibleFrame
        known.append((f, v))
        return v
    }

    /// Asks the window server again at the next read.
    static func forget() {
        known.removeAll(keepingCapacity: true)
        list.removeAll(keepingCapacity: true)
    }

    private static func watch() {
        watching = true
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { _ in forget() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { _ in forget() }
    }
}
