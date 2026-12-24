import Foundation

/// The languages Bip speaks. To add one: copy English.swift, translate every line, add a case here
/// and its code to CFBundleLocalizations in Info.plist (macOS then offers it in Language & Region › Applications).
enum Language: String, CaseIterable {
    case english = "en"
    case french = "fr"

    /// Its own name, as shown in the Language menu.
    var name: String {
        switch self {
        case .english: return "English"
        case .french: return "Français"
        }
    }

    var texts: Texts {
        switch self {
        case .english: return English()
        case .french: return French()
        }
    }

    /// The language macOS asks for (system list, or the one set for Bip alone in System Settings).
    static var system: Language {
        for id in Locale.preferredLanguages {
            if let l = allCases.first(where: { id.lowercased().hasPrefix($0.rawValue) }) { return l }
        }
        return .english
    }

    /// The user's pick in the menu; nil follows macOS.
    static var choice: Language? {
        get { UserDefaults.standard.string(forKey: "language").flatMap(Language.init(rawValue:)) }
        set {
            UserDefaults.standard.set(newValue?.rawValue ?? "auto", forKey: "language")
            txt = current.texts
        }
    }

    static var current: Language { previewed ?? choice ?? system }
    private static var previewed: Language?

    /// For off-screen previews: speak this language now, without saving it as the user's pick.
    /// Dates and numbers follow. Nil: back to theirs.
    static func preview(_ l: Language?) {
        previewed = l
        txt = current.texts
    }
}

/// What Bip says and shows right now, in the chosen language.
private(set) var txt: Texts = Language.current.texts

/// What a character says, in his own words: one line picked at random among those of the moment.
struct Voice {
    let hello, chatter, click, grabbed, dropped, codeLines, think, greet, wake, sleep, danceLines, oops, welcome, coffee, sulk,
        forgive, dizzy: [String]
    let hide, fade: [String]                 // no room left: he says how to bring him back
    let hideHint, fadeHint: String           // the same without a word of his own, once in a while
}

/// Every word Bip shows or says, in one language.
protocol Texts {
    // MARK: Menu
    var comeHere: String { get }
    var notch: String { get }               // the tile that sends him there
    var corner: String { get }              // and the one that brings him back
    var clickMe: String { get }
    var dance: String { get }
    var code: String { get }
    var nap: String { get }
    var wakeUp: String { get }
    var talk: String { get }
    var claudeSessions: String { get }
    var openSession: String { get }          // tooltip of a session in the menu
    func context(_ tokens: String) -> String // same tooltip: how full its context is, "142,000"
    var usageLimits: String { get }          // menu: your plan's limits, one line each
    var limitSession: String { get }
    var limitWeek: String { get }
    func limitWeek(_ model: String) -> String
    func limitResets(_ time: String, day: String?) -> String
    var limitHint: String { get }
    var limitsSignedOutHint: String { get }
    func cost(_ amount: String) -> String    // and what Claude Code says it cost, "$12.58"
    var size: String { get }
    var sizes: [String] { get }              // small, medium, large, huge
    var style: String { get }
    func styleHint(_ name: String) -> String // tooltip of the style when it can't be chosen: the others are only in 3D
    var wander: String { get }
    var onTop: String { get }
    var dodge: String { get }
    func talks(_ name: String) -> String
    var sound: String { get }
    var quietInFocus: String { get }
    var focusNotAllowed: String { get }
    var permissions: String { get }
    var settings: String { get }
    var language: String { get }
    var launchAtLogin: String { get }
    var settingsPages: [String] { get }          // his settings window's pages: character, place, alerts, Claude, general
    var corners: [String] { get }          // top left, top right, bottom left, bottom right
    var mapHint: String { get }          // under his screen in small
    var mapHintNotch: String { get }     // the same, on a screen with a notch
    var notchSide: String { get }
    var notchSideNote: String { get }
    var notchSides: [String] { get }     // automatic, left, right
    var mapRoaming: String { get }          // the same while he roams
    var dodgeBlind: String { get }          // under that switch, without the permission it needs
    var onTopNote: String { get }
    var wanderNote: String { get }
    var lockScreen: String { get }
    var lockScreenNote: String { get }
    var lockInNotch: String { get }         // under it, on a Mac with a notch
    var lockInNotchNote: String { get }
    func lockSessions(_ n: Int) -> String   // on the lock screen: how many, never which ones; then what these do
    func lockWaiting(_ n: Int) -> String
    func lockWorking(_ n: Int) -> String
    func lockDone(_ n: Int) -> String
    func lockFailed(_ n: Int) -> String
    var soundNote: String { get }
    var quietNote: String { get }
    var limitAlert: String { get }
    var limitAlertNote: String { get }
    func limitNear(_ name: String, _ share: String) -> String
    func limitReached(_ name: String) -> String
    func limitBack(_ time: String?, day: String?) -> String
    var talksNote: String { get }
    var automaticShort: String { get }          // language: the one macOS asks for
    var limitSessionShort: String { get }          // menu: the 5-hour limit, on one line with the week
    var limitWeekShort: String { get }             // and with a model's own limit too
    var limitWeekRing: String { get }              // under its ring in the notch: 7 letters at most
    func askHim(_ name: String) -> String    // above Dance, Code, Talk
    func newBip(_ version: String) -> String         // menu: a newer Bip can be downloaded
    func newBipHint(_ current: String) -> String
    var updateNow: String { get }                   // menu: he does it all himself
    var updating: String { get }
    func updateHint(_ version: String, _ current: String) -> String
    func updatingSaid(_ version: String) -> String
    func updateFailed(_ version: String) -> String
    func updated(_ version: String) -> String       // his first words in the new one
    var checkUpdates: String { get }
    var checkUpdatesHint: String { get }
    var reportBug: String { get }
    var reportBugHint: String { get }
    var quit: String { get }
    var loginError: String { get }

