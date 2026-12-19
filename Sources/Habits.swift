import AppKit

/// Bip's slow mood: energy and affection, from 0 to 1, kept from one launch to the next. They only change
/// his choices (what he does next, how soon he sulks), never add an animation. Petting and parties raise
/// them; a long wait or a long hiding lowers them a little, once each; between those, they drift very slowly
/// back to the middle.
struct Mood {
    private(set) var energy: Double
    private(set) var affection: Double
    private var saved: [Double]
    private static let key = "humeur"
    static let neutral = 0.6

    init() {
        // Kept under "mood" before, when it went down minute after minute and ended at its lowest: from the middle.
        UserDefaults.standard.removeObject(forKey: "mood")
        let a = UserDefaults.standard.array(forKey: Self.key) as? [Double] ?? []
        energy = a.count == 2 ? a[0] : Self.neutral
        affection = a.count == 2 ? a[1] : Self.neutral
        saved = [energy, affection]
    }

    mutating func nudge(energy e: Double = 0, affection a: Double = 0) {
        energy = min(1, max(0.05, energy + e))
        affection = min(1, max(0.05, affection + a))
    }

    /// Once a minute: a step back towards the middle (half the way in about 6 hours), then written down
    /// if it moved.
    mutating func minute() {
        nudge(energy: (Self.neutral - energy) * 0.002, affection: (Self.neutral - affection) * 0.002)
        let now = [energy, affection].map { ($0 * 1000).rounded() / 1000 }
        if zip(now, saved).contains(where: { abs($0 - $1) >= 0.005 }) {
            saved = now
            UserDefaults.standard.set(now, forKey: Self.key)
        }
    }

    var state: [String: Any] {
        ["energie": (energy * 100).rounded() / 100, "affection": (affection * 100).rounded() / 100]
    }
}

/// Are you at the Mac? Input with the screen on show says so. A minute without any, or the screen locked, dark
/// or handed to another session, starts your absence, counted from the last input seen, in wall-clock time
/// (`CACurrentMediaTime` stops while the Mac sleeps; your absence does not). A key pressed on the lock screen
/// is not you coming back: only input once the screen is seen again.
struct Presence {
    /// The last input seen with the screen on show.
    private(set) var last: Date
    /// When your absence began (your last input before it); nil while you are here.
    private(set) var awaySince: Date?
    static let awayAfter: TimeInterval = 60

    /// `idle`: seconds since your last input when Bip starts (macOS's own count), so that an absence that began
    /// before a relaunch is counted from your last input, not from the launch.
    init(now: Date = Date(), idle: TimeInterval = 0) { last = now.addingTimeInterval(-(idle.isFinite ? max(0, idle) : 0)) }

    /// `idle`: seconds since your last input; `unseen`: nobody can see the screen. Returns how long you were
    /// away when this is you coming back, nil otherwise.
    mutating func update(idle: TimeInterval, unseen: Bool, now: Date = Date()) -> TimeInterval? {
        if unseen {
            if awaySince == nil { awaySince = last }
            return nil
        }
        if idle < 1 {
            last = now.addingTimeInterval(-idle)
            guard let since = awaySince else { return nil }
            awaySince = nil
            return last.timeIntervalSince(since)
        }
        if awaySince == nil, idle >= Self.awayAfter { awaySince = last }
        return nil
    }
}

/// When you usually start and stop: the first and the last minute you were active each day (a day runs
/// from 4 am to 4 am, so a late night belongs to the evening before), and their median over the last 7
/// days. Until 3 days are known: 7 am and 11 pm.
struct Rhythm {
    /// Day (from 4 am) → [first, last] active minute, counted from 4 am.
    private var days: [String: [Int]]
    private var lastSaved: [Int] = []
    private static let key = "rhythm"
    private static let dayOffset = 4 * 60
    static let minDays = 3
    private static let defaultStart = 7 * 60 - dayOffset       // 7 am
    private static let defaultEnd = 23 * 60 - dayOffset        // 11 pm

