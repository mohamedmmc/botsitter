import AppKit
import SceneKit
import SwiftUI

// Les images du README, dessinées par le vrai Bip : son moteur 3D, son installateur, son image disque.
// À relancer quand il change de tête : ./docs/images.sh

let work = CommandLine.arguments[1], out = work + "/fixes", frames = work + "/anim"     // les images fixes, celles à animer
// Les images à mots, une fois par langue de Bip : « mots », avec -AppleLanguages '(en)'. Les autres servent à toutes.
let words = CommandLine.arguments.contains("mots"), lang = Language.current.rawValue
func say(_ en: String, _ fr: String) -> String { Language.current == .french ? fr : en }
let coral = Color(red: 0.851, green: 0.467, blue: 0.341), ink = Color(red: 0.24, green: 0.15, blue: 0.12)

// Ses portraits dans l'installateur : faits d'abord, à côté du programme, où la suite les trouvera.
if CommandLine.arguments.contains("portraits") { SetupArt.render(to: work); exit(0) }
// Ses boucles dans l'encoche ouverte, pour le Bip d'essai : « equipe ronin ».
if CommandLine.arguments.contains("equipe") { TeamArt.render(to: work, CommandLine.arguments.compactMap(Hero.init(rawValue:))); exit(0) }

// MARK: Bip, image par image

/// Bip en 3D sur fond transparent, dans un carré dont ses pieds touchent presque le bas.
final class Studio {
    private let bip: Bip3D, renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    private let aim: CGFloat        // le milieu de l'image, en points à côté de lui : Ronin et Omega tiennent quelque chose loin d'eux
    var now = 1.0
    init(_ who: Hero = .bip) {
        bip = Bip3D(who)!
        aim = who == .ronin || who == .omega ? 16 : 0
        bip.layout(size: NSSize(width: 250, height: 216), unit: 8, feetPad: 19, scale: 2)
        renderer.scene = bip.scene
        renderer.pointOfView = bip.cameraNode
        _ = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .multisampling4X)   // la première est vide
    }
    /// `seconds` de mouvement après `warm` secondes pour s'y mettre, 20 images par seconde.
    func film(_ seconds: Double, warm: Double = 1.5, _ frame: (Double) -> Bip3DFrame) -> [CGImage] {
        var shots: [CGImage] = []
        let first = Int(warm * 60), total = first + Int((seconds * 60).rounded())
        for i in 0..<total {
            now += 1 / 60
            bip.update(frame(now))
            if i >= first, (i - first) % 3 == 0 { shots.append(shot()) }
        }
        return shots
    }
    private func shot() -> CGImage {
        let img = renderer.snapshot(atTime: now, with: CGSize(width: 1000, height: 864), antialiasingMode: .multisampling4X)
        let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let w = CGFloat(cg.width), h = CGFloat(cg.height), side = h * 0.78
        return cg.cropping(to: CGRect(x: (w - side) / 2 + aim * w / 250, y: h - side, width: side, height: side).integral)!
    }
}

/// Une humeur de l'installateur, jouée comme il la joue.
func mood(_ m: SetupMood, _ seconds: Double, who: Hero = .bip, warm: Double = 1.5, from before: SetupMood? = nil, hop: CGFloat = 0,
          _ edit: @escaping (inout Bip3DFrame) -> Void = { _ in }) -> [CGImage] {
    let s = Studio(who)
    var d = SetupBipDirector(unit: 8), start: Double?
    d.set(before ?? m, now: s.now, hop: false)
    return s.film(seconds, warm: warm) { now in
        if start == nil { start = now }
        if now - start! >= warm - 0.001, warm > 0, start! > 0 {
            if before != nil { d.set(m, now: now, hop: false) }
            if hop > 0 { d.hop(hop) }
            start = -1
        } else if start == -1 { start = -1 }
        var f = d.frame(now: now, look: .zero)
        edit(&f)
        return f
    }
}

