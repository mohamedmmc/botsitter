import Foundation

struct English: Texts {
    // MARK: Menu
    let comeHere = "Come here"
    let notch = "Notch"
    let corner = "Corner"
    let clickMe = "Click, and I'll dash to the corner!"
    let dance = "Dance"
    let code = "Code"
    let nap = "Nap"
    let wakeUp = "Wake up"
    let talk = "Talk"
    let claudeSessions = "Claude sessions"
    let openSession = "Open this session's window"
    func context(_ tokens: String) -> String { "Context: \(tokens) tokens" }
    let usageLimits = "Usage limits"
    let limitSession = "5-hour session"
    let limitWeek = "This week"
    func limitWeek(_ model: String) -> String { "This week · \(model)" }
    func limitResets(_ time: String, day: String?) -> String { "Resets " + (day.map { "\($0) " } ?? "") + "at \(time)" }
    let limitHint = "See the details on claude.ai"
    let limitsSignedOutHint = "Bip asks Claude Code for them (/usage), and never sees your login. The Claude app keeps its own to itself: to see them here, sign in to Claude Code once in a terminal (claude auth login), then open this menu again."
    func cost(_ amount: String) -> String { "Cost noted by Claude Code: \(amount) (at API prices: nothing more to pay with a subscription)" }
    let size = "Size"
    let sizes = ["Small", "Medium", "Large", "Huge"]
    let style = "Style"
    func styleHint(_ name: String) -> String { "The Pixel style is for Bip only: \(name) is always in 3D." }
    let wander = "Wanders around the screen"
    let onTop = "Stays above windows"
    let dodge = "Moves aside when in the way"
    func talks(_ name: String) -> String { "\(name) talks" }
    let sound = "Sound when Claude needs you"
    let quietInFocus = "Silent during a Focus"
    let focusNotAllowed = "Allow me in Settings › Privacy & Security › Focus"
    let permissions = "Permissions"
    let settings = "Settings"
    let language = "Language"
    let launchAtLogin = "Open at login"
    let settingsPages = ["Character", "His place", "Alerts", "Claude", "General"]
    let corners = ["Top left", "Top right", "Bottom left", "Bottom right"]
    let mapHint = "Click a corner: he leaps there, and it is his."
    let mapHintNotch = "Click a corner, or the notch: he goes there, and it is his home."
    let notchSide = "Side of the notch"
    let notchSideNote = "Auto: clear of your menus."
    let notchSides = ["Auto", "Left", "Right"]
    let mapRoaming = "He is roaming. Click a corner and he settles there."
    let dodgeBlind = "It needs a permission: General › Permissions."
    let onTopNote = "Otherwise he lives on the desktop, behind your windows."
    let wanderNote = "Otherwise he stays in his corner."
    let lockScreen = "On the lock screen"
    let lockScreenNote = "With how many sessions, never their names."
    let lockInNotch = "Always in the notch when locked"
    let lockInNotchNote = "Otherwise he stays where he was."
    func lockSessions(_ n: Int) -> String { n > 1 ? "\(n) sessions" : "1 session" }
    func lockWaiting(_ n: Int) -> String { n > 1 ? "need you" : "needs you" }
    func lockWorking(_ n: Int) -> String { "working" }
    func lockDone(_ n: Int) -> String { "done" }
    func lockFailed(_ n: Int) -> String { "failed" }
    let soundNote = "A permission, a question, a plan to approve."
    let quietNote = "His card still opens, without a sound."
    let limitAlert = "Warn before the limit"
    let limitAlertNote = "Under the notch, at 90% of your Claude plan, then at 100%."
    func limitNear(_ name: String, _ share: String) -> String { "\(name): \(share)" }
    func limitReached(_ name: String) -> String { "\(name): limit reached" }
    func limitBack(_ time: String?, day: String?) -> String { (["resets"] + [day, time.map { "at \($0)" }].compactMap { $0 }).joined(separator: " ") }
    let talksNote = "His little words. Claude's cards stay."
    let automaticShort = "Automatic"
    let limitSessionShort = "5 h"
    let limitWeekShort = "Week"
    let limitWeekRing = "Week"
    func askHim(_ name: String) -> String { "Ask \(name)" }
    let updateNow = "Update Botsitter"
    let updating = "Updating…"
    func updateHint(_ version: String, _ current: String) -> String { "Botsitter \(version) is out (you have \(current)). It downloads, checks and installs itself, then comes back: your settings and permissions are kept." }
    func updatingSaid(_ version: String) -> String { "Switching to \(version), I'll be right back!" }
    func updateFailed(_ version: String) -> String { "I couldn't update myself: nothing has changed. Right-click me › Download Botsitter \(version)." }
    func updated(_ version: String) -> String { "I'm back, in \(version)! 🎉" }
    func newBip(_ version: String) -> String { "Download Botsitter \(version)…" }
    func newBipHint(_ current: String) -> String { "A new version is out (you have \(current)). Opens its page on GitHub: download Botsitter.dmg, then open “Install Botsitter”. Your settings are kept." }
    let checkUpdates = "Check for updates"
    let checkUpdatesHint = "Once a day, Botsitter asks GitHub for the number of the latest version. Nothing about you or your sessions is sent."
    let reportBug = "Report a problem…"
    let reportBugHint = "Opens a form on GitHub, with your versions of Botsitter and macOS already filled in. It is public: read it through before sending."
    let quit = "Quit Botsitter"
    let loginError = "Couldn't change the open at login setting"

