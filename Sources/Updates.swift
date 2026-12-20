import Foundation

/// Is a newer Bip out? The release asks GitHub, once a day at most: the number of the latest version, nothing about
/// you or your sessions. Bip only says so (a line in his menu, a word once per version): updating is your click (see
/// `SelfUpdate`).
/// Off from his settings (General › Check for updates). Botsitter Debug, or a copy built from a branch, never asks.
final class Updates {
    static let shared = Updates()
    /// Always these addresses: none is ever taken from an answer.
    static let page = URL(string: "https://github.com/mohamedmmc/botsitter/releases/latest")!
    private static let issues = "https://github.com/mohamedmmc/botsitter/issues/new"
    private static let question = URL(string: "https://api.github.com/repos/mohamedmmc/botsitter/releases/latest")!
    private static let every: TimeInterval = 24 * 3600, retry: TimeInterval = 3600

    /// « 2.31 »: one more at each merge into main (build.sh writes it into Info.plist).
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static let supported = Variant.fromMain && !Variant.isDebug

    private let defaults = UserDefaults.standard
    private var triedAt = Date.distantPast
    private var timer: Timer?
    private var onNew: (() -> Void)?

    var enabled: Bool {
        get { defaults.object(forKey: "checkUpdates") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "checkUpdates") }
    }

    /// The newer version out there, as last heard (kept across launches).
    var available: String? {
        guard Self.supported, enabled, let v = defaults.string(forKey: "updateFound"), Self.newer(v, than: Self.current) else { return nil }
        return v
    }

    /// `onNew` (main thread) each time an answer, or the one already known, says there is a newer Bip.
    func start(_ onNew: @escaping () -> Void) {
        guard Self.supported else { return }
        self.onNew = onNew
        let t = Timer(timeInterval: Self.retry, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if available != nil { onNew() }
        check()
    }

    /// Asks if the last answer is a day old (an hour after a question left without one: no network, for instance).
    func check() {
        let now = Date(), answered = defaults.object(forKey: "updateAskedAt") as? Date ?? .distantPast
        guard Self.supported, enabled, abs(now.timeIntervalSince(answered)) > Self.every, now.timeIntervalSince(triedAt) > Self.retry - 1 else { return }
        triedAt = now
        var r = URLRequest(url: Self.question, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("Botsitter", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)     // no cookie, nothing on disk
        session.dataTask(with: r) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let v = ok ? data.flatMap(Self.version(in:)) : nil
            DispatchQueue.main.async { [weak self] in self?.heard(v) }
        }.resume()
        session.finishTasksAndInvalidate()
    }

    private func heard(_ version: String?) {
        guard let version else { return }
        defaults.set(Date(), forKey: "updateAskedAt")
        defaults.set(version, forKey: "updateFound")
        if available != nil { onNew?() }
    }

    /// The version in GitHub's answer: "v2.32" → "2.32". Anything else than plain numbers is no version.
    static func version(in answer: Data) -> String? {
        guard answer.count < 2_000_000, let o = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              o["draft"] as? Bool != true, o["prerelease"] as? Bool != true,
              let m = (o["tag_name"] as? String)?.firstMatch(#"^v(\d{1,6}(\.\d{1,6}){1,2})$"#) else { return nil }
        return m[1]
    }

    /// Number by number: 1.100 comes after 1.31.
    static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// A new issue on GitHub, its form already knowing this Bip and this macOS.
    static var report: URL {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var c = URLComponents(string: issues)!
        c.queryItems = [URLQueryItem(name: "template", value: "bug.yml"),
                        URLQueryItem(name: "bip", value: "\(current) (\(Variant.ref))"),
                        URLQueryItem(name: "macos", value: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)" + (NotchSpot.described.map { ", \($0)" } ?? ""))]
        return c.url!
    }
}