/// Une pose à lui, que l'installateur ne joue pas.
func pose(_ act: Bot.Act, _ seconds: Double, _ edit: @escaping (inout Bip3DFrame) -> Void) -> [CGImage] {
    Studio().film(seconds) { now in
        var f = Bip3DFrame(pose: Pose(), act: act, lift: 0, walkDirX: 0, running: false, now: now, dt: 1 / 60)
        edit(&f)
        return f
    }
}

// MARK: dessiner

func save(_ cg: CGImage, _ path: String) {
    try! NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
@MainActor func draw<V: View>(_ view: V, scale: CGFloat = 2) -> CGImage {
    let r = ImageRenderer(content: view.environment(\.colorScheme, .light))
    r.scale = scale
    return r.cgImage!
}
@MainActor func animate(_ name: String, _ shots: [CGImage], _ view: (CGImage, Double) -> some View) {
    let dir = "\(frames)/\(name)"
    try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (i, s) in shots.enumerated() { save(draw(view(s, Double(i) / Double(shots.count))), "\(dir)/\(String(format: "%03d", i)).png") }
    print("  \(name) : \(shots.count) images")
}

extension Font { static func bip(_ s: CGFloat, _ w: Font.Weight = .bold) -> Font { .system(size: s, weight: w, design: .rounded) } }
extension Color { init(_ hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) } }

/// Le papier chaud de l'installateur, avec ses pastilles, dans la couleur voulue.
struct Paper: View {
    let top: Color, bottom: Color
    var radius: CGFloat = 24
    var body: some View {
        GeometryReader { g in
            ZStack {
                LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [.white.opacity(0.75), .white.opacity(0)], center: .center, startRadius: 0, endRadius: g.size.height * 0.6)
                ForEach(Array([(0.08, 0.16, 12.0), (0.92, 0.24, 9.0), (0.05, 0.74, 8.0), (0.3, 0.07, 6.0)].enumerated()), id: \.offset) { _, d in
                    Circle().fill(.white.opacity(0.6)).frame(width: d.2, height: d.2).position(x: g.size.width * d.0, y: g.size.height * d.1)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct Tile: View {
    let shot: CGImage, top: Color, bottom: Color
    var size = CGSize(width: 320, height: 220)
    var body: some View {
        Paper(top: top, bottom: bottom).frame(width: size.width, height: size.height)
            .overlay(alignment: .bottom) {
                Image(decorative: shot, scale: 1).resizable().interpolation(.high).frame(width: size.height * 1.12, height: size.height * 1.12).offset(y: -size.height * 0.04)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct Banner: View {
    let shot: CGImage
    var body: some View {
        ZStack {
            Paper(top: Color(0xFFEFE6), bottom: Color(0xF8C9AE), radius: 32)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Botsitter").font(.bip(80, .heavy)).foregroundColor(coral).fixedSize()
                    Text(say("The tiny robot who\nbabysits Claude\nso you don't have to.", "Le petit robot\nqui garde Claude\nà ta place.")).font(.bip(25, .semibold)).foregroundColor(ink).lineSpacing(3)
                }
                .padding(.leading, 64)
                Spacer(minLength: 0)
                Image(decorative: shot, scale: 1).resizable().interpolation(.high).frame(width: 372, height: 372).offset(x: -4, y: -18)
            }
        }
        .frame(width: 840, height: 340).clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
}

struct Window<C: View>: View {
    let title: String
    @ViewBuilder let content: C
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundColor(Color(0x555555))
                HStack(spacing: 7) {
                    ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { Circle().fill(Color($0)).frame(width: 11, height: 11) }
                    Spacer()
                }.padding(.leading, 12)
            }
            .frame(height: 30).background(Color(0xF4F1EF))
            content
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.black.opacity(0.12)))
        .compositingGroup()
        .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
    }
}

/// Un bouton de macOS, entouré et numéroté quand c'est là qu'il faut cliquer.
struct Press: View {
    let title: String
    var number: Int? = nil
    var body: some View {
        Text(title).font(.system(size: 12.5, weight: number == nil ? .regular : .semibold)).foregroundColor(.black.opacity(0.85))
            .padding(.horizontal, 14).frame(height: 27)
            .background(Capsule().fill(Color(0xE9E7E5)))
            .overlay { if number != nil { Capsule().strokeBorder(coral, lineWidth: 3).padding(-5) } }
            .overlay(alignment: .topTrailing) {
                if let number {
                    Text("\(number)").font(.bip(14, .heavy)).foregroundColor(.white).frame(width: 24, height: 24)
                        .background(Circle().fill(coral)).offset(x: 14, y: -17)
                }
            }
    }
}

struct Blocked: View {
    let icon: NSImage
    var body: some View {
        ZStack {
            Paper(top: Color(0xFFF6DC), bottom: Color(0xFFDF9E))
            HStack(spacing: 34) {
                VStack(spacing: 11) {
                    Image(nsImage: icon).resizable().frame(width: 58, height: 58)
                    Text(say("“Install Botsitter” Not Opened", "Élément « Install Botsitter » non ouvert")).font(.system(size: 13.5, weight: .bold)).multilineTextAlignment(.center)
                    Text(say("Apple could not verify “Install Botsitter” is free of malware…", "Apple n’a pas pu confirmer que « Install Botsitter » ne contenait pas de logiciel malveillant…"))
                        .font(.system(size: 11.5)).multilineTextAlignment(.center).foregroundColor(.black.opacity(0.7))
                    HStack(spacing: 16) { Press(title: say("Move to Trash", "Placer dans la corbeille")); Press(title: say("Done", "Terminé"), number: 1) }.padding(.top, 8)
                }
                .padding(20).frame(width: 318)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white).shadow(color: .black.opacity(0.18), radius: 14, y: 8))
                Window(title: say("Privacy & Security", "Confidentialité et sécurité")) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(say("Security", "Sécurité")).font(.system(size: 13, weight: .bold))
                        HStack(spacing: 14) {
                            Text(say("“Install Botsitter” was blocked to protect your Mac.", "« Install Botsitter » a été bloqué pour protéger votre Mac.")).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Press(title: say("Open Anyway", "Ouvrir quand même"), number: 2).fixedSize()
                        }
                        .padding(.horizontal, 14).padding(.vertical, 18)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(0xF5F3F1)))
                    }
                    .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 24).background(Color.white)
                }
                .frame(width: 388)
            }
        }
        .foregroundColor(.black.opacity(0.88)).frame(width: 840, height: 290)
    }
}

