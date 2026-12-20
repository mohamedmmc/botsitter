import AppKit
import CryptoKit
import Security

/// « Update Botsitter »: on your click only, he downloads the new version, checks it, puts it in his own place and comes
/// back in it. Each version has a note signed on its author's Mac (signer.sh): its number, its disk image's size and
/// fingerprint. Whoever could write to the GitHub page could not sign one. Anything that does not match, and nothing
/// changes: the menu then offers the download by hand.
final class SelfUpdate {
    static let shared = SelfUpdate()

    /// What a note is checked with. The other half, which signs them, is only in the keychain of that Mac.
    private static let key = "utGu7lBr82aYVCSLp4OHAYz0BHz4EZbtxBZEmZ0I7O4="
    /// Always this address: none is ever taken from an answer.
    private static let releases = "https://github.com/mohamedmmc/botsitter/releases/"
    private static let id = Variant.releaseID

    struct Note: Equatable { let version: String, sha256: String, size: Int }
    private struct Trouble: Error { let why: String }

    private(set) var running = false
    /// Why it could not be done, if it was tried: not again before the next launch.
    private(set) var trouble: String?
    var possible: Bool { trouble == nil && Self.place != nil }

    /// Where he is installed, if he may put another in his place.
    private static var place: URL? {
        let app = Bundle.main.bundleURL.standardizedFileURL
        guard SetupAssistant.installed, app.pathExtension == "app" else { return nil }
        return [app, app.deletingLastPathComponent()].allSatisfy { access($0.path, W_OK) == 0 } ? app : nil
    }