    // MARK: Status (menu header, menu bar tooltip)
    func portBusy(_ port: UInt16) -> String
    var portBusyNote: String { get }         // what to do about it
    var noSession: String { get }
    var waitsForYou: String { get }          // the opened notch, under a session that needs you
    var contextShort: String { get }         // there too, under the ring of its context
    func sessions(_ n: Int) -> String        // "2 Claude sessions"
    func workingSessions(_ working: Int, of total: Int) -> String   // after "Claude is working": "3 sessions", "1 of 3" (the menu is narrow)
    var claudeWorking: String { get }
    var claudeNeedsYou: String { get }

    // MARK: Claude Code connection (menu, header, alerts)
    var connectClaude: String { get }
    var connectClaudeHint: String { get }        // tooltip: what the click changes
    var updateClaude: String { get }             // plugged in by an older Bip
    func updateClaudeHint(events: [String], script: Bool) -> String   // what the update adds
    var updateFailed: String { get }
    var disconnectClaude: String { get }
    var disconnectClaudeHint: String { get }
    var claudeNotConnected: String { get }       // menu header
    var hooksDisabled: String { get }            // menu header: `disableAllHooks` in settings.json
    var hooksDisabledHint: String { get }
    var nothingHeard: String { get }             // menu header: plugged in, no event since Bip was launched
    var nothingHeardHint: String { get }         // what to look at when a session works and Bip hears nothing
    func claudeTooOld(_ version: String, _ place: String) -> String   // Settings: an event left out because of this Claude Code
    func claudeTooOldHint(_ event: String, needed: String) -> String
    var connectFailed: String { get }
    var disconnectFailed: String { get }
    func settingsInvalid(_ file: String, line: Int, column: Int) -> String
    func settingsUnexpected(_ file: String, key: String?) -> String   // key nil: the file itself isn't an object
    func missingInApp(_ file: String) -> String
    func writeFailed(_ file: String, _ reason: String) -> String
    func settingsChanging(_ file: String) -> String   // another program kept rewriting it

