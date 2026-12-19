import Foundation

/// Plugs Bip into Claude Code with no copying by hand: puts the hook script in ~/.bip and adds Bip's
/// entries (hooks/settings-snippet.json; both files ship inside Botsitter.app) to ~/.claude/settings.json.
/// Only Bip's entries are ever added or removed: every other setting and hook stays, in its order.
/// Nothing runs in the background: the file is read when the menu opens, at launch, and on a click.
struct ClaudeHook {
    let home: URL
    let snippet: URL?        // settings-snippet.json
    let script: URL?         // bip-hook.sh
    /// Where Homebrew and npm install for the whole Mac (Apple silicon, Intel).
    var prefixes = ["/opt/homebrew", "/usr/local"].map { URL(fileURLWithPath: $0) }
    /// For the tests: called between reading settings.json and writing it.
    var beforeWriting: (() -> Void)?

    var settings: URL { home.appendingPathComponent(".claude/settings.json") }
    var installedScript: URL { home.appendingPathComponent(".bip/bip-hook.sh") }

    /// How a hook command is recognized as Bip's, wherever the script lives.
    static let marker = "bip-hook.sh"

    /// The user's own settings, with the copies shipped in Botsitter.app (build.sh puts them in Contents/Resources).
    static var app: ClaudeHook {
        ClaudeHook(home: FileManager.default.homeDirectoryForCurrentUser,
                   snippet: Bundle.main.url(forResource: "settings-snippet", withExtension: "json"),
                   script: Bundle.main.url(forResource: "bip-hook", withExtension: "sh"))
    }

    enum Failure: Error {
        case invalidJSON(line: Int, column: Int)   // settings.json isn't JSON: nothing written
        case unexpected(key: String?)              // a key (nil: the file itself) isn't shaped as Claude Code expects
        case missingResource(String)               // Botsitter.app has no copy of this file
        case io(String)                            // reading, backing up or writing failed
        case changing                              // Claude Code (or an editor) kept rewriting the file: nothing written
    }

    // MARK: State

    struct State {
        var hooked = false                // Bip's hook is in settings.json and the script it runs is there
        var missingEvents: [String] = []  // events of this Bip's snippet that settings.json lacks (a newer Bip added some)
        var outdatedEvents: [String] = [] // Bip's entry is there but lacks a key of this Bip's (e.g. "async"), has an `"async": true`
                                          // this Bip no longer wants there (Stop…), or runs an older Bip's command
        var scriptOutdated = false        // ~/.bip/bip-hook.sh isn't the one this Bip ships
        var hooksDisabled = false         // `"disableAllHooks": true`: Claude Code runs no hook, Bip's included
        /// Events of this Bip's left out because a Claude Code found here is too old to know them: that one.
        var tooOld: (event: String, needed: [Int], found: ClaudeCode)?
        /// Plugged in, but by an older Bip: install() adds only what is missing.
        var needsUpdate: Bool { hooked && (!missingEvents.isEmpty || !outdatedEvents.isEmpty || scriptOutdated) }
    }

    var isInstalled: Bool { state.hooked }

    var state: State {
        var s = State()
        guard let data = try? Data(contentsOf: settings), let json = try? JSON.parse(data),
              case .object(let events)? = json["hooks"] else { return s }
        if case .bool(true)? = json["disableAllHooks"] { s.hooksDisabled = true }
        var command: String?
        for (_, value) in events {
            guard case .array(let groups) = value else { continue }
            for hook in groups.flatMap(Self.entries) where Self.isBip(hook) {
                if command == nil, case .string(let c)? = hook["command"] { command = c }
            }
        }
        guard let command, scriptExists(command) else { return s }
        s.hooked = true
        if let shipped = shippedSnippet() {
            let found = claudeCodes()
            (s.missingEvents, s.outdatedEvents) = Self.pending(Self.supported(shipped, oldest: found.first?.version), in: json)
            if let old = found.first, case .object(let all)? = shipped["hooks"],
               let held = all.first(where: { event, _ in
                   Self.minimumVersion[event].map { old.version.lexicographicallyPrecedes($0) } ?? false && json["hooks"]?[event] == nil
               })?.0, let needed = Self.minimumVersion[held] {
                s.tooOld = (held, needed, old)
            }
        }
        if scriptPath(command) == installedScript.path, let script, let shipped = try? Data(contentsOf: script) {
            s.scriptOutdated = (try? Data(contentsOf: installedScript)) != shipped
        }
        return s
    }

