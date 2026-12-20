"""La vie de Bip avec des sessions Claude : menu, trajets, cartes et réponses, écran verrouillé, balade."""
import re
from lib import *

home(); bip = Bip(); X0, Y0, X1, Y1 = bip.settled()
on = lambda title: bip.switch(title)['on']
act = lambda: bip('bot')['act']
calm = lambda t=10: until(lambda: act() in ('idle', 'look', 'think'), t)

story('seul ton compte peut lire /state')
def connections():
    """Les connexions locales ouvertes : « port local:port distant » → compte."""
    users = dict(l.split() for l in subprocess.run(['ps', '-axo', 'pid=,uid='], capture_output=True, text=True).stdout.splitlines())
    found = {}
    for l in subprocess.run(['netstat', '-anv', '-p', 'tcp'], capture_output=True, text=True).stdout.splitlines():
        f, m = l.split(), re.search(r':(\d+)\s+\d{5}\s', l)
        if 'ESTABLISHED' in f and m and m[1] in users: found[f[3].split('.')[-1] + ':' + f[4].split('.')[-1]] = int(users[m[1]])
    return found
def foreign():      # seulement celles qui sont restées ouvertes pendant la question
    a = connections(); r = dict(zip(a, bip('foreign', *a))) if a else {}; b = connections()
    return [(a[k], yours) for k, yours in r.items() if b.get(k) == a[k]]
others = [yours for user, yours in foreign() if user != os.getuid()]
if others: check('connexions d’autres comptes : jamais prises pour les tiennes', not any(others), f'{len(others)} vues')
else: print('     (aucune connexion d’un autre compte sur ce Mac : non vérifié)')
for family, address in ((socket.AF_INET, '127.0.0.1'), (socket.AF_INET6, '::1')):
    with socket.socket(family) as listener, socket.socket(family) as mine:
        listener.bind((address, 0)); listener.listen(); mine.connect((address, listener.getsockname()[1]))
        here, there = mine.getsockname()[1], listener.getsockname()[1]
        check(f'une connexion à toi, par {address} : reconnue', bip('foreign', f'{here}:{there}') == [True])
        check('un port que personne n’utilise : refusé', bip('foreign', f'{here}:1') == [False])
code = lambda *a: subprocess.run(['curl', '-s', '-o', '/dev/null', '-w', '%{http_code}', '-m', '3', *a, f'http://127.0.0.1:{PORT}/state'], capture_output=True, text=True).stdout
check('toi : /state répond', until(lambda: code() == '200', 5)); check('une page web : refusée', code('-H', 'Origin: http://exemple.fr') == '403')

story('menu de Bip'); bip.far()
for t in ('Au-dessus des fenêtres', 'Bip parle', 'Son quand Claude a besoin de toi'):
    a = on(t); bip('switch', t); b = on(t); bip('switch', t); check(f'« {t} » bascule et revient', a != b and on(t) == a)
for n, name, want in ((None, 'Danse', 'dance'), (None, 'Code', 'code'), (1, 'Dodo', 'sleep')):
    bip('tile', n) if n else bip('pill', 0, name); check(f'« {name} »', until(lambda: act() == want, 5), act())
bip('tile', 1); check('« Réveil »', until(lambda: act() != 'sleep', 5), act())
bip('pill', 0, 'Parle'); check('« Parle »', bool(until(lambda: bip('bot')['parole'], 4)), bip('bot')['parole'])
for size in (2, 1): check(f'taille {size + 1}', bip('segment', size, 1) == 'ok')
check('style Pixel, puis 3D', bip('segment', 1, 2) == 'ok' and act() != '' and bip('segment', 0, 2) == 'ok')
bip('language', 1); check('en anglais', bip.switch('Bip talks') is not None and bip.item('Quit Botsitter') is not None)
bip('language', 2); check('retour au français', bip.item('Quitter Botsitter') is not None)

