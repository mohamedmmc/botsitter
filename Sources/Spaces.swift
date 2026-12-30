import AppKit

/// Watches desktop (Space) switches and works out which way the user went.
///
/// The order of the Spaces comes from CGSCopyManagedDisplaySpaces: private, but unchanged for years.
/// It is looked up at run time, so a macOS without it still works: Bip then knows the desktop
/// changed, just not which way. Nothing runs between two switches.
final class SpaceWatcher {
    struct Change {
        /// +1: arrived on the desktop to the right (three fingers swiped left), -1: to the left, nil: unknown.
        let step: Int?
    }

    var onChange: ((Change) -> Void)?
    /// Bip's display, to read the right list when each display has its own Spaces.
    var screenProvider: (() -> NSScreen?)?

    private struct DisplaySpaces {
        var current: Int
        var ids: [Int]
        var fullScreen: [Bool]
    }

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private let copySpaces: (() -> [[String: Any]])?
    private var last: [String: DisplaySpaces] = [:]
    private var observer: NSObjectProtocol?

    private var count = 0
    private var lastAt: Double?
    private var lastSwipe = "aucun changement depuis le lancement"
    private var lastFrom = "", lastTo = ""
    private var lastSource = ""

    init() {
        let h = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        if let a = dlsym(h, "CGSMainConnectionID"), let b = dlsym(h, "CGSCopyManagedDisplaySpaces") {
            let connection = unsafeBitCast(a, to: MainConnection.self)
            let copy = unsafeBitCast(b, to: CopySpaces.self)
            copySpaces = { copy(connection())?.takeRetainedValue() as? [[String: Any]] ?? [] }
        } else {
            copySpaces = nil
        }
    }