struct Disk: View {
    let background: NSImage, icon: NSImage
    var body: some View {
        ZStack {
            Paper(top: Color(0xE6F3FF), bottom: Color(0xB9DBFA))
            Window(title: "Botsitter") {
                ZStack {
                    Image(nsImage: background).resizable().frame(width: 512, height: 320)
                    VStack(spacing: 4) {
                        Image(nsImage: icon).resizable().frame(width: 92, height: 92)
                        Text("Install Botsitter").font(.system(size: 12.5)).foregroundColor(.black)
                    }
                    .position(x: 256, y: 180)
                }
                .frame(width: 512, height: 320)
            }
            .frame(width: 512)
        }
        .frame(width: 840, height: 400)
    }
}

struct Page: View {
    let shot: NSImage
    var body: some View {
        ZStack {
            Paper(top: Color(0xE9F8EC), bottom: Color(0xB7E4C0))
            Image(nsImage: shot).resizable().interpolation(.high).frame(width: 576, height: 400)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).shadow(color: .black.opacity(0.2), radius: 14, y: 8)
        }
        .frame(width: 840, height: 450)
    }
}

struct Download: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 26, weight: .bold))
            Text(say("Download", "Télécharger")).font(.bip(24, .heavy))
        }
        .foregroundColor(.white).frame(width: 290, height: 64)
        .background(Capsule().fill(LinearGradient(colors: [Color(0xEC8D6C), Color(0xCF6646)], startPoint: .top, endPoint: .bottom)))
        .padding(4)
    }
}

/// Les z de sa sieste, qui montent en boucle.
struct Zzz: View {
    let t: Double
    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                let k = (t + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                Text("z").font(.bip(17 + 15 * k, .heavy)).foregroundColor(Color(0x6C7BD0))
                    .opacity(min(1, 5 * k, 3 * (1 - k))).offset(x: 46 + 34 * k + 5 * sin(k * 9), y: -8 - 78 * k)
            }
        }
    }
}

