"""L'avis de mise à jour : un faux GitHub répond, Bip ne doit parler que d'une version vraiment plus récente."""
import http.server
from lib import *

answer, seen = [b'', 200], []

class GitHub(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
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
check('pas de réseau : rien, et Bip tourne', line(bip) is None and bip('bot')['act'] != ''); finish(bip)