    func start() {
        last = snapshot() ?? [:]
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.spaceDidChange()
        }
    }

    /// For `GET /state`.
    var info: [String: Any] {
        var d: [String: Any] = ["sens_swipe": lastSwipe, "changements": count,
                                "api_ordre_des_bureaux": copySpaces == nil ? "absente (repli sans direction)" : "ok"]
        if let at = lastAt { d["il_y_a_s"] = ((CACurrentMediaTime() - at) * 10).rounded() / 10 }
        if !lastFrom.isEmpty { d["depart"] = lastFrom }
        if !lastTo.isEmpty { d["arrivee"] = lastTo }
        if !lastSource.isEmpty { d["source"] = lastSource }
        return d
    }

    // MARK: - Private

    /// Is there a desktop to go to on that side of Bip's screen (step 1: the one on the right)?
    /// nil: can't tell. A swipe towards the end of the row only rubber-bands.
    func hasNeighbour(_ step: Int) -> Bool? {
        guard let snap = snapshot(), let key = displayKey(in: snap), let d = snap[key],
              let i = d.ids.firstIndex(of: d.current) else { return nil }
        return d.ids.indices.contains(i + step)
    }

    /// Is the desktop on Bip's screen a full-screen app's (or two side by side)? nil: can't tell. macOS says so itself:
    /// on a Mac with a notch, such a window stops under it, the very size of one merely enlarged.
    var inFullScreen: Bool? {
        guard let snap = snapshot(), let key = displayKey(in: snap), let d = snap[key], let i = d.ids.firstIndex(of: d.current) else { return nil }
        return d.fullScreen[i]
    }

    /// Mission Control (or App Exposé) on screen: the Dock then shows full-screen windows at level 18.
    static func missionControlShown() -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains {
            ($0[kCGWindowOwnerName as String] as? String) == "Dock" && ($0[kCGWindowLayer as String] as? Int) == 18
        }
    }

    private func spaceDidChange() {
        count += 1
        lastAt = CACurrentMediaTime()
        lastFrom = ""; lastTo = ""
        guard let snap = snapshot(), !snap.isEmpty else {
            report(Change(step: nil), source: "repli : ordre des bureaux illisible")
            return
        }
        defer { last = snap }
        let changed = snap.keys.filter { last[$0]?.current != snap[$0]?.current }
        guard let key = displayKey(in: snap) ?? changed.first, let now = snap[key] else {
            report(Change(step: nil), source: "repli : écran de Bip introuvable")
            return
        }
        guard let before = last[key] else {
            report(Change(step: nil), source: "repli : pas d'état précédent")
            return
        }
        // Each display has its own Spaces and another one switched: Bip's desktop did not move.
        if before.current == now.current {
            lastSwipe = "aucun (un autre écran a changé de bureau)"
            lastSource = "CGSCopyManagedDisplaySpaces"
            return
        }
        let newIndex = now.ids.firstIndex(of: now.current)
        // Look the old Space up in the new list too: the Spaces may have been reordered in Mission Control.
        let oldInNew = now.ids.firstIndex(of: before.current)
        let oldIndex = oldInNew ?? before.ids.firstIndex(of: before.current)
        func describe(_ i: Int?, _ s: DisplaySpaces) -> String {
            guard let i else { return "inconnu" }
            return "\(s.fullScreen[i] ? "app plein écran" : "bureau") \(i + 1)/\(s.ids.count)"
        }
        lastFrom = describe(oldIndex, oldInNew != nil ? now : before)
        lastTo = describe(newIndex, now)
        var step: Int?
        if let n = newIndex, let o = oldIndex, n != o { step = n > o ? 1 : -1 }
        report(Change(step: step), source: step == nil ? "repli : position inconnue" : "CGSCopyManagedDisplaySpaces")
    }

    private func report(_ c: Change, source: String) {
        // Fingers to the left bring in the desktop on the right (and the other way round).
        lastSwipe = c.step.map { $0 > 0 ? "gauche" : "droite" } ?? "inconnu"
        lastSource = source
        onChange?(c)
    }

    private func snapshot() -> [String: DisplaySpaces]? {
        guard let copySpaces else { return nil }
        var out: [String: DisplaySpaces] = [:]
        for d in copySpaces() {
            guard let id = d["Display Identifier"] as? String,
                  let current = (d["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int,
                  let spaces = d["Spaces"] as? [[String: Any]], !spaces.isEmpty else { continue }
            out[id.uppercased()] = DisplaySpaces(current: current,
                                                 ids: spaces.map { $0["ManagedSpaceID"] as? Int ?? -1 },
                                                 fullScreen: spaces.map { ($0["type"] as? Int ?? 0) != 0 })
        }
        return out
    }

    /// "Main" when the displays share their Spaces, otherwise the UUID of Bip's display.
    private func displayKey(in snap: [String: DisplaySpaces]) -> String? {
        if snap.count == 1 { return snap.keys.first }
        if let s = screenProvider?(),
           let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
           let uuid = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue(),
           let str = CFUUIDCreateString(nil, uuid) as String?, snap[str.uppercased()] != nil {
            return str.uppercased()
        }
        return snap["MAIN"] != nil ? "MAIN" : nil
    }
}

/// A window-server space of Bip's own, shown above the desktops and outside them.
///
/// Windows that join every desktop still belong to each one: during a three-finger swipe they leave
/// with the old desktop and only come back once the new one has settled (about a second without Bip).
/// A window in this space is not part of the switch at all, so it stays put on screen while the desktops
/// slide underneath (the way notch apps stay visible). Private SkyLight calls, looked up at run time:
/// without them Bip simply keeps the usual behaviour.
final class FixedSpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Void
    private typealias WindowsSpaces = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias Spaces = @convention(c) (Int32, CFArray) -> Void
    private typealias Destroy = @convention(c) (Int32, UInt64) -> Void
    private typealias SpacesOfWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private let connection: Int32
    private var id: UInt64
    private let level: Int32
    private let create: Create
    private let setLevel: SetLevel
    private let show: Spaces
    private let addWindows: WindowsSpaces
    private let removeWindows: WindowsSpaces
    private let hide: Spaces
    private let destroy: Destroy
    private let spacesOf: SpacesOfWindows?
    private var members = Set<Int>()
    /// How many times a window had to be taken out of the desktops' spaces again (for `GET /state`).
    private(set) var desktopExits = 0
    /// How many times it was made again after the screens changed (see `renew`), and when last (for `GET /state`).
    private(set) var renewals = 0
    private(set) var renewedAt: Date?

    /// `level` orders it among spaces, before the windows' own levels: the desktops are at 0, so anything
    /// above puts Bip over every window (a space of the same level keeps him under its higher windows).
    init?(level: Int32) {
        let h = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        func f(_ name: String) -> UnsafeMutableRawPointer? { dlsym(h, name) }
        guard let c = f("CGSMainConnectionID"), let cr = f("CGSSpaceCreate"), let sl = f("CGSSpaceSetAbsoluteLevel"),
              let a = f("CGSAddWindowsToSpaces"), let r = f("CGSRemoveWindowsFromSpaces"),
              let sh = f("CGSShowSpaces"), let hi = f("CGSHideSpaces"), let d = f("CGSSpaceDestroy") else { return nil }
        connection = unsafeBitCast(c, to: MainConnection.self)()
        create = unsafeBitCast(cr, to: Create.self)
        setLevel = unsafeBitCast(sl, to: SetLevel.self)
        show = unsafeBitCast(sh, to: Spaces.self)
        self.level = level
        // Flag 1: a plain space (other values make Finder draw desktop icons in it).
        id = create(connection, 1, nil)
        guard id != 0 else { return nil }
        addWindows = unsafeBitCast(a, to: WindowsSpaces.self)
        removeWindows = unsafeBitCast(r, to: WindowsSpaces.self)
        hide = unsafeBitCast(hi, to: Spaces.self)
        destroy = unsafeBitCast(d, to: Destroy.self)
        spacesOf = f("CGSCopySpacesForWindows").map { unsafeBitCast($0, to: SpacesOfWindows.self) }
        setLevel(connection, id, level)
        show(connection, [NSNumber(value: id)] as CFArray)
    }

    deinit {
        hide(connection, [NSNumber(value: id)] as CFArray)
        destroy(connection, id)
    }

    /// The screens changed (a cable swapped, a USB display adapter plugged in or out): macOS builds its spaces again,
    /// and this one, made before, could be left on no screen at all. Its windows were then drawn nowhere until Botsitter
    /// started again: Bip gone after a cable was swapped, only the top of his head left on a screen behind a USB adapter.
    /// A new space, made now, takes over the windows: they join it before they leave the old one, never without a space.
    func renew() {
        let new = create(connection, 1, nil)
        guard new != 0 else { return }
        setLevel(connection, new, level)
        show(connection, [NSNumber(value: new)] as CFArray)
        // Only the windows still there (a teleport's window, say, is gone since).
        members.formIntersection(NSApp.windows.map(\.windowNumber))
        let wins = members.map { NSNumber(value: $0) } as CFArray
        if !members.isEmpty {
            addWindows(connection, wins, [NSNumber(value: new)] as CFArray)
            removeWindows(connection, wins, [NSNumber(value: id)] as CFArray)
        }
        hide(connection, [NSNumber(value: id)] as CFArray)
        destroy(connection, id)
        id = new
        renewals += 1
        renewedAt = Date()
        for n in members { leaveDesktops(n) }
    }

    func contains(_ w: NSWindow) -> Bool { members.contains(w.windowNumber) }

    func insert(_ w: NSWindow) {
        guard w.windowNumber > 0, members.insert(w.windowNumber).inserted else { return }
        addWindows(connection, [NSNumber(value: w.windowNumber)] as CFArray, [NSNumber(value: id)] as CFArray)
        leaveDesktops(w)
    }

    /// Only here, not in the desktops' own spaces too. A window that joins every desktop lands back in all
    /// of them whenever it leaves this space (while Bip's menu is open, say), and stays there once back.
    /// There it is drawn with the desktop: Mission Control closing over a full-screen app shrank it into the
    /// app's thumbnail, under the Dock's overlay. One lookup; a removal only when needed.
    func leaveDesktops(_ w: NSWindow) { leaveDesktops(w.windowNumber) }

    private func leaveDesktops(_ number: Int) {
        guard let spacesOf, members.contains(number) else { return }
        let win = [NSNumber(value: number)] as CFArray
        // Mask 7: the current space, the others, the user's (the desktops and full-screen apps).
        let desktops = (spacesOf(connection, 7, win)?.takeRetainedValue() as? [NSNumber] ?? [])
            .filter { $0.uint64Value != id }
        guard !desktops.isEmpty else { return }
        removeWindows(connection, win, desktops as CFArray)
        desktopExits += 1
    }

    func remove(_ w: NSWindow) {
        guard members.remove(w.windowNumber) != nil else { return }
        removeWindows(connection, [NSNumber(value: w.windowNumber)] as CFArray, [NSNumber(value: id)] as CFArray)
    }
}

