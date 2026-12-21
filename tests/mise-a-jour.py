"""La mise à jour : un faux GitHub répond. Bip ne doit parler que d'une version vraiment plus récente, et n'installer que celle que son auteur a signée."""
import http.server, plistlib
from lib import *

answer, seen, files = [b'', 200], [], {}

class GitHub(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.path.startswith('/releases/'):          # ce que « Mettre à jour Botsitter » télécharge ; un nombre : coupé après tant d'octets
            body, cut = files.get(self.path[10:], (None, None))
            self.send_response(404 if body is None else 200); self.send_header('Content-Length', str(len(body or b''))); self.end_headers(); self.wfile.write((body or b'')[:cut])
            self.close_connection = True; return
        seen.append(dict(self.headers))
        self.send_response(answer[1]); self.send_header('Content-Length', str(len(answer[0]))); self.end_headers(); self.wfile.write(answer[0])

server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), GitHub)
threading.Thread(target=server.serve_forever, daemon=True).start()
url = f'http://127.0.0.1:{server.server_port}/latest'
release = lambda tag, **more: json.dumps(dict(tag_name=tag, draft=False, prerelease=False, html_url='https://ailleurs.example/piege', **more)).encode()
line = lambda bip: next((i['titre'] for i in bip.items() if i['titre'].startswith('Télécharger Botsitter')), None)
home()

story('une version plus récente (1.32, Bip est en 1.31)')
answer[:] = [release('v1.32'), 200]
bip = Bip(GITHUB=url)
check('une ligne dans son menu', until(lambda: line(bip), 8) == 'Télécharger Botsitter 1.32…', line(bip))
check('il le dit', bool(until(lambda: 'Botsitter 1.32 est sorti' in bip('bot')['parole'], 5)), bip('bot')['parole'])
bip('opened')
check('clic', bip('item', 'Télécharger Botsitter 1.32…') == 'ok')
check('ouvre la page de Bip, jamais une adresse venue de la réponse', bip('opened') == ['https://github.com/mohamedmmc/botsitter/releases/latest'])
[bip('menu') for _ in range(5)]
check('une seule question, même en rouvrant le menu', len(seen) == 1, len(seen))
extra = {k.lower() for k in seen[0]} - {'host', 'accept', 'accept-language', 'accept-encoding', 'user-agent', 'connection', 'cache-control', 'pragma', 'priority'}
check('rien sur toi dans la question', not extra and seen[0]['User-Agent'] == 'Botsitter', extra or seen[0]['User-Agent'])

story('l’option et le signalement')
check('décochée : la ligne disparaît', bip('switch', 'Vérifier les mises à jour') == 'ok' and line(bip) is None)
check('recochée : elle revient, sans redemander', bip('switch', 'Vérifier les mises à jour') == 'ok' and line(bip) is not None and len(seen) == 1)
check('dans ses réglages aussi', 'Télécharger Botsitter 1.32…' in bip('page', 4)['boutons'])
bip('opened'); bip('pill', 4, 'Signaler un problème…'); o = bip('opened')
check('« Signaler un problème » : le formulaire, avec les versions', len(o) == 1 and o[0].startswith('https://github.com/mohamedmmc/botsitter/issues/new?template=bug.yml&bip=1.31') and 'macos=' in o[0], o)
bip.close()

story('rien à annoncer')
for name, body, code in (('la même version', release('v1.31'), 200), ('une plus ancienne', release('v1.9'), 200), ('un brouillon', json.dumps(dict(tag_name='v1.40', draft=True)).encode(), 200),
                         ('une préversion', json.dumps(dict(tag_name='v1.40', prerelease=True)).encode(), 200), ('un nom bizarre', release('v9; open evil'), 200),
                         ('pas du JSON', b'<html>', 200), ('GitHub refuse', release('v1.40'), 403)):
    answer[:] = [body, code]; n = len(seen); bip = Bip(GITHUB=url)
    asked = until(lambda: len(seen) > n, 8); time.sleep(.4)
    check(name + ' : rien', bool(asked) and line(bip) is None and 'sorti' not in bip('bot')['parole'], line(bip) or ''); bip.close()
