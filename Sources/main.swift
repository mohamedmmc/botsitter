import AppKit
import ServiceManagement

// The installer asks a fresh copy which permissions macOS grants right now (a running app may only learn of
// some once relaunched): answered before anything else starts.
if CommandLine.arguments.contains("--check-access") {
    print(AccessProbe.line)
    exit(0)
}

let app = NSApplication.shared
let args = CommandLine.arguments

// Build helpers: `Botsitter --preview out.png` (sprite sheet) and `Botsitter --icon out.png` (1024px icon).
if let i = args.firstIndex(of: "--preview"), i + 1 < args.count {
    Render.preview(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    Bot(unit: 8).debugSnapshot(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--snapshot3d"), i + 1 < args.count {
    Bip3D.debugSheet(to: args[i + 1], args.last.flatMap(Hero.init) ?? .bip)
    exit(0)
}
if let i = args.firstIndex(of: "--emotions3d"), i + 1 < args.count {
    Bip3D.emotionSheets(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--setup-preview"), i + 1 < args.count {
    SetupAssistant.preview(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--settings-preview"), i + 1 < args.count {
    AppDelegate().previewSettings(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--dmg-background"), i + 1 < args.count {
    DiskImageArt.render(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--setup-bip"), i + 1 < args.count {
    SetupLiveBip.sheet(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--teleport"), i + 1 < args.count {
    Teleport.sheet(to: args[i + 1], args.dropFirst(i + 2).lazy.compactMap(Hero.init(rawValue:)).first ?? .bip, pixel: args.contains("pixel"))
    exit(0)
}
if let i = args.firstIndex(of: "--team"), i + 1 < args.count {
    let who = args.dropFirst(i + 2).compactMap(Hero.init(rawValue:))
    TeamArt.render(to: args[i + 1], who.isEmpty ? Hero.allCases : who)
    exit(0)
}
if let i = args.firstIndex(of: "--art"), i + 1 < args.count {
    SetupArt.render(to: args[i + 1])
    exit(0)
}
// reset-client.sh: undoes what Bip set up outside himself, and says what it did.
if args.contains("--reset-client") {
    do {
        if let backup = try ClaudeHook.app.uninstall() {
            print("  Claude Code : déconnecté (copie de l'ancien réglage : \(backup.path))")
        } else {
            print("  Claude Code : n'était pas connecté")
        }
    } catch {
        print("  ! Claude Code : \(AppDelegate.hookErrorText(error))")
    }
    let login = SMAppService.mainApp
    if login.status == .enabled {
        do { try login.unregister(); print("  Ouverture de session : retirée") }
        catch { print("  ! Ouverture de session : \(error.localizedDescription) (Réglages › Général › Ouverture)") }
    } else {
        print("  Ouverture de session : n'était pas activée")
    }
    exit(0)
}
if let i = args.firstIndex(of: "--icon"), i + 1 < args.count {
    Render.icon(to: args[i + 1])
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