    // MARK: Status
    func portBusy(_ port: UInt16) -> String { "Claude Code: can't connect (port \(port) in use?)" }
    let portBusyNote = "Another app is using it, maybe a second Botsitter. Quit it, then open Botsitter again."
    let noSession = "No Claude session"
    let waitsForYou = "Needs you"
    let contextShort = "Context"
    func sessions(_ n: Int) -> String { "\(n) Claude session\(n > 1 ? "s" : "")" }
    func workingSessions(_ working: Int, of total: Int) -> String {
        working == total ? "\(total) sessions" : "\(working) of \(total)"
    }
    let claudeWorking = "Claude is working"
    let claudeNeedsYou = "Claude needs you"

    // MARK: Claude Code connection
    let connectClaude = "Connect to Claude Code"
    let connectClaudeHint = "Installs Botsitter's hook and adds it to ~/.claude/settings.json (a copy of the file is kept next to it)"
    let updateClaude = "Update the connection"
    func updateClaudeHint(events: [String], script: Bool) -> String {
        var parts: [String] = []
        if !events.isEmpty { parts.append("adds \(events.joined(separator: ", ")) to ~/.claude/settings.json") }
        if script { parts.append("updates ~/.bip/bip-hook.sh") }
        let s = parts.joined(separator: " and ")
        guard !s.isEmpty else { return "Updates Botsitter's entries in ~/.claude/settings.json (a copy of the file is kept next to it)" }
        return s.prefix(1).uppercased() + s.dropFirst() + (events.isEmpty ? "" : " (a copy of settings.json is kept next to it)")
    }
    let updateFailed = "Botsitter couldn't update its Claude Code connection"
    let disconnectClaude = "Disconnect from Claude Code"
    let disconnectClaudeHint = "Removes only Botsitter's hooks from ~/.claude/settings.json (a copy of the file is kept next to it)"
    let claudeNotConnected = "Claude Code not connected"
    let hooksDisabled = "Hooks are off in Claude Code"
    let hooksDisabledHint = "~/.claude/settings.json contains “disableAllHooks”: true. Claude Code then runs no hook at all, Botsitter's included. Remove that line so Bip hears your sessions."
    let nothingHeard = "Connected, nothing heard yet"
    let nothingHeardHint = "A session is working and Bip doesn't hear it? He plugs into ~/.claude/settings.json: if your sessions use another folder (CLAUDE_CONFIG_DIR), add his entries there by hand (see the README). A setting of your company's can also turn hooks off (type /hooks in Claude Code to see the active ones)."
    func claudeTooOld(_ version: String, _ place: String) -> String { "Claude Code \(version) (\(place)): older version" }
    func claudeTooOldHint(_ event: String, needed: String) -> String {
        "The \(event) event only exists since Claude Code \(needed). An older version would show a warning at each start, so Bip doesn't add it while that one is installed. He still sees Esc right away, in the session's history. To update it: claude update, then open this menu again."
    }
    let connectFailed = "Botsitter couldn't connect to Claude Code"
    let disconnectFailed = "Botsitter couldn't disconnect from Claude Code"
    func settingsInvalid(_ file: String, line: Int, column: Int) -> String {
        "\(file) isn't valid JSON (line \(line), column \(column)). Botsitter changed nothing: fix the file, then try again."
    }
    func settingsUnexpected(_ file: String, key: String?) -> String {
        guard let key else { return "\(file) doesn't contain a JSON object. Botsitter changed nothing." }
        return "In \(file), “\(key)” isn't shaped the way Claude Code expects. Botsitter changed nothing."
    }
    func missingInApp(_ file: String) -> String { "\(file) is missing from Botsitter.app. Reinstall Botsitter." }
    func writeFailed(_ file: String, _ reason: String) -> String { "Botsitter couldn't write (\(reason)). \(file) wasn't changed." }
    func settingsChanging(_ file: String) -> String { "\(file) keeps changing (Claude Code writes to it too). Botsitter changed nothing: try again in a moment." }