    // MARK: Claude Duet (Settings › Claude)
    var watchDuet: String { get }
    var watchDuetNote: String { get }        // what it shows, and the permission it takes
    var watchDuetBlind: String { get }       // on, without that permission

    // MARK: Claude sessions (bubbles, menu)
    var thinking: String { get }
    var waitingForAnswer: String { get }
    var finished: String { get }
    var needsPermission: String { get }
    var openSessionLink: String { get }      // under the card that asks for you
    var allowButton: String { get }          // the card's buttons, when Claude asks for permission
    var denyButton: String { get }
    var foldCard: String { get }             // the card's "–", for VoiceOver
    var closeBubble: String { get }          // the "✕" of a finished session, for VoiceOver
    var otherAnswer: String { get }          // last choice under Claude's question: your own words
    var typeAnswer: String { get }           // in the empty field, where you type them
    var sendButton: String { get }           // your answers go to Claude
    var nextButton: String { get }           // to Claude's next question
    var addButton: String { get }            // your own words, added to the boxes you ticked
    var backButton: String { get }
    func question(_ n: Int, of total: Int) -> String        // which of Claude's questions the card is at
    func always(_ rules: String, session: Bool) -> String   // third button: the exact rule, and until when
    func openFolder(_ path: String) -> String               // same button: a folder Claude may then change, until the session ends
    var deniedFromBip: String { get }        // told to Claude when you click Deny
    func minutes(_ n: Int) -> String
    func allow(_ what: String) -> String
    func allowEdit(_ file: String) -> String
    func allowFetch(_ url: String) -> String
    var allowControl: String { get }                     // Claude's app asks: computer use, no app named
    func allowControl(_ apps: String) -> String          // "Notes, Finder +2"
    var allowFullControl: String { get }                 // the whole screen, mouse and keyboard
    func allowSite(_ url: String) -> String              // Claude's own browser
    func allowFolder(_ path: String) -> String
    var pickFolder: String { get }                       // the folder picker is open
    var planReady: String { get }
    var severalAnswers: String { get }       // after a question you can answer with several of its options
    var aFile: String { get }
    var aCommand: String { get }
    var aWebPage: String { get }
    func reading(_ file: String) -> String
    func editing(_ file: String) -> String
    func writing(_ file: String) -> String
    func running(_ command: String) -> String
    func searching(_ pattern: String) -> String
    var browsingFiles: String { get }
    var searchingWeb: String { get }
    var readingWebPage: String { get }
    var startingAgent: String { get }
    var updatingTodos: String { get }
    var hasQuestion: String { get }
    var hasPlan: String { get }
    var openingSkill: String { get }
    var usingATool: String { get }
    func using(_ tool: String) -> String

    // MARK: Bip speaks (✏️ change them, add more, then run ./build.sh)
    var openingClaude: String { get }
    var swipeThanks: String { get }
    var swipeAsk: String { get }
    var screenAsk: String { get }
    var connectAsk: String { get }               // first launch without the hook
    var updateAsk: String { get }                // plugged in by an older Bip: once per version, and on the icon's tooltip
    func newBipSaid(_ version: String) -> String  // a newer Bip is out: once per version
    func newBipToGet(_ version: String) -> String // the same, where he can't put himself in it
    var connectedToClaude: String { get }
    var claudeUpdated: String { get }
    var disconnectedFromClaude: String { get }
    func voice(_ hero: Hero) -> Voice            // all he says of his own accord, in his own words
    func time(_ date: Date) -> String
    func hour(_ h: Int) -> [String]