    /// The file a hook command runs, arguments aside: "~/.bip/bip-hook.sh ask" → /Users/…/.bip/bip-hook.sh.
    /// Nil when it isn't a plain path ("~/", "$HOME/" or absolute).
    func scriptPath(_ command: String) -> String? {
        var path = command.trimmingCharacters(in: .whitespaces)
        if let r = path.range(of: Self.marker) { path = String(path[..<r.upperBound]) }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        for prefix in ["~/", "$HOME/", "${HOME}/"] where path.hasPrefix(prefix) {
            path = home.appendingPathComponent(String(path.dropFirst(prefix.count))).path
        }
        return path.hasPrefix("/") && path.hasSuffix(Self.marker) ? path : nil
    }

    /// The script is checked on disk when the command names a plain path; any other command is trusted.
    func scriptExists(_ command: String) -> Bool {
        scriptPath(command).map(FileManager.default.isExecutableFile(atPath:)) ?? true
    }

    // MARK: Install, uninstall

    /// Copies the script, then adds the hook events settings.json lacks: connects, and updates a connection
    /// made by an older Bip. Returns the backup made, nil if
    /// settings.json already had them all (then it isn't touched). Throws before writing anything if the file is unusable.
    @discardableResult
    func install() throws -> URL? {
        let current = try readSettings()
        guard let wanted = wantedSnippet() else { throw Failure.missingResource("settings-snippet.json") }
        _ = try Self.adding(wanted, to: current.json)
        try copyScript()
        return try rewrite { try Self.adding(wanted, to: $0) }
    }

    /// Takes Bip's hooks out of settings.json, and nothing else. Returns the backup made, nil if there were none.
    /// The script stays in ~/.bip: a project that still names it keeps working.
    @discardableResult
    func uninstall() throws -> URL? { try rewrite(Self.removingBip) }

    /// Reads the settings, changes them (nil: nothing to change), writes them back. Claude Code writes this file
    /// too (a permission you always allow, `/config`): one it wrote since Bip read it is read and changed again,
    /// never overwritten. After a few tries, nothing is written.
    private func rewrite(_ change: (JSON) throws -> JSON?) throws -> URL? {
        for _ in 0..<5 {
            let current = try readSettings()
            guard let updated = try change(current.json) else { return nil }
            if case .written(let backup) = try write(updated, original: current.data) { return backup }
        }
        throw Failure.changing
    }

    private enum Outcome { case written(URL?), changedMeanwhile }

    /// Adds the snippet's events that settings.json lacks, and completes Bip's entries already there with the
    /// keys they lack (`"async": true` for one made by an older Bip). A value already set stays as it is
    /// (`bip-hook.sh ask 600` and its timeout, say), except what an older Bip wrote itself: a plain
    /// `~/.bip/bip-hook.sh`, which becomes this Bip's command (`~/.bip/bip-hook.sh tty`), the 5-minute
    /// `~/.bip/bip-hook.sh ask` with its timeout of 330 s (`olderAsk`), and an `"async": true` on an event Claude
    /// Code must now wait for (`Stop`…), which goes. Nil: nothing to change.
    static func adding(_ snippet: JSON, to settings: JSON) throws -> JSON? {
        guard case .object = settings else { throw Failure.unexpected(key: nil) }
        guard case .object(let wanted)? = snippet["hooks"] else { throw Failure.missingResource("settings-snippet.json") }
        var events: [(String, JSON)] = []
        if let h = settings["hooks"] {
            guard case .object(let pairs) = h else { throw Failure.unexpected(key: "hooks") }
            events = pairs
        }
        var changed = false
        for (event, entry) in wanted {
            guard case .array(let add) = entry else { throw Failure.missingResource("settings-snippet.json") }
            if let i = events.lastIndex(where: { $0.0 == event }) {
                guard case .array(let groups) = events[i].1 else { throw Failure.unexpected(key: "hooks.\(event)") }
                if groups.contains(where: { entries($0).contains(where: isBip) }) {
                    guard let want = bipHook(in: entry), let completed = completing(groups, with: want) else { continue }
                    events[i].1 = .array(completed)
                } else {
                    events[i].1 = .array(groups + add)
                }
            } else {
                events.append((event, .array(add)))
            }
            changed = true
        }
        return changed ? settings.setting("hooks", .object(events)) : nil
    }