    init() {
        days = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: [Int]]) ?? [:]
    }

    private static func split(_ date: Date) -> (day: String, minute: Int) {
        let shifted = date.addingTimeInterval(-Double(dayOffset) * 60)
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: shifted)
        let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        return (day, (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// You are active at `date` (called once a minute at most).
    mutating func active(at date: Date) {
        let (day, m) = Self.split(date)
        var d = days[day] ?? [m, m]
        d[0] = min(d[0], m)
        d[1] = max(d[1], m)
        days[day] = d
        // Written when the day starts, then every 5 minutes of activity at most.
        guard lastSaved.isEmpty || lastSaved[0] != d[0] || d[1] - lastSaved[1] >= 5 || d[1] < lastSaved[1] else { return }
        lastSaved = d
        let keep = Set(days.keys.sorted().suffix(8))
        days = days.filter { keep.contains($0.key) }
        UserDefaults.standard.set(days, forKey: Self.key)
    }

    /// Finished days with at least an hour between the first and last activity, the 7 most recent.
    private var known: [[Int]] {
        let today = Self.split(Date()).day
        return days.filter { $0.key != today && $0.value.count == 2 && $0.value[1] - $0.value[0] >= 60 }
            .sorted { $0.key < $1.key }.suffix(7).map(\.value)
    }

    private static func median(_ v: [Int]) -> Int {
        let s = v.sorted(), n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    var learned: Bool { known.count >= Self.minDays }
    /// Minutes from 4 am.
    private var start: Int { learned ? Self.median(known.map { $0[0] }) : Self.defaultStart }
    private var end: Int { learned ? Self.median(known.map { $0[1] }) : Self.defaultEnd }

    /// `m` (minutes from 4 am) in [a, b), going round midnight if needed.
    private static func within(_ m: Int, _ a: Int, _ b: Int) -> Bool {
        let x = ((m - a) % 1440 + 1440) % 1440, len = ((b - a) % 1440 + 1440) % 1440
        return x < len
    }

    /// Coffee time: from an hour before you usually start to four hours after (6 am to 11 am by default).
    func morning(_ date: Date) -> Bool { Self.within(Self.split(date).minute, start - 60, start + 240) }
    /// Nap time: from when you usually stop until you usually start (11 pm to 7 am by default).
    func night(_ date: Date) -> Bool { !Self.within(Self.split(date).minute, start, end) }
    /// Yawning time: two hours either side of when you usually stop (9 pm to 1 am by default).
    func evening(_ date: Date) -> Bool { Self.within(Self.split(date).minute, end - 120, end + 120) }

    private static func clock(_ m: Int) -> String {
        let t = ((m + dayOffset) % 1440 + 1440) % 1440
        return String(format: "%d h %02d", t / 60, t % 60)
    }

    var state: [String: Any] {
        let k = known.count
        return ["source": learned ? "appris (médiane de \(k) jours)" : "par défaut (\(k) jour(s) connu(s) sur \(Self.minDays) nécessaires)",
                "debut_habituel": Self.clock(start), "fin_habituelle": Self.clock(end),
                "cafe": "\(Self.clock(start - 60)) – \(Self.clock(start + 240))",
                "nuit": "\(Self.clock(end)) – \(Self.clock(start))",
                "soir_baillements": "\(Self.clock(end - 120)) – \(Self.clock(end + 120))",
                "jours": days.keys.sorted().map { d in "\(d) : \(days[d].map { "\(Self.clock($0[0])) → \(Self.clock($0[1]))" } ?? "")" }]
    }
}

/// His corner on each screen, by the screen's own id (it stays the same across unplugging and restarts).
/// His screen unplugged, he goes to the main one; plugged back in, he goes back to his corner on it.
struct ScreenCorners {
    /// Screen id → corner ("haut-gauche", "haut-droite", "bas-gauche", "bas-droite").
    private(set) var corners: [String: String]
    /// The screen he was last put on (by you): his own, even while it is unplugged.
    private(set) var own: String?
    private static let cornersKey = "cornerByScreen", ownKey = "homeScreen"

    init() {
        corners = (UserDefaults.standard.dictionary(forKey: Self.cornersKey) as? [String: String]) ?? [:]
        own = UserDefaults.standard.string(forKey: Self.ownKey)
    }

    static func key(_ s: NSScreen) -> String {
        guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return "?" }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue(),
              let str = CFUUIDCreateString(nil, uuid) as String? else { return "display-\(n)" }
        return str
    }

    static func screen(_ key: String) -> NSScreen? { NSScreen.screens.first { Self.key($0) == key } }

    /// The corner of `s` nearest `p`, by name.
    static func name(of p: CGPoint, on s: NSScreen) -> String {
        let vf = s.visible
        return (p.y < vf.midY ? "bas" : "haut") + (p.x < vf.midX ? "-gauche" : "-droite")
    }

    /// A point deep in that corner of `s`, still on it (to snap from).
    static func point(_ name: String, on s: NSScreen) -> CGPoint {
        let vf = s.visible
        return CGPoint(x: name.hasSuffix("gauche") ? vf.minX : vf.maxX - 1, y: name.hasPrefix("haut") ? vf.maxY - 1 : vf.minY)
    }

    /// You put him in `corner` of screen `key`: that screen is his from now on.
    mutating func set(_ corner: String, on key: String) {
        guard key != "?" else { return }
        if corners[key] != corner {
            corners[key] = corner
            UserDefaults.standard.set(corners, forKey: Self.cornersKey)
        }
        if own != key {
            own = key
            UserDefaults.standard.set(key, forKey: Self.ownKey)
        }
    }

    var state: [String: Any] {
        var d: [String: Any] = [:]
        for (k, c) in corners {
            let s = Self.screen(k)
            d[(s?.localizedName ?? "débranché") + " · " + String(k.prefix(8))] = c + (k == own ? " (son écran)" : "")
        }
        return d
    }
}
