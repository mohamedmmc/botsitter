import Foundation

/// What a session left running in the background when Claude's turn ended (`background_tasks` of its Stop: a command,
/// a subagent, a watch…). Claude Code wakes Claude up at the end of each one, for a turn that often lasts a second and
/// ends with a Stop of its own: a session is finished only at the Stop that leaves no work behind.
struct BackgroundTask {
    let id: String
    let type: String             // shell, monitor, subagent, workflow… (Claude Code's own words)
    let isServer: Bool           // a command that never ends by itself
    var since: Date              // first Stop that listed it

    init(id: String, type: String, isServer: Bool, since: Date) {
        (self.id, self.type, self.isServer, self.since) = (id, type, isServer, since)
    }

    /// Nil for one that is over, or that Claude Code doesn't name.
    init?(_ j: [String: Any]) {
        guard let id = j["id"] as? String, !id.isEmpty,
              !["completed", "failed", "killed", "stopped"].contains(j["status"] as? String ?? "") else { return nil }
        self.init(id: id, type: j["type"] as? String ?? "", isServer: Self.isServer(j["command"] as? String ?? ""), since: Date())
    }

    var isAgent: Bool { type == "subagent" || type == "local_agent" }

    /// A command or a watch still there an hour later is no longer the session's work but something left open (a
    /// server, a loop waiting for the battery to run low): of 1900 commands measured, 95 % were over in 27 min.
    static let commandLimit: TimeInterval = 3600

    /// The session isn't finished while this runs. A subagent (up to 3 h 25 measured), a workflow… always reports back.
    func isWork(at now: Date) -> Bool {
        guard ["shell", "local_bash", "monitor", "teammate"].contains(type) else { return true }
        return !isServer && now.timeIntervalSince(since) < Self.commandLimit
    }

    /// A development server: known by its command, so the session it was left by is finished at once, not an hour
    /// later. Only the command's last step counts: a server started for the tests that follow is work.
    static func isServer(_ command: String) -> Bool {
        let steps = command.replacingOccurrences(of: "[0-9]*>&[0-9]|&>", with: ">", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: "&;\n"))
        guard let last = steps.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return false }
        return last.range(of: servers, options: .regularExpression) != nil
    }
    private static let servers = "(^|[\\s/])(" + [
        "(npm|pnpm|yarn|bun)( run)? (dev|start|serve|preview)(?![\\w:.-])",
        "(next|nuxt|astro|wrangler|vercel|netlify) dev(?![\\w:.-])",
        "vite( dev| serve| preview)?(?= *($|-|>|\\|))",
        "python[0-9.]* -m http\\.server", "flask run", "manage\\.py runserver", "rails (s|server)(?![\\w:.-])", "uvicorn ", "nodemon ",
        "(server|serveur)[\\w-]*\\.(js|mjs|ts|py|rb|sh)(?![\\w.])",
    ].joined(separator: "|") + ")"
}