    /// The snippet's events settings.json lacks, and those whose Bip entry `adding` would complete.
    static func pending(_ snippet: JSON, in settings: JSON) -> (missing: [String], outdated: [String]) {
        guard case .object(let wanted)? = snippet["hooks"] else { return ([], []) }
        var missing: [String] = [], outdated: [String] = []
        for (event, entry) in wanted {
            guard case .array(let groups)? = settings["hooks"]?[event],
                  groups.contains(where: { entries($0).contains(where: isBip) }) else { missing.append(event); continue }
            if let want = bipHook(in: entry), completing(groups, with: want) != nil { outdated.append(event) }
        }
        return (missing, outdated)
    }

    /// Bip's hook in one event of the snippet.
    static func bipHook(in entry: JSON) -> JSON? {
        guard case .array(let groups) = entry else { return nil }
        return groups.flatMap(entries).first(where: isBip)
    }

    /// The commands older Bips wrote, which this one may replace with its own.
    static let olderCommands: Set<String> = ["~/.bip/bip-hook.sh"]
    /// The permission request as older Bips wrote it: 5 minutes to answer, both values. One of them changed by
    /// hand: both stay.
    static let olderAsk = (command: "~/.bip/bip-hook.sh ask", timeout: "330")

    private static func isOlderAsk(_ hook: JSON) -> Bool {
        guard case .string(let command)? = hook["command"],
              command.trimmingCharacters(in: .whitespaces) == olderAsk.command else { return false }
        switch hook["timeout"] {
        case nil: return true
        case .number(let t)?: return t == olderAsk.timeout
        default: return false
        }
    }

    /// An event's groups with Bip's hooks completed by `want`'s keys; nil when none lacks anything.
    /// Where `want` has no `async` (UserPromptSubmit, Stop, StopFailure, SessionEnd, Interrupt), Claude Code
    /// waits for the hook (about 10 ms): `"async": true` on Bip's hook there is taken out, and nothing else.
    /// In `claude -p`, Claude Code kills any hook still running in the background at the end (a Stop, a
    /// SessionEnd would be lost), and only waited-for hooks keep the order prompt → tools → end.
    static func completing(_ groups: [JSON], with want: JSON) -> [JSON]? {
        guard case .object(let wantPairs) = want else { return nil }
        let waitedFor = want["async"] == nil
        func asyncTrue(_ pair: (String, JSON)) -> Bool {
            if pair.0 == "async", case .bool(true) = pair.1 { return true }
            return false
        }
        var changed = false
        let out: [JSON] = groups.map { group in
            var hooks = entries(group)
            var touched = false
            for (n, hook) in hooks.enumerated() where isBip(hook) {
                guard case .object(var pairs) = hook else { continue }
                var longer = false        // an older Bip's 5 minutes
                if isOlderAsk(hook), case .string(let new)? = want["command"] {
                    longer = new != olderAsk.command && new.hasPrefix(olderAsk.command)
                }
                for (key, value) in wantPairs {
                    if let i = pairs.lastIndex(where: { $0.0 == key }) {
                        var older = longer && (key == "command" || key == "timeout")
                        if !older, key == "command", case .string(let have) = pairs[i].1, case .string(let new) = value {
                            older = have != new && olderCommands.contains(have.trimmingCharacters(in: .whitespaces))
                        }
                        guard older else { continue }
                        pairs[i].1 = value
                    } else {
                        pairs.append((key, value))
                    }
                    touched = true
                }
                if waitedFor, pairs.contains(where: asyncTrue) {
                    pairs.removeAll(where: asyncTrue)
                    touched = true
                }
                hooks[n] = .object(pairs)
            }
            guard touched else { return group }
            changed = true
            return group.setting("hooks", .array(hooks))
        }
        return changed ? out : nil
    }

