// L'outil de signer.sh : la fiche signée d'une version, que Sources/SelfUpdate.swift vérifie avant d'installer quoi que ce soit.
// La clé privée n'arrive que par l'entrée standard : jamais en argument, jamais dans un fichier, jamais à l'écran.
//
//   signer neuve                                   une clé privée (refuse de l'écrire dans un terminal)
//   signer publique              < clé privée      sa moitié publique, celle de SelfUpdate.swift
//   signer fiche <dmg> <version> < clé privée      la fiche signée
//   signer verifie <clé publique> <fiche> <dmg>    la version de la fiche, si la signature et l'image sont bonnes
import CryptoKit
import Foundation

func stop(_ why: String) -> Never { FileHandle.standardError.write(Data("✗ \(why)\n".utf8)); exit(1) }
func secret() -> Curve25519.Signing.PrivateKey {
    let words = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let d = Data(base64Encoded: words), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { stop("pas de clé privée") }
    return k
}
func image(_ path: String) -> (sha: String, size: Int) {
    guard let d = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe), !d.isEmpty else { stop("image illisible : \(path)") }
    return (SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined(), d.count)
}

let a = CommandLine.arguments, app = ProcessInfo.processInfo.environment["BIP_ID"] ?? "local.bip.desktopbot"
switch (a.count > 1 ? a[1] : "", a.count) {
case ("neuve", 2):
    guard isatty(1) == 0 else { stop("une clé privée ne s'affiche pas : ./signer.sh --cle") }
    print(Curve25519.Signing.PrivateKey().rawRepresentation.base64EncodedString())
case ("publique", 2):
    print(secret().publicKey.rawRepresentation.base64EncodedString())
case ("fiche", 4):
    let i = image(a[2]), note = #"{"app":"\#(app)","version":"\#(a[3])","sha256":"\#(i.sha)","size":\#(i.size)}"#
    guard let s = try? secret().signature(for: Data(note.utf8)),
          let out = try? JSONSerialization.data(withJSONObject: ["note": note, "signature": s.base64EncodedString()], options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]) else { stop("signature impossible") }
    print(String(decoding: out, as: UTF8.self))
case ("verifie", 5):
    guard let d = try? Data(contentsOf: URL(fileURLWithPath: a[3])), let o = try? JSONSerialization.jsonObject(with: d) as? [String: String],
          let note = o["note"], let s = o["signature"].flatMap({ Data(base64Encoded: $0) }), let raw = Data(base64Encoded: a[2]),
          let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw), key.isValidSignature(s, for: Data(note.utf8)),
          let n = try? JSONSerialization.jsonObject(with: Data(note.utf8)) as? [String: Any] else { stop("signature fausse") }
    let i = image(a[4])
    guard n["sha256"] as? String == i.sha, n["size"] as? Int == i.size, let v = n["version"] as? String else { stop("ce n'est pas cette image") }
    print(v)
default: stop("voir signer.sh")
}