/// The three-finger swipe between desktops, followed live (the desktop-change notification only comes once
/// the slide is over). A listen-only event tap on the Dock's own gesture events: they only exist while a
/// Dock gesture runs, so it costs nothing the rest of the time and sees no keystrokes.
final class SwipeTracker {
    enum Phase { case began, changed, ended, cancelled }
    /// Sideways: between desktops; progress in screen widths, positive = fingers to the left (the desktop
    /// on the right comes in). velocity: only on .ended, same sign convention.
    var onSwipe: ((Phase, CGFloat, CGFloat) -> Void)?
    /// Up and down: Mission Control and App Exposé; progress negative = fingers up.
    var onVerticalSwipe: ((Phase, CGFloat) -> Void)?
    /// The permission came while Bip runs: the gestures now reach him.
    var onAllowed: (() -> Void)?
    private(set) var running = false
    private(set) var gestures = 0
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var permissionCheck: Timer?

    /// macOS only passes the gesture events to an app allowed to monitor input (Settings › Privacy &
    /// Security › Input Monitoring). Started from a terminal, Bip borrows the terminal's right; opened
    /// like any app, he needs his own, or he only learns of a switch once the slide is over.
    static var allowed: Bool { CGPreflightListenEventAccess() }
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!

    // Private fields of the Dock gesture events (as used by the apps that follow space swipes).
    private static let dockControl: UInt32 = 30
    private static let fHID: UInt32 = 110, fMotion: UInt32 = 123, fProgress: UInt32 = 124
    private static let fVelocity: UInt32 = 129, fPhase: UInt32 = 132
    private static let hidDockSwipe: Int64 = 23