    // MARK: Claude Code versions

    /// Events an older Claude Code doesn't know, with the version that brought them. In settings.json, an
    /// unknown event makes Claude Code show a "Settings Warning" at each start (2.1.232 does for Interrupt):
    /// Bip adds these only once every Claude Code it finds on this Mac knows them.
    static let minimumVersion: [String: [Int]] = [
        "Interrupt": [2, 1, 335],
        // Known to 2.1.232 (checked); older ones may not know them: not added there, to be safe.
        "StopFailure": [2, 1, 232], "SubagentStart": [2, 1, 232], "PostCompact": [2, 1, 232], "PostToolUseFailure": [2, 1, 232],
        "Elicitation": [2, 1, 232],
    ]

    /// The snippet shipped in Botsitter.app.
    private func shippedSnippet() -> JSON? {
        guard let url = snippet, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSON.parse(data)
    }

    /// The same, without the events the Claude Code found here don't know.
    func wantedSnippet() -> JSON? {
        shippedSnippet().map { Self.supported($0, oldest: oldestClaudeCode()) }
    }

    static func supported(_ snippet: JSON, oldest: [Int]?) -> JSON {
        guard case .object(let events)? = snippet["hooks"] else { return snippet }
        let kept = events.filter { event, _ in
            guard let needed = minimumVersion[event] else { return true }
            guard let oldest else { return false }          // no Claude Code found: not worth the risk
            return !oldest.lexicographicallyPrecedes(needed)
        }
        return snippet.setting("hooks", .object(kept))
    }

    /// "2.1.232", or the first such number in a name ("anthropic.claude-code-2.1.348-darwin-arm64").
    static func version(_ s: String) -> [Int]? {
        guard let r = s.range(of: "[0-9]+\\.[0-9]+\\.[0-9]+", options: .regularExpression) else { return nil }
        return s[r].split(separator: ".").compactMap { Int($0) }
    }

    /// A Claude Code found on this Mac: its version, and where ("terminal", "Homebrew"…).
    struct ClaudeCode: Equatable {
        let version: [Int]
        let place: String
        var number: String { version.map(String.init).joined(separator: ".") }
    }

    func oldestClaudeCode() -> [Int]? { claudeCodes().first?.version }

    /// The Claude Code installed where they usually live, the oldest first: the terminal's (what
    /// ~/.local/bin/claude points to), the desktop app's, the VS Code extension's (and Cursor's, Windsurf's),
    /// Homebrew's, and those of npm, pnpm, bun, Volta and fnm. A few folder listings, read when the menu opens
    /// and on a click: nothing runs in the background.
    func claudeCodes() -> [ClaudeCode] {
        let fm = FileManager.default
        var found: [ClaudeCode] = []
        func add(_ version: [Int]?, _ place: String) { if let version { found.append(ClaudeCode(version: version, place: place)) } }
        func list(_ dir: URL) -> [String] { (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] }
        func newest(_ dir: URL, prefix: String = "") -> [Int]? {
            list(dir).filter { $0.hasPrefix(prefix) }.compactMap(Self.version).max { $0.lexicographicallyPrecedes($1) }
        }
        func package(in modules: URL) -> [Int]? {
            guard let d = try? Data(contentsOf: modules.appendingPathComponent("@anthropic-ai/claude-code/package.json")),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
            return (o["version"] as? String).flatMap(Self.version)
        }
        let bin = home.appendingPathComponent(".local/bin/claude").path
        add((try? fm.destinationOfSymbolicLink(atPath: bin)).flatMap { Self.version(($0 as NSString).lastPathComponent) }, "terminal")
        add(newest(home.appendingPathComponent("Library/Application Support/Claude/claude-code")), "app Claude")
        for (dir, name) in [(".vscode", "VS Code"), (".vscode-insiders", "VS Code Insiders"), (".cursor", "Cursor"), (".windsurf", "Windsurf")] {
            add(newest(home.appendingPathComponent("\(dir)/extensions"), prefix: "anthropic.claude-code-"), name)
        }
        for prefix in prefixes {
            // One folder per version (`claude-code@latest` is the same app, kept more up to date).
            for cask in ["claude-code", "claude-code@latest"] { add(newest(prefix.appendingPathComponent("Caskroom/\(cask)")), "Homebrew") }
            add(package(in: prefix.appendingPathComponent("lib/node_modules")), "npm")
        }
        for dir in [".claude/local/node_modules", ".npm-global/lib/node_modules"] { add(package(in: home.appendingPathComponent(dir)), "npm") }
        for (root, rest) in [(".nvm/versions/node", "lib/node_modules"),
                             (".local/share/fnm/node-versions", "installation/lib/node_modules"),
                             ("Library/Application Support/fnm/node-versions", "installation/lib/node_modules")] {
            let dir = home.appendingPathComponent(root)
            for node in list(dir) { add(package(in: dir.appendingPathComponent("\(node)/\(rest)")), "npm") }
        }
        let pnpm = home.appendingPathComponent("Library/pnpm/global")
        for n in list(pnpm) { add(package(in: pnpm.appendingPathComponent("\(n)/node_modules")), "pnpm") }
        add(package(in: home.appendingPathComponent(".bun/install/global/node_modules")), "bun")
        add(package(in: home.appendingPathComponent(".volta/tools/image/packages/@anthropic-ai/claude-code/lib/node_modules")), "Volta")
        return found.enumerated().sorted {
            $0.element.version == $1.element.version ? $0.offset < $1.offset
                : $0.element.version.lexicographicallyPrecedes($1.element.version)
        }.map(\.element)
    }

