import AppKit
import ScreenCaptureKit

/// What the other windows show on Bip's screen: where there is "content" (text, pictures, buttons) and
/// where there is nothing (a plain white, black or coloured area, or no window at all).
///
/// Built from one screenshot of the windows of every app but Bip, one pixel per point, in grey: a pixel is
/// content when it differs from its right or lower neighbour. Long straight lines (window edges, separators,
/// table borders, indent guides) are not content: only their short pieces (letters, icons, pictures) count.
struct ContentMap {
    let frame: NSRect           // the screen, in Cocoa coordinates (points, y up)
    let visible: NSRect         // its visible frame (no menu bar, no Dock)
    /// The part of the screen captured (the whole of it, or around Bip's corner: see `ContentWatch.area`), on
    /// the screen's grid of cells. Elsewhere counts as empty.
    let region: NSRect
    let width: Int, height: Int // pixels of `region` (one per point)
    /// Content is counted in cells of 4 × 4 points: a summed-area table of (cols + 1) × (rows + 1), rows from
    /// the top (about 370 KB for a laptop screen; per pixel it would take 6 MB).
    static let cell = 4
    private let cols: Int, rows: Int
    private let sat: [UInt32]

    /// Content pixels inside a rect given in screen points (to the nearest cell). Off the screen (or off the
    /// captured region) counts as empty.
    func count(_ r: NSRect) -> Int {
        let c = CGFloat(Self.cell)
        let sx = CGFloat(width) / region.width / c, sy = CGFloat(height) / region.height / c
        func cx(_ v: CGFloat) -> Int { min(cols, max(0, Int(((v - region.minX) * sx).rounded()))) }
        func cy(_ v: CGFloat) -> Int { min(rows, max(0, Int(((region.maxY - v) * sy).rounded()))) }
        let x0 = cx(r.minX), x1 = cx(r.maxX), y0 = cy(r.maxY), y1 = cy(r.minY)
        guard x1 > x0, y1 > y0 else { return 0 }
        let W = cols + 1
        return Int(sat[y1 * W + x1]) - Int(sat[y0 * W + x1]) - Int(sat[y1 * W + x0]) + Int(sat[y0 * W + x0])
    }

    /// Grey-level step that makes a pixel content (out of 255): faint separators and dithering stay below.
    static let step = 16
    /// A straight run at least this long (in points) is a line, not content.
    static let line = 60

    /// Nothing at all in `region` (no window there to capture).
    init(empty region: NSRect, frame: NSRect, visible: NSRect) {
        self.frame = frame
        self.visible = visible
        self.region = region
        width = max(1, Int(region.width.rounded()))
        height = max(1, Int(region.height.rounded()))
        cols = (width + Self.cell - 1) / Self.cell
        rows = (height + Self.cell - 1) / Self.cell
        sat = [UInt32](repeating: 0, count: (cols + 1) * (rows + 1))
    }

    init?(_ img: CGImage, frame: NSRect, visible: NSRect, region: NSRect? = nil) {
        let w = img.width, h = img.height, n = w * h
        guard w > 2, h > 2 else { return nil }
        self.frame = frame
        self.visible = visible
        self.region = region ?? frame
        width = w
        height = h
        cols = (w + Self.cell - 1) / Self.cell
        rows = (h + Self.cell - 1) / Self.cell
        // One page-backed buffer, handed straight back to the system afterwards (a big malloc'd one is kept
        // in the allocator's cache: each look would leave megabytes behind).
        guard let raw = mmap(nil, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0), raw != MAP_FAILED else { return nil }
        defer { munmap(raw, n) }
        let m = raw.assumingMemoryBound(to: UInt8.self)
        // Grey, top row first. Areas no window covers come out black, like an empty dark area.
        do {
            guard let ctx = CGContext(data: raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return nil }
            ctx.interpolationQuality = .none
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }

        // In place, left to right and top to bottom (each pixel only needs its right and lower neighbours,
        // still grey): bit 1, a step sideways (vertical strokes); bit 2, a step downwards (horizontal strokes).
        let T = Self.step, L = Self.line
        for y in 0..<h {
            let r = y * w
            for x in 0..<w {
                let v = Int(m[r + x])
                var bits: UInt8 = 0
                if x < w - 1, abs(Int(m[r + x + 1]) - v) >= T { bits |= 1 }
                if y < h - 1, abs(Int(m[r + w + x]) - v) >= T { bits |= 2 }
                m[r + x] = bits
            }
        }
        // Horizontal lines: long runs of downward steps along a row.
        for y in 0..<h {
            let r = y * w
            var start = 0, run = 0
            for x in 0...w {
                if x < w, m[r + x] & 2 != 0 {
                    if run == 0 { start = x }
                    run += 1
                } else {
                    if run >= L { for i in start..<(start + run) { m[r + i] &= ~2 } }
                    run = 0
                }
            }
        }
        // Vertical lines: long runs of sideways steps down a column (one counter per column, row by row).
        var runs = [Int32](repeating: 0, count: w)
        for y in 0...h {
            for x in 0..<w {
                if y < h, m[y * w + x] & 1 != 0 {
                    runs[x] += 1
                } else {
                    let k = Int(runs[x])
                    if k >= L { for yy in (y - k)..<y { m[yy * w + x] &= ~1 } }
                    runs[x] = 0
                }
            }
        }

        // Content pixels per cell, then summed: each entry adds the cell to the sums above and to the left.
        let nc = cols, nr = rows, W = nc + 1, c = Self.cell
        var table = [UInt32](repeating: 0, count: W * (nr + 1))
        table.withUnsafeMutableBufferPointer { s in
            for y in 0..<h {
                let r = y * w, row = (y / c + 1) * W + 1
                for x in 0..<w where m[r + x] != 0 { s[row + x / c] += 1 }
            }
            for cy in 1...nr {
                for cx in 1...nc {
                    let i = cy * W + cx
                    s[i] = s[i] &+ s[i - 1] &+ s[i - W] &- s[i - W - 1]
                }
            }
        }
        sat = table
    }
}