story('caresse et long trajet'); r = bip('pet'); check('clic sur Bip : il le prend', r == 'ok', r); bip.far(); calm()
for i in range(3): hook(i, 'UserPromptSubmit', prompt='a')
check('trois sessions, trois bulles', until(lambda: len(bip('rows')['ordre']) == 3, 5))
start = bip('bot')['coin']; bip('mouse', X1 - 40, Y1 - 40); bip('tile', 0); T = bip('track', 6, 1); bip('pet'); bip('track', 1); bip.far()
steps = [distance(a, b) for a, b in zip(T, T[1:])]; moving = [i for i, s in enumerate(steps, 1) if s > .3]
check('« Viens ici », puis un clic : il traverse et change de coin', bip('bot')['coin'] != start and distance(T[0], T[-1]) > 500, f'{start} → {bip("bot")["coin"]}, {distance(T[0], T[-1]):.0f} pt')
# Un Mac chargé saute des images : c'est la vitesse qui ne doit pas sauter, regardée sur un dixième de seconde (il
# traverse l'écran en une seconde environ).
def speed(a): b = next((f for f in T if f[0] >= a[0] + .1), None); return distance(a, b) / (b[0] - a[0]) if b else 0
fast = max(map(speed, T)); check('en courant, sans sauter d’un point à l’autre', 0 < fast < 1.7 * max(1500, X1 - X0), f'{fast:.0f} pt/s au plus')
check('bulles rangées pendant le trajet', sum(T[i][4] == 0 for i in moving) > len(moving) / 2)
check('et revenues à l’arrivée', until(lambda: bip('track', .05)[-1][4] == 1, 4))

story('« Réduire les animations »'); until(lambda: act() != 'walk', 5); bip('reduce', 1); bip('mouse', X0 + 40, Y0 + 40); bip('tile', 0); T = bip('track', 4); bip.far()
steps = [s for s in (distance(a, b) for a, b in zip(T, T[1:])) if s > .3]
check('« Viens ici » : il y est d’un coup, sans courir', 0 < len(steps) <= 3 and max(steps) > 500, f'{len(steps)} pas')
until(lambda: act() in ('idle', 'look', 'think', 'code'), 8); bip('pill', 0, 'Danse'); T = bip('track', 2.5)
check('« Danse » demandée : il danse, sans sauter', max(f[3] for f in T) < .5)
hook(0, 'Stop', last_assistant_message='Fini.'); T = bip('track', 2)
check('fin d’une session : ni saut ni confettis', max(f[3] for f in T) < .5 and not bip('bot')['confettis']); bip('reduce', 0)

story('autoriser et refuser depuis sa carte')
for button, word in (('allow', 'allow'), ('deny', 'deny')):
    p = ask(1); seen_at = None; check('la carte arrive', bool(bip.card(sid(1)))); t = time.time(); early = bip.row(sid(1))['allow_on']
    check('ses boutons attendent avant de s’allumer', not early and bool(bip.ready(sid(1))), f'{time.time() - t:.2f} s')
    check(f'clic sur « {bip.row(sid(1))[button] if button == "allow" else "Refuser"} »', bip('click', button, sid(1)) == 'ok'); out = p.stdout.read()
    check('Claude Code reçoit la réponse', f'"behavior":"{word}"' in out.replace(' ', ''), out.strip()[:140]); bip.far(); until(lambda: (bip.row(sid(1)) or {}).get('mode') != 'card', 5)

story('écran verrouillé puis rendu'); bip('unseen', 1); hook(3, 'UserPromptSubmit', prompt='a'); p = ask(1, 20); time.sleep(1.2); q = bip('rows')
check('verrouillé : rien ne bouge, aucun bouton actif', sid(3) not in q['ordre'] and not any(r['allow_on'] for r in q['rangs'].values())); bip('unseen', 0); t = time.time(); r = bip.card(sid(1), 4)
check('déverrouillé : la carte est là, ses boutons attendent', bool(r) and not r['allow_on'] and bool(bip.ready(sid(1), 4)) and time.time() - t > .5, f'actifs après {time.time() - t:.2f} s')
check('clic sur « Refuser »', bip('click', 'deny', sid(1)) == 'ok'); check('réponse reçue', 'deny' in p.stdout.read())
for i in range(4): hook(i, 'SessionEnd')

until(lambda: not bip('rows')['ordre'], 5); story('clic sur une session de l’app Claude : celle-là, pas celle que l’app montrait'); APP = 'com.anthropic.claudefordesktop'
def desktop(i, name, **more):     # la fiche que l'app Claude garde de cette session
    d = f'{HOME}/Library/Application Support/Claude/claude-code-sessions/compte/organisation'; os.makedirs(d, exist_ok=True)
    with open(f'{d}/local_{name}.json', 'w') as f: json.dump(dict(recordKind='ccd', sessionId='local_' + name, cliSessionId=sid(i), cwd='/tmp', **more), f, separators=(',', ':'))