// MARK: tout fabriquer

MainActor.assumeIsolated {
    _ = NSApplication.shared
    // Ses propres pages : l'installateur, le fond de l'image disque, l'icône.
    let made = "\(work)/pieces/\(words ? lang : "toutes")"
    try! FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true)
    Render.icon(to: made + "/icone.png")
    let icon = NSImage(contentsOfFile: "\(made)/icone.png")!

    if words {
        try! FileManager.default.createDirectory(atPath: "\(out)/\(lang)", withIntermediateDirectories: true)
        animate("\(lang)/accueil", mood(.hello, 4.5, warm: 2, from: .calm)) { s, _ in Banner(shot: s) }
        SetupAssistant.preview(to: made)
        save(draw(Download()), "\(out)/\(lang)/telecharger.png")
        save(draw(Blocked(icon: icon)), "\(out)/\(lang)/etape-2.png")
        save(draw(Page(shot: NSImage(contentsOfFile: "\(made)/\(lang)-clair-1.png")!)), "\(out)/\(lang)/etape-3.png")
        return
    }

    DiskImageArt.render(to: made)
    save(draw(Disk(background: NSImage(contentsOfFile: "\(made)/background@2x.png")!, icon: icon)), "\(out)/etape-1.png")

    animate("travaille", mood(.coding, 3.9)) { s, _ in Tile(shot: s, top: Color(0xE6F3FF), bottom: Color(0xB5D8F8)) }
    animate("attend", mood(.asking(1), 3.84)) { s, _ in Tile(shot: s, top: Color(0xFFF6DC), bottom: Color(0xFFD98A)) }
    animate("fini", mood(.party, 5.88, warm: 1, from: .calm)) { s, _ in Tile(shot: s, top: Color(0xE9F8EC), bottom: Color(0xAFE2BB)) }
    animate("dodo", pose(.sleep, 3.6) { $0.pose.crouch = true; $0.pose.eyes = .closed; $0.pose.leftArm = 0.5; $0.pose.rightArm = 0.5 }) { s, t in
        Tile(shot: s, top: Color(0xEDEBFF), bottom: Color(0xC3BDF4)).overlay(Zzz(t: t))
    }

    let pink = (Color(0xFFEDF2), Color(0xFBC4D3)), small = CGSize(width: 200, height: 170)
    animate("caresse", mood(.love, 2.6, warm: 2.4, hop: 0.6)) { s, _ in Tile(shot: s, top: pink.0, bottom: pink.1, size: small) }
    animate("danse", mood(.party, 2.52, warm: 2.52) { $0.mood.confetti = false }) { s, _ in Tile(shot: s, top: Color(0xE9F8EC), bottom: Color(0xAFE2BB), size: small) }
    animate("glisse", pose(.dragged, 2) { f in
        f.pose.legs = 3; f.pose.eyes = .wide; f.pose.leftArm = -2; f.pose.rightArm = -2
        f.lift = 26 + 7 * sin(CGFloat(f.now) * .pi); f.mood.mouth = .o
    }) { s, _ in Tile(shot: s, top: Color(0xE6F3FF), bottom: Color(0xB5D8F8), size: small) }
    // Les personnages : chacun au travail, à sa façon.
    for (who, top, bottom) in [(Hero.bip, 0xFFEFE6, 0xF8C9AE), (.ronin, 0xEDEBFF, 0xC3BDF4), (.rivet, 0xE6F3FF, 0xB5D8F8), (.omega, 0xFFEDF2, 0xFBC4D3)] as [(Hero, UInt32, UInt32)] {
        animate("perso-\(who.rawValue)", mood(.coding, 3.9, who: who, warm: 3)) { s, _ in Tile(shot: s, top: Color(top), bottom: Color(bottom), size: small) }
    }
    animate("secoue", pose(.idle, 2.99) { f in f.mood.dizzy = true; f.mood.mouth = .wavy }) { s, _ in Tile(shot: s, top: Color(0xFFF6DC), bottom: Color(0xFFD98A), size: small) }
}
