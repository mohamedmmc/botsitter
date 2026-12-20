import AppKit

/// Your plan's usage limits, as Claude Code's own `/usage` tells them.
///
/// Bip never sees your Claude login: he runs the Claude Code installed on this Mac (`claude -p "/usage"`), which
/// asks with its own. No model is called, no token spent, no session kept, none of your hooks run (`--safe-mode`).
/// Only when the menu opens, every 5 minutes at most, and nothing in between. Signed in, `/usage` also reads a week
/// of your sessions to say what used the most: 4 s of CPU for words Bip doesn't show. Kept from reading them, 0.25 s.
/// The Claude app keeps its login to itself: signed in there only, `/usage` has no limits to tell (`signedOut`).
final class ClaudeUsage {
    struct Limit: Equatable {
        enum Kind: Equatable { case session, week, model(String) }
        let kind: Kind
        let percent: Int
        let resets: String?         // Claude's words: "resets Dec 18, 3pm (Europe/Paris)"
    }

    static let shared = ClaudeUsage()
    static let page = URL(string: "https://claude.ai/settings/usage")!
    private static let patience: TimeInterval = 12

    private(set) var limits: [Limit] = []
    private(set) var signedOut = false      // no subscription Claude Code can ask about
    private(set) var readAt: Date?          // the last answer, whatever it said
    private var limitsAt = Date.distantPast
    private var busy = false
    private var waiting: [() -> Void] = []
    var onRead: (() -> Void)?               // each time Claude Code gives them, whoever asked
    /// Not those of half an hour ago.
    var fresh: [Limit] { Date().timeIntervalSince(limitsAt) > 1800 ? [] : limits }

    /// Asks again if the last answer is old: 5 minutes, or 20 s when it had no limits (you may have just signed in).
    /// `done` (main thread) only when one comes in. Figures of half an hour ago are forgotten: they would mislead.
    func refresh(_ done: @escaping () -> Void) {
        if Date().timeIntervalSince(limitsAt) > 1800 { limits = [] }
        if let at = readAt, Date().timeIntervalSince(at) < (limits.isEmpty ? 20 : 300) { return }
        waiting.append(done)
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let words = ClaudeHook.app.claudeProgram().flatMap(Self.ask)
            DispatchQueue.main.async { self.heard(words) }
        }
    }

    private func heard(_ words: String?) {
        busy = false
        readAt = Date()
        if let words {
            let found = Self.parse(words)
            // Signed out, /usage only tells what the session cost. Any other words (a failure): nothing to conclude.
            signedOut = found.isEmpty && words.firstMatch(#"^(Estimated|Total) cost:"#) != nil
            if !found.isEmpty || signedOut { limits = found; limitsAt = Date() }
        }
        let tell = waiting
        waiting = []
        tell.forEach { $0() }
        onRead?()
    }

    /// For off-screen previews: these, without asking anyone.
    func pretend(_ words: String) { limits = Self.parse(words); limitsAt = Date(); readAt = limitsAt }

    /// "Current session: 42% used · resets Dec 18, 3pm (Europe/Paris)", "Current week (all models): 41% used · day 3 of 7
    /// · resets Dec 22 at 5pm (Europe/Paris)", "Current week (Opus): …".
    static func parse(_ words: String) -> [Limit] {
        words.split(separator: "\n").compactMap { line in
            let parts = line.components(separatedBy: " · "), resets = parts.dropFirst().first { $0.hasPrefix("resets ") && $0.count < 70 }
            guard let m = parts[0].firstMatch(#"^Current (session|week \(([^()]{1,40})\)): (\d{1,3})% used$"#), let n = Int(m[3]) else { return nil }
            let kind: Limit.Kind = m[1] == "session" ? .session : m[2] == "all models" ? .week : .model(m[2].replacingOccurrences(of: " only", with: ""))
            return Limit(kind: kind, percent: n, resets: resets)
        }
    }

    /// What `/usage` answers, nil if it doesn't in time.
    private static func ask(_ program: URL) -> String? {
        let p = Process(), out = Pipe(), home = NSHomeDirectory(), mine = ProcessInfo.processInfo.environment
        p.executableURL = program
        p.arguments = ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--safe-mode"]
        let fence = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        if FileManager.default.isExecutableFile(atPath: fence.path) {       // becomes Claude Code: same process
            let config = mine["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: home).appendingPathComponent(".claude")
            let folder = config.appendingPathComponent("projects").path, real = realpath(folder, nil)       // the fence only knows real paths
            defer { free(real) }
            let sessions = real.map { String(cString: $0) } ?? folder
            p.executableURL = fence
            p.arguments = ["-D", "SESSIONS=" + sessions, "-p", #"(version 1)(allow default)(deny file-read* (subpath (param "SESSIONS")))"#, program.path] + p.arguments!
        }
        p.environment = ["HOME": home, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "USER": NSUserName(), "LOGNAME": NSUserName(),
                         "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8", "DISABLE_AUTOUPDATER": "1"]
            .merging(mine.filter { $0.key == "CLAUDE_CONFIG_DIR" }) { a, _ in a }
        let quiet = URL(fileURLWithPath: home).appendingPathComponent(".bip")        // no project of yours
        if FileManager.default.fileExists(atPath: quiet.path) { p.currentDirectoryURL = quiet }
        p.standardInput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.standardOutput = out
        guard (try? p.run()) != nil else { return nil }
        let late = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + patience, execute: late)
        let data = (try? out.fileHandleForReading.readToEnd()) ?? nil
        p.waitUntilExit()
        late.cancel()
        guard p.terminationStatus == 0, let data, data.count < 1 << 20,
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], o["is_error"] as? Bool != true else { return nil }
        return o["result"] as? String
    }
}

/// The limits in words and colors, for the menu and the settings window.
extension ClaudeUsage {
    static func name(_ l: Limit) -> String {
        switch l.kind {
        case .session: return txt.limitSession
        case .week: return txt.limitWeek
        case .model(let n): return txt.limitWeek(n)
        }
    }

    /// Where there is little room: "5 h", "Week", "Opus".
    static func short(_ l: Limit) -> String {
        switch l.kind {
        case .session: return txt.limitSessionShort
        case .week: return txt.limitWeekRing
        case .model(let n): return n
        }
    }

    /// All of them for the menu: "5 h 42 % · Semaine 78 %". With a model's own limit beside them, it is
    /// tightened as far as it has to be: "5 h 42% · Sem. 78% · Fable 12%". Never cut: a figure would go missing.
    static func line(_ limits: [Limit]) -> String {
        func joined(_ week: String) -> String {
            limits.map { l in
                let name: String
                switch l.kind {
                case .session: name = txt.limitSessionShort
                case .week: name = week
                case .model(let n): name = n
                }
                return "\(name) \(share(l.percent))"
            }.joined(separator: " · ")
        }
        let short = joined(txt.limitWeekShort), tight = short.replacingOccurrences(of: #"\s%"#, with: "%", options: .regularExpression)
        return [joined(txt.limitWeek), short].first { MenuKit.fit($0, .menuFont(ofSize: 0)) == $0 } ?? tight
    }

    static func share(_ percent: Int) -> String {
        (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(ClaudeLink.clockLocale))
    }

    static func resets(_ l: Limit) -> String? {
        ClaudeLink.resumeTime([l.resets]).map { txt.limitResets($0.time, day: $0.day) }
    }

    static func color(_ percent: Int) -> NSColor { percent >= 90 ? .systemRed : percent >= 75 ? .systemOrange : .systemGreen }
}