    /// The newest Claude Code here that runs by itself (not npm's, which needs node): the desktop app's, the
    /// terminal's, Homebrew's or an editor's. Nil if none is as recent as the oldest one checked.
    func claudeProgram() -> URL? {
        let fm = FileManager.default
        var found: [(version: [Int], url: URL)] = []
        func add(_ version: [Int]?, _ url: URL) {
            if let version, !version.lexicographicallyPrecedes([2, 1, 232]), fm.isExecutableFile(atPath: url.path) { found.append((version, url)) }
        }
        func list(_ dir: URL) -> [URL] { (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] }
        let bin = home.appendingPathComponent(".local/bin/claude").resolvingSymlinksInPath()
        add(Self.version(bin.lastPathComponent), bin)
        for v in list(home.appendingPathComponent("Library/Application Support/Claude/claude-code")) {
            for dir in [v] + list(v) { add(Self.version(v.lastPathComponent), dir.appendingPathComponent("claude.app/Contents/MacOS/claude")) }
        }
        for dir in [".vscode", ".vscode-insiders", ".cursor", ".windsurf"] {
            for x in list(home.appendingPathComponent("\(dir)/extensions")) where x.lastPathComponent.hasPrefix("anthropic.claude-code-") {
                add(Self.version(x.lastPathComponent), x.appendingPathComponent("resources/native-binary/claude"))
            }
        }
        for prefix in prefixes {
            for cask in ["claude-code", "claude-code@latest"] {
                for v in list(prefix.appendingPathComponent("Caskroom/\(cask)")) { add(Self.version(v.lastPathComponent), v.appendingPathComponent("claude")) }
            }
        }
        return found.max { $0.version.lexicographicallyPrecedes($1.version) }?.url
    }

    static func removingBip(from settings: JSON) throws -> JSON? {
        guard case .object = settings else { throw Failure.unexpected(key: nil) }
        guard let h = settings["hooks"] else { return nil }
        guard case .object(var events) = h else { throw Failure.unexpected(key: "hooks") }
        var changed = false
        for (n, (_, value)) in events.enumerated().reversed() {
            guard case .array(let groups) = value, groups.contains(where: { entries($0).contains(where: isBip) }) else { continue }
            let kept: [JSON] = groups.compactMap { group in
                let hooks = entries(group)
                guard hooks.contains(where: isBip) else { return group }
                let rest = hooks.filter { !isBip($0) }
                return rest.isEmpty ? nil : group.setting("hooks", .array(rest))
            }
            changed = true
            if kept.isEmpty { events.remove(at: n) } else { events[n].1 = .array(kept) }
        }
        guard changed else { return nil }
        return settings.setting("hooks", events.isEmpty ? nil : .object(events))
    }

