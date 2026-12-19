import Foundation

/// « Toujours autoriser » on a permission card: whether the button may show, and what it says.
///
/// Claude Code sends with each request the rules its own "don't ask again" would add (`permission_suggestions`),
/// and a hook may send them back as `updatedPermissions`: the button does exactly that, with the request's own
/// suggestions, untouched. It shows only when every one of them can be read in full on it and is narrow enough.
/// Anything else (a permission mode, a rule for a whole tool, a wildcard that lets anything through, a key Bip
/// doesn't know) and there is no button: Claude's own window has the choice.
enum AlwaysAllow {
    struct Offer: Equatable {
        let rules: [String]     // as Claude Code writes them: "Bash(npm run *)"; an MCP tool as its card names it
        let session: Bool       // until the session ends, or kept in the project's .claude/settings.local.json
        var folder: String? = nil   // a folder opened to Claude instead of rules: "~/Projets/api"
    }

    /// The oldest Claude Code this was checked with (as was 2.1.352): an older one gets no button.
    static let minimumVersion = [2, 1, 232]

    static func offer(tool: String, input: [String: Any], suggestions: [[String: Any]], home: String = NSHomeDirectory()) -> Offer? {
        guard !suggestions.isEmpty, !ClaudeLink.answeredInClaudeOnly.contains(tool),
              input["dangerouslyDisableSandbox"] as? Bool != true else { return nil }
        if let folder = folder(tool: tool, suggestions: suggestions, home: home) { return Offer(rules: [], session: true, folder: folder) }
        var rules: [String] = [], destinations: Set<String> = []
        for s in suggestions {
            guard Set(s.keys) == ["type", "rules", "behavior", "destination"], s["type"] as? String == "addRules",
                  s["behavior"] as? String == "allow", let to = s["destination"] as? String, to == "session" || to == "localSettings",
                  let list = s["rules"] as? [[String: Any]], !list.isEmpty else { return nil }
            destinations.insert(to)
            for r in list {
                guard Set(r.keys).isSubset(of: ["toolName", "ruleContent"]), let name = r["toolName"] as? String,
                      r["ruleContent"] == nil || r["ruleContent"] is String,
                      let text = rule(name, r["ruleContent"] as? String, tool: tool, home: home),
                      ClaudeLink.visible(text) == text, !text.contains("\n") else { return nil }
                if !rules.contains(text) { rules.append(text) }
            }
        }
        guard destinations.count == 1, rules.count <= 3 else { return nil }
        return Offer(rules: rules, session: destinations == ["session"])
    }

    /// The folder outside the project that a change needs, when opening it for the session is all Claude suggests:
    /// the session already accepts changes ("accept edits"), so it won't ask there again. In the default mode Claude
    /// adds that very mode to the folder: no button then (a mode is never offered, and the folder alone would leave
    /// it asking at each change). A folder goes with its real path (/tmp/a, /private/tmp/a): the same one.
    private static func folder(tool: String, suggestions: [[String: Any]], home: String) -> String? {
        guard ["Bash", "Edit", "Write", "MultiEdit", "NotebookEdit"].contains(tool), suggestions.count == 1, let s = suggestions.first,
              Set(s.keys) == ["type", "directories", "destination"], s["type"] as? String == "addDirectories",
              s["destination"] as? String == "session", let list = s["directories"] as? [String], !list.isEmpty else { return nil }
        let real = Set(list.map { $0.hasPrefix("/private/tmp/") && !$0.hasPrefix(home + "/") ? String($0.dropFirst(8)) : $0 })
        guard real.count == 1, let path = real.first, isOwn(folder: path, home: home) else { return nil }
        let shown = path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
        return ClaudeLink.visible(shown) == shown && !shown.contains("\n") ? shown : nil
    }

    /// A folder Claude may change: inside one of your home's own (not "~/Documents" whole), of another disk or of
    /// /tmp, and nothing hidden (.git, .ssh) nor Library on its way.
    static func isOwn(folder p: String, home: String) -> Bool {
        let parts = p.split(separator: "/", omittingEmptySubsequences: true), mine = home.split(separator: "/")
        guard p.hasPrefix("/"), !parts.contains(where: { $0.hasPrefix(".") }),
              p.rangeOfCharacter(from: CharacterSet(charactersIn: "*?[]{}!\\")) == nil else { return false }
        if parts.starts(with: mine) { return parts.count >= mine.count + 2 && parts[mine.count] != "Library" }
        return (parts.first == "Volumes" && parts.count >= 3) || (parts.first == "tmp" && parts.count >= 2)
    }

    /// One rule as the button shows it, nil for one it must not offer.
    private static func rule(_ name: String, _ content: String?, tool: String, home: String) -> String? {
        if name.hasPrefix("mcp__") {
            // This very tool, never its whole server ("mcp__github").
            guard name == tool, content == nil, !name.contains("*"), let shown = ClaudeLink.mcpName(name), shown.contains(" › ") else { return nil }
            return shown
        }
        // Without a content, the rule would allow every use of the tool.
        guard let content, !content.isEmpty, content == content.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let fine: Bool
        switch name {
        case "Bash": fine = tool == "Bash" && isNarrow(command: content)
        case "WebFetch": fine = tool == "WebFetch" && content.range(of: "^domain:[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+$", options: .regularExpression) != nil
        case "Read": fine = (tool == "Read" || tool == "Bash") && isNarrow(path: content, home: home)
        default: fine = false
        }
        return fine ? "\(name)(\(content))" : nil
    }