    /// `failed` (main thread): nothing has changed. Otherwise the new one quits this one.
    func start(_ failed: @escaping () -> Void) {
        guard !running, let app = Self.place else { return }
        running = true
        let give = { (why: String) in
            self.running = false
            self.trouble = why
            failed()
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let (version, old) = try Self.replace(app)
                DispatchQueue.main.async { self.comeBack(version, app, old, give) }
            } catch {
                DispatchQueue.main.async { give((error as? Trouble)?.why ?? error.localizedDescription) }
            }
        }
    }

    // MARK: - The new one, in his place

    /// The version that is there now, and where the old app is: hidden beside it, until the new one runs.
    private static func replace(_ app: URL) throws -> (version: String, old: URL) {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("botsitter-update-" + UUID().uuidString)
        let image = work.appendingPathComponent("Botsitter.dmg"), disk = work.appendingPathComponent("disk")
        let fresh = app.deletingLastPathComponent().appendingPathComponent(".Botsitter-\(UUID().uuidString).app")
        try fm.createDirectory(at: disk, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var mounted = false, done = false
        defer {
            if mounted, !run("/usr/bin/hdiutil", "detach", "-quiet", disk.path) { run("/usr/bin/hdiutil", "detach", "-quiet", "-force", disk.path) }
            try? fm.removeItem(at: work)
            if !done { try? fm.removeItem(at: fresh) }
        }

        let words = work.appendingPathComponent("note")
        try download("latest/download/Botsitter.update.json", to: words, atMost: 10_000)
        guard let note = (try? Data(contentsOf: words)).flatMap({ read($0, key: key) }) else { throw Trouble(why: "signature") }
        guard Updates.newer(note.version, than: Updates.current) else { throw Trouble(why: "version") }

        try download("download/v\(note.version)/Botsitter.dmg", to: image, atMost: note.size)
        guard try fingerprint(image) == note.sha256 else { throw Trouble(why: "fingerprint") }
        mounted = run("/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", disk.path, image.path)
        guard mounted else { throw Trouble(why: "disk image") }

        // Beside him first, and checked there: what is checked is what will run.
        try fm.copyItem(at: disk.appendingPathComponent("Install Botsitter.app"), to: fresh)
        try check(fresh, note)
        UserDefaults.standard.set(fresh.path, forKey: "updateOld")
        // One for the other in a single step: there is an app at that place at any time.
        guard swap(fresh, app) else { throw Trouble(why: "place") }
        done = true
        return (note.version, fresh)
    }

    private static func swap(_ a: URL, _ b: URL) -> Bool { renamex_np(a.path, b.path, UInt32(RENAME_SWAP)) == 0 }

    /// The note, if it was signed with the other half of `key`.
    static func read(_ data: Data, key: String) -> Note? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: String], let words = o["note"],
              let signature = o["signature"].flatMap({ Data(base64Encoded: $0) }), let raw = Data(base64Encoded: key),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw), key.isValidSignature(signature, for: Data(words.utf8)),
              let n = try? JSONSerialization.jsonObject(with: Data(words.utf8)) as? [String: Any], n["app"] as? String == id,
              let version = n["version"] as? String, version.firstMatch(#"^\d{1,6}(\.\d{1,6}){1,2}$"#) != nil,
              let sha = n["sha256"] as? String, let size = n["size"] as? Int, (1..<300_000_000).contains(size) else { return nil }
        return Note(version: version, sha256: sha, size: size)
    }

    /// The app of that note, whole, for this macOS.
    private static func check(_ app: URL, _ note: Note) throws {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
        guard info["CFBundleIdentifier"] as? String == id, info["CFBundleShortVersionString"] as? String == note.version,
              (info["BipBuildRef"] as? String)?.firstMatch(#"^main [0-9a-f]{7,40}$"#) != nil else { throw Trouble(why: "app") }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        guard let least = info["LSMinimumSystemVersion"] as? String, !Updates.newer(least, than: "\(os.majorVersion).\(os.minorVersion)") else { throw Trouble(why: "macOS") }
        var code: SecStaticCode?, who: SecRequirement?
        SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        SecRequirementCreateWithString("identifier \"\(id)\"" as CFString, [], &who)
        let all = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard let code, let who, SecStaticCodeCheckValidity(code, all, who) == errSecSuccess else { throw Trouble(why: "code signature") }
    }

    private static func fingerprint(_ file: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: file)
        defer { try? h.close() }
        var sha = SHA256()
        while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { sha.update(data: d) }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func download(_ path: String, to file: URL, atMost size: Int) throws {
        var r = URLRequest(url: URL(string: releases + path)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.setValue("Botsitter", forHTTPHeaderField: "User-Agent")
        let conf = URLSessionConfiguration.ephemeral            // no cookie, nothing kept
        conf.timeoutIntervalForResource = 600
        let session = URLSession(configuration: conf), over = DispatchSemaphore(value: 0)
        var why: String? = "network"
        session.downloadTask(with: r) { temp, response, _ in
            defer { over.signal() }
            guard let temp, let code = (response as? HTTPURLResponse)?.statusCode else { return }
            let found = (try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
            why = code != 200 ? "not there (\(code))" : found > size ? "size" : (try? FileManager.default.moveItem(at: temp, to: file)) == nil ? "disk" : nil
        }.resume()
        session.finishTasksAndInvalidate()
        over.wait()
        if let why { throw Trouble(why: why) }
    }

    @discardableResult
    private static func run(_ program: String, _ words: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = words
        (p.standardInput, p.standardOutput, p.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    // MARK: - From one to the other

    /// Opens the new one, which quits this one once it is up (see `Variant.takeOver`). If it does not open, the old app takes
    /// its place back.
    private func comeBack(_ version: String, _ app: URL, _ old: URL, _ give: @escaping (String) -> Void) {
        let defaults = UserDefaults.standard
        defaults.set(version, forKey: "updatedTo")
        defaults.synchronize()
        Self.launch(app) { up in
            if up() {       // (it has 10 s to quit this one)
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { if up() { NSApp.terminate(nil) } else { undo() } }
            } else { undo() }
        }
        func undo() {
            if Self.swap(old, app) { try? FileManager.default.removeItem(at: old) }
            for k in ["updatedTo", "updateOld"] { defaults.removeObject(forKey: k) }
            give("launch")
        }
    }

    private static func launch(_ app: URL, _ then: @escaping (@escaping () -> Bool) -> Void) {
        let conf = NSWorkspace.OpenConfiguration()
        conf.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: app, configuration: conf) { new, _ in
            DispatchQueue.main.async { then { new.map { !$0.isTerminated } ?? false } }
        }
    }

    /// At launch: the version he has just come back in, if so. The old app goes a little later, when all is well.
    static func arrived() -> String? {
        let defaults = UserDefaults.standard
        if let p = defaults.string(forKey: "updateOld") {
            defaults.removeObject(forKey: "updateOld")
            let old = URL(fileURLWithPath: p).standardizedFileURL, mine = Bundle.main.bundleURL.standardizedFileURL
            if old.deletingLastPathComponent() == mine.deletingLastPathComponent(), old.lastPathComponent.firstMatch(#"^\.Botsitter-[0-9A-F-]{36}\.app$"#) != nil {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 20) { try? FileManager.default.removeItem(at: old) }
            }
        }
        guard let v = defaults.string(forKey: "updatedTo") else { return nil }
        defaults.removeObject(forKey: "updatedTo")
        return v == Updates.current ? v : nil
    }
}