    /// The hooks of one matcher group: `{"matcher": "*", "hooks": [{"type": "command", "command": …}]}`.
    static func entries(_ group: JSON) -> [JSON] {
        if case .array(let hooks)? = group["hooks"] { return hooks }
        return []
    }

    static func isBip(_ hook: JSON) -> Bool {
        if case .string(let command)? = hook["command"] { return command.contains(marker) }
        return false
    }

    // MARK: Files

    /// The settings as they are: an absent or blank file reads as `{}`.
    private func readSettings() throws -> (json: JSON, data: Data?) {
        let url = settings.resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: url.path) else { return (.object([]), nil) }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw Failure.io(error.localizedDescription) }
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }) { return (.object([]), data) }
        do { return (try JSON.parse(data), data) } catch let e as JSON.ParseError {
            throw Failure.invalidJSON(line: e.line, column: e.column)
        }
    }

    private func copyScript() throws {
        guard let script, let data = try? Data(contentsOf: script) else { throw Failure.missingResource("bip-hook.sh") }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: installedScript.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? Data(contentsOf: installedScript)) != data { try data.write(to: installedScript, options: .atomic) }
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installedScript.path)
        } catch {
            throw Failure.io(error.localizedDescription)
        }
    }

    /// Backs up the file as it was (same folder, same permissions: it can hold keys), then replaces it in one
    /// step, unless it is no longer the `original` (looked at again right before: then nothing is left behind).
    /// A symlinked settings.json (dotfiles) stays a link: its target is what gets written.
    private func write(_ json: JSON, original: Data?) throws -> Outcome {
        let fm = FileManager.default
        let target = settings.resolvingSymlinksInPath()
        let mode = (try? fm.attributesOfItem(atPath: target.path))?[.posixPermissions] as? NSNumber
        var backup: URL?
        do {
            if let original {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.dateFormat = "yyyyMMdd-HHmmss"
                let base = "settings.json.bip-backup-\(f.string(from: Date()))"
                let dir = settings.deletingLastPathComponent()
                var b = dir.appendingPathComponent(base)
                var n = 2
                while fm.fileExists(atPath: b.path) {
                    b = dir.appendingPathComponent("\(base)-\(n)")
                    n += 1
                }
                try original.write(to: b, options: .withoutOverwriting)
                try fm.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: b.path)
                backup = b
            } else {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            }
            var text = json.text
            let blank = original?.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D } ?? true
            if blank || original?.last == 0x0A { text += "\n" }
            let data = Data(text.utf8)
            beforeWriting?()
            guard fm.contents(atPath: target.path) == original else {
                if let backup { try? fm.removeItem(at: backup) }      // a copy of what is no longer there
                return .changedMeanwhile
            }
            try data.write(to: target, options: .atomic)
            if let mode { try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path) }
            if backup != nil { Self.pruneBackups(in: settings.deletingLastPathComponent()) }
        } catch {
            throw Failure.io(error.localizedDescription)
        }
        return .written(backup)
    }

    /// Backups Bip keeps next to settings.json: the latest ones only, since each is a full copy (keys in `env`
    /// included).
    static let backupsKept = 3

    /// Deletes all but the `backupsKept` latest of Bip's own backups (`settings.json.bip-backup-AAAAMMJJ-HHMMSS`,
    /// or `…-2` for a second one within the same second): plain files of that exact name only, nothing else.
    static func pruneBackups(in dir: URL) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        let ours = names.compactMap { name in backupOrder(name).map { (name, $0) } }
            .sorted { $0.1.lexicographicallyPrecedes($1.1) }          // oldest first
        for (name, _) in ours.dropLast(backupsKept) {
            let path = dir.appendingPathComponent(name).path
            // A plain file only: never a link (whose target lies elsewhere) nor a folder.
            guard (try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeRegular else { continue }
            try? fm.removeItem(atPath: path)
        }
    }

    /// Date, time and rank of a backup's name ([20261218, 093000, 1] for "settings.json.bip-backup-20261218-093000"),
    /// nil for any other name.
    static func backupOrder(_ name: String) -> [Int]? {
        guard let m = name.firstMatch(#"^settings\.json\.bip-backup-([0-9]{8})-([0-9]{6})(?:-([0-9]{1,4}))?$"#),
              let day = Int(m[1]), let time = Int(m[2]) else { return nil }
        return [day, time, Int(m[3]) ?? 1]
    }
}

