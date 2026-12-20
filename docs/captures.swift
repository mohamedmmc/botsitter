import AppKit
import ScreenCaptureKit
import SwiftUI

// Un faux bureau sous le Bip d'essai, et des photos des deux seulement : rien d'autre de l'écran n'y entre.
// captures <pid du Bip d'essai>, puis une commande par ligne :
//   fond x y largeur hauteur [éditeur]   (« éditeur » : où il commence, depuis la gauche ; rien : pas d'éditeur)
//   ecran largeur hauteur                (le haut d'un MacBook : l'écran au milieu, son encoche, sa barre des menus)
//   photo fichier.png [menu]             (« menu » : son menu sans lui)

let pid = pid_t(CommandLine.arguments[1])!
extension Color { init(_ hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) } }

/// Un fond d'écran pastel et un éditeur sans un vrai mot dedans.
struct Desk: View {
    let editor: CGFloat?
    var menuBar = false
    static let bar: CGFloat = 32, bezel: CGFloat = 13
    private let lines: [[(CGFloat, UInt32)]] = [
        [(54, 0xC792EA), (92, 0x82AAFF), (30, 0x89DDFF)], [(22, 0), (70, 0x82AAFF), (120, 0xC3E88D)], [(22, 0), (46, 0xC792EA), (64, 0xF78C6C), (88, 0xC3E88D)],
        [(44, 0), (110, 0x82AAFF), (40, 0xFFCB6B)], [(44, 0), (60, 0xFFCB6B), (150, 0xC3E88D)], [(22, 0), (28, 0x89DDFF)], [], [(70, 0xC792EA), (130, 0x82AAFF)],
        [(22, 0), (96, 0xFFCB6B), (74, 0xC3E88D)], [(22, 0), (40, 0xC792EA), (120, 0x82AAFF)],
    ]
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(0xFFD9C2), Color(0xF6B7C6), Color(0xB9B4F2)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.25)).frame(width: 420).offset(x: 240, y: -190)
            Circle().fill(.white.opacity(0.18)).frame(width: 300).offset(x: -270, y: 160)
            if menuBar {
                HStack(spacing: 9) {
                    Circle().frame(width: 10, height: 10)
                    Capsule().frame(width: 22, height: 6)
                    Spacer()
                    Capsule().frame(width: 12, height: 6)
                    Capsule().frame(width: 20, height: 6)
                }
                .foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 12).frame(height: Self.bar).frame(maxHeight: .infinity, alignment: .top)
            }
            if let editor { VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) { ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { Circle().fill(Color($0)).frame(width: 11, height: 11) } }.padding(12)
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(lines.indices, id: \.self) { i in
                        HStack(spacing: 8) { ForEach(lines[i].indices, id: \.self) { j in Capsule().fill(lines[i][j].1 == 0 ? .clear : Color(lines[i][j].1).opacity(0.85)).frame(width: lines[i][j].0, height: 8) } }.frame(height: 8)
                    }
                }.padding(.horizontal, 20).padding(.top, 8)
                Spacer(minLength: 0)
            }
            .frame(width: 470, height: 138, alignment: .topLeading).background(Color(0x292D3E)).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 22, y: 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.leading, editor).padding(.top, 24) }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
/// Sous la barre des menus aussi : macOS la ferait descendre.
final class Backdrop: NSPanel { override func constrainFrameRect(_ r: NSRect, to: NSScreen?) -> NSRect { r } }
let desk = Backdrop(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
desk.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
desk.ignoresMouseEvents = true
nonisolated(unsafe) var notched = false

@MainActor func photo(_ file: String, menu: Bool) async throws {
    let all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let mine = all.windows.filter { $0.owningApplication?.processID == pid && (!menu || $0.windowLayer > 50) || $0.windowID == CGWindowID(desk.windowNumber) }
    let display = all.displays.first { $0.displayID == CGMainDisplayID() }!, c = SCStreamConfiguration(), f = desk.frame
    c.sourceRect = CGRect(x: f.minX, y: CGFloat(display.height) - f.maxY, width: f.width, height: f.height)
    (c.width, c.height, c.showsCursor) = (Int(f.width) * 2, Int(f.height) * 2, false)
    let cg = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: mine), configuration: c)
    // Coins arrondis, comme les autres images du README. Le haut d'un MacBook : son bord noir autour, et sa caméra.
    let edge = notched ? Int(Desk.bezel * 2) : 0, inner = CGRect(x: edge, y: 0, width: cg.width, height: cg.height)
    let all4 = CGRect(x: 0, y: 0, width: cg.width + 2 * edge, height: cg.height + edge)
    let round = CGContext(data: nil, width: Int(all4.width), height: Int(all4.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    round.addPath(CGPath(roundedRect: all4, cornerWidth: 44, cornerHeight: 44, transform: nil)); round.clip()
    if notched {
        round.setFillColor(CGColor(gray: 0, alpha: 1)); round.fill(all4)
        round.saveGState()
        round.addPath(CGPath(roundedRect: inner.insetBy(dx: 0, dy: -20).offsetBy(dx: 0, dy: -20), cornerWidth: 20, cornerHeight: 20, transform: nil)); round.clip()
        round.draw(cg, in: inner)
        round.restoreGState()
        let eye = CGPoint(x: inner.midX, y: inner.maxY - Desk.bar)
        for (r, g) in [(7.0, 0.16), (3.5, 0.3)] { round.setFillColor(CGColor(gray: g, alpha: 1)); round.fillEllipse(in: CGRect(x: eye.x - r, y: eye.y - r, width: 2 * r, height: 2 * r)) }
    } else { round.draw(cg, in: all4) }
    try NSBitmapImageRep(cgImage: round.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
}

Thread.detachNewThread {
    while let l = readLine() {
        let w = l.split(separator: " ").map(String.init), done = DispatchSemaphore(value: 0)
        Task { @MainActor in
            if w[0] == "fond" {
                let n = w.dropFirst().map { CGFloat(Double($0)!) }
                let view = NSHostingView(rootView: Desk(editor: n.count > 4 ? n[4] : nil))
                view.sizingOptions = []             // l'éditeur dépasse à droite : la fenêtre garde sa taille
                desk.contentView = view
                desk.setFrame(NSRect(x: n[0], y: n[1], width: n[2], height: n[3]), display: true)
                desk.orderFrontRegardless()
                notched = false
            } else if w[0] == "ecran" {
                let n = w.dropFirst().map { CGFloat(Double($0)!) }, s = NSScreen.screens[0].frame
                let size = NSSize(width: n[0] - 2 * Desk.bezel, height: n[1] - Desk.bezel)
                let view = NSHostingView(rootView: Desk(editor: nil, menuBar: true).ignoresSafeArea())
                view.sizingOptions = []
                desk.contentView = view
                desk.setFrame(NSRect(x: (s.midX - size.width / 2).rounded(), y: s.maxY - size.height, width: size.width, height: size.height), display: true)
                desk.orderFrontRegardless()
                notched = true
            } else {
                // macOS refuse parfois une capture pendant que le menu s'ouvre : on réessaie.
                for n in 1...4 {
                    do { try await photo(w[1], menu: w.count > 2); break } catch {
                        if n == 4 { print("raté : \(error)") } else { try? await Task.sleep(nanoseconds: 400_000_000) }
                    }
                }
            }
            done.signal()
        }
        done.wait()
        print("ok"); fflush(stdout)
    }
    exit(0)
}
app.run()
