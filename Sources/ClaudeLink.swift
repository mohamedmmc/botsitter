import AppKit
import CryptoKit
import Network

/// One Claude Code hook event, as sent by hooks/bip-hook.sh.
struct ClaudeEvent {
    let name: String
    let session: String
    let cwd: String
    let transcript: String?
    let toolName: String?
    let toolInput: [String: Any]
    /// PreToolUse, PostToolUse, PostToolUseFailure: the call's id (a permission request has none).
    let toolUseID: String?
    let message: String?
    let notificationType: String?
    let source: String?
    let appBundleID: String?
    /// Set when the event fires inside a subagent; on SubagentStart and SubagentStop, that subagent.
    let agentID: String?
    /// Stop: Claude's final text. StopFailure: the error as Claude Code shows it.
    let lastMessage: String?
    /// StopFailure: why the turn ended (rate_limit, server_error, billing_error…), and the API's own words.
    let error: String?
    let errorDetails: String?
    /// Stop, SubagentStop: the session's tasks still running in the background (shells, subagents…); nil when Claude
    /// Code doesn't list them (an older one).
    let backgroundTasks: [BackgroundTask]?
    /// SessionStart, UserPromptSubmit: the session's name, when it has one.
    let sessionTitle: String?
    /// Stop: Claude had already been sent back to work once by a Stop hook of yours.
    let stopHookActive: Bool
    /// Elicitation: the MCP server that asks you something, and whether it wants a page opened rather than a form filled.
    let mcpServer: String?
    let opensPage: Bool
    /// Nobody in front of the session (`claude -p`, a program of the Agent SDK): the hook says so.
    let attended: Bool
    /// PermissionRequest: the rules Claude's own "don't ask again" would add (see `AlwaysAllow`).
    let suggestions: [[String: Any]]
    /// The Claude Code process behind the session (`CLAUDE_PID`, Claude Code 2.1.214 and later).
    let pid: Int32?
    /// The terminal the Claude process runs in ("/dev/ttys003"), sent along by an older `bip-hook.sh tty` (the
    /// current one sends it on its own, just after the event: see `EventServer.onTTY`).
    let tty: String?

    var project: String { cwd.isEmpty ? "Claude" : (cwd as NSString).lastPathComponent }