/// JSON that keeps what it read: keys in their order, numbers as written. It is written back the way
/// Claude Code writes its settings (2 spaces, `"key": value`), so a file it wrote comes out byte for byte
/// the same, plus Bip's entries.
indirect enum JSON {
    case object([(String, JSON)])
    case array([JSON])
    case string(String)
    case number(String)
    case bool(Bool)
    case null

    /// The value of a key (the last one if repeated, as JavaScript reads it).
    subscript(key: String) -> JSON? {
        guard case .object(let pairs) = self else { return nil }
        return pairs.last { $0.0 == key }?.1
    }

    /// The same object with this key set in place (added at the end if new), or removed if nil.
    func setting(_ key: String, _ value: JSON?) -> JSON {
        guard case .object(var pairs) = self else { return self }
        if let value {
            if let i = pairs.lastIndex(where: { $0.0 == key }) { pairs[i].1 = value } else { pairs.append((key, value)) }
        } else {
            pairs.removeAll { $0.0 == key }
        }
        return .object(pairs)
    }

    // MARK: Writing

    var text: String {
        var out = ""
        write(to: &out, depth: 0)
        return out
    }

    private func write(to out: inout String, depth: Int) {
        let pad = String(repeating: "  ", count: depth + 1)
        switch self {
        case .object(let pairs):
            guard !pairs.isEmpty else { out += "{}"; return }
            out += "{\n"
            for (n, (key, value)) in pairs.enumerated() {
                out += pad
                Self.quote(key, to: &out)
                out += ": "
                value.write(to: &out, depth: depth + 1)
                out += n < pairs.count - 1 ? ",\n" : "\n"
            }
            out += String(repeating: "  ", count: depth) + "}"
        case .array(let items):
            guard !items.isEmpty else { out += "[]"; return }
            out += "[\n"
            for (n, value) in items.enumerated() {
                out += pad
                value.write(to: &out, depth: depth + 1)
                out += n < items.count - 1 ? ",\n" : "\n"
            }
            out += String(repeating: "  ", count: depth) + "]"
        case .string(let s): Self.quote(s, to: &out)
        case .number(let n): out += n
        case .bool(let b): out += b ? "true" : "false"
        case .null: out += "null"
        }
    }

    /// Escaped as JavaScript's JSON.stringify does: quotes, backslashes and control characters only.
    private static func quote(_ s: String, to out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{8}": out += "\\b"
            case "\u{C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where u.value < 0x20:
                let hex = String(u.value, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default: out.unicodeScalars.append(u)
            }
        }
        out += "\""
    }

    // MARK: Reading

    struct ParseError: Error {
        let line: Int
        let column: Int
    }

    static func parse(_ data: Data) throws -> JSON {
        var p = Parser(bytes: Array(data))
        if p.bytes.starts(with: [0xEF, 0xBB, 0xBF]) { p.i = 3 }     // a BOM some editors add
        p.skipSpace()
        let value = try p.value(depth: 0)
        p.skipSpace()
        guard p.i == p.bytes.count else { throw p.failure() }
        return value
    }

    private struct Parser {
        let bytes: [UInt8]
        var i = 0

        init(bytes: [UInt8]) { self.bytes = bytes }

        func failure() -> ParseError {
            let before = bytes[..<min(i, bytes.count)]
            let line = before.reduce(1) { $1 == 0x0A ? $0 + 1 : $0 }
            let start = before.lastIndex(of: 0x0A).map { $0 + 1 } ?? 0
            return ParseError(line: line, column: String(decoding: bytes[start..<before.endIndex], as: UTF8.self).count + 1)
        }

        func at(_ c: Character) -> Bool { i < bytes.count && bytes[i] == c.asciiValue! }

        mutating func skipSpace() {
            while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
        }

        mutating func expect(_ c: Character) throws {
            guard at(c) else { throw failure() }
            i += 1
        }

        mutating func value(depth: Int) throws -> JSON {
            guard depth < 256, i < bytes.count else { throw failure() }
            switch bytes[i] {
            case UInt8(ascii: "{"):
                i += 1
                skipSpace()
                var pairs: [(String, JSON)] = []
                if at("}") { i += 1; return .object(pairs) }
                while true {
                    guard at("\"") else { throw failure() }
                    let key = try string()
                    skipSpace()
                    try expect(":")
                    skipSpace()
                    pairs.append((key, try value(depth: depth + 1)))
                    skipSpace()
                    if at(",") { i += 1; skipSpace(); continue }
                    try expect("}")
                    return .object(pairs)
                }
            case UInt8(ascii: "["):
                i += 1
                skipSpace()
                var items: [JSON] = []
                if at("]") { i += 1; return .array(items) }
                while true {
                    items.append(try value(depth: depth + 1))
                    skipSpace()
                    if at(",") { i += 1; skipSpace(); continue }
                    try expect("]")
                    return .array(items)
                }
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "t"): try word("true"); return .bool(true)
            case UInt8(ascii: "f"): try word("false"); return .bool(false)
            case UInt8(ascii: "n"): try word("null"); return .null
            default: return .number(try number())
            }
        }

        mutating func word(_ w: String) throws {
            let u = Array(w.utf8)
            guard bytes.count - i >= u.count, Array(bytes[i..<i + u.count]) == u else { throw failure() }
            i += u.count
        }

        mutating func number() throws -> String {
            let start = i
            func digits() -> Bool {
                let from = i
                while i < bytes.count, (0x30...0x39).contains(bytes[i]) { i += 1 }
                return i > from
            }
            if at("-") { i += 1 }
            if at("0") { i += 1 } else { guard digits() else { throw failure() } }
            if at(".") { i += 1; guard digits() else { throw failure() } }
            if at("e") || at("E") {
                i += 1
                if at("+") || at("-") { i += 1 }
                guard digits() else { throw failure() }
            }
            return String(decoding: bytes[start..<i], as: UTF8.self)
        }

        mutating func hex4() throws -> UInt32 {
            guard bytes.count - i >= 4, let v = UInt32(String(decoding: bytes[i..<i + 4], as: UTF8.self), radix: 16) else {
                throw failure()
            }
            i += 4
            return v
        }

        mutating func string() throws -> String {
            i += 1                                          // the opening quote
            var out: [UInt8] = []
            while i < bytes.count {
                let c = bytes[i]
                i += 1
                switch c {
                case UInt8(ascii: "\""):
                    guard let s = String(bytes: out, encoding: .utf8) else { throw failure() }
                    return s
                case UInt8(ascii: "\\"):
                    guard i < bytes.count else { throw failure() }
                    let e = bytes[i]
                    i += 1
                    switch e {
                    case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(e)
                    case UInt8(ascii: "b"): out.append(0x08)
                    case UInt8(ascii: "f"): out.append(0x0C)
                    case UInt8(ascii: "n"): out.append(0x0A)
                    case UInt8(ascii: "r"): out.append(0x0D)
                    case UInt8(ascii: "t"): out.append(0x09)
                    case UInt8(ascii: "u"):
                        var v = try hex4()
                        if (0xD800..<0xDC00).contains(v), bytes.count - i >= 6, bytes[i] == 0x5C, bytes[i + 1] == UInt8(ascii: "u") {
                            let save = i
                            i += 2
                            let low = try hex4()
                            if (0xDC00..<0xE000).contains(low) { v = 0x10000 + ((v - 0xD800) << 10) + (low - 0xDC00) } else { i = save }
                        }
                        out.append(contentsOf: Array(String(Unicode.Scalar(v) ?? "\u{FFFD}").utf8))
                    default:
                        i -= 1
                        throw failure()
                    }
                case 0..<0x20:
                    i -= 1
                    throw failure()                         // a raw line break inside a string
                default:
                    out.append(c)
                }
            }
            throw failure()
        }
    }
}