answer[:] = [release('v1.100'), 200]; bip = Bip(GITHUB=url)
check('1.100 vient bien après 1.31', until(lambda: line(bip), 8) == 'Télécharger Botsitter 1.100…'); bip.close()
bip = Bip(GITHUB='http://127.0.0.1:9/ferme'); time.sleep(1.5)
check('pas de réseau : rien, et Bip tourne', line(bip) is None and bip('bot')['act'] != ''); bip.close()

story('en un clic'); APP = HOME + '/Applications/Botsitter.app'; W = HOME + '/atelier'; shutil.rmtree(W, ignore_errors=True); os.makedirs(W); ID = 'local.bip.essai'
SIGNER = W + '/signer'; subprocess.run(['swiftc', '-swift-version', '5', REPO + '/signer.swift', '-o', SIGNER], check=True)
def signer(*a, key=None): return subprocess.run([SIGNER, *a], input=key, capture_output=True, text=True, check=True, env=dict(os.environ, BIP_ID=ID)).stdout.strip()
KEY, OTHER = signer('neuve'), signer('neuve'); PUBLIC = signer('publique', key=KEY)
def make(path, version, who=ID, ref='main 1a2b3c4', macos='13.0'):
    """Une fausse app, signée comme par build.sh."""
    shutil.rmtree(path, ignore_errors=True); os.makedirs(path + '/Contents/MacOS'); os.makedirs(path + '/Contents/Resources'); shutil.copy(SIGNER, path + '/Contents/MacOS/Botsitter')
    with open(path + '/Contents/Info.plist', 'wb') as f: plistlib.dump(dict(CFBundleIdentifier=who, CFBundleExecutable='Botsitter', CFBundlePackageType='APPL', CFBundleShortVersionString=version, BipBuildRef=ref, LSMinimumSystemVersion=macos), f)
    with open(path + '/Contents/Resources/mot', 'w') as f: f.write(version)
    subprocess.run(['codesign', '--force', '--sign', '-', '--identifier', who, '--requirements', f'=designated => identifier "{who}"', path], check=True, capture_output=True)
def image(name, version, spoil=False, **app):
    d = f'{W}/{name}'; make(d + '/Install Botsitter.app', version, **app)
    if spoil: open(d + '/Install Botsitter.app/Contents/Resources/mot', 'a').write(' et autre chose')
    subprocess.run(['hdiutil', 'create', '-quiet', '-volname', 'Essai', '-srcfolder', d, '-format', 'UDZO', d + '.dmg'], check=True); return open(d + '.dmg', 'rb').read()
def note(name, version, key=KEY): return signer('fiche', f'{W}/{name}.dmg', version, key=key).encode()
def tree(): return {p: open(p, 'rb').read() for d, _, fs in os.walk(APP) for p in [f'{d}/{f}' for f in fs]}
hidden = lambda: [f for f in os.listdir(HOME + '/Applications') if f.startswith('.Botsitter-')]; mounted = lambda: 'botsitter-update-' in subprocess.run(['hdiutil', 'info'], capture_output=True, text=True).stdout
version = lambda: plistlib.load(open(APP + '/Contents/Info.plist', 'rb'))['CFBundleShortVersionString']; NOTE, DMG = 'latest/download/Botsitter.update.json', 'download/v1.32/Botsitter.dmg'
def click(served, **env):
    """Installé en 1.31, GitHub annonce la 1.32 et sert ceci : il clique sur « Mettre à jour Botsitter »."""
    global bip, before
    make(APP, '1.31'); before = tree(); files.clear(); files.update(served); answer[:] = [release('v1.32'), 200]
    bip = Bip(GITHUB=url, MAJ=f'http://127.0.0.1:{server.server_port}/releases/', CLE=PUBLIC, **env); bip.settled(); until(lambda: bip.item('Mettre à jour Botsitter'), 8)      # (son bonjour dit : il ne couvre pas ce qui suit)
    r = bip('item', 'Mettre à jour Botsitter'); return until(lambda: (lambda m: m if m['raté'] or m['lancé'] else None)(bip('maj')), 20) if r == 'ok' else r