    /// Commands that run another one, or any code, given in their arguments; and those whose arguments do the harm.
    private static let open: Set<String> = [
        "sudo", "su", "doas", "env", "command", "builtin", "exec", "eval", "source", "nohup", "time", "timeout", "nice", "caffeinate",
        "watch", "xargs", "parallel", "find", "ssh", "osascript", "open", "launchctl", "bash", "sh", "zsh", "dash", "ksh", "fish", "tclsh",
        "node", "deno", "ruby", "perl", "php", "lua", "awk", "gawk", "sed", "npx", "bunx", "pnpx", "uvx", "pipx", "docker", "podman",
        "kubectl", "make", "rm", "dd", "chmod", "chown", "kill", "killall", "pkill", "mv", "cp", "ln", "tee", "curl", "wget", "nc", "rsync", "scp",
        "defaults", "security", "diskutil", "crontab", "script", "expect", "screen", "tmux", "vim", "vi", "emacs", "gdb", "lldb",
    ]
    private static let openPairs: Set<String> = [
        "npm exec", "npm x", "pnpm dlx", "pnpm exec", "yarn dlx", "yarn exec", "bun x", "bun run", "uv run", "uv tool", "poetry run", "pipenv run",
        "git config", "git filter-branch", "git bisect", "git submodule", "gh api", "gh alias", "gh extension", "go run", "cargo run", "swift run",
    ]
    /// Alone before a wildcard: these only read, or make a folder.
    private static let harmless: Set<String> = ["ls", "cat", "head", "tail", "grep", "rg", "wc", "echo", "mkdir", "tree", "stat", "file", "diff", "which", "pwd"]

    /// A whole command, exactly, or a few plain words and a wildcard at their end ("npm run *", "npm run:*").
    static func isNarrow(command c: String) -> Bool {
        guard c.contains("*") || c.contains("?") || c.contains("[") else { return true }     // that command and nothing else
        var head = c
        if head.hasSuffix(":*") { head.removeLast(2) } else if head.hasSuffix(" *") { head.removeLast(2) } else { return false }
        guard head.range(of: "^[A-Za-z0-9._/@:+-]+( [A-Za-z0-9._/@:+-]+)*$", options: .regularExpression) != nil else { return false }
        let words = head.split(separator: " ").map(String.init)
        guard let path = words.first, !path.hasPrefix("-") else { return false }
        let first = (path as NSString).lastPathComponent.lowercased()
        if words.count == 1 { return path == first && harmless.contains(first) }
        guard !words[1].hasPrefix("-"), !open.contains(first), !openPairs.contains("\(first) \(words[1].lowercased())"),
              first.range(of: "^(python|pypy|pip|ruby|perl|php|node|lua|tclsh)[0-9.]*$", options: .regularExpression) == nil else { return false }
        return true
    }

    /// A folder or a file to read, well inside the Mac: never the disk, your home nor what is above it, nor its
    /// hidden folders (keys, tokens) or Library. "//a/b/**" is absolute, "/a" counts from the project's folder.
    static func isNarrow(path p: String, home: String) -> Bool {
        var base = p
        if base.hasSuffix("/**") { base.removeLast(3) } else if base.hasSuffix("/*") { base.removeLast(2) }
        guard base.rangeOfCharacter(from: CharacterSet(charactersIn: "*?[]{}!\\")) == nil,
              !base.split(separator: "/").contains("..") else { return false }
        let full: String
        if base.hasPrefix("//") { full = String(base.dropFirst()) }
        else if base == "~" || base.hasPrefix("~/") { full = home + base.dropFirst() }
        else { return !base.split(separator: "/").filter { $0 != "." }.isEmpty }       // inside the project, but not all of it
        let parts = ClaudeLink.normalized(full, base: "/").split(separator: "/"), mine = home.split(separator: "/")
        guard parts.count >= 3, !mine.starts(with: parts) else { return false }
        if parts.starts(with: mine) {
            let inside = parts[mine.count]
            return !inside.hasPrefix(".") && inside != "Library"
        }
        return parts.first != "Users" && !["etc", "var"].contains(String(parts[0])) && !(parts[0] == "private" && ["etc", "var"].contains(String(parts[1])))
    }

    // MARK: The session's own Claude Code

    /// The version of a running Claude Code, from where its program is: ".../versions/2.1.232",
    /// ".../claude-code/2.1.352/…/claude". Nil for one run by node (its path gives node's version), or any other.
    static func version(pid: Int32) -> [Int]? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return version(path: String(cString: buffer))
    }

    static func version(path: String) -> [Int]? {
        let number = "^[0-9]+\\.[0-9]+\\.[0-9]+$", name = (path as NSString).lastPathComponent
        guard name == "claude" || name.range(of: number, options: .regularExpression) != nil else { return nil }
        for part in path.split(separator: "/").reversed() {
            if part.range(of: number, options: .regularExpression) != nil { return ClaudeHook.version(String(part)) }
            if part.hasPrefix("anthropic.claude-code-") { return ClaudeHook.version(String(part)) }
        }
        return nil
    }

    static func isSupported(_ version: [Int]?) -> Bool { version.map { !$0.lexicographicallyPrecedes(minimumVersion) } ?? false }
}
