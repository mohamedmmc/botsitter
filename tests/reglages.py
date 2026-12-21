"""Le menu, court, et la fenêtre de réglages : chaque choix s'applique tout de suite et il est retenu."""
from lib import *

home()
for f in ('bip-hook.sh', 'settings-snippet.json'):
    with open(HOME + '/Applications/Bip/' + f, 'w') as out: out.write(open(f'{REPO}/hooks/{f}').read().replace('47823', PORT) + ('# plus récent\n' if f.endswith('.sh') else ''))      # son port, jamais celui du Bip de ce Mac
bip = Bip(); X0, Y0, X1, Y1 = bip.settled(); info = lambda: bip('bot')
saved = lambda k: bip('saved', k)
titles = lambda: [i['titre'] for i in bip('menu') if i['titre']]
def corner(name): return until(lambda: info()['coin'] == name and abs(info()['x'] - (X0 if 'gauche' in name else X1)) < 200, 4)

story('le menu'); bip.far()
check('sans session : l’essentiel', titles()[-2:] == ['Réglages…', 'Quitter Botsitter'] and not [t for t in titles() if t in ('Apparence', 'Comportement', 'Bip parle')], titles())
check('la connexion d’un Bip plus ancien se met à jour, et la ligne s’en va', bip('item', 'Mettre à jour la connexion') == 'ok' and until(lambda: 'Mettre à jour la connexion' not in titles(), 5), titles())
LONG = 'Vérifie que chaque page de la documentation renvoie bien vers la bonne image, puis recommence'
TALK = HOME + '/long.jsonl'
with open(TALK, 'w') as f:
    f.write(json.dumps(dict(type='custom-title', customTitle=LONG)) + '\n')
    f.write(json.dumps(dict(type='assistant', message=dict(model='claude-opus-5-5', usage=dict(input_tokens=123456, output_tokens=10)))) + '\n')
for i in range(3): hook(i, 'UserPromptSubmit', prompt=LONG, transcript_path=TALK); hook(i, 'PreToolUse', tool_name='Bash', transcript_path=TALK, tool_input=dict(command='true', description=LONG))
until(lambda: len(bip('rows')['ordre']) == 3, 5); named = lambda: next((i for i in bip('menu') if i['titre'].startswith('Vérifie que')), None)
until(lambda: (lambda i: i and (not i.get('sous') or '…' in i['sous']))(named()), 5); row = named() or bip('menu')[0]        # l'outil en cours arrive après le nom
w, h = bip('menusize'); check('étroit, même avec trois longues sessions et leurs tokens', w <= 266 and (not row.get('sous') or row['sous'].endswith('… · 123k')), f'{w:.0f} × {h:.0f} pt')
check('un long nom est coupé, entier dans sa bulle', row['titre'].endswith('…') and LONG[:50] in row['bulle'], (row['titre'], row['bulle'][:200]))
for i in range(3): hook(i, 'SessionEnd')

story('la fenêtre'); check('fermée au départ', bip('pages') == [])
check('« Réglages… » l’ouvre', bip('item', 'Réglages…') == 'ok' and bip('pages')[0]['visible']); P = bip('pages')[0]
check('sur le personnage, lui en 3D à gauche', P['page'] == 'Personnage' and P['3d'], P['page'])
for how in ('escape', 'pageclose'): bip('page', 0); check(f'« {how} » la ferme', bip(how) and bip('pages') == [])
for lang, name in ((1, 'anglais'), (2, 'français')):
    bip('language', lang); pages = [bip('page', n) for n in range(5)]
    check(f'{name} : cinq pages, rien ne dépasse', len({p['page'] for p in pages}) == 5 and all(p['deborde'] == 0 for p in pages), [p['page'] for p in pages])
bip('language', 0); check('langue automatique', saved('language') == 'auto'); bip('language', 2)

