#!/usr/bin/env python3
"""Prépare les sources du Bip d'essai : le code de Bip tel quel, sauf ce qui toucherait au Mac de celui qui teste
(sa souris, ses réglages, ses fenêtres, le port de son Bip). Un passage introuvable arrête tout : le code a changé,
ce fichier est à mettre à jour.      preparer.py <dépôt> <dossier de sortie>"""
import glob, os, re, shutil, sys

repo, out = sys.argv[1:3]
shutil.rmtree(out, ignore_errors=True)
os.makedirs(out)
for p in glob.glob(repo + '/Sources/*.swift') + glob.glob(repo + '/Sources/Lang/*.swift'):
    if not p.endswith('/main.swift'): shutil.copy(p, out)

def swap(file, old, new):
    p = f'{out}/{file}'; s = open(p).read()
    if old not in s: sys.exit(f'tests/preparer.py : « {old} » introuvable dans Sources/{file}')
    open(p, 'w').write(s.replace(old, new))

ENV = 'ProcessInfo.processInfo.environment'
# Son propre port, et aucune fenêtre ni page ouverte : seulement notées (commande « opened »).
swap('ClaudeLink.swift', 'static let port: UInt16 = 47823', f'static var port = UInt16({ENV}["PORT"]!)!')
swap('ClaudeLink.swift', 'Self.reveal(bundleID', 'tReveal(bundleID')
swap('ClaudeLink.swift', 'NSWorkspace.shared.open(', 'tOpen(')
swap('App.swift', 'NSWorkspace.shared.open(', 'tOpen(')
# La souris et l'écran des essais, pas les vrais. « Réduire les animations » : seulement quand un essai le demande
# (les Mac de GitHub l'ont toujours activé).
swap('Bot.swift', 'NSWorkspace.shared.accessibilityDisplayShouldReduceMotion', 'false')
swap('Bot.swift', 'NSEvent.mouseLocation', 'tMouse')
swap('Bot.swift', 'NSEvent.pressedMouseButtons', 'tPressed')
swap('Bot.swift', 'CGEventSource.secondsSinceLastEventType(', 'tIdle(')
# Le Dock des essais (commande « dock »), pas celui de ce Mac.
swap('Bot.swift', 'let d = UserDefaults(suiteName: "com.apple.dock")\n        return (d?.string(forKey: "orientation") ?? "bottom", d?.bool(forKey: "autohide") == true)', 'return tDock')
# Le champ où l'on écrit sa réponse ne prend pas le clavier de celui qui teste, sauf si l'essai le demande.
swap('CardReply.swift', '        makeKey()', f'        if {ENV}["CLAVIER"] != nil {{ makeKey() }}')
# La fenêtre des réglages s'ouvre hors de l'écran, sans passer devant l'app de celui qui teste.
swap('Settings.swift', '        NSApp.activate(ignoringOtherApps: true)\n        window.makeKeyAndOrderFront(nil)', '        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))\n        window.orderFrontRegardless()')
line = 'private func setUnseen(_ why: String, _ on: Bool) {'
swap('Bot.swift', line, line + '\n        guard why == "essai" || why == Self.filmWhy else { return }')
# L'écran verrouillé de celui qui teste ne compte pas : seulement celui de l'essai.
swap('Bot.swift', 'self?.lockScene?.someoneIsBack()', '_ = self')
swap('LockScreen.swift', 'NSWorkspace.shared.accessibilityDisplayShouldReduceMotion', 'tStill')
swap('VideoWatch.swift', 'private func set(_ on: Bool) {', 'private func set(_ on: Bool, essai: Bool = false) {\n        guard on == playing || essai else { return }')
# Une encoche seulement quand l'essai en veut une, et la même sur tous les Mac (185 × 32 points, au milieu) ; ou l'île des
# MacBook Pro de fin 2026 (58 × 31). Ce que la barre des menus a de libre à côté : ce que dit l'essai (commande « barre »).
swap('Notch.swift', 'private static func cutout(_ s: NSScreen) -> NSRect? {', f'private static func cutout(_ s: NSScreen) -> NSRect? {{\n        guard {ENV}["ENCOCHE"] != nil, s == NSScreen.screens.first else {{ return nil }}\n        if s.frame.width > 0 {{ return {ENV}["ENCOCHE"] == "ile" ? NSRect(x: s.frame.midX - 29, y: s.frame.maxY - 31, width: 58, height: 31) : NSRect(x: (s.frame.midX - 92.5).rounded(), y: s.frame.maxY - 32, width: 185, height: 32) }}')
swap('MenuBarRoom.swift', '_ done: @escaping (Free?) -> Void) {\n        let top', '_ done: @escaping (Free?) -> Void) {\n        if tLooks >= 0 { tLooks += 1; DispatchQueue.main.async { done(tFree) }; return }\n        let top')
# Claude Duet : jamais le vrai. Installé quand l'essai le dit (DUET), sa fenêtre donnée par la commande « duet ».
swap('DuetWatch.swift', 'static var installed: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil }', f'static var installed: Bool {{ {ENV}["DUET"] != nil }}')
swap('DuetWatch.swift', 'static var allowed: Bool { AXIsProcessTrusted() }', 'static var allowed: Bool { true }')
swap('DuetWatch.swift', 'static func ask() { _ =', 'static func ask() {} ; private static func tUnused() { _ =')
swap('DuetWatch.swift', 'private func start() {', 'private func start() {}\n    private func tStart() {')
# Le bouton de sa carte, qu'il presserait : noté, avec ce qu'on ouvrirait.
swap('DuetWatch.swift', 'func press(_ option: String, of card: Card, done: @escaping (Bool) -> Void) {', 'func press(_ option: String, of card: Card, done: @escaping (Bool) -> Void) {\n        opened.append("duet " + option); done(true) }\n    private func tPress(_ option: String, of card: Card, done: @escaping (Bool) -> Void) {')
# Un Bip « installé », seul, dont les réglages restent en mémoire.
swap('Setup.swift', 'let p = Bundle.main.bundlePath', 'let p = NSHomeDirectory() + "/Applications/Bip"')
p = out + '/Variant.swift'; s = open(p).read()
s, n = re.subn(r'    static func takeOver\(.*?\n    }\n', '    static func takeOver(then: @escaping () -> Void) { then() }\n', s, flags=re.S)
if n != 1: sys.exit('tests/preparer.py : takeOver introuvable dans Sources/Variant.swift')
open(p, 'w').write(s)
# Les mises à jour : demandées au faux GitHub de l'essai, ou à personne.
swap('Updates.swift', 'URL(string: "https://api.github.com/repos/mohamedmmc/botsitter/releases/latest")!', f'URL(string: {ENV}["GITHUB"] ?? "http://127.0.0.1:9")!')
swap('Updates.swift', 'Variant.fromMain && !Variant.isDebug', f'{ENV}["GITHUB"] != nil')
swap('Updates.swift', 'Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"', '"1.31"')
swap('App.swift', '.now() + 20', '.now() + 0.5')
# « Mettre à jour Botsitter » : la clé et le faux GitHub de l'essai (MAJ, CLE), une fausse app à remplacer, et rien n'est lancé.
p = out + '/SelfUpdate.swift'; s = open(p).read()
s, n = re.subn(r'static let key = "[^"]{44}"', f'static let key = {ENV}["CLE"] ?? ""', s)
if n != 1: sys.exit('tests/preparer.py : clé introuvable dans Sources/SelfUpdate.swift')
open(p, 'w').write(s)
swap('SelfUpdate.swift', '"https://github.com/mohamedmmc/botsitter/releases/"', f'({ENV}["MAJ"] ?? "http://127.0.0.1:9/")')
swap('SelfUpdate.swift', 'static let id = Variant.releaseID', 'static let id = "local.bip.essai"')
swap('SelfUpdate.swift', 'Bundle.main.bundleURL', f'URL(fileURLWithPath: NSHomeDirectory() + ({ENV}["MAJ"] == nil ? "/rien" : "/Applications/Botsitter.app"))')
swap('SelfUpdate.swift', 'NSWorkspace.shared.openApplication(at: app, configuration: conf) { new, _ in\n            DispatchQueue.main.async { then { new.map { !$0.isTerminated } ?? false } }', f'tLaunch(app, conf) {{ ok in\n            DispatchQueue.main.async {{ then {{ ok }} }}')
swap('SelfUpdate.swift', '.now() + 20', '.now() + 0.5')

for p in glob.glob(out + '/*.swift'):
    s = open(p).read()
    if 'UserDefaults.standard' in s: open(p, 'w').write(s.replace('UserDefaults.standard', 'TestDefaults.shared'))
here = os.path.dirname(os.path.abspath(__file__)) + '/swift/'
shutil.copy(here + 'Defaults.swift', out)
shutil.copy(here + 'Main.swift', out + '/main.swift')
for part in open(here + 'Access.swift').read().split('\n//// ')[1:]:
    name, code = part.split('\n', 1)
    open(f'{out}/{name}', 'a').write('\n' + code)
