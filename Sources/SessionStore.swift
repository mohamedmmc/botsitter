import Foundation

/// What Bip knows of your Claude Code sessions, kept across his own restarts (`./release.sh`, a crash): their
/// bubbles, a card waiting for you, a finish you haven't seen, how long they've been at it. In
/// ~/.bip/sessions.json, readable by you alone (it holds Claude's questions and summaries).
///
/// A permission request can't come back with its buttons: the hook's connection to the old Bip is gone, and
/// Claude asks in its own window. Such a session comes back waiting for you, without buttons, like a request
/// the hook gave up on: a click on its card opens its window.
enum SessionStore {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".bip/sessions.json")
    static let version = 1

    // MARK: Session ⇄ record

    /// One session as stored: plain JSON values only. Its calls keep their input as is (the card's text and
    /// details come from it); `data(_:)` trims an input too large to be worth keeping.
    static func record(_ s: ClaudeSession) -> [String: Any] {
        var r: [String: Any] = [
            "id": s.id, "project": s.project, "cwd": s.cwd, "state": name(s.state), "activity": s.activity,
            "workStart": s.workStart.timeIntervalSince1970, "lastEvent": s.lastEvent.timeIntervalSince1970,
            "titleRead": NSNumber(value: s.titleRead), "titleScanned": s.titleScanned, "titleFromAgent": s.titleFromAgent,
            "tasks": s.tasks.map { ["id": $0.id, "type": $0.type, "server": $0.isServer, "since": $0.since.timeIntervalSince1970] as [String: Any] },
            "agents": s.agents.mapValues { $0.timeIntervalSince1970 },
            "awaited": s.awaited.map { c -> [String: Any] in
                var a: [String: Any] = ["tool": c.tool, "input": c.input]
                if let id = c.useID { a["useID"] = id }
                if let id = c.agentID { a["agentID"] = id }
                if !c.cwd.isEmpty { a["cwd"] = c.cwd }
                return a
            },
        ]
        func put(_ key: String, _ value: Any?) { if let value { r[key] = value } }
        func put(_ key: String, _ date: Date?) { if let date { r[key] = date.timeIntervalSince1970 } }
        put("question", s.question)
        put("summary", s.summary)
        put("appBundleID", s.appBundleID)
        put("tty", s.tty)
        put("pid", s.pid.map { Int($0) })
        put("pidSince", s.pidSince)
        put("transcript", s.transcript)
        put("title", s.title)
        put("failure", s.failure)
        put("inputWait", s.inputWait.map { $0 == .mcp ? "mcp" : "other" })
        put("agentHeardAt", s.agentHeardAt)
        put("compactingSince", s.compactingSince)
        put("endedAt", s.endedAt)
        put("leftWork", s.leftWork)
        put("doneAt", s.doneAt)
        put("seenFrom", s.seenFrom)
        put("noticedAt", s.noticedAt)
        put("promptedAt", s.promptedAt)
        return r
    }

    /// A stored session back, as Bip left it, but for what can't come back: the requests held on its card (see
    /// above) and what was only kept for a moment (calls just announced, a search under way). Waiting for you,
    /// it stays so until Claude moves on (`restoredWait`). Nil for a record that makes no sense.
    static func session(_ r: [String: Any]) -> ClaudeSession? {
        guard let id = r["id"] as? String, !id.isEmpty, let state = state(r["state"] as? String),
              let workStart = date(r["workStart"]), let lastEvent = date(r["lastEvent"]) else { return nil }
        let s = ClaudeSession(id: id, project: r["project"] as? String ?? "Claude")
        s.cwd = r["cwd"] as? String ?? ""
        s.state = state
        s.activity = r["activity"] as? String ?? ""
        s.question = r["question"] as? String
        s.summary = r["summary"] as? String
        s.workStart = workStart
        s.lastEvent = lastEvent
        s.agentHeardAt = date(r["agentHeardAt"])
        s.appBundleID = r["appBundleID"] as? String
        s.tty = ClaudeEvent.tty((r["tty"] as? String).map { ($0 as NSString).lastPathComponent })
        s.pid = (r["pid"] as? Int).flatMap { $0 > 1 && $0 <= Int(Int32.max) ? Int32($0) : nil }
        s.pidSince = date(r["pidSince"])
        s.transcript = r["transcript"] as? String
        s.title = r["title"] as? String
        s.titleRead = (r["titleRead"] as? NSNumber)?.uint64Value ?? 0
        s.titleScanned = r["titleScanned"] as? Bool ?? false
        s.titleFromAgent = r["titleFromAgent"] as? Bool ?? false
        s.awaited = (r["awaited"] as? [[String: Any]] ?? []).compactMap { a in
            guard let tool = a["tool"] as? String else { return nil }
            return ClaudeSession.Call(tool: tool, input: a["input"] as? [String: Any] ?? [:],
                                      useID: a["useID"] as? String, agentID: a["agentID"] as? String,
                                      cwd: a["cwd"] as? String ?? "")
        }
        switch r["inputWait"] as? String {
        case "mcp": s.inputWait = .mcp
        case "other": s.inputWait = .other
        default: break
        }
        s.failure = r["failure"] as? String
        s.left((r["tasks"] as? [[String: Any]] ?? []).compactMap { t in
            guard let id = t["id"] as? String, let since = date(t["since"]) else { return nil }
            return BackgroundTask(id: id, type: t["type"] as? String ?? "", isServer: t["server"] as? Bool ?? false, since: since)
        })
        s.agents = (r["agents"] as? [String: Any] ?? [:]).compactMapValues { date($0) }
        s.compactingSince = date(r["compactingSince"])
        s.endedAt = date(r["endedAt"])
        s.leftWork = r["leftWork"] as? Bool ?? false
        s.doneAt = date(r["doneAt"])
        s.seenFrom = date(r["seenFrom"])
        s.noticedAt = date(r["noticedAt"])
        s.promptedAt = date(r["promptedAt"])
        s.restoredWait = s.state == .waiting && s.inputWait == nil
        return s
    }

    private static func name(_ s: ClaudeSession.State) -> String {
        switch s {
        case .idle: return "idle"
        case .working: return "working"
        case .waiting: return "waiting"
        case .done: return "done"
        }
    }

    private static func state(_ s: String?) -> ClaudeSession.State? {
        switch s {
        case "idle": return .idle
        case "working": return .working
        case "waiting": return .waiting
        case "done": return .done
        default: return nil
        }
    }

    private static func date(_ v: Any?) -> Date? {
        guard let t = (v as? NSNumber)?.doubleValue, t.isFinite, t > 0 else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    // MARK: File

    /// The file's bytes for these records (made off the main thread). A call's input over 64 KB (a whole file
    /// to write) keeps only its short texts: enough for the card to name what it waits for.
    static func data(_ records: [[String: Any]]) -> Data? {
        let trimmed = records.map { r -> [String: Any] in
            guard let calls = r["awaited"] as? [[String: Any]] else { return r }
            var r = r
            r["awaited"] = calls.map { c -> [String: Any] in
                var c = c
                guard let input = c["input"] as? [String: Any], JSONSerialization.isValidJSONObject(input) else {
                    c["input"] = [String: Any]()
                    return c
                }
                guard let d = try? JSONSerialization.data(withJSONObject: input), d.count > 64 << 10 else { return c }
                c["input"] = input.filter { ($0.value as? String).map { $0.utf8.count <= 4096 } ?? false }
                return c
            }
            return r
        }
        let file: [String: Any] = ["version": version, "sessions": trimmed]
        guard JSONSerialization.isValidJSONObject(file) else { return nil }
        return try? JSONSerialization.data(withJSONObject: file, options: [.sortedKeys])
    }

    static func sessions(_ data: Data) -> [ClaudeSession] {
        guard let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              file["version"] as? Int == version, let list = file["sessions"] as? [[String: Any]] else { return [] }
        return list.compactMap(session)
    }

    static func read(_ url: URL = url) -> Data? {
        try? Data(contentsOf: url)
    }

    /// Replaces the file in one step, readable by you alone from the start: written to a new file created
    /// with those rights, then renamed over the old one.
    @discardableResult
    static func write(_ data: Data, to url: URL = url) -> Bool {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temp = dir.appendingPathComponent(".\(url.lastPathComponent).\(getpid()).tmp")
        unlink(temp.path)
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { return false }
        let written = data.withUnsafeBytes { buf -> Bool in
            var done = 0
            while done < buf.count {
                let n = Darwin.write(fd, buf.baseAddress! + done, buf.count - done)
                if n <= 0 { return false }
                done += n
            }
            return true
        }
        close(fd)
        guard written, rename(temp.path, url.path) == 0 else {
            unlink(temp.path)
            return false
        }
        return true
    }
}
