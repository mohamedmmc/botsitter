import Foundation

/// A session of the Claude app, as the app itself knows it. It gives each session an id of its own
/// ("local_…"), not the one Claude Code tells its hooks, and keeps both in one small file per session
/// (`~/Library/Application Support/Claude/claude-code-sessions/<account>/<organization>/local_….json`).
/// Neither these files nor the link are documented: anything unexpected gives no link, and Bip only brings the
/// app forward.
enum DesktopSession {
    static let app = "com.anthropic.claudefordesktop"

    private static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")

    /// The link that shows this session in the app. It only goes there: nothing is started, copied or resumed
    /// (unlike `claude://resume`, which may import the session). Nil for a session the app doesn't have, or
    /// archived: the link would lead to an empty new session. Reads the start of each file (a few hundred, some
    /// 20 ms): off the main thread, on a click only.
    static func link(to cliSession: String) -> URL? {
        guard let file = file(of: cliSession),
              let j = (try? Data(contentsOf: file)).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
              j["cliSessionId"] as? String == cliSession, j["isArchived"] as? Bool != true else { return nil }
        return URL(string: "claude://code/continue?session=" + file.deletingPathExtension().lastPathComponent)
    }

    /// The app's file for this session: the one written last, should two of them name it.
    private static func file(of cliSession: String) -> URL? {
        let fm = FileManager.default
        func list(_ dir: URL) -> [URL] {
            (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        }
        func written(_ f: URL) -> Date {
            (try? fm.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date ?? .distantPast
        }
        let id = Data("\"\(cliSession)\"".utf8)
        return list(root).flatMap(list).flatMap(list)
            .filter { $0.lastPathComponent.range(of: "^local_[A-Za-z0-9-]{1,64}\\.json$", options: .regularExpression) != nil }
            .filter { head(of: $0).range(of: id) != nil }
            .max { written($0) < written($1) }
    }

    /// The ids come first in the file, which can reach several hundred KB.
    private static func head(of file: URL) -> Data {
        guard let h = try? FileHandle(forReadingFrom: file) else { return Data() }
        defer { try? h.close() }
        return (try? h.read(upToCount: 1024)) ?? Data()
    }
}