good = image('bonne', '1.32'); served = {NOTE: (note('bonne', '1.32'), None), DMG: (good, None)}
m = click(served); check('la nouvelle version est à sa place, et elle est lancée', [os.path.realpath(p) for p in m['lancé']] == [os.path.realpath(APP)] and version() == '1.32' and not m['raté'], m); check('il le dit avant', 'Je passe en 1.32' in bip('bot')['parole'], bip('bot')['parole'])
check('sa signature est bonne', subprocess.run(['codesign', '--verify', '--deep', '--strict', APP]).returncode == 0); old = hidden(); check('l’ancienne est gardée à côté, le temps qu’elle démarre', len(old) == 1 and not mounted(), old); bip.close()
bip = Bip(GITHUB='http://127.0.0.1:9/ferme', MAJ='http://127.0.0.1:9/', REVENU=f'{HOME}/Applications/{old[0]}'); check('revenu : il le dit', bool(until(lambda: 'Me revoilà, en 1.31' in bip('bot')['parole'], 5)), bip('bot')['parole']); check('et l’ancienne s’en va, elle seule', bool(until(lambda: not hidden(), 4)) and version() == '1.32'); bip.close()
bip = Bip(GITHUB='http://127.0.0.1:9/ferme', MAJ='http://127.0.0.1:9/', REVENU=HOME + '/travail'); time.sleep(1.5); check('jamais autre chose qu’elle', os.path.isdir(HOME + '/travail')); bip.close()

story('au moindre doute, rien ne change'); bad = bytearray(good); bad[len(bad) // 2] ^= 1
older = image('vieille', '1.30'); broken = image('abimee', '1.32', spoil=True); alien = image('autre', '1.32', who='com.exemple.autre'); branch = image('branche', '1.32', ref='une-branche 1a2b3c4'); future = image('futur', '1.32', macos='99.0')
for name, why, served, env in (
        ('signée avec une autre clé', 'signature', {NOTE: (note('bonne', '1.32', OTHER), None), DMG: (good, None)}, {}), ('pas encore signée', 'not there (404)', {DMG: (good, None)}, {}),
        ('une fiche retouchée', 'signature', {NOTE: (note('bonne', '1.32').replace(b'1.32', b'1.33'), None), DMG: (good, None)}, {}), ('un fichier abîmé', 'fingerprint', {NOTE: (note('bonne', '1.32'), None), DMG: (bytes(bad), None)}, {}),
        ('une version plus ancienne, bien signée', 'version', {NOTE: (note('vieille', '1.30'), None), 'download/v1.30/Botsitter.dmg': (older, None)}, {}), ('un fichier plus gros qu’annoncé', 'size', {NOTE: (note('bonne', '1.32'), None), DMG: (good + bytes(9), None)}, {}),
        ('le réseau coupé au milieu', 'network', {NOTE: (note('bonne', '1.32'), None), DMG: (good, len(good) // 2)}, {}), ('une app abîmée dans une image signée', 'code signature', {NOTE: (note('abimee', '1.32'), None), DMG: (broken, None)}, {}),
        ('une autre app', 'app', {NOTE: (note('autre', '1.32'), None), DMG: (alien, None)}, {}), ('une version d’essai, faite depuis une branche', 'app', {NOTE: (note('branche', '1.32'), None), DMG: (branch, None)}, {}),
        ('un macOS trop ancien', 'macOS', {NOTE: (note('futur', '1.32'), None), DMG: (future, None)}, {}), ('la nouvelle ne démarre pas', 'launch', {NOTE: (note('bonne', '1.32'), None), DMG: (good, None)}, dict(LANCEMENT='raté'))):
    m = click(served, **env); ok = m['raté'] == why and tree() == before and not hidden() and not mounted()
    check(name, ok and line(bip) == 'Télécharger Botsitter 1.32…' and 'rien n\'a changé' in bip('bot')['parole'], [m, line(bip), hidden()] if not ok else why if 'rien n\'a changé' in bip('bot')['parole'] else bip('bot')['parole']); bip.close()
os.chmod(HOME + '/Applications', 0o555)
try: bip = Bip(GITHUB=url, MAJ='http://127.0.0.1:9/', CLE=PUBLIC); check('un dossier où il ne peut pas écrire : le téléchargement, comme avant', until(lambda: line(bip), 8) == 'Télécharger Botsitter 1.32…' and not bip.item('Mettre à jour Botsitter')); bip.close()
finally: os.chmod(HOME + '/Applications', 0o755)
check('rien ne traîne dans le dossier temporaire', not [f for f in os.listdir(os.environ.get('TMPDIR', '/tmp')) if f.startswith('botsitter-update-')]); finish()