    // MARK: Claude sessions
    let thinking = "Thinking"
    let waitingForAnswer = "Waiting for your answer"
    let finished = "Done"
    let needsPermission = "Claude needs your permission"
    let watchDuet = "Watch Claude Duet"
    let watchDuetNote = "Reads its window (Accessibility). Keep it open."
    let watchDuetBlind = "Allow Botsitter in Privacy › Accessibility."
    let openSessionLink = "Open session ›"
    let allowButton = "Allow"
    let denyButton = "Deny"
    let foldCard = "Fold the card"
    let closeBubble = "Dismiss"
    let otherAnswer = "Something else…"
    let typeAnswer = "Type your answer, then Return"
    let sendButton = "Send"
    let nextButton = "Next"
    let addButton = "Add"
    let backButton = "Back"
    func question(_ n: Int, of total: Int) -> String { "\(n) of \(total)" }
    func always(_ rules: String, session: Bool) -> String { "Always \(rules) · \(session ? "this session" : "this project")" }
    func openFolder(_ path: String) -> String { "Open \(path) · this session" }
    let deniedFromBip = "The user denied this from Botsitter."
    func minutes(_ n: Int) -> String { "\(n) min" }
    func allow(_ what: String) -> String { "Allow: \(what)" }
    func allowEdit(_ file: String) -> String { "Allow editing \(file)" }
    func allowFetch(_ url: String) -> String { "Allow reading \(url)" }
    let allowControl = "Allow control of your Mac"
    func allowControl(_ apps: String) -> String { "Allow control of \(apps)" }
    let allowFullControl = "Allow control of the whole screen"
    func allowSite(_ url: String) -> String { "Allow the site \(url)" }
    func allowFolder(_ path: String) -> String { "Allow access to the folder \(path)" }
    let pickFolder = "Pick a folder to open to Claude"
    let planReady = "A plan is ready for your review"
    let severalAnswers = "several answers allowed"
    let aFile = "a file"
    let aCommand = "a command"
    let aWebPage = "a web page"
    func reading(_ file: String) -> String { "Reading \(file)" }
    func editing(_ file: String) -> String { "Editing \(file)" }
    func writing(_ file: String) -> String { "Writing \(file)" }
    func running(_ command: String) -> String { "Running \(command)" }
    func searching(_ pattern: String) -> String { "Searching “\(pattern)”" }
    let browsingFiles = "Browsing files"
    let searchingWeb = "Searching the web"
    let readingWebPage = "Reading a web page"
    let startingAgent = "Starting a subagent"
    let updatingTodos = "Updating its to-do list"
    let hasQuestion = "Has a question for you"
    let hasPlan = "Has a plan to show you"
    let openingSkill = "Opening a skill"
    let usingATool = "Using a tool"
    func using(_ tool: String) -> String { "Using \(tool)" }

    // MARK: Bip speaks
    let openingClaude = "Opening Claude 👀"
    let swipeThanks = "Thanks! Now I follow you during swipes."
    let swipeAsk = "Allow me (Settings › Privacy & Security › Input Monitoring) to follow you during swipes."
    let screenAsk = "Allow me (Settings › Privacy & Security › Screen & System Audio Recording) to see if I'm in the way."
    let connectAsk = "Plug me into Claude Code: right-click me › Connect to Claude Code."
    let updateAsk = "My Claude Code connection is from an older me: right-click me › Update the Claude Code connection."
    func newBipSaid(_ version: String) -> String { "Botsitter \(version) is out! Right-click me › Update Botsitter." }
    func newBipToGet(_ version: String) -> String { "Botsitter \(version) is out! Right-click me › Download Botsitter \(version)." }
    let connectedToClaude = "Plugged in! Your Claude sessions talk to me from their next message, even those already open."
    let claudeUpdated = "Up to date! Your Claude sessions use it from their next message."
    let disconnectedFromClaude = "Unplugged. Your Claude sessions don't talk to me anymore."