    init?(json j: [String: Any], headers h: [String: String]) {
        guard let name = j["hook_event_name"] as? String else { return nil }
        self.name = name
        session = j["session_id"] as? String ?? "?"
        cwd = j["cwd"] as? String ?? ""
        transcript = j["transcript_path"] as? String
        toolName = j["tool_name"] as? String
        toolInput = j["tool_input"] as? [String: Any] ?? [:]
        toolUseID = (j["tool_use_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        message = j["message"] as? String
        notificationType = j["notification_type"] as? String
        source = j["source"] as? String
        let app = h["x-bip-app"] ?? ""
        appBundleID = app.isEmpty ? nil : app
        agentID = (j["agent_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        lastMessage = j["last_assistant_message"] as? String
        error = j["error"] as? String
        errorDetails = j["error_details"] as? String
        backgroundTasks = (j["background_tasks"] as? [[String: Any]])?.compactMap(BackgroundTask.init)
        sessionTitle = (j["session_title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        stopHookActive = j["stop_hook_active"] as? Bool ?? false
        mcpServer = j["mcp_server_name"] as? String
        opensPage = j["mode"] as? String == "url"
        attended = h["x-bip-attended"] != "0"
        suggestions = j["permission_suggestions"] as? [[String: Any]] ?? []
        tty = Self.tty(h["x-bip-tty"])
        pid = Int32(h["x-bip-pid"] ?? "").flatMap { $0 > 1 ? $0 : nil }
    }

    /// "/dev/ttys003" for a terminal's name as `ps` gives it ("ttys003"); nil for anything else.
    static func tty(_ name: String?) -> String? {
        guard let t = name, t.range(of: "^ttys[0-9]{1,4}$", options: .regularExpression) != nil else { return nil }
        return "/dev/" + t
    }
}

/// A permission request that `bip-hook.sh ask` holds open until you answer on Bip's card.
/// Only a click on the card answers it, signed so the hook knows the answer comes from Bip and is for this
/// very request. Anything else (Bip quits, the hook gives up, Claude was answered first) leaves Claude's
/// own question in charge: no decision is ever sent by default.
final class PermissionAsk {
    let id = UUID()
    let event: ClaudeEvent
    let opened = Date()
    let wait: TimeInterval             // how long the hook waits for an answer
    let texts = CardTexts()
    fileprivate let connection: NWConnection
    private let nonce: String
    private let bodyHash: String
    private(set) var isOpen = true

    fileprivate init(event: ClaudeEvent, connection: NWConnection, nonce: String, body: Data, wait: TimeInterval) {
        self.event = event
        self.connection = connection
        self.nonce = nonce
        self.wait = wait
        bodyHash = SHA256.hash(data: body).hex
    }

    /// Your answer, from the card's buttons.
    func answer(allow: Bool) {
        send(allow ? ["behavior": "allow"] : ["behavior": "deny", "message": txt.deniedFromBip])
    }

    /// "Always allow": allowed, with the rules the request itself came with, as they came. Nothing is sent
    /// unless they may be offered (looked at again here, at the click).
    func answerAlways() {
        guard always != nil else { return }
        send(["behavior": "allow", "updatedPermissions": event.suggestions])
    }

    /// What "Always allow" would add, if the button may show for this request.
    var always: AlwaysAllow.Offer? {
        texts("toujours") {
            guard let tool = event.toolName, !event.suggestions.isEmpty,
                  let pid = event.pid, AlwaysAllow.isSupported(AlwaysAllow.version(pid: pid)) else { return nil }
            return AlwaysAllow.offer(tool: tool, input: event.toolInput, suggestions: event.suggestions)
        }
    }

    /// Your answers to Claude's questions (AskUserQuestion), as the hooks reference documents it: allowed, with the
    /// questions' own input plus `answers` (question → label of the option, several joined by ", ", or your own words).
    func answer(_ answers: [String: String]) {
        var updated = event.toolInput
        updated["answers"] = answers
        send(["behavior": "allow", "updatedInput": updated])
    }

    private func send(_ decision: [String: Any]) {
        guard isOpen, let key = BipKey.value,
              let reply = Self.signed(decision, key: key, nonce: nonce, bodyHash: bodyHash) else { return pass() }
        finish(reply)
    }

    /// What the hook receives: the signature, then the decision on one line. The signature covers Bip's key,
    /// the hook's token for this request, the request itself and the decision.
    static func signed(_ decision: [String: Any], key: String, nonce: String, bodyHash: String) -> Data? {
        let out = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        guard JSONSerialization.isValidJSONObject(out),
              let data = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) else { return nil }
        let json = String(decoding: data, as: UTF8.self)
        let sig = SHA256.hash(data: Data("\(key)\n\(nonce)\n\(bodyHash)\n\(json)".utf8)).hex
        return Data("\(sig)\n\(json)".utf8)
    }

    /// No decision: Claude asks as usual.
    func pass() { finish(Data()) }

    fileprivate func close() { isOpen = false }

    private func finish(_ body: Data) {
        guard isOpen else { return }
        isOpen = false
        var reply = Data("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        reply.append(body)
        let c = connection
        c.send(content: reply, completion: .contentProcessed { _ in c.cancel() })
    }
}

/// What a card says of one call, worked out once per language: the cards are written again at each event of any
/// session, and a command to cut, an edit to compare or a file to look up on disk doesn't change meanwhile.
final class CardTexts {
    private var language: ObjectIdentifier?
    private var kept: [String: Any] = [:]
    /// The value kept under `key`, else the one `make` gives, kept from now on. Main thread.
    func callAsFunction<T>(_ key: String, _ make: () -> T) -> T {
        let now = ObjectIdentifier(type(of: txt))
        if now != language { language = now; kept.removeAll() }
        if let v = (kept[key] as? [T])?.first { return v }
        let v = make()
        kept[key] = [v]             // in an array: "nothing to say" (nil) is kept too
        return v
    }
}

/// Tells each time something is written at the end of a file, for as long as it is kept: nothing runs in between.
final class TranscriptWatch {
    let path: String
    private let source: DispatchSourceFileSystemObject

    init?(_ path: String, on queue: DispatchQueue, _ written: @escaping () -> Void) {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        self.path = path
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.extend, .write], queue: queue)
        source.setEventHandler(handler: written)
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit { source.cancel() }
}

/// The secret Bip shares with its hook (~/.bip/key, readable by you alone): it signs each answer.
enum BipKey {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".bip/key")

    /// Read once; created the first time (32 random bytes, in hex).
    static let value: String? = {
        if let k = read() { return k }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)   // never overwrites, never readable by others
        if fd >= 0 {
            let hex = Data(bytes).hex
            _ = hex.withCString { write(fd, $0, strlen($0)) }
            close(fd)
        }
        return read()
    }()

    private static func read() -> String? {
        guard let s = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let k = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return k.count >= 32 ? k : nil
    }
}

extension Sequence where Element == UInt8 {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

final class ClaudeSession {
    enum State { case idle, working, waiting, done }
    let id: String
    var project: String
    var cwd = ""
    var state: State = .idle
    /// What it does, what Claude waits for, the error it stopped on. Bip's own words in them are written when
    /// read, in the language of the moment, so a language change shows at once: set them with `doing`,
    /// `waitingFor`, `stopped`. A plain string (Claude's own words, or nil) is kept as is.
    var activity: String { get { activityMaker() } set { activityMaker = { newValue } } }
    var question: String? { get { questionMaker?() } set { questionMaker = newValue.map { v in { v } } } }
    var failure: String? { get { failureMaker?() } set { failureMaker = newValue.map { v in { v } } } }
    private var activityMaker: () -> String = { "" }
    private var questionMaker: (() -> String)?
    private var failureMaker: (() -> String)?
    func doing(_ make: @escaping () -> String) { activityMaker = make }
    func waitingFor(_ make: (() -> String)?) { questionMaker = make }
    func stopped(_ make: @escaping () -> String) { failureMaker = make }
    var summary: String?         // first sentence of the final answer
    var workStart = Date()
    var lastEvent = Date()       // its own latest event (a subagent's don't count: see `agentHeardAt`)
    var agentHeardAt: Date?      // a subagent's latest event
    var checkedSize: UInt64?     // its transcript's size when last read for an Esc mark (read again once it grows)
    var escWatch: TranscriptWatch?   // its transcript, watched for that mark while it works (see `watchForEsc`)
    var sendsInterrupt = false   // its Claude Code says so itself when you press Esc: nothing to watch
    var appAskWatch: TranscriptWatch?   // where the end of what Claude's app asks you is written (see `watchAppAsk`)
    var appBundleID: String?
    var tty: String?             // its terminal (Terminal, iTerm2): a click brings back that very tab
    var pid: Int32?              // its Claude Code process
    var pidSince: Date?          // when Bip first heard of that process: one started later only reuses its number
    var transcript: String?
    var title: String?           // the session's name in Claude (e.g. "Fix login bug"), read from its transcript
    var titleRead: UInt64 = 0    // its transcript was searched for a name up to here (whole lines)
    var titleScanned = false     // searched back from its end once (named or not): from now on, only what follows
    var titleReading = false     // a search is under way
    var titleFromAgent = false   // the name is an agent's: a session name found later replaces it
    var asks: [PermissionAsk] = []   // permission requests you can answer on the card, oldest first
    /// The calls Claude waits on you for (a permission, a question, a plan), held on the card or not. Only the
    /// end of one of them (or a new message, the end of the turn) lets the wait go: a subagent's tool or one
    /// running alongside never does.
    var awaited: [Call] = []
    var announced: [Call] = []   // the last calls announced (PreToolUse): a permission request gets its id from them
    var inputWait: InputWait?    // waiting for you outside a tool's permission
    var form: Form?              // what an MCP server asked you last (Elicitation), until it is answered
    var unattended = false       // nobody in front of it (`claude -p`, a program): shown while it works, nothing more
    var promptedAt: Date?        // your latest message to it
    private(set) var recentCalls: [String] = []   // the ids of its latest calls heard of, kept after the end of its turn
    func heard(_ id: String) {
        guard !recentCalls.contains(id) else { return }
        recentCalls.append(id)
        if recentCalls.count > 64 { recentCalls.removeFirst(recentCalls.count - 64) }
    }
    fileprivate(set) var tasks: [BackgroundTask] = []   // what its last turn left running in the background
    /// Those it already had keep the time they were first seen.
    func left(_ running: [BackgroundTask]) {
        tasks = running.map { t in
            var t = t
            if let known = tasks.first(where: { $0.id == t.id }) { t.since = known.since }
            return t
        }
    }
    var leftWork = false         // its last turn ended on that work
    /// Its turn is over, yet it works on: what it left in the background will wake Claude up. (Not one back to work on your
    /// answer to a request that came after its turn: that one left nothing, and nothing says when it is done.)
    var onTasks: Bool { state == .working && leftWork && endedAt != nil }
    var agents: [String: Date] = [:]   // subagents at work, by id
    var agentsEnded: [String: Date] = [:]   // subagents that stopped (for 30 min): a SubagentStart heard late is old news
    var compactingSince: Date?   // compacting its context (PreCompact → PostCompact)
    var endedAt: Date?           // its turn ended (Stop, StopFailure, Interrupt): tool events right after are leftovers
    var doneAt: Date?            // when it finished, or stopped on an error
    var seenFrom: Date?          // when you were there to see it: its ✓ stays 10 minutes from then
    var noticedAt: Date?         // when Bip first noticed you at the Mac after it finished (seen one sweep later)
    /// Waiting for you when Bip restarted (see `SessionStore`): the calls it waited on may have been dealt with
    /// meanwhile, so Claude's next step of its own (a call announced, a request) ends the wait.
    var restoredWait = false
    /// Not a Claude Code session: Claude Duet, read from its window (`DuetWatch`).
    var duet = false
    var duetChat = ""
    var duetCard: DuetWatch.Card?
    var duetAsk = UUID()     // one per card shown: a click on an old one answers nothing

    init(id: String, project: String) {
        self.id = id
        self.project = project
    }

    /// Where Claude waits for you outside a permission: an MCP tool's form or page (its call ends it), or
    /// elsewhere (an agent's question, a lifted usage limit: Claude's next step ends it).
    enum InputWait { case mcp, other }

    /// What an MCP server asks you in Claude: a form to fill, or a page to open.
    final class Form {
        let server: String, message: String, opensPage: Bool
        init(server: String, message: String, opensPage: Bool) {
            self.server = server
            self.message = message
            self.opensPage = opensPage
        }
    }

    /// One tool call.
    struct Call {
        let tool: String
        let input: [String: Any]
        var useID: String?
        let agentID: String?        // nil: the main agent's
        let cwd: String             // the folder it runs in: a card names its file from there
        let texts = CardTexts()     // shared by its copies

        init?(_ e: ClaudeEvent) {
            guard let tool = e.toolName else { return nil }
            self.init(tool: tool, input: e.toolInput, useID: e.toolUseID, agentID: e.agentID, cwd: e.cwd)
        }

        init(tool: String, input: [String: Any], useID: String?, agentID: String?, cwd: String = "") {
            self.tool = tool
            self.input = input
            self.useID = useID
            self.agentID = agentID
            self.cwd = cwd
        }

        /// The same call: by its id when both know it, else by its tool and input.
        func matches(_ tool: String?, _ input: [String: Any], useID: String?) -> Bool {
            guard tool == self.tool else { return false }
            if let a = self.useID, let b = useID { return a == b }
            return Self.sameInput(tool: self.tool, self.input, input)
        }

        /// A question comes back with its answer (`answers`), given in Claude or on the card.
        static func sameInput(tool: String?, _ a: [String: Any], _ b: [String: Any]) -> Bool {
            var a = a, b = b
            if tool == "AskUserQuestion" { a["answers"] = nil; b["answers"] = nil }
            return NSDictionary(dictionary: a).isEqual(to: b)
        }
    }
}

/// Minimal HTTP server bound to 127.0.0.1 only: receives hook events.
final class EventServer {
    static let port: UInt16 = 47823
    private var listener: NWListener?
    private(set) var isListening = false
    var onEvent: ((ClaudeEvent) -> Void)?
    /// `POST /ask` (bip-hook.sh ask): a permission request, kept open until it is answered or passed.
    var onAsk: ((PermissionAsk) -> Void)?
    /// The hook let go of a request before Bip answered (Claude was answered first, or it stopped waiting).
    var onAskGone: ((PermissionAsk) -> Void)?
    /// `POST /tty` (bip-hook.sh tty, from Terminal and iTerm2): a session's terminal ("/dev/ttys003"), looked up
    /// by the hook once the event itself was sent, so that Claude never waits for it.
    var onTTY: ((_ session: String, _ tty: String) -> Void)?
    var onStateChange: (() -> Void)?
    /// Answers `GET /state` (debugging, future status-line use).
    var stateProvider: (() -> [String: Any])?
    /// `GET /test/swipe/gauche` (or droite, haut, bas: the fingers' way): plays a quick swipe as if on the trackpad.
    /// `GET /test/bureau/gauche`: a desktop switch with no swipe (keyboard, Dock).
    var onSpaceTest: ((_ swipe: Bool, _ word: String) -> Void)?
    /// `GET /test/oups` (look under Bip now), `/test/pardon` (as if his spot were covered), `/test/cache` (hide),
    /// `/test/viens` ("Come here").
    var onTest: ((String) -> Void)?

    func start() {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.port)!)
        params.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: params)
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self, let l, l === self.listener else { return }   // a listener given up on
                switch state {
                case .ready:
                    self.isListening = true
                    self.retryDelay = 1
                case .failed:
                    self.isListening = false
                    l.cancel()
                    self.retryLater()
                case .cancelled: self.isListening = false
                default: break
                }
                self.onStateChange?()
            }
            l.newConnectionHandler = { [weak self] c in
                guard let self else { return c.cancel() }
                c.start(queue: self.io)
                self.read(c)
            }
            listener = l
            l.start(queue: .main)
        } catch {
            NSLog("Bip: cannot listen on port \(Self.port): \(error)")
            retryLater()
        }
    }

    /// The port is taken (another program, or a previous Bip's connections still closing, which lasts up to
    /// 30 s): try again, less and less often, so hooks reach Bip as soon as it is free. One bind every 15 s at most.
    private var retryDelay: TimeInterval = 1
    private func retryLater() {
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 15)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.isListening else { return }
            self.start()
        }
    }

    /// Where requests are read and decoded, one after the other: off the main thread, which only receives what
    /// they mean (an event, a request to answer), in the order they arrived.
    private let io = DispatchQueue(label: "local.bip.events", qos: .userInitiated)

    /// On `io`.
    private func read(_ c: NWConnection, _ incoming: Incoming = Incoming()) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] data, _, done, error in
            guard let self else { return c.cancel() }
            if let data { incoming.add(data) }
            if let req = incoming.request {
                guard Self.isLocal(req.headers) else { return Self.refuse(c) }
                if !req.isGet, req.path == "/ask" { return self.ask(c, req) }
                if req.isGet { return Self.isYours(c) ? self.get(c, req.path) : Self.refuse(c) }
                Self.reply(c, Data("ok".utf8))
                if req.path == "/tty" {
                    guard let session = req.headers["x-bip-session"], (1...128).contains(session.count),
                          let tty = ClaudeEvent.tty(req.headers["x-bip-tty"]) else { return }
                    DispatchQueue.main.async { self.onTTY?(session, tty) }
                    return
                }
                // Decoded here, off the main thread: a tool's result (a whole file read or written, a command's
                // output) is never read at all, and the main thread only gets the few fields Bip uses.
                guard let event = Self.event(req.body, headers: req.headers) else { return }
                DispatchQueue.main.async { self.onEvent?(event) }
            } else if done || error != nil || incoming.isHopeless {
                c.cancel()
            } else {
                self.read(c, incoming)
            }
        }
    }

    /// `GET /state` and, on Botsitter Debug only, the `/test/…` paths: they touch Bip, on the main thread, then reply.
    private func get(_ c: NWConnection, _ path: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return c.cancel() }
            if path.hasPrefix("/test/"), !Variant.isDebug { return Self.refuse(c) }
            let word = path.split(separator: "/").last.map(String.init) ?? ""
            if path.hasPrefix("/test/bureau") || path.hasPrefix("/test/swipe") {
                self.onSpaceTest?(path.hasPrefix("/test/swipe"), word)
            } else if path.hasPrefix("/test/") {
                self.onTest?(word)
            }
            var body = Data("ok".utf8)
            if let state = self.stateProvider?(),
               let json = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
                body = json
            }
            Self.reply(c, body)
        }
    }

    private static func reply(_ c: NWConnection, _ body: Data) {
        var reply = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        reply.append(body)
        c.send(content: reply, completion: .contentProcessed { _ in c.cancel() })
    }

    /// A hook's JSON as an event, its tool's result left out unread (see `skippingValue`).
    static func event(_ body: Data, headers: [String: String]) -> ClaudeEvent? {
        guard let obj = try? JSONSerialization.jsonObject(with: skippingValue(of: "tool_response", in: body)) as? [String: Any] else { return nil }
        return ClaudeEvent(json: obj, headers: headers)
    }

    /// The same JSON object with the value of one of its own keys replaced by `null`, found by a plain scan of
    /// its bytes (strings and nesting followed, nothing decoded): what PostToolUse carries in `tool_response`
    /// (a file read or written in full, a command's output) can weigh megabytes that Bip never looks at.
    /// Anything unexpected returns the data as it was.
    static func skippingValue(of key: String, in d: Data) -> Data {
        let b = [UInt8](d)
        let k = Array("\"\(key)\"".utf8)
        var i = 0
        func space() { while i < b.count, b[i] == 0x20 || b[i] == 0x09 || b[i] == 0x0A || b[i] == 0x0D { i += 1 } }
        /// Past a string that starts at `i` (its opening quote).
        func string() -> Bool {
            i += 1
            while i < b.count {
                if b[i] == 0x5C { i += 2; continue }            // \x
                if b[i] == 0x22 { i += 1; return true }
                i += 1
            }
            return false
        }
        /// Past the value that starts at `i`.
        func value() -> Bool {
            guard i < b.count else { return false }
            if b[i] == 0x22 { return string() }
            if b[i] == 0x7B || b[i] == 0x5B {                   // { [
                var depth = 0
                while i < b.count {
                    switch b[i] {
                    case 0x22: guard string() else { return false }; continue
                    case 0x7B, 0x5B: depth += 1
                    case 0x7D, 0x5D:
                        depth -= 1
                        if depth == 0 { i += 1; return true }
                    default: break
                    }
                    i += 1
                }
                return false
            }
            while i < b.count, ![0x2C, 0x7D, 0x5D, 0x20, 0x09, 0x0A, 0x0D].contains(b[i]) { i += 1 }    // number, true…
            return true
        }
        space()
        guard i < b.count, b[i] == 0x7B else { return d }
        i += 1
        while true {
            space()
            guard i < b.count, b[i] == 0x22 else { return d }
            let keyStart = i
            guard string() else { return d }
            let isKey = b[keyStart..<i].elementsEqual(k)
            space()
            guard i < b.count, b[i] == 0x3A else { return d }       // :
            i += 1
            space()
            let start = i
            guard value() else { return d }
            if isKey {
                var out = Data(b[..<start])
                out.append(contentsOf: Array("null".utf8))
                out.append(contentsOf: b[i...])
                return out
            }
            space()
            guard i < b.count, b[i] == 0x2C else { return d }       // , (or the end: no such key)
            i += 1
        }
    }

    /// On `io`.
    private func ask(_ c: NWConnection, _ req: Request) {
        let nonce = req.headers["x-bip-nonce"] ?? ""
        let wait = min(3600, max(1, TimeInterval(req.headers["x-bip-wait"] ?? "") ?? 300))
        guard nonce.count == 32, nonce.allSatisfy(\.isHexDigit),
              let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
              let event = ClaudeEvent(json: obj, headers: req.headers), event.name == "PermissionRequest" else {
            let reply = Data("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            return c.send(content: reply, completion: .contentProcessed { _ in c.cancel() })
        }
        let a = PermissionAsk(event: event, connection: c, nonce: nonce, body: req.body, wait: wait)
        // From here on, the request is only touched on the main thread.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return a.pass() }
            self.watch(a)
            self.onAsk?(a)
        }
    }

    /// Notices when the hook's side closes (it gave up, or Claude stopped it after an answer in Claude).
    /// Heard on `io`, handled on the main thread, after the request itself.
    private func watch(_ a: PermissionAsk) {
        a.connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] _, _, done, error in
            DispatchQueue.main.async {
                guard a.isOpen else { return }
                if done || error != nil {
                    a.close()
                    a.connection.cancel()
                    self?.onAskGone?(a)
                } else {
                    self?.watch(a)
                }
            }
        }
    }

    /// Only this Mac's own programs (the hook's curl, a terminal) talk to Bip. A web page sends `Origin`, or for an
    /// image, a link or a `no-cors` request without it, the `Sec-Fetch-…` headers a page can't remove; a name
    /// a hostile DNS points at 127.0.0.1 (DNS rebinding) arrives with its own `Host`. Any gets an empty answer.
    static func isLocal(_ headers: [String: String]) -> Bool {
        guard headers["origin"] == nil, !headers.keys.contains(where: { $0.hasPrefix("sec-fetch-") }),
              let host = headers["host"]?.lowercased() else { return false }
        return host == "127.0.0.1:\(port)" || host == "localhost:\(port)"
    }

    /// The program at the other end runs under your own account. The port is open to every account of this Mac,
    /// and `/state` tells what your sessions do: `sessions.json` is yours alone, this is too. The system only shows
    /// the sockets of one's own processes: the one this request comes from is there, or it is someone else's.
    /// The newest processes first: a `curl` just started is found at once.
    private static func isYours(_ c: NWConnection) -> Bool {
        guard case .hostPort(_, let p) = c.endpoint else { return false }
        return isYours(port: p.rawValue)
    }

    static func isYours(port client: UInt16) -> Bool {
        var pids = [pid_t](repeating: 0, count: 8192)
        let bytes = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        for pid in pids.prefix(max(0, Int(bytes)) / MemoryLayout<pid_t>.size).sorted(by: >) where pid > 0 {
            let room = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard room > 0 else { continue }
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(room) / MemoryLayout<proc_fdinfo>.size)
            let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, room)
            for fd in fds.prefix(max(0, Int(got)) / MemoryLayout<proc_fdinfo>.size) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                var info = socket_fdinfo()
                let size = Int32(MemoryLayout<socket_fdinfo>.size)
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
                      info.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
                let ends = info.psi.soi_proto.pri_tcp.tcpsi_ini
                if UInt16(truncatingIfNeeded: ends.insi_lport).byteSwapped == client,
                   UInt16(truncatingIfNeeded: ends.insi_fport).byteSwapped == port { return true }
            }
        }
        return false
    }

    /// An empty answer, and nothing else happens.
    private static func refuse(_ c: NWConnection) {
        let reply = Data("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        c.send(content: reply, completion: .contentProcessed { _ in c.cancel() })
    }

    typealias Request = (headers: [String: String], body: Data, isGet: Bool, path: String)

    /// A request on its way in: each block joins the same buffer (never copied again), and the headers are read
    /// once, when their end has arrived.
    final class Incoming {
        private var buffer = Data()
        private var head: (headers: [String: String], isGet: Bool, path: String)?
        private var bodyStart = 0, length = 0
        private var refused = false
        static let maxHead = 64 << 10, maxBody = 16 << 20

        func add(_ block: Data) {
            // The headers' end can straddle two blocks.
            let from = max(0, buffer.count - 3)
            buffer.append(block)
            guard head == nil, !refused else { return }
            guard let end = buffer.range(of: Data("\r\n\r\n".utf8), in: from..<buffer.count) else {
                refused = buffer.count > Self.maxHead
                return
            }
            let text = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
            var headers: [String: String] = [:]
            for line in text.components(separatedBy: "\r\n").dropFirst() {
                guard let i = line.firstIndex(of: ":") else { continue }
                headers[line[..<i].lowercased()] = line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
            length = Int(headers["content-length"] ?? "0") ?? 0
            guard (0...Self.maxBody).contains(length) else { refused = true; return }
            bodyStart = end.upperBound
            buffer.reserveCapacity(bodyStart + length)
            let requestLine = text.prefix { $0 != "\r" && $0 != "\n" }.split(separator: " ")
            head = (headers, text.hasPrefix("GET "), requestLine.count > 1 ? String(requestLine[1]) : "/")
        }

        /// Headers (lower-cased) and body, once the whole request has arrived.
        var request: Request? {
            guard let head, buffer.count - bodyStart >= length else { return nil }
            return (head.headers, buffer.subdata(in: bodyStart..<bodyStart + length), head.isGet, head.path)
        }
        /// Too long, or a length that makes no sense: nothing more is read.
        var isHopeless: Bool { refused }
    }
}

/// Keeps track of Claude Code sessions and tells Bip how to react.
final class ClaudeLink {
    let server = EventServer()
    private(set) var sessions: [String: ClaudeSession] = [:]
    var onChange: (() -> Void)?
    private unowned let bot: Bot
    private var sweepTimer: Timer?
    /// When Bip last heard from Claude Code, since he was launched.
    private(set) var lastEventAt: Date?
    /// Sessions closed (SessionEnd) in the last minute: a tool event still on its way doesn't bring back their bubble.
    private var closedAt: [String: Date] = [:]

    init(bot: Bot) { self.bot = bot }

    let duetWatch = DuetWatch()
    private static let duetID = "claude-duet"
    /// The Claude Code sessions: what is counted as such (Duet's is not one).
    var claudeSessions: [ClaudeSession] { sessions.values.filter { !$0.duet } }

    /// What Duet's window shows, as the one session it is here.
    private func duet(_ r: DuetWatch.Reading?) {
        let old = sessions[Self.duetID], now = Date()
        guard let r, r.working || r.waiting else {
            guard let s = old else { return }
            if s.state == .done || s.state == .idle { return }      // its ✓ stays, window or not
            if let r, s.state == .working, r.chat == s.duetChat {
                // Its Stop button went, nothing asks: it has finished.
                s.state = .done
                (s.doneAt, s.lastEvent, s.seenFrom, s.noticedAt) = (now, now, nil, nil)
                bot.claudeFinished(others: overall, worked: now.timeIntervalSince(s.workStart), background: false, allDone: false)
            } else {
                sessions[Self.duetID] = nil     // window closed, another chat on screen: nothing to claim
            }
            bot.claudeMode = overall
            changed()
            return
        }
        let s = old ?? ClaudeSession(id: Self.duetID, project: "Claude Duet")
        sessions[Self.duetID] = s
        (s.duet, s.appBundleID, s.lastEvent, s.duetChat) = (true, DuetWatch.app, now, r.chat)
        let state: ClaudeSession.State = r.waiting ? .waiting : .working
        let task = r.waiting ? r.task : nil
        let card = r.waiting ? r.card : nil
        guard old == nil || s.state != state || s.question != task || s.duetCard != card else { return }
        if s.duetCard != card { (s.duetCard, s.duetAsk) = (card, UUID()) }
        if state == .working, s.state != .working { s.workStart = now }
        s.state = state
        s.question = task
        s.doing { txt.thinking }
        bot.claudeMode = overall
        changed()
    }

    /// You stopped watching Duet: nothing of it stays, not even its ✓.
    func forgetDuet() {
        guard sessions.removeValue(forKey: Self.duetID) != nil else { return }
        bot.claudeMode = overall
        changed()
    }

    /// Claude Code talked to him in the last half hour (even through a hook set outside ~/.claude/settings.json).
    var isAlive: Bool { lastEventAt.map { Date().timeIntervalSince($0) < 30 * 60 } ?? false }

    func start() {
        server.onEvent = { [weak self] e in self?.handle(e) }
        duetWatch.onReading = { [weak self] r in self?.duet(r) }
        server.onAsk = { [weak self] a in self?.received(a) }
        server.onAskGone = { [weak self] a in self?.askGone(a) }
        server.onTTY = { [weak self] id, tty in
            guard let self, let s = self.sessions[id], s.tty != tty else { return }
            s.tty = tty
            self.scheduleSave()
        }
        server.onStateChange = { [weak self] in self?.onChange?() }
        server.stateProvider = { [weak self] in
            guard let self else { return [:] }
            let hook = ClaudeHook.app.state
            let pending = hook.missingEvents + hook.outdatedEvents.map { "\($0) (entrée à revoir)" } + (hook.scriptOutdated ? ["script"] : [])
            let models = Dictionary(self.bubbleModels.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return [
                "version": Variant.label, "mise_a_jour": SelfUpdate.shared.running ? "en cours" : SelfUpdate.shared.trouble.map { "ratée : " + $0 } ?? (SelfUpdate.shared.possible ? "possible" : "à la main"),
                "claude_code": (hook.hooked ? "connecté" : "non connecté") + (self.isAlive ? ", vivant" : "")
                    + (hook.needsUpdate ? ", à mettre à jour (\(pending.joined(separator: ", ")))" : ""),
                "mode": "\(self.overall)",
                "personnage": self.bot.hero.rawValue,
                "bip": "\(self.bot.act)",
                "emotion": self.bot.feeling?.rawValue ?? "aucune",
                "son_alerte": self.bot.alertSound,
                "bubble": self.bot.currentBubble ?? "",
                "sessions": self.orderedSessions.map { s -> [String: Any] in
                    ["id": s.id, "title": s.title ?? "", "project": s.project, "state": "\(s.state)", "activity": s.activity,
                     "app": s.appBundleID ?? "", "tty": s.tty ?? "", "pid": s.pid.map(Int.init) ?? 0,
                     "question": s.question ?? "", "summary": s.summary ?? "",
                     "erreur": s.failure ?? "", "sous_agents": s.agents.count, "taches_en_fond": s.onTasks || s.state == .done ? s.tasks.count : 0,
                     "en_fond": s.onTasks,
                     "compacte": s.compactingSince != nil, "vue": s.seenFrom != nil, "demandes": s.asks.count,
                     "questions": (models[s.id]?.questions ?? []).map { ["texte": $0.text, "choix": $0.options, "plusieurs": $0.several] as [String: Any] },
                     // What its card shows on hover: the card itself, each option's button.
                     "survol": models[s.id]?.detail ?? "", "survol_choix": models[s.id]?.questions.map(\.notes) ?? []]
                },
                "bubbles": self.bubbleModels.map { "\($0.state) · \($0.title) · \($0.line)" },
                "rendu": (self.bot.renderStats as [String: Any]).merging(["ecran_vu": self.bot.unseenState,
                                                                          "couche_3d": self.bot.layer3DState ?? "aucune (style Pixel)"]) { a, _ in a },
                "bureau": self.bot.spaceState,
                "esquive": self.bot.dodgeState,
                "encoche": self.bot.notchState,
                "ecran_verrouille": self.bot.lockState,
                "boutons": BubbleStack.shown?.permissionButtons ?? [],
                "boutons_choix": BubbleStack.shown?.choiceButtons ?? [],
                "survol": BubbleStack.shown?.hoverState ?? [],
                "colonne": self.bot.columnState,
                "verre": GlassTouches.state,
                "limites": ["lues": ClaudeUsage.shared.limits.map { "\($0.kind) \($0.percent) %" }, "non_connecte": ClaudeUsage.shared.signedOut,
                            "il_y_a_s": ClaudeUsage.shared.readAt.map { Int(-$0.timeIntervalSinceNow) } ?? -1] as [String: Any],
            ]
        }
        server.onSpaceTest = { [weak self] swipe, word in
            // The fingers' way, like a real switch: to the left brings in the desktop on the right.
            let step = word == "gauche" ? 1 : word == "droite" ? -1 : nil
            if swipe, word == "haut" || word == "bas" { self?.bot.testVerticalSwipe(up: word == "haut") }
            else if swipe, let step { self?.bot.testSwipe(CGFloat(step)) }
            else { self?.bot.spaceChanged(SpaceWatcher.Change(step: step), test: true) }
        }
        server.onTest = { [weak self] word in
            switch word {
            case "oups": self?.bot.testDodge(force: false)
            case "pardon": self?.bot.testDodge(force: true)
            case "cache": self?.bot.testHide()
            case "viens": self?.bot.comeHere()
            case let w where w.hasPrefix("coin-"): self?.bot.testCorner(String(w.dropFirst(5)))
            case let w where w.hasPrefix("cache-"): self?.bot.testHide(String(w.dropFirst(6)))
            case let w where w.hasPrefix("emo-"): self?.bot.testFeeling(String(w.dropFirst(4)))
            default: break
            }
        }
        BubbleStack.onReply = { [weak self] id, ask, replies in self?.reply(sessionID: id, ask: ask, replies) }
        BubbleStack.onAlways = { [weak self] id, ask in self?.always(sessionID: id, ask: ask) }
        bot.claudeAwayNote = { [weak self] _ in self?.awayNote() }
        _ = BipKey.value      // the hook needs it before its first request
        restore()
        server.start()
        sweepTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.sweep() }
        sweepTimer?.tolerance = 5
    }

    // MARK: - Kept across Bip's restarts

    /// The sessions changed: bubbles and menu now, the file a little later.
    private func changed() {
        for s in sessions.values {
            watchForEsc(s)
            watchAppAsk(s)
        }
        onChange?()
        scheduleSave()
    }

    private var saveTimer: Timer?
    /// What the sessions looked like, for `scheduleSave`, when last written.
    private var savedKey = ""
    /// Writes the file one at a time, off the main thread.
    private let saver = DispatchQueue(label: "local.bip.sessions", qos: .utility)
    /// What the file holds (only touched on `saver`, or before it is first used): unchanged sessions aren't
    /// written again.
    private var saved: Data?

    /// What a Bip started again after a crash must not have wrong: which sessions there are, their state, what
    /// they wait for, their name, an end you haven't seen.
    private var saveKey: String {
        claudeSessions.sorted { $0.id < $1.id }.map { s in
            ["\(s.id)", "\(s.state)", s.title ?? "", s.tty ?? "", "\(s.pid ?? 0)", "\(s.asks.count)", "\(s.awaited.count)", "\(s.inputWait.map { "\($0)" } ?? "")",
             "\(s.failure != nil)", "\(s.seenFrom != nil)", "\(s.compactingSince != nil)", "\(s.onTasks)"].joined(separator: "|")
        }.joined(separator: "\n")
    }

    /// Something that matters changed (`saveKey`): written in 3 s, several changes at once. The rest (the tool in
    /// use, the time of its last event) changes at each event of a session at work: once a minute is enough,
    /// and Bip writes it all when he quits.
    private func scheduleSave() {
        let delay: TimeInterval = saveKey != savedKey ? 3 : 60
        let due = Date().addingTimeInterval(delay)
        if let t = saveTimer, t.isValid, t.fireDate <= due { return }
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.save() }
        saveTimer?.tolerance = delay / 5
    }

    /// Writes the sessions as they are now. `wait`: before Bip quits, done when this returns.
    func save(wait: Bool = false) {
        saveTimer?.invalidate()
        saveTimer = nil
        savedKey = saveKey
        let records = claudeSessions.map(SessionStore.record)      // cheap: the encoding is done on `saver`
        let work = { [weak self] in
            guard let self, let data = SessionStore.data(records), data != self.saved else { return }
            if self.saved == nil, records.isEmpty { return }        // no file, nothing to keep: none is made
            if SessionStore.write(data) { self.saved = data }
        }
        if wait { saver.sync(execute: work) } else { saver.async(execute: work) }
    }

    /// At launch, the sessions as the last Bip left them: those heard from in the last 3 hours, and a finish or
    /// an error you haven't seen yet (a running Bip keeps those too: see `sweep`). One whose Claude Code process
    /// has gone meanwhile keeps only that finish or error.
    private func restore() {
        guard let data = SessionStore.read() else { return }
        saved = data
        let now = Date()
        for s in SessionStore.sessions(data) where sessions[s.id] == nil {
            let silent = now.timeIntervalSince(max(s.lastEvent, s.agentHeardAt ?? .distantPast))
            let unseen = (s.state == .done || s.failure != nil) && s.seenFrom == nil
            guard silent < 3 * 3600 || unseen else { continue }
            sessions[s.id] = s
            if let pid = s.pid, !Self.isRunning(pid, heardAt: s.pidSince) { processGone(s) }
        }
        guard !sessions.isEmpty else { return }
        savedKey = saveKey
        sessions.values.forEach(watchAppAsk)        // perhaps answered while Bip was away
        bot.claudeMode = overall
        onChange?()
    }

    /// What Bip himself goes by. A session with nobody in front of it has its bubble, but he doesn't work for it.
    var overall: Bot.ClaudeMode {
        let yours = sessions.values.filter { !$0.unattended }
        if yours.contains(where: { $0.state == .waiting }) { return .waiting }
        if yours.contains(where: { $0.state == .working || $0.compactingSince != nil }) { return .working }
        return .idle
    }

    var orderedSessions: [ClaudeSession] { sessions.values.sorted { $0.lastEvent > $1.lastEvent } }

    /// The event's session, created if new, with what the event tells about it.
    private func touch(_ e: ClaudeEvent) -> ClaudeSession {
        lastEventAt = Date()
        let s = sessions[e.session] ?? ClaudeSession(id: e.session, project: e.project)
        sessions[e.session] = s
        // The session's folder is its main agent's: a subagent's (a worktree, a `cd`) doesn't move its bubble.
        // A session first heard through a subagent takes that one until the main agent speaks.
        if !e.cwd.isEmpty, e.agentID == nil || s.cwd.isEmpty {
            s.cwd = e.cwd
            s.project = e.project
        }
        // A subagent's events (often ignored) don't keep the session "lively": its silence is what tells an Esc.
        if e.agentID == nil { s.lastEvent = Date() } else { s.agentHeardAt = Date() }
        s.unattended = !e.attended
        if let app = e.appBundleID { s.appBundleID = app }
        if let t = e.tty { s.tty = t }
        if let p = e.pid, p != s.pid {
            s.pid = p
            s.pidSince = Date()
        }
        if let t = e.transcript, t != s.transcript {
            s.transcript = t
            s.titleRead = 0                      // another file: searched afresh
            s.titleScanned = false
        }
        if let t = e.sessionTitle {
            s.title = Self.clipTitle(t)          // Claude says it: no need to look in the transcript
            s.titleFromAgent = false
        } else {
            refreshTitle(s, due: ["SessionStart", "UserPromptSubmit", "Stop"].contains(e.name))
        }
        return s
    }

    /// A tool event that comes in just after the turn ended (each hook runs on its own, so they can arrive out of
    /// order), or from a subagent left running in the background: it doesn't put the session back to work. A call
    /// never heard of, a moment later, isn't one: a Stop hook of yours sent Claude back to work.
    private func isLeftover(_ e: ClaudeEvent, _ s: ClaudeSession) -> Bool {
        guard let ended = s.endedAt, s.state != .working || s.onTasks else { return false }
        if e.agentID != nil { return true }
        let since = Date().timeIntervalSince(ended)
        if since > 1, e.name == "PreToolUse", let id = e.toolUseID, !s.recentCalls.contains(id) { return false }
        return since < 5
    }

    /// Claude needs you: the sound and the raised hand, unless nobody is in front of that session.
    private func needsYou(_ s: ClaudeSession, urgent: Bool) {
        let urgent = urgent && !s.unattended
        let view = urgent ? inView(s) : .no
        bot.claudeNeedsYou(urgent: urgent, quiet: view != .no && Self.secondsSinceInput() < 5, seen: view == .yes)
    }

    func handle(_ e: ClaudeEvent) {
        guard !isClosed(e) else { return }
        let s = touch(e)
        let now = Date()
        firstContact(s)

        switch e.name {
        case "SessionStart":
            s.compactingSince = nil       // a compaction ends with one (`source`: "compact"), PostCompact or not

        case "UserPromptSubmit":
            s.promptedAt = now
            nameSoon(s)
            passAll(s)
            if s.state != .working { s.workStart = now }
            let wokenUp = s.onTasks       // one of its tasks ended: it was at work all along
            s.state = .working
            s.doing { txt.thinking }
            s.question = nil
            s.summary = nil
            s.failure = nil
            s.inputWait = nil
            s.restoredWait = false
            s.awaited.removeAll()
            s.announced.removeAll()
            s.endedAt = nil
            s.compactingSince = nil
            s.form = nil
            guard !s.unattended else { break }
            bot.claudeTool = .edit
            if !wokenUp { bot.claudeStarted(project: s.project) }
            tip(.hover)

        case "PreToolUse":
            guard let tool = e.toolName, let call = ClaudeSession.Call(e), !isLeftover(e, s) else { break }
            s.endedAt = nil
            // The main agent goes on: its compaction is over, whatever became of PostCompact.
            if e.agentID == nil, let c = s.compactingSince, now.timeIntervalSince(c) > 2 { s.compactingSince = nil }
            // Waiting for you when Bip restarted, and the main agent goes on: that wait was dealt with meanwhile.
            if e.agentID == nil, s.restoredWait {
                s.restoredWait = false
                s.awaited.removeAll()
                release(s)
            }
            announce(s, call)
            if e.agentID == nil { s.failure = nil }       // it carries on: the error is behind it
            // The main agent moves on: an agent's question or a lifted usage limit was dealt with in Claude.
            if e.agentID == nil, s.inputWait == .other {
                s.inputWait = nil
                release(s)
            }
            // Kept as long as it shows: not a whole file written.
            let brief = Self.brief(e.toolInput)
            let text = { Self.describe(tool: tool, input: brief) }
            if tool == "AskUserQuestion" || tool == "ExitPlanMode" {
                let replaced = supersede(s, call, byRequest: false)
                // Its card may already be up (PermissionRequest can come first). One that replaces a plan or a
                // question refused in Claude is new to you: Bip says so again.
                let first = s.state != .waiting || replaced
                s.state = .waiting
                waitOn(s, call)
                if let q = Self.question(tool: tool, input: e.toolInput) { s.question = q } else { s.waitingFor(text) }
                needsYou(s, urgent: first)
            } else {
                // Waiting for you, it stays so: this is another call (a subagent's, or one running alongside).
                if s.state != .waiting {
                    if s.state == .idle || s.state == .done { s.workStart = now }    // after an answer: the same round
                    s.state = .working
                }
                if !tool.hasPrefix("mcp__ccd_") { s.doing(text) }
                expectAppAsk(s, call)
                if e.agentID == nil, !s.unattended { bot.claudeTool = Self.toolKind(tool) }    // what Bip mimes: the main agent only
            }

        case "PostToolUse", "PostToolUseFailure":
            guard let tool = e.toolName, !isLeftover(e, s) else { break }
            // Allowed in Claude while the card was up (in case Claude let the hook run on): put that card away.
            for a in s.asks where a.event.toolName == tool && ClaudeSession.Call.sameInput(tool: tool, a.event.toolInput, e.toolInput) {
                a.pass()
            }
            s.asks.removeAll { !$0.isOpen }
            s.announced.removeAll { $0.matches(tool, e.toolInput, useID: e.toolUseID) }
            let awaitedOne = s.awaited.contains { $0.matches(tool, e.toolInput, useID: e.toolUseID) }
            s.awaited.removeAll { $0.matches(tool, e.toolInput, useID: e.toolUseID) }
            // The end of an MCP call ends its form; any step of the main agent ends a wait elsewhere.
            if tool.hasPrefix("mcp__") { s.form = nil }
            if e.agentID == nil, s.inputWait == .other || (s.inputWait == .mcp && tool.hasPrefix("mcp__")) { s.inputWait = nil }
            if e.agentID == nil {
                s.failure = nil
                if !s.unattended { bot.claudeTool = .edit }          // between two tools, he types
            }
            // Only the end of what it waited for lets the wait go. Without a known call (no PermissionRequest
            // hook), the main agent's next result does; a subagent's never does.
            if awaitedOne || e.agentID == nil { release(s) }

        case "Notification":
            notification(e, s)

        case "Elicitation":
            // An MCP server asks you something in Claude. The notification comes 6 s later in a terminal, and never
            // in Claude's app. A moment first: a hook of yours may answer it, or Claude refuse it, right away.
            let form = ClaudeSession.Form(server: e.mcpServer ?? "", message: e.message ?? "", opensPage: e.opensPage)
            s.form = form
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak s] in
                guard let self, let s, s.form === form, self.sessions[s.id] === s, s.inputWait != .mcp else { return }
                self.waitForForm(s, opensPage: form.opensPage)
                self.bot.claudeMode = self.overall
                self.changed()
            }

        case "Stop" where s.unattended:
            // A script's `claude -p`: nobody to tell. Its bubble goes, without a ✓ nor a party.
            endTurn(s)
            s.state = .idle
            s.agents.removeAll()

        case "Stop":
            let worked = s.state == .working || s.state == .waiting ? now.timeIntervalSince(s.workStart) : 0
            endTurn(s)
            s.left(e.backgroundTasks ?? [])
            // Subagents still at work after the turn: only those Claude Code lists in the background (none
            // without its list). A SubagentStop lost or heard before its own start no longer leaves
            // "1 subagent" on the bubble for hours.
            if e.agentID == nil {
                let kept = Set(s.tasks.filter(\.isAgent).map(\.id))
                for id in s.agents.keys where !kept.contains(id) {
                    s.agents[id] = nil
                    s.agentsEnded[id] = now
                }
            }
            // Work goes on in the background: still at work (`onTasks`), no ✓ until the Stop that leaves none.
            if s.tasks.contains(where: { $0.isWork(at: now) }) {
                if worked == 0 { s.workStart = now }
                s.leftWork = true
                s.state = .working
                bot.claudeTool = .run         // he sits back, as while a command runs
            } else {
                s.state = .done
            }
            if let m = e.lastMessage?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty {
                s.summary = Self.summary(m)
            } else {
                summaryFromTranscript(s)
            }
            if s.state == .done { finished(s, at: now, worked: worked, sentBack: e.stopHookActive) }

        case "StopFailure":
            // An API error ended the turn: no party, no alarm, the bubble says what happened.
            endTurn(s)
            s.state = .idle
            let error = e.error, resume = Self.resumeTime([e.lastMessage, e.errorDetails, e.message])
            s.stopped { txt.failure(error) + (resume.map { txt.resumesAt(day: $0.day, time: $0.time) } ?? "") }
            ended(s, at: now)

        case "Interrupt":
            // Esc (or another stop): the session simply rests. No party, no alert.
            s.sendsInterrupt = true
            endTurn(s)
            s.state = .idle
            s.doing { txt.interrupted }
            s.agents.removeAll()

        case "SubagentStart":
            // Each hook runs on its own: a start can come in after its own stop.
            if let id = e.agentID, s.agentsEnded[id] == nil { s.agents[id] = now }

        case "SubagentStop":
            if let id = e.agentID {
                s.agents[id] = nil
                s.agentsEnded[id] = now
                // It may leave a command of its own running, which will wake it up.
                s.left((e.backgroundTasks ?? s.tasks).filter { $0.id != id })
            }

        case "PreCompact":
            s.compactingSince = now

        case "PostCompact":
            s.compactingSince = nil

        case "SessionEnd":
            passAll(s)
            sessions[e.session] = nil
            closedAt[e.session] = now

        default:
            break
        }
        if let id = e.toolUseID { s.heard(id) }
        bot.claudeMode = overall
        changed()
    }

    /// The session ended (SessionEnd) less than a minute ago: whatever else comes from it is late. Only a new
    /// start or a new message (the same session resumed) opens it again.
    private func isClosed(_ e: ClaudeEvent) -> Bool {
        guard let closed = closedAt[e.session] else { return false }
        if Date().timeIntervalSince(closed) < 60, e.name != "SessionStart", e.name != "UserPromptSubmit" { return true }
        closedAt[e.session] = nil
        return false
    }

    /// Its round is over, nothing of its own still at work: the ✓, and Bip is glad.
    private func finished(_ s: ClaudeSession, at now: Date, worked: TimeInterval, sentBack: Bool = false) {
        s.state = .done
        ended(s, at: now)
        // Sent back to work for a moment by a Stop hook of yours: he has already been glad for this round.
        if !sentBack || worked >= 30 {
            let recent = sessions.values.filter { $0.state == .done && now.timeIntervalSince($0.doneAt ?? .distantPast) < 15 * 60 }
            bot.claudeFinished(others: overall, worked: worked, background: !s.tasks.isEmpty,
                               allDone: !sentBack && overall == .idle && recent.count >= 2)
        }
        tip(.back)
    }

    /// It finished or stopped on an error just now: not seen yet, whoever sits at the Mac. It is once you touch
    /// the keyboard or the mouse after this (see `sweep`), or once Bip told you on your return (`awayNote`).
    private func ended(_ s: ClaudeSession, at now: Date) {
        s.doneAt = now
        s.seenFrom = nil
        s.noticedAt = nil
    }

    /// What a Stop, a failure and an interruption have in common: the round is over.
    private func endTurn(_ s: ClaudeSession) {
        passAll(s)
        s.question = nil
        s.failure = nil
        s.inputWait = nil
        s.form = nil
        s.restoredWait = false
        s.awaited.removeAll()
        s.announced.removeAll()
        s.compactingSince = nil
        s.leftWork = false
        s.endedAt = Date()
    }

    /// A call announced (PreToolUse): kept a moment, so the permission request for it (which has no id) finds
    /// its id, and the request already heard gets it.
    private func announce(_ s: ClaudeSession, _ c: ClaudeSession.Call) {
        s.announced.append(c)
        if s.announced.count > 16 { s.announced.removeFirst(s.announced.count - 16) }
        for i in s.awaited.indices where s.awaited[i].useID == nil && s.awaited[i].agentID == c.agentID
            && s.awaited[i].matches(c.tool, c.input, useID: nil) {
            s.awaited[i].useID = c.useID
        }
    }

    /// Claude waits for you on this call (its permission, its question, its plan): once per call.
    private func waitOn(_ s: ClaudeSession, _ call: ClaudeSession.Call) {
        var c = call
        if c.useID == nil {
            c.useID = s.announced.last { $0.agentID == c.agentID && $0.matches(c.tool, c.input, useID: nil) }?.useID
        }
        if let i = s.awaited.firstIndex(where: { $0.matches(c.tool, c.input, useID: c.useID) }) {
            if s.awaited[i].useID == nil { s.awaited[i].useID = c.useID }
        } else {
            s.awaited.append(c)
        }
    }

    /// A new plan or question of the main agent replaces those of the same tool it still waits on: Claude asks
    /// them one at a time, so those are over, refused in Claude (a refusal has no end event: Claude plans again,
    /// or asks again). Without this, a plan refused then redone kept the session "waiting for you" through the
    /// whole work that followed. Their requests still on the card go back to Claude, nothing decided; with
    /// `byRequest` (the call comes with its own request), all of that tool's are older. A subagent's stay.
    /// True when one was replaced.
    @discardableResult
    private func supersede(_ s: ClaudeSession, _ c: ClaudeSession.Call, byRequest: Bool) -> Bool {
        guard c.agentID == nil, Self.answeredInClaudeOnly.contains(c.tool) else { return false }
        let before = s.awaited.count
        s.awaited.removeAll { $0.agentID == nil && $0.tool == c.tool && !$0.matches(c.tool, c.input, useID: c.useID) }
        var replaced = s.awaited.count < before
        for a in s.asks where a.isOpen && a.event.agentID == nil && a.event.toolName == c.tool
            && (byRequest || !ClaudeSession.Call.sameInput(tool: c.tool, a.event.toolInput, c.input)) {
            a.pass()
            replaced = true
        }
        s.asks.removeAll { !$0.isOpen }
        return replaced
    }

    /// Nothing holds the session any more (no request on the card, no call awaited, no other wait): back to
    /// work. Something still does: the card says what.
    private func release(_ s: ClaudeSession) {
        guard s.state == .waiting else { return }
        if s.asks.isEmpty, s.awaited.isEmpty, s.inputWait == nil {
            s.state = .working
            s.question = nil
            s.restoredWait = false
        } else if s.asks.isEmpty, s.inputWait == nil, !s.restoredWait, let c = s.awaited.last {
            let cwd = s.cwd
            s.waitingFor { Self.waitText(c, cwd: cwd) }
        }
    }

    /// What the card says while Claude waits on this call (`cwd`: the session's folder).
    static func waitText(_ c: ClaudeSession.Call, cwd: String) -> String {
        guard c.tool == "AskUserQuestion" || c.tool == "ExitPlanMode" else {
            return c.texts("demande " + cwd) { permissionText(tool: c.tool, input: c.input, roots: [c.cwd, cwd]) }
        }
        return question(tool: c.tool, input: c.input) ?? describe(tool: c.tool, input: c.input)
    }

    private func notification(_ e: ClaudeEvent, _ s: ClaudeSession) {
        let type = e.notificationType
        // Shown just before an Esc but heard just after it (each hook runs on its own): the round is over.
        // (A subagent's question after the turn, `agent_needs_input`, is no leftover: only the time counts here.)
        if type != "idle_prompt", type != "quota_auto_resume_fired", let ended = s.endedAt, s.state != .working || s.onTasks,
           Date().timeIntervalSince(ended) < 5 { return }
        switch type {
        case "permission_prompt",
             nil where (e.message ?? "").lowercased().contains("permission"):     // older Claude Code: no type
            // Already on the card (PermissionRequest comes first): no second alert.
            guard s.asks.isEmpty else { return }
            let first = s.state != .waiting
            s.state = .waiting
            let raw = e.message ?? ""
            let english = "Claude needs your permission to use "
            let cwd = s.cwd
            // Without a PermissionRequest hook: the call announced last and not over yet.
            if let c = s.awaited.last ?? s.announced.last { s.waitingFor { Self.waitText(c, cwd: cwd) } }
            else if raw.hasPrefix(english) { let what = String(raw.dropFirst(english.count)); s.waitingFor { txt.allow(what) } }
            else if !raw.isEmpty { s.question = raw }
            else { s.waitingFor { txt.needsPermission } }
            needsYou(s, urgent: first)

        case "elicitation_dialog", "elicitation_url_dialog":
            waitForForm(s, opensPage: type == "elicitation_url_dialog")

        case "agent_needs_input", "quota_auto_resume_stale":
            // Claude waits for you somewhere Bip has no buttons for: the card opens its window.
            let first = s.state != .waiting
            s.state = .waiting
            s.inputWait = .other
            s.waitingFor { type == "agent_needs_input" ? txt.agentNeedsInput : txt.usageLimitLifted }
            needsYou(s, urgent: first)

        case "elicitation_complete", "elicitation_response":
            formAnswered(s)

        case "quota_auto_resume_fired":
            // The usage limit reset and Claude carries on with the task.
            s.failure = nil
            s.inputWait = nil
            s.awaited.removeAll()
            s.endedAt = nil
            if s.state != .working { s.workStart = Date() }
            s.state = .working
            s.question = nil
            s.doing { txt.thinking }
            bot.claudeStarted(project: s.project)

        case "idle_prompt":
            // A minute after the end of the turn (never while Claude itself asks you something): still working,
            // or still waiting on its own question, plan or request, means an Esc Bip didn't hear about.
            if mayBeStopped(s) { interrupted(s) }

        default:
            break
        }
    }

    /// An MCP server's form or page waits for you in Claude: Bip has no buttons for it, the card opens its window
    /// and says who asks, and what (from the Elicitation event; the notification only says that it waits).
    private func waitForForm(_ s: ClaudeSession, opensPage: Bool) {
        let first = s.state != .waiting
        s.state = .waiting
        s.inputWait = .mcp
        let server = Self.oneLine(s.form?.server ?? "", 30), message = Self.oneLine(s.form?.message ?? "", 100)
        s.waitingFor {
            server.isEmpty || message.isEmpty ? (opensPage ? txt.mcpOpensPage : txt.mcpNeedsInput)
                : opensPage ? txt.mcpOpensPage(server, message) : txt.mcpAsks(server, message)
        }
        needsYou(s, urgent: first)
    }

    private func formAnswered(_ s: ClaudeSession) {
        s.form = nil
        guard s.inputWait == .mcp else { return }
        s.inputWait = nil
        release(s)
    }

    /// Claude may have been stopped (Esc) without Bip hearing of it, in a Claude Code without Interrupt: it works,
    /// or waits on a call of its own with nothing held on the card (a question, a plan, a request the hook gave
    /// up on, an MCP form). Not a subagent's request, nor an agent's question or a usage limit: those can come
    /// after the turn's end.
    private func mayBeStopped(_ s: ClaudeSession) -> Bool {
        guard s.compactingSince == nil, !s.onTasks else { return false }
        if s.state == .working { return true }
        return s.state == .waiting && s.asks.isEmpty && s.inputWait != .other && s.awaited.allSatisfy { $0.agentID == nil }
    }

    /// Where the transcripts watched are read: off the main thread, one at a time.
    private let escQueue = DispatchQueue(label: "local.bip.esc", qos: .utility)

    /// An Esc leaves a mark in the transcript, in every Claude Code: heard as it is written, for a session at work
    /// whose Claude Code hasn't sent any Interrupt (Bip can only ask for that event once every Claude Code of this
    /// Mac knows it). It used to be looked for every 30 s, after 20 s of silence: he went on typing meanwhile.
    private func watchForEsc(_ s: ClaudeSession) {
        guard !s.sendsInterrupt, mayBeStopped(s), let path = s.transcript else { return s.escWatch = nil }
        guard s.escWatch?.path != path else { return }
        let id = s.id
        var due = false             // on `escQueue`: several lines written at once, one look
        s.escWatch = TranscriptWatch(path, on: escQueue) { [weak self] in
            guard let self, !due else { return }
            due = true
            self.escQueue.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                due = false
                // Most lines aren't it: its last 16 KB, searched as bytes, then read for good only if it is there.
                guard let end = Self.tail(path, 16 << 10), end.range(of: Self.escMark, options: .backwards) != nil,
                      let at = Self.interruption(path) else { return }
                DispatchQueue.main.async {
                    // Of this round: you may have written again since.
                    guard let self, let s = self.sessions[id], s.transcript == path, self.mayBeStopped(s),
                          at >= s.promptedAt ?? s.workStart else { return }
                    self.interrupted(s)
                    self.bot.claudeMode = self.overall
                    self.changed()
                }
            }
        }
    }
    private static let escMark = Data("[Request interrupted by user".utf8)

    /// Stopped without an Interrupt event (a Claude Code too old to send it): the session rests.
    private func interrupted(_ s: ClaudeSession) {
        endTurn(s)
        s.state = .idle
        s.doing { txt.interrupted }
        s.agents.removeAll()
    }

    /// One bubble per live session: those waiting for you first, then working, then just finished; the one silent
    /// for longest first. The column keeps its own order from there (see `ColumnOrder`).
    var bubbleModels: [BubbleModel] {
        func rank(_ s: ClaudeSession) -> Int { s.state == .waiting ? 0 : s.state == .working || s.compactingSince != nil ? 1 : 2 }
        return sessions.values
            .filter { $0.state != .idle || $0.failure != nil || $0.compactingSince != nil }
            .sorted { (rank($0), $0.lastEvent) < (rank($1), $1.lastEvent) }
            .map { s in
                let n = Self.names(s)
                let state: BubbleModel.State = s.state == .waiting ? .waiting
                    : s.state == .working || s.compactingSince != nil ? .working
                    : s.state == .done ? .done : .error
                let ask = s.state == .waiting ? s.asks.first : nil
                let card = s.duet && s.state == .waiting ? s.duetCard : nil      // Duet's own question, with its answers
                // Nothing to answer on the card: the call Claude waits on, which the card names (its plan, its
                // questions, a request the hook gave up on). Not while it waits elsewhere (an MCP form…).
                let held = s.state == .waiting && ask == nil && s.inputWait == nil ? s.awaited.last : nil
                let tool = ask?.event.toolName ?? held?.tool
                let input = ask?.event.toolInput ?? held?.input ?? [:]
                let texts = ask?.texts ?? held?.texts ?? CardTexts()
                var questions = ask == nil || tool != "AskUserQuestion" ? [] : texts("questions") { Self.questions(tool: tool, input: input) ?? [] }
                if let card {
                    questions = [CardQuestion(text: card.question, options: card.options, notes: card.options.map { _ in "" }, several: false)]
                }
                return BubbleModel(id: s.id, title: n.title, subtitle: n.subtitle, state: state, line: Self.line(s),
                                   since: s.compactingSince ?? s.workStart, ask: ask?.id ?? card.map { _ in s.duetAsk },
                                   questions: questions,
                                   detail: tool == nil ? nil : texts("détail") { Self.fullText(tool: tool, input: input, buttons: ask != nil) },
                                   detailIsCode: tool.map { $0 != "ExitPlanMode" && $0 != "AskUserQuestion" } ?? false,
                                   agents: s.state == .working && !s.onTasks ? s.agents.count : 0,
                                   always: ask?.always.flatMap { o in texts("bouton") { SessionBubble.alwaysTitle(o) } },
                                   duet: s.duet)
            }
    }

    /// Clicking a session's bubble: bring its window forward, and put away a finished (or failed) one.
    func openFromBubble(_ id: String) {
        open(sessionID: id)
        putAway(id)
    }

    /// Its "✕": a finished (or failed) one goes, you stay where you are. Nothing is told to Claude; the session comes
    /// back as soon as it works again.
    func putAway(_ id: String) {
        guard let s = sessions[id], s.state == .done || s.failure != nil else { return }
        if s.state == .done { s.state = .idle }
        s.failure = nil
        changed()
    }

    // MARK: - Permission requests answered on the card

    /// Tools whose "permission" is really a question for you (answers to pick, a plan to read): Claude keeps
    /// them, except the questions the card can ask in full (see `questions`).
    static let answeredInClaudeOnly: Set<String> = ["AskUserQuestion", "ExitPlanMode"]
    static let maxAsks = 8

    private func received(_ a: PermissionAsk) {
        guard !isClosed(a.event), let tool = a.event.toolName, let call = ClaudeSession.Call(a.event) else { return a.pass() }
        let s = touch(a.event)
        guard !Self.controlOfTheMac.contains(tool) else { return a.pass() }     // its card: see `expectAppAsk`
        if s.restoredWait {      // a new request: what it waited on before Bip restarted is behind it
            s.restoredWait = false
            s.awaited.removeAll()
        }
        let replaced = supersede(s, call, byRequest: true)
        waitOn(s, call)          // Claude asks it now, on the card or only in Claude
        guard !Self.answeredInClaudeOnly.contains(tool) || Self.questions(tool: tool, input: a.event.toolInput) != nil,
              sessions.values.reduce(0, { $0 + $1.asks.count }) < Self.maxAsks else { return a.pass() }
        let first = s.state != .waiting || replaced
        s.asks.append(a)
        s.state = .waiting
        let cwd = s.cwd
        if tool == "AskUserQuestion" { s.question = Self.question(tool: tool, input: a.event.toolInput) }
        else { s.waitingFor { Self.waitText(call, cwd: cwd) } }
        needsYou(s, urgent: first)
        bot.claudeMode = overall
        changed()
        tip(.answer)
        watchCommands()
    }

    // MARK: Allowed in Claude

    private var commandTimer: Timer?

    /// Claude stops the hook when you deny in its own window, not when you allow there: the hook would hold
    /// the card until the tool ends, an hour perhaps. A command shows when it starts: Claude runs it as a child
    /// of its own process. Looked for every 2 s while a command's card is up, and only then.
    private func watchCommands() {
        let waiting = sessions.values.contains { s in s.pid != nil && s.asks.contains { $0.event.toolName == "Bash" } }
        guard waiting else {
            commandTimer?.invalidate()
            commandTimer = nil
            return
        }
        guard commandTimer == nil else { return }
        commandTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.lookForCommands() }
        commandTimer?.tolerance = 1
    }

    private func lookForCommands() {
        var found = false
        for s in sessions.values {
            guard let pid = s.pid else { continue }
            let started = s.asks.filter { a in
                a.event.toolName == "Bash"
                    && (a.event.toolInput["command"] as? String).map { Self.hasStarted($0, under: pid, since: a.opened) } ?? false
            }
            guard !started.isEmpty else { continue }
            found = true
            for a in started {
                a.pass()                // nothing decided: Claude already has your answer
                forget(a, in: s)
            }
            s.asks.removeAll { !$0.isOpen }
            release(s)
        }
        if found {
            bot.claudeMode = overall
            changed()
        }
        watchCommands()
    }

    /// Claude started this very command after `since`: a child of its process (`pid`) whose arguments hold it
    /// whole, quoted as Claude Code does for its shell (`eval '…'`; 2.1.232 and 2.1.352, checked).
    static func hasStarted(_ command: String, under pid: Int32, since: Date) -> Bool {
        var children = [pid_t](repeating: 0, count: 512)
        guard proc_listchildpids(pid, &children, Int32(children.count * MemoryLayout<pid_t>.size)) > 0 else { return false }
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let quoted = Set([command, trimmed]).map { Data(("eval '" + $0.replacingOccurrences(of: "'", with: "'\"'\"'") + "'").utf8) }
        for child in children where child > 0 {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(child, PROC_PIDTBSDINFO, 0, &info, size) == size,
                  TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1e6 >= since.timeIntervalSince1970,
                  let arguments = arguments(of: child) else { continue }
            if quoted.contains(where: { arguments.range(of: $0) != nil }) { return true }
        }
        return false
    }

    /// A process's arguments as the system keeps them (one of yours; nil for anyone else's).
    private static func arguments(of pid: pid_t) -> Data? {
        var name = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var data = Data(count: size)
        let ok = data.withUnsafeMutableBytes { sysctl(&name, 3, $0.baseAddress, &size, nil, 0) == 0 }
        return ok ? data.prefix(size) : nil
    }

    /// The hook let go before you answered on the card.
    private func askGone(_ a: PermissionAsk) {
        guard let s = sessions[a.event.session], s.asks.contains(where: { $0 === a }) else { return }
        s.asks.removeAll { $0 === a }
        // Well before its time: Claude stopped the hook because you answered in Claude. On time: the hook
        // gave up, and Claude's own question is still there, so the card stays (with its link, without buttons).
        let answeredInClaude = Date().timeIntervalSince(a.opened) < a.wait - 1
        if answeredInClaude {
            forget(a, in: s)
            release(s)
        }
        bot.claudeMode = overall
        changed()
    }

    /// A click on Allow or Deny.
    func answer(sessionID: String, ask id: UUID, allow: Bool) {
        guard let s = sessions[sessionID], let a = s.asks.first(where: { $0.id == id }),
              a.event.toolName != "AskUserQuestion" else { return }      // a question is answered by `reply` only
        settle(s, a) { a.answer(allow: allow) }
        if allow { allowedOnCard(s, a) }
    }

    /// A click on "Always allow".
    func always(sessionID: String, ask id: UUID) {
        guard let s = sessions[sessionID], let a = s.asks.first(where: { $0.id == id }), a.always != nil else { return }
        settle(s, a) { a.answerAlways() }
        allowedOnCard(s, a)
    }

    /// Your answers to Claude's questions, all of them at once. The questions and their options are read again from the
    /// request itself.
    func reply(sessionID: String, ask id: UUID, _ replies: [CardReply]) {
        if let s = sessions[sessionID], s.duet { return reply(duet: s, ask: id, replies) }
        guard let s = sessions[sessionID], let a = s.asks.first(where: { $0.id == id }),
              let qs = Self.questions(tool: a.event.toolName, input: a.event.toolInput), let answers = Self.answers(to: qs, replies) else { return }
        settle(s, a) { a.answer(answers) }
    }

    /// Your pick on Duet's card: that button, pressed in Duet. Not pressed (the card changed or left): the buttons come back.
    private func reply(duet s: ClaudeSession, ask id: UUID, _ replies: [CardReply]) {
        guard s.duetAsk == id, let card = s.duetCard, let i = replies.first?.picked.first, card.options.indices.contains(i) else { return }
        duetWatch.press(card.options[i], of: card) { [weak self, weak s] pressed in
            guard !pressed, let self, let s, s.duetAsk == id else { return }
            s.duetAsk = UUID()
            self.changed()
        }
    }

    /// What Claude is told, per question; nil (nothing is sent) unless each one has its answer: one option or your own
    /// words, or for a question that takes several, at least one of them.
    static func answers(to questions: [CardQuestion], _ replies: [CardReply]) -> [String: String]? {
        guard replies.count == questions.count else { return nil }
        var out: [String: String] = [:]
        for (q, r) in zip(questions, replies) {
            guard r.answers(q) else { return nil }
            out[q.text] = (r.picked.sorted().map { q.options[$0] } + (r.words.isEmpty ? [] : [r.words])).joined(separator: ", ")
        }
        return out
    }

    private func settle(_ s: ClaudeSession, _ a: PermissionAsk, _ reply: () -> Void) {
        s.asks.removeAll { $0 === a }
        guard a.isOpen else { changed(); return }
        reply()
        forget(a, in: s)         // answered: a denied call has no end to wait for
        release(s)
        bot.claudeMode = overall
        changed()
    }

    /// The request was answered (here or in Claude): its call no longer holds the session.
    private func forget(_ a: PermissionAsk, in s: ClaudeSession) {
        s.awaited.removeAll { $0.agentID == a.event.agentID && $0.matches(a.event.toolName, a.event.toolInput, useID: nil) }
    }

    /// Claude Code asked first, as for any tool: the call only starts now, and Claude's app may ask in its turn.
    private func allowedOnCard(_ s: ClaudeSession, _ a: PermissionAsk) {
        guard var call = ClaudeSession.Call(a.event) else { return }
        call.useID = call.useID ?? s.announced.last { $0.agentID == call.agentID && $0.matches(call.tool, call.input, useID: nil) }?.useID
        expectAppAsk(s, call)
    }

    // MARK: Asked by Claude's app itself

    /// Control of an app or of the whole screen. Its PermissionRequest is left to Claude: an Allow from the card doesn't
    /// settle it (Claude's app still waits for its own answer), and one comes even with nothing to ask you, the app being
    /// allowed already (both seen with 2.1.354). What tells is a call that lasts.
    static let controlOfTheMac: Set<String> = ["mcp__computer-use__request_access", "mcp__computer-use__request_full_control"]
    /// The tools for which Claude's app has a request of its own: that control, a site, a folder to pick. For the last
    /// two, a PermissionRequest gives the card its buttons; the app may still ask once the call has started, and Claude
    /// Code then says nothing until it ends. (A site or a file asked for in the middle of an ordinary browser tool
    /// can't be told from a slow page: not here.)
    static let askedByApp = controlOfTheMac.union(["mcp__Claude_Browser__request_access", "mcp__ccd_directory__request_directory"])
    /// Nothing to ask you (allowed already, no such app), these calls end within a second (measured: 1 s at most);
    /// with your OK to wait for, never in less than 2.8 s.
    static let appAskDelay: TimeInterval = 2

    /// Such a call started, with no request on the card: if it isn't over in a moment, the app is asking you. The card
    /// says what, without buttons (only the app can take the answer): a click opens the session.
    private func expectAppAsk(_ s: ClaudeSession, _ call: ClaudeSession.Call) {
        guard Self.askedByApp.contains(call.tool), !s.unattended else { return }
        func underWay(_ s: ClaudeSession) -> Bool {
            func same(_ c: ClaudeSession.Call) -> Bool { c.agentID == call.agentID && c.matches(call.tool, call.input, useID: call.useID) }
            return sessions[s.id] === s && s.announced.contains(where: same) && !s.awaited.contains(where: same)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.appAskDelay) { [weak self, weak s] in
            guard let self, let s, underWay(s) else { return }
            let path = Self.transcript(of: call, in: s)
            self.escQueue.async {
                let over = Self.hasResult(call, in: path)       // refused by Claude itself: that call has no end event
                DispatchQueue.main.async {
                    guard !over, underWay(s) else { return }
                    let first = s.state != .waiting, cwd = s.cwd
                    s.state = .waiting
                    self.waitOn(s, call)
                    s.waitingFor { Self.waitText(call, cwd: cwd) }
                    self.needsYou(s, urgent: first)
                    self.bot.claudeMode = self.overall
                    self.changed()
                }
            }
        }
    }

    /// While the card shows such a request, the transcript is watched for the call's result: Claude may refuse it by
    /// itself a few seconds late (auto mode takes a moment to decide), and no event says so.
    private func watchAppAsk(_ s: ClaudeSession) {
        guard s.state == .waiting, let call = s.awaited.last(where: { Self.askedByApp.contains($0.tool) && $0.useID != nil }),
              let path = Self.transcript(of: call, in: s) else { return s.appAskWatch = nil }
        guard s.appAskWatch?.path != path else { return }
        let id = s.id
        let look = { [weak self] in
            guard Self.hasResult(call, in: path) else { return }
            DispatchQueue.main.async {
                guard let self, let s = self.sessions[id], s.awaited.contains(where: { $0.useID == call.useID }) else { return }
                s.appAskWatch = nil
                s.announced.removeAll { $0.useID == call.useID }
                s.awaited.removeAll { $0.useID == call.useID }
                self.release(s)
                self.bot.claudeMode = self.overall
                self.changed()
            }
        }
        s.appAskWatch = TranscriptWatch(path, on: escQueue, look)
        escQueue.async(execute: look)           // written meanwhile
    }

    /// Where this call's result is written: a subagent has a transcript of its own, next to the session's.
    private static func transcript(of call: ClaudeSession.Call, in s: ClaudeSession) -> String? {
        guard let path = s.transcript, let agent = call.agentID else { return s.transcript }
        return (path as NSString).deletingPathExtension + "/subagents/agent-\(agent).jsonl"
    }

    /// Its number alone proves nothing: Claude Code (2.1.354) also writes it as the call starts ("data-flow-records").
    private static func hasResult(_ call: ClaudeSession.Call, in path: String?) -> Bool {
        guard let path, let id = call.useID, let end = tail(path, 256 << 10) else { return false }
        let number = Data("\"tool_use_id\":\"\(id)\"".utf8), result = Data("\"type\":\"tool_result\"".utf8)
        return end.split(separator: 0x0A).contains { $0.range(of: number) != nil && $0.range(of: result) != nil }
    }

    /// What Claude's app asks, on the card. Nil for any other tool.
    private static func appAskText(tool: String, input: [String: Any]) -> String? {
        switch tool {
        case "mcp__computer-use__request_access":
            let apps = (input["apps"] as? [String] ?? []).map { oneLine(appName($0), 40) }.filter { !$0.isEmpty }
            return apps.isEmpty ? txt.allowControl : txt.allowControl(apps.prefix(3).joined(separator: ", ") + (apps.count > 3 ? " +\(apps.count - 3)" : ""))
        case "mcp__computer-use__request_full_control": return txt.allowFullControl
        case "mcp__Claude_Browser__request_access": return txt.allowSite(codeLine(input["url"] as? String ?? txt.aWebPage, 60))
        case "mcp__ccd_directory__request_directory":
            guard let path = input["path"] as? String, !path.isEmpty else { return txt.pickFolder }
            return txt.allowFolder(cardPath(path, roots: []).name)
        default: return nil
        }
    }

    /// An app Claude names by its identifier ("com.apple.TextEdit"), as the Finder shows it; anything else as it is.
    private static func appName(_ s: String) -> String {
        guard s.contains("."), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: s) else { return s }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// The round ended or moved on: whatever is still open is Claude's to ask.
    private func passAll(_ s: ClaudeSession) {
        for a in s.asks { a.pass() }
        s.asks.removeAll()
    }

    /// Claude's questions, one to four of them, each with 2 to 4 options, as Claude Code asks them: answerable from the
    /// card. Anything else (two questions or two options with the same words: one answer could pass for the other's)
    /// stays Claude's to ask.
    static func questions(tool: String?, input: [String: Any]) -> [CardQuestion]? {
        guard tool == "AskUserQuestion", input["answers"] == nil,
              let qs = input["questions"] as? [[String: Any]], (1...4).contains(qs.count) else { return nil }
        func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let out = qs.compactMap { q -> CardQuestion? in
            guard let text = q["question"] as? String, !blank(text),
                  let options = q["options"] as? [[String: Any]], (2...SessionBubble.maxOptions).contains(options.count) else { return nil }
            let labels = options.compactMap { $0["label"] as? String }
            guard labels.count == options.count, !labels.contains(where: blank), Set(labels).count == labels.count else { return nil }
            let notes = options.map { ($0["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            return CardQuestion(text: text, options: labels, notes: notes, several: q["multiSelect"] as? Bool == true)
        }
        return out.count == qs.count && Set(out.map(\.text)).count == out.count ? out : nil
    }

    /// What a session is doing, in a few words: its question, its summary, or its current action.
    static func line(_ s: ClaudeSession) -> String {
        if s.state == .waiting, let a = s.asks.first, let tool = a.event.toolName {
            return a.texts("demande " + s.cwd) {
                tool == "AskUserQuestion" ? question(tool: tool, input: a.event.toolInput) ?? permissionText(a.event, cwd: s.cwd)
                    : permissionText(a.event, cwd: s.cwd)
            }
        }
        if s.compactingSince != nil, s.state != .waiting { return txt.compacting }
        if s.state == .idle, let f = s.failure { return f }
        switch s.state {
        case .waiting: return s.question ?? txt.waitingForAnswer
        case .working where s.onTasks && !s.tasks.isEmpty:
            let now = Date()
            return txt.inBackground(max(1, s.tasks.filter { $0.isWork(at: now) }.count))
        case .done: return s.tasks.isEmpty ? s.summary ?? txt.finished : txt.finishedWithBackground(s.tasks.count)
        default: return s.activity
        }
    }

    /// A session's name as Claude shows it ("Fix login bug"), with its project below.
    /// Untitled (e.g. a fresh terminal session): its folder, as `names(cwd:fallback:)` reads it.
    static func names(_ s: ClaudeSession) -> (title: String, subtitle: String) {
        let folder = names(cwd: s.cwd, fallback: s.project)
        guard let title = s.title else { return folder }
        return (title, folder.subtitle.isEmpty ? folder.title : folder.subtitle)
    }

    /// Readable names: a worktree ".../repo/.claude/worktrees/fix-login-3fa2c1" becomes "Fix login" (repo),
    /// anything else its folder name.
    static func names(cwd: String, fallback: String) -> (title: String, subtitle: String) {
        func pretty(_ raw: String) -> String {
            var t = raw
            if let r = t.range(of: "-[0-9a-f]{6}$", options: .regularExpression) { t.removeSubrange(r) }
            t = t.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            return t.prefix(1).uppercased() + t.dropFirst()
        }
        let c = (cwd as NSString).pathComponents
        if let i = c.lastIndex(of: "worktrees"), i >= 2, c[i - 1] == ".claude", i + 1 < c.count {
            return (pretty(c[i + 1]), pretty(c[i - 2]))
        }
        return (pretty(c.last.map { $0 == "/" ? fallback : $0 } ?? fallback), "")
    }

    static func question(tool: String, input: [String: Any]) -> String? {
        if tool == "ExitPlanMode" { return txt.planReady }
        let qs = input["questions"] as? [[String: Any]]
        return (qs?.first?["question"] as? String) ?? (input["question"] as? String)
    }

    /// What the card says of a permission request (`cwd`: the session's folder).
    private static func permissionText(_ e: ClaudeEvent, cwd: String) -> String {
        permissionText(tool: e.toolName ?? "", input: e.toolInput, roots: [e.cwd, cwd])
    }

    /// What the permission card says if this tool turns out to need your OK. `roots`: the folders a file is
    /// named from (the call's, the session's): "Sources/Bot.swift", or in full and "outside the project".
    static func permissionText(tool: String, input: [String: Any], roots: [String] = []) -> String {
        switch tool {
        case "Bash":
            let text = txt.allow(codeLine(input["command"] as? String ?? txt.aCommand, commandRoom(input)))
            // Said before the command, which could otherwise write the same words itself.
            return unsandboxed(input) ? txt.outsideSandbox + " · " + text : text
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            let path = (input[tool == "NotebookEdit" ? "notebook_path" : "file_path"] as? String) ?? ""
            let place = path.isEmpty ? (name: txt.aFile, outside: false) : cardPath(path, roots: roots)
            var notes = place.outside ? [txt.outsideProject] : []
            if let d = lineDelta(tool: tool, input: input) {
                // Write replaces a whole file: how long it will be, not lines "added" (a new file: they all are).
                notes.append(tool == "Write" && !path.isEmpty && FileManager.default.fileExists(atPath: path)
                    ? txt.rewritten(d.added) : txt.lineDelta(added: d.added, removed: d.removed))
            }
            let text = txt.allowEdit(place.name)
            return notes.isEmpty ? text : text + " (" + notes.joined(separator: ", ") + ")"
        case "Read":
            guard let path = input["file_path"] as? String, !path.isEmpty else { break }
            let place = cardPath(path, roots: roots)
            return txt.allow(txt.reading(place.name)) + (place.outside ? " (\(txt.outsideProject))" : "")
        case "Grep", "Glob", "LS":
            // Where it looks, when Claude says it: your whole home isn't the project.
            guard let path = input["path"] as? String, !path.isEmpty else { break }
            let place = cardPath(path, roots: roots)
            return txt.allow(describe(tool: tool, input: input)) + " (" + place.name + (place.outside ? ", \(txt.outsideProject)" : "") + ")"
        case "WebFetch": return txt.allowFetch(codeLine(input["url"] as? String ?? txt.aWebPage, 60))
        default:
            if let text = appAskText(tool: tool, input: input) { return text }
            // An MCP tool: its server and the tool itself (`create_issue` and `delete_repo` aren't the same OK).
            if let name = mcpName(tool) { return txt.allow(oneLine(name, 90)) }
            // Another tool that runs a command (Monitor, PowerShell): the command, as for Bash.
            if let c = input["command"] as? String, !c.isEmpty {
                let text = txt.allow(tool + " · " + codeLine(c, commandRoom(input) - tool.count - 3))
                return unsandboxed(input) ? txt.outsideSandbox + " · " + text : text
            }
        }
        return txt.allow(describe(tool: tool, input: input))
    }

    /// `shownPath` on a card, nothing hidden in it; a long one is cut in its middle: its file's name shows.
    private static func cardPath(_ path: String, roots: [String]) -> (name: String, outside: Bool) {
        let place = shownPath(path, roots: roots)
        return (codeLine(place.name, 70), place.outside)
    }

    /// Claude asks to run this command without its sandbox.
    private static func unsandboxed(_ input: [String: Any]) -> Bool { input["dangerouslyDisableSandbox"] as? Bool == true }

    /// How much of a command fits on its card's three lines, what is said before it included.
    private static func commandRoom(_ input: [String: Any]) -> Int { unsandboxed(input) ? 68 : 90 }

    /// An MCP tool's name (`mcp__server__tool`) as "server › tool"; nil for any other tool.
    static func mcpName(_ tool: String) -> String? {
        guard tool.hasPrefix("mcp__") else { return nil }
        let parts = tool.dropFirst(5).components(separatedBy: "__")
        guard let server = parts.first, !server.isEmpty else { return nil }
        let name = parts.dropFirst().joined(separator: "__")
        return name.isEmpty ? server : server + " › " + name
    }

    /// A file as a card names it: from the folder it is in among `roots` (the call's, the session's), the
    /// shortest ("Sources/Bot.swift"); in none of them, in full ("~/.zshrc") and outside the project. "." and
    /// ".." count before anything else, so "project/../.ssh/key" is outside; a symbolic link counts as the file
    /// it leads to ("project/notes" → "~/.zshrc": that one, outside). No folder known: in full.
    static func shownPath(_ path: String, roots: [String]) -> (name: String, outside: Bool) {
        let named = roots.filter { !$0.isEmpty }.map { normalized($0, base: "/") }
        let asked = normalized(path, base: named.first ?? "/")
        let real = followed(asked), realFolders = named.map(followed)
        // Through a link out of every folder: the file really written. Otherwise the path as Claude gave it.
        let leaves = !realFolders.contains { real == $0 || $0 == "/" || real.hasPrefix($0 + "/") }
        let p = leaves ? real : asked
        let folders = leaves ? realFolders : named + realFolders
        var best: String?
        for r in folders {
            let rel: String
            if p == r { rel = (p as NSString).lastPathComponent }
            else if r == "/" { rel = String(p.dropFirst()) }
            else if p.hasPrefix(r + "/") { rel = String(p.dropFirst(r.count + 1)) }
            else { continue }
            if best.map({ rel.count < $0.count }) ?? true { best = rel }
        }
        if let best { return (best, false) }
        let home = normalized(NSHomeDirectory(), base: "/")
        let full = p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p
        return (full, !folders.isEmpty)
    }

    /// An absolute path with its "." and ".." worked out, without looking at the disk (a relative one from
    /// `base`, "~" from the home folder).
    static func normalized(_ path: String, base: String) -> String {
        let full = path.hasPrefix("/") ? path
            : path == "~" || path.hasPrefix("~/") ? NSHomeDirectory() + path.dropFirst()
            : base + "/" + path
        var parts: [Substring] = []
        for c in full.split(separator: "/") where c != "." {
            if c == ".." { _ = parts.popLast() } else { parts.append(c) }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// A normalized path with its symbolic links followed, even to a file that doesn't exist yet (writing through
    /// such a link creates it). A loop of links: as it is after 40.
    static func followed(_ path: String) -> String {
        var left = path.split(separator: "/").map(String.init), done = "", links = 0
        while !left.isEmpty {
            let next = done + "/" + left.removeFirst()
            if links < 40, let to = try? FileManager.default.destinationOfSymbolicLink(atPath: next) {
                links += 1
                let target = normalized(to.hasPrefix("/") ? to : done + "/" + to, base: "/")
                left = target.split(separator: "/").map(String.init) + left
                done = ""
            } else {
                done = next
            }
        }
        return done.isEmpty ? "/" : done
    }

    /// A command, an address or a tool's argument on one line of a card: like `oneLine`, but each line end shows
    /// as "⏎" (a space would let a line after a `# comment` pass for the comment's own words), and too long, it
    /// is cut in its middle: its end (`| sh`, `&& rm`) is what you allow too, and shows without hovering.
    static func codeLine(_ s: String, _ n: Int) -> String {
        // Each end is enough for its part, however long the text is.
        let long = s.utf8.count > 8192
        func line(_ part: Substring) -> String {
            visible(String(part)).split(separator: "\n").map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
                .filter { !$0.isEmpty }.joined(separator: " ⏎ ")
        }
        let start = line(long ? s.prefix(4096) : s[...])
        guard long || start.count > n else { return start }
        let end = long ? line(s.suffix(4096)) : start
        let tail = n * 2 / 5
        return start.prefix(n - tail) + " … " + end.suffix(tail)
    }

    /// One line for a card: every run of spaces, tabs and line ends a single space, nothing hidden (`visible`),
    /// cut at `n` characters with "…". A command's next step keeps its place: "npm test␣␣␣…; curl x|sh" reads
    /// "npm test ; curl x|sh". Only its first 4 KB are read.
    static func oneLine(_ s: String, _ n: Int) -> String {
        let head = s.utf8.count > 4096 ? String(s.prefix(4096)) : s
        let one = visible(head).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return one.count > n || head.utf8.count < s.utf8.count ? String(one.prefix(n)) + "…" : one
    }

    /// What a card shows while you hover it, to read before you answer: the complete command (Bash, its start and
    /// its end if it is too long: `codeExcerpt`), the start of the plan (ExitPlanMode), the questions and their
    /// options (AskUserQuestion, when the card has no buttons for them; with buttons, each one shows its own
    /// description). Nil if the card says it all.
    static func fullText(tool: String?, input: [String: Any], buttons: Bool = true) -> String? {
        switch tool {
        case "Bash":
            // Shown whole on the card already: nothing more to read.
            guard let c = input["command"] as? String, codeLine(c, commandRoom(input)) != c else { return nil }
            return codeExcerpt(c)
        case "Edit":
            return editExcerpt([input])
        case "MultiEdit":
            return (input["edits"] as? [[String: Any]]).flatMap { editExcerpt($0) }
        case "Write":
            return (input["content"] as? String).flatMap { codeExcerpt($0) }
        case "NotebookEdit":
            return (input["new_source"] as? String).flatMap { codeExcerpt($0) }
        case "ExitPlanMode":
            return (input["plan"] as? String).flatMap { planExcerpt($0) }
        case "AskUserQuestion":
            return buttons ? nil : questionList(input)
        case nil:
            return nil
        default:
            // Another tool that runs a command: all of it, as for Bash.
            if let tool, mcpName(tool) == nil, let c = input["command"] as? String, !c.isEmpty { return codeExcerpt(c) }
            // An MCP tool or any other: what it is given, in plain words.
            return argumentList(input)
        }
    }

    /// What an edit changes, for its card: the lines it removes ("− "), then those it adds ("+ "), without the
    /// lines the old and new text share at their start and end, nor the indent all of them share. Each edit of a
    /// MultiEdit in turn, a blank line between; "Every occurrence" before one that replaces them all. Bounded
    /// like any code (`codeExcerpt`).
    static func editExcerpt(_ edits: [[String: Any]]) -> String? {
        func lines(_ s: String) -> [Substring] {
            guard !s.isEmpty else { return [] }
            var l = s.split(separator: "\n", omittingEmptySubsequences: false)
            if s.hasSuffix("\n") { l.removeLast() }
            return l
        }
        var out: [String] = []
        for e in edits {
            guard let old = e["old_string"] as? String, let new = e["new_string"] as? String else { continue }
            let a = lines(visible(old)), b = lines(visible(new))
            var head = 0
            while head < a.count, head < b.count, a[head] == b[head] { head += 1 }
            var tail = 0
            while tail < a.count - head, tail < b.count - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
            let removed = a[head..<(a.count - tail)], added = b[head..<(b.count - tail)]
            guard !removed.isEmpty || !added.isEmpty else { continue }
            let indent = (removed + added).filter { !$0.allSatisfy { $0 == " " } }
                .map { $0.prefix { $0 == " " }.count }.min() ?? 0
            if !out.isEmpty { out.append("") }
            if (e["replace_all"] as? Bool) == true { out.append(txt.everyOccurrence) }
            out += removed.map { "− " + $0.dropFirst(indent) } + added.map { "+ " + $0.dropFirst(indent) }
        }
        return out.isEmpty ? nil : codeExcerpt(out.joined(separator: "\n"))
    }

    /// A tool's arguments in plain words, for its card: "key: value", one per line, in alphabetical order, a
    /// value on one line and cut at 300 characters (a list or an object as JSON). Bounded like any code. Nil
    /// without any.
    static func argumentList(_ input: [String: Any]) -> String? {
        let lines = input.keys.sorted().map { key -> String in
            let text: String
            switch input[key] {
            case let s as String: text = s
            case let n as NSNumber: text = CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : n.stringValue
            case is NSNull, nil: text = "null"
            case let v?:
                text = JSONSerialization.isValidJSONObject(v)
                    ? (try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .withoutEscapingSlashes]))
                        .map { String(decoding: $0, as: UTF8.self) } ?? "\(v)"
                    : "\(v)"
            }
            return oneLine(key, 60) + ": " + codeLine(text, 300)
        }
        return lines.isEmpty ? nil : codeExcerpt(lines.joined(separator: "\n"))
    }

    /// Code as a card shows it (monospaced), in rows of `columns` characters, a long line wrapped as the card
    /// would: each row is one line on the card, so what is shown is exactly what fits. All of it within `rows`;
    /// longer, its first rows, "… N lines …", then its last `tail` rows: the end of a command (`&& rm`, `| sh`,
    /// `> file`) is what you allow, and it always shows. Blank lines at either end go. A huge text (a whole
    /// file written) is only read at its two ends, and its hidden rows are counted from its bytes.
    static func codeExcerpt(_ raw: String, columns: Int = SessionBubble.codeColumns, rows limit: Int = 20, tail: Int = 3) -> String? {
        let cols = max(8, columns), keep = max(1, limit - tail - 1)
        func rows(_ text: String) -> [String] {
            var out: [String] = []
            for line in visible(text).split(separator: "\n", omittingEmptySubsequences: false) {
                var rest = line[...]
                repeat {
                    out.append(String(rest.prefix(cols)))
                    rest = rest.dropFirst(cols)
                } while !rest.isEmpty
            }
            return out
        }
        func blank(_ r: String) -> Bool { r.allSatisfy { $0 == " " } }
        var head: [String], end: [String], hidden: Int
        if raw.utf8.count <= 16 << 10 {
            var all = rows(raw)
            while let f = all.first, blank(f) { all.removeFirst() }
            while let l = all.last, blank(l) { all.removeLast() }
            guard !all.isEmpty else { return nil }
            if all.count <= limit { return all.joined(separator: "\n") }
            head = Array(all.prefix(keep))
            end = Array(all.suffix(tail))
            hidden = all.count - keep - tail
        } else {
            head = rows(String(raw.prefix(keep * (cols + 1))))
            while let f = head.first, blank(f) { head.removeFirst() }
            head = Array(head.prefix(keep))
            end = rows(String(raw.suffix(tail * (cols + 1) * 2)))
            while let l = end.last, blank(l) { end.removeLast() }
            end = Array(end.suffix(tail))
            hidden = max(1, rowCount(raw, columns: cols) - keep - tail)
        }
        return (head + [txt.moreLines(hidden)] + end).joined(separator: "\n")
    }

    /// How many rows of `columns` characters a text takes, counted on its bytes (a character is a code point):
    /// a megabyte in about a millisecond.
    static func rowCount(_ s: String, columns: Int) -> Int {
        var rows = 0, n = 0
        for b in s.utf8 {
            if b == 0x0A {
                rows += max(1, (n + columns - 1) / columns)
                n = 0
            } else if b & 0xC0 != 0x80 {
                n += 1
            }
        }
        return rows + max(1, (n + columns - 1) / columns)
    }

    /// Text from Claude as a card shows it, nothing hidden: line ends become "\n", a tab four spaces, and what
    /// draws nothing or turns the text around (control characters, bidirectional marks, zero-width characters,
    /// tags, the empty braille cell) a visible "�". Kept: the joiners inside an emoji or a word of a script that
    /// uses them (not Latin, Greek nor Cyrillic: "é" followed by one would look like "é" alone), and the
    /// variation selectors after an emoji.
    static func visible(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        var afterCR = false
        var before: Unicode.Scalar?
        for u in s.unicodeScalars {
            defer { afterCR = u.value == 0x0D; before = u }
            switch u.value {
            case 0x0A where afterCR: continue                       // "\r\n": one line end
            case 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029: out.append("\n")
            case 0x09: out.append(contentsOf: "    ".unicodeScalars)
            case 0x00...0x1F, 0x7F...0x9F, 0x061C, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069:
                out.append("\u{FFFD}")
            case 0x2800: out.append("\u{FFFD}")
            case 0x200C, 0x200D:
                let joins = before.map { $0.value >= 0x0590 && !(0x1E00...0x1FFF).contains($0.value) && !$0.properties.isDefaultIgnorableCodePoint
                    || u.value == 0x200D && $0.value == 0xFE0F } ?? false
                out.append(joins ? u : "\u{FFFD}")
            case 0xFE0E, 0xFE0F:
                out.append(before.map { $0.value > 0x7F && $0.properties.isEmoji } == true ? u : "\u{FFFD}")
            default: out.append(u.properties.isDefaultIgnorableCodePoint ? "\u{FFFD}" : u)
            }
        }
        return String(out)
    }

    /// The start of a plan (Markdown) as plain text: at most `lines` lines, "…" if there is more. Headings lose
    /// their `#`, list items become bullets, bold, inline code and links lose their marks; blank lines are
    /// kept one at a time, code fences, rules and table separators go.
    static func planExcerpt(_ plan: String, lines limit: Int = 12) -> String? {
        var out: [String] = []
        var more = false
        plan.enumerateLines { raw, stop in
            guard let line = plainLine(raw) else { return }
            if line.isEmpty {
                if let last = out.last, !last.isEmpty { out.append("") }
                return
            }
            if out.count >= limit {
                more = true
                stop = true
                return
            }
            out.append(line)
        }
        while out.last?.isEmpty == true { out.removeLast() }
        guard !out.isEmpty else { return nil }
        if more { out[out.count - 1] += " …" }
        return out.joined(separator: "\n")
    }

    /// One line of Markdown as plain text; nil for a line that only carries layout (a fence, a rule, a table's
    /// separator). Nested items keep a little of their indent.
    static func plainLine(_ raw: String) -> String? {
        let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return "" }
        if s.hasPrefix("```") || s.hasPrefix("~~~") { return nil }
        let marks = Set(s.filter { !$0.isWhitespace })
        if s.count >= 3, marks.count == 1, let m = marks.first, "-*_=".contains(m) { return nil }          // a rule
        if s.contains("|"), s.contains("-"), s.allSatisfy({ "|-: ".contains($0) }) { return nil }      // a table's separator
        var bullet = ""
        if let r = s.range(of: "^#{1,6}\\s+", options: .regularExpression) {
            s.removeSubrange(r)
            s = s.replacingOccurrences(of: "\\s+#+$", with: "", options: .regularExpression)
        } else if let r = s.range(of: "^>\\s?", options: .regularExpression) {
            s.removeSubrange(r)
        }
        if let r = s.range(of: "^[-*+]\\s+", options: .regularExpression) {
            s.removeSubrange(r)
            bullet = "• "
        }
        s = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        s = s.replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        let pad = String(repeating: "  ", count: min(2, indent / 2))
        let line = pad + bullet + s
        return line.count > 240 ? String(line.prefix(239)) + "…" : line
    }

    /// Claude's questions and their options, one per line, for a card without buttons for them (no hook to answer
    /// through, or not as `questions` wants them). A lone question is already the card's line:
    /// only its options follow. Nil without any option.
    static func questionList(_ input: [String: Any]) -> String? {
        guard let qs = input["questions"] as? [[String: Any]], !qs.isEmpty else { return nil }
        var out: [String] = []
        var anyOption = false
        for q in qs {
            let text = (q["question"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let several = (q["multiSelect"] as? Bool) == true
            if qs.count > 1, !text.isEmpty {
                out.append(several ? text + " (" + txt.severalAnswers + ")" : text)
            } else if several {
                out.append(txt.severalAnswers.prefix(1).uppercased() + txt.severalAnswers.dropFirst())
            }
            for o in q["options"] as? [[String: Any]] ?? [] {
                guard let label = (o["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { continue }
                out.append("• " + label)
                anyOption = true
            }
        }
        return anyOption ? out.joined(separator: "\n") : nil
    }

    /// Lines an edit adds and removes: Edit (old_string → new_string), MultiEdit (each of its edits), Write (content).
    /// Lines the old and new text share at their start and end don't count.
    static func lineDelta(tool: String, input: [String: Any]) -> (added: Int, removed: Int)? {
        func lines(_ s: String) -> [Substring] {
            guard !s.isEmpty else { return [] }
            var l = s.split(separator: "\n", omittingEmptySubsequences: false)
            if s.hasSuffix("\n") { l.removeLast() }
            return l
        }
        func delta(_ old: String, _ new: String) -> (Int, Int) {
            let a = lines(old), b = lines(new)
            var head = 0
            while head < a.count, head < b.count, a[head] == b[head] { head += 1 }
            var tail = 0
            while tail < a.count - head, tail < b.count - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
            return (b.count - head - tail, a.count - head - tail)
        }
        switch tool {
        case "Edit":
            guard let old = input["old_string"] as? String, let new = input["new_string"] as? String else { return nil }
            let d = delta(old, new)
            return (d.0, d.1)
        case "MultiEdit":
            guard let edits = input["edits"] as? [[String: Any]], !edits.isEmpty else { return nil }
            var sum = (added: 0, removed: 0)
            for e in edits {
                guard let old = e["old_string"] as? String, let new = e["new_string"] as? String else { return nil }
                let d = delta(old, new)
                sum = (sum.added + d.0, sum.removed + d.1)
            }
            return sum
        case "Write":
            guard let content = input["content"] as? String else { return nil }
            return (lines(content).count, 0)
        default:
            return nil
        }
    }

    /// How Bip works at his laptop while Claude uses this tool.
    static func toolKind(_ tool: String) -> Bot.ClaudeTool {
        switch tool {
        case "Read", "Grep", "Glob", "LS": return .read
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return .edit
        case "Bash": return .run
        case "WebFetch", "WebSearch": return .web
        default: return .other
        }
    }

    /// Forget sessions that went quiet (e.g. a window closed), and let a ✓ go 10 minutes after you saw it.
    /// Nothing changed (most of the time): nothing is shown nor written again.
    private func sweep() {
        let now = Date()
        var dirty = false
        closedAt = closedAt.filter { now.timeIntervalSince($0.value) < 60 }
        let lastInput = now.addingTimeInterval(-Self.secondsSinceInput())
        for (id, s) in sessions {
            if let pid = s.pid, !Self.isRunning(pid, heardAt: s.pidSince) {
                let before = (s.state, s.asks.count, s.agents.count, s.compactingSince)
                processGone(s)
                if sessions[id] == nil { dirty = true; continue }
                if before != (s.state, s.asks.count, s.agents.count, s.compactingSince) { dirty = true }
            }
            let quiet = now.timeIntervalSince(s.lastEvent)
            let silent = now.timeIntervalSince(max(s.lastEvent, s.agentHeardAt ?? .distantPast))   // its subagents too
            // Working and silent for long: its window was closed. Waiting stays: a question left over lunch keeps
            // its card (forgotten after 3 h, below, like any session).
            if s.state == .working && !s.onTasks && silent > 15 * 60 { s.state = .idle; dirty = true }
            // On its background tasks: the end of one wakes Claude up, and the last Stop finishes it. Otherwise: no task
            // left and no word for a minute, nothing but what isn't work (see `BackgroundTask`) for 10 min, or no word
            // at all for 3 h.
            if s.onTasks, silent > (s.tasks.isEmpty ? 60 : s.tasks.contains { $0.isWork(at: now) } ? 3 * 3600 : 10 * 60) {
                finished(s, at: now, worked: s.lastEvent.timeIntervalSince(s.workStart))
                dirty = true
            }
            // Finished (or failed) while you were away: it stays until you touch the Mac after it, then 10 minutes.
            // Seen from the first sweep that notices you, but only at the next one: Bip's welcome back tells you
            // about it first.
            let shown = s.state == .done || s.failure != nil
            if shown, s.seenFrom == nil, let done = s.doneAt, lastInput > done {
                if let noticed = s.noticedAt { s.seenFrom = noticed } else { s.noticedAt = now }
                dirty = true
            }
            if shown, let seen = s.seenFrom, now.timeIntervalSince(seen) > 10 * 60 {
                if s.state == .done { s.state = .idle }
                s.failure = nil
                dirty = true
            }
            if let c = s.compactingSince, now.timeIntervalSince(c) > 10 * 60 { s.compactingSince = nil; dirty = true }
            for (agent, since) in s.agents where now.timeIntervalSince(since) > 3 * 3600 { s.agents[agent] = nil; dirty = true }
            if !s.agentsEnded.isEmpty { s.agentsEnded = s.agentsEnded.filter { now.timeIntervalSince($0.value) < 30 * 60 } }
            if silent > 3 * 3600 && !(shown && s.seenFrom == nil) { passAll(s); sessions[id] = nil; dirty = true }
            // The hook stopped waiting long ago and its side never closed: let go.
            for a in s.asks where now.timeIntervalSince(a.opened) > a.wait + 30 { a.pass() }
            if s.asks.contains(where: { !$0.isOpen }) { s.asks.removeAll { !$0.isOpen }; dirty = true }
            // Silent while working or waiting on its own call: Esc in a Claude Code that doesn't send Interrupt
            // leaves a mark in the transcript. Read again only once the transcript has grown.
            if mayBeStopped(s), quiet > 20, let path = s.transcript,
               let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? UInt64, size != s.checkedSize {
                s.checkedSize = size
                let last = s.lastEvent
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    guard Self.interruption(path) != nil else { return }
                    DispatchQueue.main.async {
                        guard let self, let s = self.sessions[id], self.mayBeStopped(s), s.lastEvent == last else { return }
                        self.interrupted(s)
                        self.bot.claudeMode = self.overall
                        self.changed()
                    }
                }
            }
        }
        guard dirty else { return }
        bot.claudeMode = overall
        changed()
    }

    /// The Claude Code process is still there: `kill(pid, 0)` finds it (EPERM: it exists, someone else's), and it
    /// started before Bip heard of it (one started since only reuses its number).
    static func isRunning(_ pid: Int32, heardAt: Date?) -> Bool {
        if kill(pid, 0) != 0, errno == ESRCH { return false }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard let heardAt, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return true }
        return Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec)) <= heardAt.addingTimeInterval(1)
    }

    /// Its Claude Code process is gone with no SessionEnd (a window closed, a crash): nothing of it can go on, so
    /// it no longer works nor waits, and its card goes. A finish or an error you haven't seen stays (it did
    /// happen) until you have; anything else goes as at a SessionEnd.
    private func processGone(_ s: ClaudeSession) {
        passAll(s)
        if s.state == .working || s.state == .waiting {
            endTurn(s)
            s.state = .idle
        }
        s.agents.removeAll()
        s.compactingSince = nil
        if s.state != .done && s.failure == nil {
            sessions[s.id] = nil
            closedAt[s.id] = Date()
        }
    }

    /// You have this very session before your eyes: its app is in front, and shows it (an app holds several sessions:
    /// another tab's request is not before your eyes). The Claude app says which one; of another app, Bip only knows
    /// which one you wrote to last. No sound then if you touched the Mac in the last 5 s; and when it is sure, no card.
    /// Only looked at while a session waits for you or tells you something.
    private func inView(_ s: ClaudeSession) -> InView {
        guard let app = s.appBundleID, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == app else { return .no }
        if s.duet { return .yes }
        let there = sessions.values.filter { $0.appBundleID == app }
        return InView.of(s.title, app: app, last: Self.isLastWritten(s, among: there), alone: !there.contains { $0 !== s && $0.title == s.title })
    }
    func inView(_ id: String) -> InView { sessions[id].map(inView) ?? .no }

    /// Of these sessions, the one you sent a message to last. The only one there is, even if Bip heard no message.
    static func isLastWritten(_ s: ClaudeSession, among all: [ClaudeSession]) -> Bool {
        let others = all.filter { $0 !== s && !$0.unattended }
        guard !others.isEmpty else { return true }
        guard let mine = s.promptedAt else { return false }
        return others.allSatisfy { ($0.promptedAt ?? .distantPast) < mine }
    }

    /// Since your last key press, click or mouse move on this Mac.
    static func secondsSinceInput() -> TimeInterval {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }

    // MARK: - While you were away, first words, tips

    /// "While you were away: Y is waiting for you, X finished" (nil when there is nothing to tell), for Bip's
    /// welcome back: the sessions waiting for you first (the one thing to act on), then those that stopped on
    /// an error or finished that you haven't seen yet, under short names (`awayName`). No time is counted: how
    /// long you were away is only a guess (Bip's clock stops while the Mac sleeps). Once told, they count as
    /// seen: their ✓ stays 10 minutes from now.
    private func awayNote() -> String? {
        let now = Date()
        let unseen = sessions.values.filter { ($0.state == .done || $0.failure != nil) && $0.seenFrom == nil }
        func names(_ list: [ClaudeSession]) -> [String] {
            list.sorted { ($0.doneAt ?? $0.lastEvent) < ($1.doneAt ?? $1.lastEvent) }.map { Self.awayName(Self.names($0).title) }
        }
        let finished = names(unseen.filter { $0.state == .done })
        let failed = names(unseen.filter { $0.state != .done })
        let waiting = names(sessions.values.filter { $0.state == .waiting })
        for s in unseen { s.seenFrom = now }
        if !unseen.isEmpty { scheduleSave() }
        guard !finished.isEmpty || !failed.isEmpty || !waiting.isEmpty else { return nil }
        return txt.awayNote(finished: finished, failed: failed, waiting: waiting)
    }

    /// A session's name short enough for Bip's speech: 24 characters at most, "…" if cut.
    static func awayName(_ title: String) -> String {
        title.count > 24 ? String(title.prefix(23)).trimmingCharacters(in: .whitespaces) + "…" : title
    }

    /// The very first event Bip hears: he says so, once.
    private func firstContact(_ s: ClaudeSession) {
        let d = UserDefaults.standard
        guard !d.bool(forKey: Self.firstContactKey) else { return }
        if bot.tell(txt.seeYourSession(Self.names(s).title), 5) {
            d.set(true, forKey: Self.firstContactKey)
            d.set(Date().timeIntervalSince1970, forKey: Self.tipAtKey)
        }
    }

    /// Three tips, each said once in Bip's life, when it fits and never two within 10 minutes.
    enum Tip: String {
        case hover = "claudeTipHover"     // hover the bubbles
        case answer = "claudeTipAnswer"   // answer here or in Claude
        case back = "claudeTipBack"       // click the ✓ to go back
    }
    private static let firstContactKey = "claudeFirstContact"
    private static let tipAtKey = "claudeTipAt"

    private func tip(_ t: Tip) {
        let d = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        guard d.bool(forKey: Self.firstContactKey), !d.bool(forKey: t.rawValue),
              now - d.double(forKey: Self.tipAtKey) > 10 * 60 else { return }
        let text = t == .hover ? txt.tipHover : t == .answer ? txt.tipAnswer : txt.tipBack
        if bot.tell(text, 6) {
            d.set(true, forKey: t.rawValue)
            d.set(now, forKey: Self.tipAtKey)
        }
    }

    // MARK: - The right window

    func open(sessionID: String) {
        guard let s = sessions[sessionID] else { return }
        show(s)
    }

    /// Bring forward the window of the session that needs the user (or the latest one).
    func openMostRelevant() {
        show(orderedSessions.first { $0.state == .waiting } ?? orderedSessions.first)
    }

    /// The Claude app holds all its sessions in one window: brought forward alone, it stays on the one it was
    /// showing. Its own link shows the right one, whether the app is in front, in full screen or behind. No link
    /// (a session it doesn't have, or that you archived): the app alone, like before.
    private func show(_ s: ClaudeSession?) {
        guard let s, s.appBundleID == DesktopSession.app else { return Self.reveal(bundleID: s?.appBundleID, tty: s?.tty) }
        let id = s.id
        DispatchQueue.global(qos: .userInitiated).async {
            let link = DesktopSession.link(to: id)
            DispatchQueue.main.async {
                if let link, NSWorkspace.shared.open(link) { return }
                Self.reveal(bundleID: DesktopSession.app, tty: nil)
            }
        }
    }

    /// Terminal and iTerm2: the tab of the session itself (its terminal, sent by the hook), through AppleScript.
    /// macOS asks you once whether Bip may do so; refused, or the tab is gone, the app alone comes forward.
    /// Anywhere else (VS Code…): the app. VS Code has a link that resumes a session, but its documentation
    /// doesn't promise it finds the one already open (it may start a new conversation instead).
    static func reveal(bundleID: String?, tty: String?) {
        guard let tty, let id = bundleID, let script = tabScript[id] else { return activate(bundleID: bundleID) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script, tty]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { p in
            let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            guard p.terminationStatus != 0 || !said.hasPrefix("ok") else { return }
            DispatchQueue.main.async { activate(bundleID: id) }
        }
        do { try p.run() } catch { activate(bundleID: id) }
    }

    /// Selects the tab whose terminal is `item 1 of argv`, brings its window to the front: "ok", or "none".
    private static let tabScript: [String: String] = [
        "com.apple.Terminal": """
            on run argv
                set theTTY to item 1 of argv
                tell application id "com.apple.Terminal"
                    repeat with w in windows
                        repeat with t in tabs of w
                            if tty of t is theTTY then
                                if miniaturized of w then set miniaturized of w to false
                                set selected tab of w to t
                                set index of w to 1
                                activate
                                return "ok"
                            end if
                        end repeat
                    end repeat
                end tell
                return "none"
            end run
            """,
        "com.googlecode.iterm2": """
            on run argv
                set theTTY to item 1 of argv
                tell application id "com.googlecode.iterm2"
                    repeat with w in windows
                        repeat with t in tabs of w
                            repeat with s in sessions of t
                                if tty of s is theTTY then
                                    tell w to select
                                    tell t to select
                                    tell s to select
                                    activate
                                    return "ok"
                                end if
                            end repeat
                        end repeat
                    end repeat
                end tell
                return "none"
            end run
            """,
    ]

    static func activate(bundleID: String?) {
        let id = bundleID ?? DesktopSession.app
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Session names

    /// Reads the session's name from its transcript, off the main thread, and only what Claude wrote there
    /// since the last look. The first look goes back from the end to the latest name (through the whole file
    /// if it has none, once): at its first event while it has no name, else at the first `due`. Then only when
    /// `due` (a start, a new message, the end of a turn), and once 10 s after a message while it has no name of
    /// its own (`nameSoon`): never on each tool.
    private func refreshTitle(_ s: ClaudeSession, due: Bool) {
        guard let path = s.transcript, !s.titleReading, due || (s.title == nil && !s.titleScanned) else { return }
        s.titleReading = true
        let id = s.id, from = s.titleScanned ? s.titleRead : 0
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = Self.sessionTitle(path, from: from)
            DispatchQueue.main.async {
                guard let self, let s = self.sessions[id] else { return }
                s.titleReading = false
                guard let found, s.transcript == path else { return }     // unreadable: looked at again next time
                s.titleScanned = true
                s.titleRead = found.end
                let before = s.title
                if let t = found.custom {
                    s.title = t
                    s.titleFromAgent = false
                } else if let a = found.agent, s.title == nil || s.titleFromAgent {
                    s.title = a
                    s.titleFromAgent = true
                }
                if s.title != before { self.changed() } else { self.scheduleSave() }
            }
        }
    }

    /// Claude names a new session a few seconds after its first message: one more look 10 s later, unless the
    /// session already has a name of its own.
    private func nameSoon(_ s: ClaudeSession) {
        guard s.title == nil || s.titleFromAgent else { return }
        let id = s.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, let s = self.sessions[id], s.title == nil || s.titleFromAgent else { return }
            self.refreshTitle(s, due: true)
        }
    }

    /// The latest names in a transcript (`custom-title` lines, which Claude rewrites all along it, and an agent's
    /// name), and where the search ended: past the last whole line, where the next one starts.
    /// `from` 0: back from the end 512 KB at a time, stopping at the first session name found (a transcript can
    /// weigh hundreds of MB, and is never loaded whole). Otherwise only what follows `from`, 512 KB at a time.
    static func sessionTitle(_ path: String, from: UInt64) -> (custom: String?, agent: String?, end: UInt64)? {
        guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? fh.close() }
        guard let size = try? fh.seekToEnd() else { return nil }
        let chunk: UInt64 = 512 << 10, overlap: UInt64 = 4 << 10
        var custom: String?, agent: String?
        if from > 0, from <= size {
            var pos = from
            var inLongLine = false
            while pos < size {
                guard (try? fh.seek(toOffset: pos)) != nil,
                      let data = try? fh.read(upToCount: Int(min(chunk, size - pos))), !data.isEmpty else { break }
                guard let last = data.lastIndex(of: 0x0A) else {
                    if UInt64(data.count) < chunk { break }        // the line being written: read again next time
                    pos += UInt64(data.count)                       // inside a line longer than a chunk (a tool's result)
                    inLongLine = true
                    continue
                }
                var lines = data[data.startIndex...last]
                if inLongLine, let first = lines.firstIndex(of: 0x0A) { lines = lines[(first + 1)...] }   // its end
                inLongLine = false
                if let t = lastValue("customTitle", in: lines) { custom = t }
                if let a = lastValue("agentName", in: lines) { agent = a }
                pos += UInt64(last - data.startIndex + 1)
            }
            return (custom, agent, pos)
        }
        var end = size, stop = size
        repeat {
            let start = stop > chunk ? stop - chunk : 0
            guard (try? fh.seek(toOffset: start)) != nil,
                  let data = try? fh.read(upToCount: Int(min(size, stop + overlap) - start)) else { return nil }
            if stop == size {
                // The last whole line: the next look starts after it (a line still being written is read then).
                end = data.lastIndex(of: 0x0A).map { start + UInt64($0 - data.startIndex + 1) } ?? start
            }
            // A line cut at the chunk's start is read whole with the chunk before it (they overlap by 4 KB).
            let lines = start == 0 ? data : data.firstIndex(of: 0x0A).map { data[($0 + 1)...] } ?? Data()
            if let t = lastValue("customTitle", in: lines) { return (t, agent, end) }
            if agent == nil { agent = lastValue("agentName", in: lines) }
            stop = start
        } while stop > 0
        return (nil, agent, end)
    }

    static func clipTitle(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > 60 ? String(t.prefix(59)) + "…" : t
    }

    /// The value of `key` on the last JSON line that has it.
    private static func lastValue(_ key: String, in data: Data) -> String? {
        let k = Data("\"\(key)\"".utf8)
        var end = data.endIndex
        for _ in 0..<8 {
            guard let r = data.range(of: k, options: .backwards, in: data.startIndex..<end) else { break }
            end = r.lowerBound
            let start = data[..<r.lowerBound].lastIndex(of: 0x0A).map { $0 + 1 } ?? data.startIndex
            let stop = data[r.upperBound...].firstIndex(of: 0x0A) ?? data.endIndex
            guard let obj = try? JSONSerialization.jsonObject(with: data[start..<stop]) as? [String: Any],
                  let raw = obj[key] as? String else { continue }
            let t = clipTitle(raw)
            if !t.isEmpty { return t }
        }
        return nil
    }

    // MARK: - Text helpers

    /// What `describe` reads of a tool's input, kept for as long as the session shows it: its short texts, never
    /// a file's whole content.
    static func brief(_ input: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for key in ["file_path", "path", "notebook_path", "description", "command", "pattern"] {
            if let v = input[key] as? String { out[key] = v.utf8.count > 8192 ? String(v.prefix(4096)) : v }
        }
        return out
    }

    static func describe(tool: String, input: [String: Any]) -> String {
        func file(_ key: String = "file_path") -> String {
            let p = (input[key] as? String) ?? (input["path"] as? String) ?? ""
            return p.isEmpty ? txt.aFile : (p as NSString).lastPathComponent
        }
        func clip(_ s: String, _ n: Int) -> String { oneLine(s, n) }
        switch tool {
        case "Read": return txt.reading(file())
        case "Edit", "MultiEdit": return txt.editing(file())
        case "Write": return txt.writing(file())
        case "NotebookEdit": return txt.editing(file("notebook_path"))
        case "Bash":
            if let d = input["description"] as? String, !d.isEmpty { return clip(d, 48) }
            return txt.running(clip(input["command"] as? String ?? txt.aCommand, 34))
        case "Grep": return txt.searching(clip(input["pattern"] as? String ?? "", 22))
        case "Glob", "LS": return txt.browsingFiles
        case "WebSearch": return txt.searchingWeb
        case "WebFetch": return txt.readingWebPage
        case "Task", "Agent": return txt.startingAgent
        case "TodoWrite": return txt.updatingTodos
        case "AskUserQuestion": return txt.hasQuestion
        case "ExitPlanMode": return txt.hasPlan
        case "Skill": return txt.openingSkill
        default:
            if tool.hasPrefix("mcp__") { return mcpName(tool).map { txt.using(clip($0, 60)) } ?? txt.usingATool }
            return tool
        }
    }

    /// Stop without `last_assistant_message` (an older Claude Code): the summary from the transcript's end,
    /// a moment later (it is written after the hook runs).
    private func summaryFromTranscript(_ s: ClaudeSession) {
        guard let transcript = s.transcript else { return }
        let id = s.id
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4) { [weak self] in
            let summary = Self.lastAssistantText(transcript).map(Self.summary)
            DispatchQueue.main.async {
                guard let self, let s = self.sessions[id], s.state == .done || s.onTasks, s.summary == nil else { return }
                s.summary = summary
                self.changed()
            }
        }
    }

    /// The last `bytes` of a file.
    static func tail(_ path: String, _ bytes: UInt64) -> Data? {
        guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        guard (try? fh.seek(toOffset: size > bytes ? size - bytes : 0)) != nil else { return nil }
        return try? fh.readToEnd()
    }

    /// How full a session's context is, in tokens (its last answer's, or what a compaction left), and what it cost
    /// when Claude Code noted it after that answer (it does as it quits; an older figure would be wrong). Read when
    /// the menu opens, from the transcript's end: its last 64 KB, 512 KB if no answer is in there.
    static func usage(_ path: String) -> (context: Int, cost: Double?)? {
        func named(_ line: Data.SubSequence, _ word: String) -> Bool { line.range(of: Data(word.utf8)) != nil }
        for bytes in [64 << 10, 512 << 10] as [UInt64] {
            guard let data = tail(path, bytes) else { return nil }
            var cost: Double?
            for line in data.split(separator: 0x0A).reversed() {
                guard named(line, "\"input_tokens\"") || named(line, "\"cost-state\"") || named(line, "\"compact_boundary\""),
                      let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], obj["isSidechain"] as? Bool != true else { continue }
                switch obj["type"] as? String {
                case "cost-state": if cost == nil, obj["hasUnknownModelCost"] as? Bool != true { cost = obj["totalCostUSD"] as? Double }
                case "system":
                    if obj["subtype"] as? String == "compact_boundary", let left = (obj["compactMetadata"] as? [String: Any])?["postTokens"] as? Int { return (left, cost) }
                case "assistant":
                    guard let m = obj["message"] as? [String: Any], m["model"] as? String != "<synthetic>", let u = m["usage"] as? [String: Any] else { continue }
                    let n = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"].reduce(0) { $0 + (u[$1] as? Int ?? 0) }
                    if n > 0 { return (n, cost) }
                default: continue
                }
            }
            if UInt64(data.count) < bytes { return nil }        // the whole file was read
        }
        return nil
    }

    func context(of id: String) -> Int? { sessions[id]?.transcript.flatMap(Self.usage)?.context }

    /// "850", "142k", "1.2M": as short as the menu's pill.
    static func short(tokens n: Int) -> String {
        n < 1000 ? "\(n)" : n < 999_500 ? "\(Int((Double(n) / 1000).rounded()))k"
            : (Double(n) / 1_000_000).formatted(.number.precision(.fractionLength(0...1)).locale(clockLocale)) + "M"
    }

    /// Last text Claude wrote, read from the end of the session transcript (JSONL): its last 128 KB only.
    static func lastAssistantText(_ path: String) -> String? {
        guard let data = tail(path, 128 << 10) else { return nil }
        for line in data.split(separator: 0x0A).reversed() {
            guard line.range(of: Data("\"assistant\"".utf8)) != nil,
                  let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  obj["type"] as? String == "assistant",
                  let msg = obj["message"] as? [String: Any] else { continue }
            if let content = msg["content"] as? [[String: Any]] {
                let texts = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                if let t = texts.last(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { return t }
            } else if let s = msg["content"] as? String, !s.isEmpty {
                return s
            }
        }
        return nil
    }

    /// The transcript's last message is Claude Code's "[Request interrupted by user…]": stopped with Esc, and when
    /// (long ago if it isn't said). Nil otherwise. Its last 64 KB only, a subagent's lines left out.
    static func interruption(_ path: String) -> Date? {
        guard let data = tail(path, 64 << 10) else { return nil }
        for line in data.split(separator: 0x0A).reversed() {
            guard line.range(of: Data("\"type\":\"user\"".utf8)) != nil || line.range(of: Data("\"type\":\"assistant\"".utf8)) != nil,
                  let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let type = obj["type"] as? String, type == "user" || type == "assistant",
                  obj["isSidechain"] as? Bool != true else { continue }
            guard type == "user", let msg = obj["message"] as? [String: Any] else { return nil }
            let texts = (msg["content"] as? String).map { [$0] }
                ?? (msg["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String } ?? []
            guard texts.contains(where: { $0.hasPrefix("[Request interrupted by user") }) else { return nil }
            return (obj["timestamp"] as? String).flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) } ?? .distantPast
        }
        return nil
    }

    /// When a usage limit lifts, if Claude Code's words say so: "… · resets 3pm (Europe/Paris)", "resets Dec 19,
    /// 3:30pm" (or "Jan 2, 2027, 9am"), or an older "…limit reached|1734567890". In Bip's language and your
    /// region's clock, with the day when it isn't today. Nil when none says.
    static func resumeTime(_ texts: [String?], now: Date = Date(), locale: Locale = clockLocale) -> (day: String?, time: String)? {
        guard let when = resumeDate(texts, now: now) else { return nil }
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate("jmm")
        let time = f.string(from: when)
        guard !Calendar.current.isDate(when, inSameDayAs: now) else { return (nil, time) }
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return (f.string(from: when), time)
    }

    static func resumeDate(_ texts: [String?], now: Date = Date()) -> Date? {
        var cal = Calendar.current
        cal.timeZone = .current
        var when: Date?
        for case let t? in texts where when == nil {
            if let m = t.firstMatch(#"\|(\d{10})(?!\d)"#), let secs = TimeInterval(m[1]) {
                when = Date(timeIntervalSince1970: secs)
            } else if let m = t.firstMatch(#"(?i)\bresets?\s+(?:at\s+)?(?:([a-z]{3})[a-z]*\.?\s+(\d{1,2}),?\s+(?:\d{4},?\s+)?(?:at\s+)?)?(\d{1,2})(?::(\d{2}))?\s*([ap])\.?m\b"#),
                      let h = Int(m[3]), (1...12).contains(h) {
                var c = cal.dateComponents([.year, .month, .day], from: now)
                c.hour = h % 12 + (m[5].lowercased() == "p" ? 12 : 0)
                c.minute = Int(m[4]) ?? 0
                let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
                if let month = months.firstIndex(of: m[1].lowercased()), let day = Int(m[2]) {
                    c.month = month + 1
                    c.day = day
                    if let d = cal.date(from: c), d < now.addingTimeInterval(-86400) { c.year = (c.year ?? 0) + 1 }   // "Jan 2" seen in late December
                    when = cal.date(from: c)
                } else if let d = cal.date(from: c) {
                    when = d < now.addingTimeInterval(-60) ? cal.date(byAdding: .day, value: 1, to: d) : d       // "3pm" said at 11 pm: tomorrow
                }
            }
        }
        return when
    }

    /// Bip's language, your region's clock (24 h in France, even in English).
    static var clockLocale: Locale {
        Locale(identifier: Language.current.rawValue + (Locale.current.region.map { "_" + $0.identifier } ?? ""))
    }

    /// First sentence, without markdown, short enough for a bubble.
    static func summary(_ t: String) -> String {
        var s = t
        for token in ["**", "`", "#", "> "] { s = s.replacingOccurrences(of: token, with: "") }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = s.split(separator: "\n").first { s = String(first) }
        if let r = s.range(of: ". ") { s = String(s[..<r.lowerBound]) + "." }
        return s.count > 130 ? String(s.prefix(129)) + "…" : s         // three lines of a bubble's note
    }
}

extension String {
    /// The groups of the first match of `pattern` ("" for a group that took no part), nil without a match.
    func firstMatch(_ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: self).map { String(self[$0]) } ?? "" }
    }
}