    // MARK: Installer (a new Mac, or opened from the disk image)
    func setupStep(_ n: Int, of total: Int) -> String
    var setupRequiredTag: String { get }
    var setupWindowTitle: String { get }
    var setupQuitInstaller: String { get }
    var setupWindowMenu: String { get }
    var setupCloseWindow: String { get }
    var setupNavWelcome: String { get }
    var setupNavInstall: String { get }
    var setupNavSwipes: String { get }
    var setupNavScreen: String { get }
    var setupNavPrefs: String { get }
    var setupNavLaunch: String { get }
    var setupWelcomeTitle: String { get }
    var setupWelcomeBody: String { get }
    func setupUpdateBody(_ version: String) -> String   // same page, when Bip is already installed
    var setupStart: String { get }
    var setupInstallTitle: String { get }
    var setupInstallBody: String { get }
    var setupInstalling: String { get }
    var setupInstallWhere: String { get }
    func setupInstalledIn(_ folder: String) -> String
    var setupInstalledTag: String { get }
    var setupHandoff: String { get }
    var setupInstalledBody: String { get }
    var setupInstallFailed: String { get }
    var setupRetry: String { get }
    var setupClaudeTitle: String { get }
    var setupClaudeBody: String { get }
    var setupConnected: String { get }
    var setupClaudeOn: String { get }
    var setupConnect: String { get }
    var setupUpdate: String { get }
    var setupClaudeOld: String { get }
    var setupClaudeOff: String { get }
    var setupClaudeMissing: String { get }
    var setupClaudeFine: String { get }
    var setupContinueWithout: String { get }
    var setupSwipesTitle: String { get }
    var setupSwipesBody: String { get }
    var setupScreenTitle: String { get }
    var setupScreenBody: String { get }
    var setupPrivacy: String { get }
    var setupPaneSwipes: String { get }
    var setupPaneScreen: String { get }
    var setupAllowed: String { get }
    var setupHow: String { get }
    var setupQuitLater: String { get }
    var setupPermDone: String { get }
    var setupOpenSettings: String { get }
    var setupGuideTitle: String { get }
    func setupGuideBody(_ pane: String) -> String
    var setupGuideDrag: String { get }
    var setupReopenSettings: String { get }
    var setupBackToInstaller: String { get }
    var setupTasteTitle: String { get }
    var setupTasteBody: String { get }
    var setupLogin: String { get }
    var setupDoneTitle: String { get }
    var setupDoneBody: String { get }
    var setupTips: [String] { get }
    var setupLaunch: String { get }
    var setupNext: String { get }
    var setupLater: String { get }
    var setupBack: String { get }
    var setupAllSet: String { get }

    // MARK: - Lot Claude
    var interrupted: String { get }                      // stopped with Esc
    var compacting: String { get }                       // PreCompact → PostCompact
    func failure(_ error: String?) -> String             // StopFailure, by its `error` type
    func resumesAt(day: String?, time: String) -> String // after a usage limit, when Claude Code says: " · resumes at 3:00 PM"
    func inBackground(_ tasks: Int) -> String            // Stop with work left in the background: still at work
    func finishedWithBackground(_ tasks: Int) -> String  // Stop with only a server or a watch left running
    func subagents(_ n: Int) -> String                   // on the hovered bubble
    func lineDelta(added: Int, removed: Int) -> String   // an edit's card: "+12 −3 lines"
    func rewritten(_ lines: Int) -> String               // Write over an existing file: "rewritten, 40 lines"
    func moreLines(_ n: Int) -> String                   // code on a hovered card, between its start and its end
    var outsideSandbox: String { get }                   // a command's card: Claude asks to run it without its sandbox
    var outsideProject: String { get }                   // an edit's card: the file isn't in the session's folder
    var everyOccurrence: String { get }                  // an edit's hovered card: it replaces them all
    var mcpNeedsInput: String { get }                    // elicitation_dialog
    var mcpOpensPage: String { get }                     // elicitation_url_dialog
    func mcpAsks(_ server: String, _ message: String) -> String        // who asks, and what (Elicitation)
    func mcpOpensPage(_ server: String, _ message: String) -> String
    var agentNeedsInput: String { get }                  // agent_needs_input
    var usageLimitLifted: String { get }                 // quota_auto_resume_stale
    func awayNote(finished: [String], failed: [String], waiting: [String]) -> String   // waiting first, then errors, then finished
    func seeYourSession(_ name: String) -> String        // the first event Bip receives
    var tipHover: String { get }
    var tipAnswer: String { get }
    var tipBack: String { get }
}