    func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeStyle = .short
        f.dateStyle = .none
        return "It's \(f.string(from: date))."
    }

    func hour(_ h: Int) -> [String] {
        let h12 = h % 12 == 0 ? 12 : h % 12, ampm = h < 12 ? "am" : "pm"
        return ["It's \(h12) \(ampm)! 💧 Glass of water?", "\(h12) \(ampm) sharp! Quick break?", "Ding dong, \(h12) o'clock!"]
    }

    // MARK: Setup assistant
    func setupStep(_ n: Int, of total: Int) -> String { "STEP \(n) OF \(total)" }
    let setupRequiredTag = "REQUIRED"
    let setupWindowTitle = "Install Botsitter"
    let setupQuitInstaller = "Quit Botsitter Installer"
    let setupWindowMenu = "Window"
    let setupCloseWindow = "Close"
    let setupNavWelcome = "Welcome"
    let setupNavInstall = "Install"
    let setupNavSwipes = "Swipes"
    let setupNavScreen = "Screen"
    let setupNavPrefs = "Your style"
    let setupNavLaunch = "Let's go"
    let setupWelcomeTitle = "Hi! I'm Bip."
    let setupWelcomeBody = "I live in a corner of your screen and keep you company while Claude codes for you. Shall we install me together? It takes a minute, and I show up in my corner at the very end."
    func setupUpdateBody(_ version: String) -> String { "I'm already installed here. One click, and I'm back in my corner as version \(version), with all your settings." }
    let setupStart = "Let's go!"
    let setupInstallTitle = "Moving in"
    let setupInstallBody = "I copy myself into your Applications folder: nothing to drag."
    let setupInstalling = "Copying…"
    let setupInstallWhere = "Into Applications, with your other apps."
    func setupInstalledIn(_ folder: String) -> String { "Installed in \(folder)" }
    let setupInstalledTag = "Installed"
    let setupHandoff = "We carry on from there, right here."
    let setupInstalledBody = "I'm in my place. On to the next step."
    let setupInstallFailed = "I couldn't copy myself into Applications. Try again; if it still fails, check there is room left on the disk."
    let setupRetry = "Try again"
    let setupClaudeTitle = "Connect me to Claude Code"
    let setupClaudeBody = "I'll see when Claude is working or needs you, and you can answer it from my bubbles."
    let setupConnected = "Connected"
    let setupClaudeOn = "I'm listening to your Claude Code sessions."
    let setupConnect = "Connect"
    let setupUpdate = "Update"
    let setupClaudeOld = "Already connected, by an older version of me."
    let setupClaudeOff = "Not connected yet."
    let setupClaudeMissing = "Claude Code hasn't been used on this Mac yet: connect me anyway, I'll be ready."
    let setupClaudeFine = "I add a few lines to ~/.claude/settings.json and keep a backup copy. Nothing leaves your Mac. Even sessions already open talk to me, from their next message."
    let setupContinueWithout = "Continue without"
    let setupSwipesTitle = "Follow your swipes"
    let setupSwipesBody = "When you switch desktops, I run along with your fingers. I only listen to that gesture, never to what you type."
    let setupScreenTitle = "See if I'm in the way"
    let setupScreenBody = "If I cover text or a button, I move aside. To see it, I only look right around me, and keep or send nothing."
    let setupPrivacy = "Privacy & Security"
    let setupPaneSwipes = "Input Monitoring"
    let setupPaneScreen = "Screen & System Audio Recording"
    let setupAllowed = "Allowed"
    let setupHow = "Click “Open Settings”: this window tucks in beside it and shows you what to turn on. I'll notice by myself when it's done."
    let setupQuitLater = "If macOS offers to “Quit & Reopen”, choose “Later”: I start at the end anyway."
    let setupPermDone = "All good, thank you! You can change your mind anytime in Settings."
    let setupOpenSettings = "Open Settings"
    let setupGuideTitle = "Turn Botsitter on here"
    func setupGuideBody(_ pane: String) -> String { "In “\(pane)”, turn on the switch next to Botsitter. I'll come back by myself once it's done." }
    let setupGuideDrag = "Not in the list? Drag my icon into it."
    let setupReopenSettings = "Reopen Settings"
    let setupBackToInstaller = "Back"
    let setupTasteTitle = "Just the way you like"
    let setupTasteBody = "Pick my size and style. You can change it all later with a right-click on me."
    let setupLogin = "Open me at login"
    let setupDoneTitle = "All set!"
    let setupDoneBody = "Click “Launch Botsitter” and I'll show up in my corner. A few tips first:"
    let setupTips = [
        "Right-click me: my menu, your sessions and my settings.",
        "Drag me to your favorite corner.",
        "Hover my bubbles to see what Claude is doing.",
        "When Claude asks for permission, answer from my card.",
    ]
    let setupLaunch = "Launch Botsitter"
    let setupNext = "Continue"
    let setupLater = "Later"
    let setupBack = "Back"
    let setupAllSet = "Here I am! 🎉"

    // MARK: - Lot Claude
    let interrupted = "Interrupted"
    let compacting = "Compacting the context…"
    func failure(_ error: String?) -> String {
        switch error {
        case "rate_limit": return "Stopped: usage limit reached"
        case "authentication_failed": return "Stopped: sign-in to Claude refused, sign in again"
        case "oauth_org_not_allowed": return "Stopped: your organization doesn't allow this sign-in (API key or admin)"
        case "account_on_hold": return "Stopped: account on hold"
        case "billing_error": return "Stopped: billing problem"
        case "invalid_request": return "Stopped: request refused by the API"
        case "model_not_found": return "Stopped: model not found"
        case "server_error": return "Stopped: Claude server error, try again"
        case "max_output_tokens": return "Stopped: answer too long"
        case "cloud_credential_error": return "Stopped: cloud credentials refused"
        default: return "Stopped: API error"
        }
    }
    func resumesAt(day: String?, time: String) -> String { day.map { " · resumes \($0) at \(time)" } ?? " · resumes at \(time)" }
    func inBackground(_ tasks: Int) -> String { "\(tasks) task\(tasks > 1 ? "s" : "") in the background" }
    func finishedWithBackground(_ tasks: Int) -> String { "Done · \(tasks) task\(tasks > 1 ? "s" : "") in the background" }
    func subagents(_ n: Int) -> String { "\(n) subagent\(n > 1 ? "s" : "")" }
    func lineDelta(added: Int, removed: Int) -> String {
        let unit = max(added, removed) > 1 ? "lines" : "line"
        if removed == 0 { return "+\(added) \(unit)" }
        if added == 0 { return "−\(removed) \(unit)" }
        return "+\(added) −\(removed) \(unit)"
    }
    func rewritten(_ lines: Int) -> String { "rewritten, \(lines) line\(lines > 1 ? "s" : "")" }
    func moreLines(_ n: Int) -> String { "… \(n) more line\(n > 1 ? "s" : "") …" }
    let outsideSandbox = "Outside the sandbox"
    let outsideProject = "outside the project"
    let everyOccurrence = "Every occurrence:"
    let mcpNeedsInput = "An MCP tool is waiting for your answer"
    let mcpOpensPage = "An MCP tool asks you to open a page"
    func mcpAsks(_ server: String, _ message: String) -> String { "\(server) (MCP) asks: \(message)" }
    func mcpOpensPage(_ server: String, _ message: String) -> String { "\(server) (MCP) wants to open a page: \(message)" }
    let agentNeedsInput = "Waiting for your answer"
    let usageLimitLifted = "Usage limit lifted: press Enter to carry on"
    func awayNote(finished: [String], failed: [String], waiting: [String]) -> String {
        func list(_ names: [String]) -> String {
            let shown = names.prefix(2).joined(separator: " and ")
            return names.count > 2 ? "\(shown) +\(names.count - 2)" : shown
        }
        // What waits for you first: if the speech runs out of room, it is the end that goes.
        var parts: [String] = []
        if !waiting.isEmpty { parts.append("\(list(waiting)) \(waiting.count > 1 ? "are" : "is") waiting for you") }
        if !failed.isEmpty { parts.append("\(list(failed)) stopped on an error") }
        if !finished.isEmpty { parts.append("\(list(finished)) finished") }
        return "While you were away: " + parts.joined(separator: ", ") + "."
    }
    func seeYourSession(_ name: String) -> String { "I can see your session “\(name)” 👀" }
    let tipHover = "Hover my bubbles to see what each session is doing."
    let tipAnswer = "Answer here or in Claude, as you like: the first answer counts."
    let tipBack = "Click the ✓ to go back to the session."
}