/// Tells Bip when what lies under him may have changed (another app, another window or page in front),
/// and takes the screenshot when he wants to look. Nothing runs between two window switches.
final class ContentWatch {
    /// Something new may be under Bip (the reason, for `GET /state`).
    var onChange: ((String) -> Void)?
    /// Something scrolled where Bip may be covered (at most every 0.1 s while it lasts): what lies under him
    /// may have moved.
    var onScroll: (() -> Void)?
    /// What Bip's next look needs, in screen points (Cocoa, y up): around his corner, as far as he may move or
    /// hide there. Only that part of the screen is captured, and scrolls in windows away from it are ignored.
    /// Nil: the whole screen.
    var area: (() -> NSRect?)?
    /// When the last scroll event came (momentum included).
    private(set) var lastScroll: Double = 0
    private var lastScrollReport: Double = 0
    /// The scroll going on: where the pointer was when it was judged, and whether it may move what is under
    /// Bip (nil: not known yet).
    private var scrollAt = CGPoint(x: -1e9, y: -1e9)
    private var scrollNear: Bool?
    /// Scrolls seen, and those that led to a look.
    private(set) var scrolls = 0, scrollsNear = 0
    /// Whether scrolls are listened to: only while a look under Bip may follow (see `Bot.updateScrollWatch`).
    /// Each scroll event wakes him, 60 to 120 times a second while a page glides.
    var listening = false {
        didSet {
            guard listening != oldValue, let scrollTap else { return }
            CGEvent.tapEnable(tap: scrollTap, enable: listening)
        }
    }
    private var scrollTap: CFMachPort?
    private var scrollSource: CFRunLoopSource?
    private(set) var busy = false
    private(set) var scans = 0
    /// Capturing a part of the screen gave one pixel per point (else: the whole screen, as before).
    private var regionWorks = true
    private var observer: NSObjectProtocol?
    private var front: FrontWindow?
    private var frontCheckPending = false
    private let queue = DispatchQueue(label: "bip.content", qos: .utility)

    struct FrontWindow: Equatable { let id: Int; let title: String }

