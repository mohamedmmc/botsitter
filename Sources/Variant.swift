import AppKit

/// Which Bip this is. Two can be installed side by side, never on screen together:
/// The app is Botsitter; Bip is who lives in it (and in the identifiers, the app's first name).
/// - the release, « Botsitter » (local.bip.desktopbot): only what is merged into main, built by ./release.sh;
/// - « Botsitter Debug » (local.bip.desktopbot.debug): whatever is being worked on, built by ./build.sh from a
///   working folder, with a DEBUG tag under his feet and his branch at the top of his menu.
/// build.sh sets the identifier and writes the branch and commit into Info.plist (BipBuildRef).
enum Variant {
    static let releaseID = "local.bip.desktopbot"
    static let debugID = releaseID + ".debug"
    /// Which app this is (Botsitter Debug's own identifier): where the installer puts him, which settings he reads.
    static let isDebug = Bundle.main.bundleIdentifier == debugID
    /// The app's name, as in Applications and in System Settings' lists. `oldName`: until version 1.33.
    static let name = isDebug ? "Botsitter Debug" : "Botsitter", oldName = isDebug ? "Bip Debug" : "Bip"
    /// « main 5e1d6b4 », « claude/une-branche 5e1d6b4 +modifs »…
    static let ref = Bundle.main.object(forInfoDictionaryKey: "BipBuildRef") as? String ?? "?"
    /// Built from main as it is on GitHub (./release.sh): the only one without the DEBUG tag.
    static let fromMain = ref.range(of: #"^main [0-9a-f]{7,40}$"#, options: .regularExpression) != nil
    /// Shows that this is not the release: Botsitter Debug, and also a copy with the release's identifier built
    /// from a branch (a disk image made to try the installer), so it can't pass for the release.
    static let tagged = isDebug || !fromMain
    static var label: String { name + " · " + ref }

    /// Opening one Bip quits the other (and any stray copy of this one): one Bip on screen, one listener on
    /// Claude Code's port. `then` runs once they are gone (3 s at most), so the port is free by then.
    static func takeOver(then: @escaping () -> Void) {
        let me = NSRunningApplication.current
        let others = [releaseID, debugID].flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .filter { $0 != me }
        others.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(3)
        func wait() {
            if others.allSatisfy(\.isTerminated) || Date() > deadline { then(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: wait)
        }
        wait()
    }

    /// The tag under his feet, on any Bip not built from main: drawn once, then only moved along with him.
    static func makeTag() -> CALayer? {
        guard tagged else { return nil }
        let text = NSAttributedString(string: "DEBUG", attributes: [
            .font: NSFont.systemFont(ofSize: 9, weight: .heavy), .foregroundColor: NSColor.white, .kern: 1.0,
        ])
        let ts = text.size()
        let size = NSSize(width: (ts.width + 12).rounded(.up), height: 14)
        let image = NSImage(size: size, flipped: false) { r in
            Palette.ink.withAlphaComponent(0.88).setFill()
            NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
            text.draw(at: NSPoint(x: (r.width - ts.width) / 2, y: (r.height - ts.height) / 2))
            return true
        }
        let tag = CALayer()
        tag.bounds = CGRect(origin: .zero, size: size)
        tag.contentsScale = max(2, NSScreen.main?.backingScaleFactor ?? 2)
        tag.contents = image.layerContents(forContentsScale: tag.contentsScale)
        tag.contentsGravity = .resize
        return tag
    }
}