def opens(i):
    bip.far(); bip('opened'); r = bip('click', 'card', sid(i)); o = until(lambda: bip('opened'), 3); bip.far(); return o if r == 'ok' else r
for i in (10, 11, 12): hook(i, 'UserPromptSubmit', app=APP, prompt='a')
desktop(10, 'aaaa-10', isArchived=False); desktop(11, 'bbbb-11', isArchived=False); desktop(12, 'cccc-12', isArchived=True)
check('leurs bulles sont là', until(lambda: all(bip.row(sid(i)) for i in (10, 11, 12)), 5)); LINK = 'claude://code/continue?session=local_'
for i, name in ((10, 'aaaa-10'), (11, 'bbbb-11')): o = opens(i); check(f'au travail : ouvre local_{name}', o == [LINK + name], o)
hook(10, 'Stop', app=APP, last_assistant_message='Fini.'); time.sleep(.5)
o = opens(10); check('finie, une autre encore au travail : ouvre la finie', o == [LINK + 'aaaa-10'], o)
o = opens(12); check('archivée dans l’app : l’app seule', o == [APP + ' -'], o)
os.remove(f'{HOME}/Library/Application Support/Claude/claude-code-sessions/compte/organisation/local_bbbb-11.json')
o = opens(11); check('inconnue de l’app : l’app seule', o == [APP + ' -'], o)
hook(13, 'UserPromptSubmit', app='com.microsoft.VSCode', prompt='a'); desktop(13, 'dddd-13'); until(lambda: bip.row(sid(13)), 5)
o = opens(13); check('dans une autre app : cette app', o == ['com.microsoft.VSCode -'], o)
for i in (10, 11, 12, 13): hook(i, 'SessionEnd')

story('app en plein écran'); until(lambda: not bip('rows')['ordre'], 5); bip('full', 'com.essai'); hook(5, 'UserPromptSubmit', prompt='a'); hook(5, 'Stop', last_assistant_message='Fini.'); time.sleep(1); b = bip('bot')
check('discret : ni parole ni confettis', not b['parole'] and not b['confettis'], b['parole']); bip('full', 0); hook(5, 'SessionEnd')

story('balade'); WANDER = "Se balade sur l'écran"; bip.far(); calm(); bip('switch', WANDER); check('activée', on(WANDER)); T, walks, end = [], 0, time.time() + 90
while time.time() < end and walks < 2:
    if bip('bot')['act'] == 'sleep': bip('pet'); bip.far()          # la nuit, il s'endort bien plus souvent : une caresse le réveille
    t = bip('track', 15, 1); walks += any(distance(a, b) > .3 for a, b in zip(t, t[1:])); T += t
check('il se promène', walks >= 2, f'{walks} trajets'); check('toujours dans l’écran', all(X0 - 2 <= f[1] <= X1 + 2 and Y0 - 2 <= f[2] <= Y1 + 2 for f in T))
end = time.time() + 60
while time.time() < end:        # en plein trajet, une carte arrive
    t = bip('track', .2)
    if any(b[5] and distance(a, b) > .3 for a, b in zip(t, t[1:])): break
p = ask(7, 20); bip.card(sid(7)); bip('track', .5); T = bip('track', 1.5)
check('une carte arrive : il s’arrête', max(distance(a, b) for a, b in zip(T, T[1:])) < .3, act()); bip.ready(sid(7))
check('clic sur « Refuser »', bip('click', 'deny', sid(7)) == 'ok'); check('réponse reçue', 'deny' in p.stdout.read()); hook(7, 'SessionEnd'); bip.far()
def corner():
    b = bip('bot'); return min(abs(b['x'] - X0), abs(b['x'] - X1)) < 140 and min(abs(b['y'] - Y0), abs(b['y'] - Y1)) < 140
def away():
    f = bip('track', .3)[-1]; return X0 + 200 < f[1] < X1 - 200 or Y0 + 200 < f[2] < Y1 - 200
left = until(away, 90); bip('switch', WANDER); check('désactivée : il rentre dans son coin', bool(left) and until(corner, 12) and not on(WANDER), bip('bot')['coin'])
finish(bip)