    /// Screenshots need Settings › Privacy & Security › Screen & System Audio Recording.
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }
    static func request() { CGRequestScreenCaptureAccess() }
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
    static var supported: Bool { if #available(macOS 14.0, *) { return true } else { return false } }

    func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let self, app?.processIdentifier != getpid() else { return }
            self.onChange?("app")
            // The front window is noted by Bot's look at the window list a moment later (`frontState`): one
            // read of the list per switch, not two.
        }
        watchScrolls()
    }

    /// A listen-only tap on scroll events (Settings › Input Monitoring, like the swipes): it only notes the
    /// time, so a scroll costs next to nothing. Made again once the permission comes (a tap made before
    /// may stay deaf).
    func watchScrolls() {
        if let t = scrollTap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        if let s = scrollSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        scrollTap = nil
        scrollSource = nil
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: CGEventMask(1) << CGEventMask(CGEventType.scrollWheel.rawValue),
                                          callback: { _, type, event, info in
            if let info { Unmanaged<ContentWatch>.fromOpaque(info).takeUnretainedValue().scrolled(type, event.location) }
            return Unmanaged.passUnretained(event)
        }, userInfo: me) else { return }
        let s = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: listening)
        scrollTap = tap
        scrollSource = s
    }

    /// `p`: the pointer, in global display coordinates (y down from the top of the main screen).
    private func scrolled(_ type: CGEventType, _ p: CGPoint) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if listening, let scrollTap { CGEvent.tapEnable(tap: scrollTap, enable: true) }
            return
        }
        let now = CACurrentMediaTime()
        // A new scroll, or the pointer moved on: is it in a window that reaches Bip's corner?
        if now - lastScroll > 0.5 || hypot(p.x - scrollAt.x, p.y - scrollAt.y) > 40 {
            scrollAt = p
            judgeScroll(p)
        }
        lastScroll = now
        if scrollNear == true, now - lastScrollReport > 0.1 {
            lastScrollReport = now
            onScroll?()
        }
    }

    /// Whether the scroll at `p` may move what is under Bip: with the pointer near his corner, yes; else only
    /// if the window under the pointer reaches it (one look at the window list, off the main thread).
    private func judgeScroll(_ p: CGPoint) {
        scrolls += 1
        guard let a = area?(), let top = NSScreen.screens.first?.frame.maxY else { near(true); return }
        let g = CGRect(x: a.minX, y: top - a.maxY, width: a.width, height: a.height)     // y down, like `p`
        if g.insetBy(dx: -40, dy: -40).contains(p) { near(true); return }
        scrollNear = nil
        let me = Int(getpid())
        queue.async { [weak self] in
            let w = Self.window(at: p, notOf: me)
            DispatchQueue.main.async {
                guard let self, self.scrollAt == p else { return }       // judged again since
                self.near(w?.intersects(g) ?? false)
                if self.scrollNear == true { self.lastScrollReport = CACurrentMediaTime(); self.onScroll?() }
            }
        }
    }

    private func near(_ n: Bool) {
        scrollNear = n
        if n { scrollsNear += 1 }
    }

    /// The frame (global display coordinates) of the front window at `p`, Bip's own aside: the one scrolled.
    private static func window(at p: CGPoint, notOf pid: Int) -> CGRect? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let menuBar = Int(CGWindowLevelForKey(.mainMenuWindow))
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer >= 0, layer < menuBar,
                  (w[kCGWindowOwnerPID as String] as? Int) != pid, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: d as CFDictionary), r.contains(p) else { continue }
            return r
        }
        return nil
    }

    /// After a click elsewhere: another window of the same app may have come forward, or another page
    /// (its title changed). One look at the window list, off the main thread.
    func clicked() { checkFront(report: true) }

    private func checkFront(report: Bool) {
        guard !frontCheckPending else { return }
        frontCheckPending = true
        queue.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            let f = Self.frontWindow()
            DispatchQueue.main.async {
                guard let self else { return }
                self.frontCheckPending = false
                let changed = f != nil && self.front != nil && f != self.front
                self.front = f
                if report, changed { self.onChange?("fenêtre au premier plan") }
            }
        }
    }

    /// After a switch of app or desktop, from Bot's single look at the window list.
    func noteFront(_ f: FrontWindow?) { if f != nil { front = f } }

    /// One read of the window list for an app switch: the frontmost ordinary window of another app (to tell a
    /// new window or page later, see `clicked`), and whether a window of `pid` fills a whole screen.
    static func frontState(_ pid: pid_t) -> (front: FrontWindow?, fillsScreen: Bool) {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = Int(getpid())
        var front: FrontWindow?, fills = false
        if let w = list.first(where: { ($0[kCGWindowLayer as String] as? Int) == 0 && ($0[kCGWindowOwnerPID as String] as? Int) != me }) {
            front = FrontWindow(id: w[kCGWindowNumber as String] as? Int ?? 0, title: w[kCGWindowName as String] as? String ?? "")
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        if CGGetActiveDisplayList(16, &ids, &n) == .success {
            let screens = ids.prefix(Int(n)).map { CGDisplayBounds($0) }
            // Any of its windows: the first may be a strip of its own over the large one (a toolbar).
            fills = list.contains { w in
                guard (w[kCGWindowOwnerPID as String] as? Int) == Int(pid), (w[kCGWindowLayer as String] as? Int) == 0,
                      let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { return false }
                return screens.contains { abs($0.minX - r.minX) < 1 && abs($0.minY - r.minY) < 1 && abs($0.width - r.width) < 1 && abs($0.height - r.height) < 1 }
            }
        }
        return (front, fills)
    }

    /// The frontmost ordinary window of another app (its title needs the screen recording permission).
    private static func frontWindow() -> FrontWindow? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = Int(getpid())
        for w in list where (w[kCGWindowLayer as String] as? Int) == 0 && (w[kCGWindowOwnerPID as String] as? Int) != me {
            return FrontWindow(id: w[kCGWindowNumber as String] as? Int ?? 0, title: w[kCGWindowName as String] as? String ?? "")
        }
        return nil
    }

    /// The part of `frame` to capture for `area`: with room for the long lines that reach into it (so they are
    /// told from content as on the whole screen), on the screen's grid of cells (so cells are counted alike).
    static func region(_ area: NSRect?, in frame: NSRect) -> NSRect {
        guard let area else { return frame }
        let m = CGFloat(ContentMap.line + ContentMap.cell), c = CGFloat(ContentMap.cell)
        let a = area.insetBy(dx: -m, dy: -m).intersection(frame)
        guard !a.isNull, a.width > 2 * c, a.height > 2 * c else { return frame }
        let x0 = frame.minX + ((a.minX - frame.minX) / c).rounded(.down) * c
        let x1 = min(frame.maxX, frame.minX + ((a.maxX - frame.minX) / c).rounded(.up) * c)
        let y1 = frame.maxY - ((frame.maxY - a.maxY) / c).rounded(.down) * c
        let y0 = max(frame.minY, frame.maxY - ((frame.maxY - a.minY) / c).rounded(.up) * c)
        return NSRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// One screenshot of `screen` (of `area` on it) without Bip's own windows, turned into a content map off
    /// the main thread. The answer comes back on the main thread, with timings for `GET /state`. `under`: Bip's
    /// window level when he lives on the desktop, under the windows: only what is under him then (the desktop
    /// icons), since he covers nothing else.
    func scan(_ screen: NSScreen, under: Int? = nil, _ done: @escaping (ContentMap?, [String: Any]) -> Void) {
        guard #available(macOS 14.0, *) else { done(nil, ["erreur": "macOS 14 minimum"]); return }
        guard !busy else { return }
        busy = true
        scans += 1
        let t0 = CACurrentMediaTime()
        let frame = screen.frame, visible = screen.visible
        let region = regionWorks ? Self.region(area?(), in: frame) : frame
        let top = NSScreen.screens.first?.frame.maxY ?? frame.maxY
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        let me = getpid()
        func finish(_ map: ContentMap?, _ info: [String: Any]) {
            DispatchQueue.main.async {
                self.busy = false
                done(map, info)
            }
        }
        func ms(_ a: Double, _ b: Double) -> Int { Int(((b - a) * 1000).rounded()) }
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
            guard let content, let display = content.displays.first(where: { $0.displayID == displayID }) else {
                finish(nil, ["erreur": error?.localizedDescription ?? "écran introuvable"])
                return
            }
            let t1 = CACurrentMediaTime()
            // Every window from the desktop icons up that reaches the region, except Bip's own (and the
            // wallpaper, below them); on the desktop, only those under him. Global display coordinates: y down
            // from the top of the main screen.
            let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
            let g = CGRect(x: region.minX, y: top - region.maxY, width: region.width, height: region.height)
            let windows = content.windows.filter {
                $0.windowLayer >= iconLevel && $0.windowLayer < (under ?? .max)
                    && $0.owningApplication?.processID != me && $0.frame.intersects(g)
            }
            // No window there (on the desktop, no icon under him): nothing to capture, nothing under him.
            if windows.isEmpty {
                finish(ContentMap(empty: region, frame: frame, visible: visible),
                       ["fenetres": 0, "liste_ms": ms(t0, t1), "zone": region == frame ? "écran entier" : "son coin"])
                return
            }
            let filter = SCContentFilter(display: display, including: windows)
            func capture(_ r: NSRect) {
                let config = SCStreamConfiguration()
                if r != frame {     // in the display's own points, from its top left
                    config.sourceRect = CGRect(x: r.minX - frame.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
                }
                let w = max(1, Int(r.width.rounded())), h = max(1, Int(r.height.rounded()))
                config.width = w
                config.height = h
                config.showsCursor = false
                config.pixelFormat = kCVPixelFormatType_32BGRA
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { img, error in
                    guard let img else {
                        finish(nil, ["erreur": error?.localizedDescription ?? "capture vide"])
                        return
                    }
                    // Not one pixel per point: the cells would not be the same. The whole screen, from now on.
                    if r != frame, img.width != w || img.height != h {
                        DispatchQueue.main.async { self.regionWorks = false }
                        capture(frame)
                        return
                    }
                    let t2 = CACurrentMediaTime()
                    let map = ContentMap(img, frame: frame, visible: visible, region: r)
                    let t3 = CACurrentMediaTime()
                    finish(map, ["fenetres": windows.count, "liste_ms": ms(t0, t1), "capture_ms": ms(t1, t2),
                                 "analyse_ms": ms(t2, t3), "image": "\(img.width)×\(img.height)",
                                 "zone": r == frame ? "écran entier" : "son coin"])
                }
            }
            capture(region)
        }
    }
}
