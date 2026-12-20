import Foundation

/// Les réglages du Bip d'essai : en mémoire, rien sur le disque, jamais ceux du Bip installé.
final class TestDefaults: UserDefaults {
    static let shared = TestDefaults(suiteName: nil)!
    private var d: [String: Any] = [:]
    override func object(forKey k: String) -> Any? { d[k] }
    override func set(_ v: Any?, forKey k: String) { d[k] = v }
    override func set(_ v: Bool, forKey k: String) { d[k] = v }
    override func set(_ v: Int, forKey k: String) { d[k] = v }
    override func set(_ v: Double, forKey k: String) { d[k] = v }
    override func set(_ v: Float, forKey k: String) { d[k] = v }
    override func removeObject(forKey k: String) { d[k] = nil }
    override func bool(forKey k: String) -> Bool { d[k] as? Bool ?? false }
    override func integer(forKey k: String) -> Int { d[k] as? Int ?? 0 }
    override func double(forKey k: String) -> Double { d[k] as? Double ?? 0 }
    override func string(forKey k: String) -> String? { d[k] as? String }
    override func data(forKey k: String) -> Data? { d[k] as? Data }
    override func array(forKey k: String) -> [Any]? { d[k] as? [Any] }
    override func stringArray(forKey k: String) -> [String]? { d[k] as? [String] }
    override func dictionary(forKey k: String) -> [String: Any]? { d[k] as? [String: Any] }
    override func register(defaults r: [String: Any]) { for (k, v) in r where d[k] == nil { d[k] = v } }
}