    func start() {
        guard tap == nil else { return }
        if !Self.allowed {
            CGRequestListenEventAccess()    // macOS asks once, then points to Settings
            waitForPermission()
        }
        createTap()
    }

    /// Not allowed yet: a look every 3 s (a tiny call, and only until it is granted), then a fresh tap,
    /// since one made before the grant may stay deaf.
    private func waitForPermission() {
        guard permissionCheck == nil else { return }
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] t in
            guard let self, Self.allowed else { return }
            t.invalidate()
            self.permissionCheck = nil
            self.removeTap()
            self.createTap()
            self.onAllowed?()
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        permissionCheck = t
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil; running = false
    }

    private func createTap() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                eventsOfInterest: CGEventMask(1) << CGEventMask(Self.dockControl),
                                callback: { _, type, event, info in
            if let info { Unmanaged<SwipeTracker>.fromOpaque(info).takeUnretainedValue().handle(type, event) }
            return Unmanaged.passUnretained(event)
        }, userInfo: me)
        guard let tap else { return }
        let s = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes)
        source = s
        CGEvent.tapEnable(tap: tap, enable: true)
        running = true
    }

    private func handle(_ type: CGEventType, _ e: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard type.rawValue == Self.dockControl else { return }
        func int(_ f: UInt32) -> Int64 { e.getIntegerValueField(CGEventField(rawValue: f)!) }
        func num(_ f: UInt32) -> CGFloat { CGFloat(e.getDoubleValueField(CGEventField(rawValue: f)!)) }
        let motion = int(Self.fMotion)      // 1: sideways, 2: up or down
        guard int(Self.fHID) == Self.hidDockSwipe, motion == 1 || motion == 2 else { return }
        let phase: Phase
        switch int(Self.fPhase) {
        case 1: phase = .began; gestures += 1
        case 2: phase = .changed
        case 4: phase = .ended
        case 8: phase = .cancelled
        default: return
        }
        if motion == 2 { onVerticalSwipe?(phase, num(Self.fProgress)); return }
        onSwipe?(phase, num(Self.fProgress), phase == .ended ? num(Self.fVelocity) : 0)
    }
}
