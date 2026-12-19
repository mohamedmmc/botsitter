import AppKit
import IOKit.pwr_mgt

/// Tells whether a video is playing full screen on Bip's screen, from two things macOS says by itself (no permission
/// to ask for):
/// - a player keeps the display awake while it plays, and lets go as soon as it pauses: browsers ("Video Wake Lock",
///   WebKit's media playback), VLC and the players made with AVKit all do;
/// - its window covers the screen, without a toolbar of its own across the top: a browser in full screen with a small
///   video in a page has one, and the page is not the video.
///
/// Looked at once a second, and only while an app is in full screen (`active`): 0.2 ms, and the list of windows only
/// if something keeps the display awake. Nothing runs otherwise. (macOS has a notice for this; it never came.)
final class VideoWatch {
    /// A full-screen video starts (true), or is over (false): stopped for `holdOff`, or no longer in full screen.
    var onChange: ((Bool) -> Void)?
    var screen: (() -> NSScreen?)?
    private(set) var playing = false
    /// What the last look found, for `GET /state`.
    private(set) var found = "aucune app en plein écran"
    /// An app is in full screen (set by Bot): worth looking.
    var active = false {
        didSet {
            guard active != oldValue else { return }
            timer?.invalidate()
            timer = nil
            ticket += 1
            if active {
                let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
                t.tolerance = 0.2
                RunLoop.main.add(t, forMode: .common)
                timer = t
                look()
            } else {
                found = "aucune app en plein écran"
                set(false)
            }
        }
    }
    /// A pause this long and Bip is back. Shorter (another episode, a jump in the film), he stays away.
    private static let holdOff: Double = 3
    private var timer: Timer?
    private var ticket = 0
    private var lastSeen: Double = 0
    private let queue = DispatchQueue(label: "bip.video", qos: .utility)