story('les interrupteurs')
for title, key, at in (("Se pousse s'il cache quelque chose", 'dodge', False), ('Au-dessus des fenêtres', 'onTop', True), ("Se balade sur l'écran", 'wander', False), ("Sur l'écran verrouillé", 'lockScreen', False),
                       ('Son quand Claude a besoin de toi', 'sound', False), ('Bip parle', 'bubbles', True)):
    s = bip.switch(title)
    if s is None and key == 'dodge': continue            # macOS 13 : il ne peut pas voir ce qu'il cache
    first = s['on'] == at; bip('switch', title); after = bip.switch(title)['on']
    if key == 'sound': bip('switch', title); check('sans le son, « Silencieux » ne sert à rien : grisé', not bip.switch('Silencieux en mode Concentration')['actif'] and bip('switch', 'Silencieux en mode Concentration') == 'grisé'); bip('switch', title)
    bip('switch', title); check(f'« {title} »', first and after != at and bip.switch(title)['on'] == at)

story('sa place')
for n, name in ((0, 'en haut à gauche'), (2, 'en bas à gauche'), (1, 'en haut à droite'), (3, 'en bas à droite')):
    bip('spot', n); check(name, bool(corner(name)), info()['coin'])
bip('hide', 'droite'); until(lambda: info()['cache'], 5); bip('spot', 0); check('caché : il sort et y va', bool(corner('en haut à gauche')) and not info()['cache'])
bip('switch', "Se balade sur l'écran"); bip('spot', 3); check('en balade : il s’y installe', bool(corner('en bas à droite')) and not bip.switch("Se balade sur l'écran")['on'])
q = ask(5); bip.card(sid(5)); bip('spot', 2); check('une carte attend : elle le suit', bool(corner('en bas à gauche')) and bool(bip.card(sid(5)))); bip.ready(sid(5))
check('et répond toujours', bip('click', 'allow', sid(5)) == 'ok' and 'allow' in q.stdout.read()); bip.far(); bip('spot', 3)

story('Claude'); SETTINGS = HOME + '/.claude/settings.json'; plugged = lambda: 'bip-hook.sh' in open(SETTINGS).read()
check('connecté', 'Connecté' not in bip('page', 3)['boutons'] and 'Déconnecter de Claude Code' in bip('page', 3)['boutons'])
check('« Déconnecter »', bip('pill', 3, 'Déconnecter de Claude Code') == 'ok' and not plugged()); 
check('la page propose de le rebrancher', 'Connecter' in bip('page', 3)['boutons'], bip('page', 3)['boutons']); check('« Connecter »', bip('pill', 3, 'Connecter') == 'ok' and plugged() and 'Connecter' not in bip('page', 3)['boutons'])

story('général'); G = bip('page', 4)
check('les autorisations y sont', 'Autorisations' in G['mots'] and 'Suivre tes swipes' in G['mots'], G['mots'])
check('refermée, elle ne laisse rien', bip('pageclose') and bip('pages') == []); bip.close()

story('sur un Mac à encoche : une ligne de plus dans « Sa place »'); bip = Bip(ENCOCHE='1'); bip.settled(); bip.far()
for lang, name in ((1, 'anglais'), (2, 'français')):
    bip('language', lang); pages = [bip('page', n) for n in range(5)]; place = pages[1]
    check(f'{name} : rien ne dépasse', all(p['deborde'] == 0 for p in pages), [p['marge'] for p in pages])
    check(f'{name} : page Alertes, tout tient', pages[2]['marge'] >= 0, (pages[2]['marge'], pages[2]['mots']))
    check(f'{name} : ses quatre lignes tiennent, avec de l’air dessous', len(place['interrupteurs']) == 3 and place['marge'] >= 20, (place['marge'], place['mots']))
IN, LOCK = "Verrouillé, toujours dans l'encoche", "Sur l'écran verrouillé"
check('« toujours dans l’encoche » : coché au départ, grisé sans l’écran verrouillé', bip.switch(IN) == dict(bip.switch(IN), on=True, actif=False) and bip('switch', IN) == 'grisé', bip.switch(IN))
bip('switch', LOCK); check('avec : il se décoche', bip.switch(IN)['actif'] and bip('switch', IN) == 'ok' and not bip.switch(IN)['on'] and saved('lockInNotch') in ('false', '0'), (bip.switch(IN), saved('lockInNotch')))
bip('switch', IN); check('et se recoche', bip.switch(IN)['on']); bip('switch', LOCK); check('sans l’écran verrouillé : grisé de nouveau', not bip.switch(IN)['actif']); bip.close()

story('sur un Mac sans encoche'); bip = Bip(); bip.settled(); check('pas de ligne « toujours dans l’encoche »', bip.switch(LOCK) and bip.switch(IN) is None)
finish(bip)