    private func look() {
        guard let s = screen?() else { return }
        let top = NSScreen.screens.first?.frame.maxY ?? s.frame.maxY, f = s.frame
        let area = CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)      // y down, like the windows
        let bar = f.maxY - s.visibleFrame.maxY, asked = ticket
        queue.async { [weak self] in
            let (video, why) = Self.look(area, menuBar: bar)
            DispatchQueue.main.async {
                guard let self, self.ticket == asked else { return }
                let now = CACurrentMediaTime()
                self.found = why
                if video { self.lastSeen = now }
                if video { self.set(true) } else if now - self.lastSeen >= Self.holdOff { self.set(false) }
            }
        }
    }

    private func set(_ on: Bool) {
        guard on != playing else { return }
        playing = on
        onChange?(on)
    }

    // MARK: - One look

    /// Claude's own app: a small video in its browser, full screen with no toolbar, is no film.
    private static let never: Set<String> = ["com.anthropic.claudefordesktop"]
    /// Held for something else than a video: an Electron app's own "keep awake", a web page's wake lock.
    private static let notVideo: Set<String> = ["Electron", "Blink Wake Lock"]

    private static func look(_ area: CGRect, menuBar: CGFloat) -> (Bool, String) {
        let awake = keepingAwake()
        guard !awake.isEmpty else { return (false, "aucune vidéo en lecture") }
        guard let (pid, toolbar) = covering(area, menuBar: menuBar, windows()) else { return (false, "lecture, mais pas en plein écran") }
        let app = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "pid \(pid)"
        guard !never.contains(app) else { return (false, "lecture dans l'app Claude : ignorée") }
        guard awake.contains(where: { $0 == pid || (bundle($0) != nil && bundle($0) == bundle(pid)) }) else {
            return (false, "lecture dans une autre app que celle en plein écran (\(app))")
        }
        guard !toolbar else { return (false, "lecture dans une page, barre d'outils visible (\(app))") }
        return (true, "vidéo en plein écran (\(app))")
    }

    /// The processes that keep the display awake for a video.
    private static func keepingAwake() -> [pid_t] {
        var ref: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&ref) == kIOReturnSuccess,
              let all = ref?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        return all.compactMap { pid, list in
            list.contains { a in
                guard let type = a[kIOPMAssertionTypeKey] as? String, let name = a[kIOPMAssertionNameKey] as? String else { return false }
                return (type == "PreventUserIdleDisplaySleep" || type == "NoDisplaySleepAssertion")
                    && (a[kIOPMAssertionLevelKey] as? Int ?? 0) != 0 && !notVideo.contains(name)
            } ? pid.int32Value : nil
        }
    }

    /// The apps' windows on the screens, front to back (not Bip's, nor the see-through ones).
    private static func windows() -> [(pid: pid_t, frame: CGRect)] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? Int, pid != Int(getpid()),
                  let layer = w[kCGWindowLayer as String] as? Int, layer >= 0, layer < Int(CGWindowLevelForKey(.mainMenuWindow)),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { return nil }
            return (pid_t(pid), r)
        }
    }

    /// The app whose window covers `area` with nothing as large in front of it, and whether it shows a toolbar of its
    /// own across the top. The strip under the notch, where no window goes, does not count.
    private static func covering(_ area: CGRect, menuBar: CGFloat, _ windows: [(pid: pid_t, frame: CGRect)]) -> (pid: pid_t, toolbar: Bool)? {
        func wide(_ r: CGRect) -> Bool { abs(r.minX - area.minX) < 3 && abs(r.width - area.width) < 3 }
        guard let front = windows.first(where: { wide($0.frame) && $0.frame.height > area.height * 0.5 }),
              front.frame.minY <= area.minY + menuBar + 3, front.frame.maxY >= area.maxY - 3 else { return nil }
        let toolbar = windows.contains {
            $0.pid == front.pid && wide($0.frame) && $0.frame.height < 200 && $0.frame.intersection(area).height > 12
                && $0.frame.minY < area.minY + 130
        }
        return (front.pid, toolbar)
    }

    /// The app a process belongs to (a browser's helpers, say): the path of its outermost bundle.
    private static func bundle(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        return path.range(of: ".app/").map { String(path[..<$0.lowerBound]) }
    }
}

/// All that shows over a full-screen video when Claude waits for you: a small red "?" at the edge of the screen, with
/// no card and no sound. A click brings Bip and the card.
final class VideoMark: NSPanel {
    var onClick: (() -> Void)?
    private static let size: CGFloat = 24

    private final class Disc: NSView {
        var onClick: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() } }
        override func draw(_ dirtyRect: NSRect) {
            let r = bounds.insetBy(dx: 1, dy: 1), disc = NSBezierPath(ovalIn: r)
            NSColor.systemRed.setFill()
            disc.fill()
            NSColor(white: 1, alpha: 0.35).setStroke()
            disc.stroke()
            let s = NSAttributedString(string: "?", attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .bold), .foregroundColor: NSColor.white])
            let z = s.size()
            s.draw(at: NSPoint(x: bounds.midX - z.width / 2, y: bounds.midY - z.height / 2))
        }
    }

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        alphaValue = 0.9
        let disc = Disc()
        disc.onClick = { [weak self] in self?.onClick?() }
        disc.setAccessibilityElement(true)
        disc.setAccessibilityRole(.button)
        disc.setAccessibilityLabel(txt.waitingForAnswer)
        contentView = disc
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Against the side of the screen nearest his corner, well away from the top and the bottom: a player's own
    /// buttons are there.
    func show(near corner: CGPoint, on screen: NSScreen) {
        let f = screen.frame, s = Self.size
        let x = corner.x < f.midX ? f.minX + 10 : f.maxX - 10 - s
        let y = corner.y < f.midY ? f.minY + 140 : f.maxY - 140 - s
        setFrameOrigin(NSPoint(x: x, y: y))
        if !isVisible { orderFrontRegardless() }
    }
}
