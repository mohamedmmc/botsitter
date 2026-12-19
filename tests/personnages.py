"""Les autres personnages : le menu les fait venir, chacun a sa taille, ses mots, son coin et ses cachettes."""
from lib import *

home(); bip = Bip(); X0, Y0, X1, Y1 = bip.settled(); info = lambda: bip('bot')
WHO = [n.lower() for n in bip('choices')[0]['choix']]
def pick(who): return bip('segment', WHO.index(who), 0)
def words(L, k): return any(L.startswith(x[:12]) for x in bip('voice')[k])
def apart(f):      # les bulles ne se touchent pas
    D = list(f['b'].values()); return all(math.hypot(a[0] + a[2] - b[0] - b[2], a[1] + a[3] - b[1] - b[3]) / 2 >= 26 for n, a in enumerate(D) for b in D[n + 1:])
def inside(T): return all(b[0] >= X0 - 1 and b[2] <= X1 + 1 and b[1] >= Y0 - 1 and b[3] <= Y1 + 1 for f in T for b in f['b'].values())
def gaps(T):
    """De combien chaque bulle a bougé par rapport à lui, en largeur."""
    g = {}
    for f in T:
        for k, b in f['b'].items(): g.setdefault(k, []).append(b[0] - f['x'])
    return max((max(v) - min(v) for v in g.values()), default=999)

story('le menu'); c = bip('choices')
check('quatre personnages au moins', len(WHO) >= 4, c[0]['choix']); check('Bip d’abord, et choisi', WHO[0] == 'bip' and c[0]['pris'] == 0 and info()['perso'] == 'bip')
check('son style se choisit', c[2]['actif'] and c[2]['bulle'] == ''); body = info()['corps']
check('Pixel', bip('segment', 1, 2) == 'ok' and info()['style'] == 'pixel')
voices = {'bip': bip('voice')}
for who in WHO[1:]:
    story(who); bip.far(); check('il arrive, en 3D', pick(who) == 'ok' and info()['perso'] == who and info()['style'] == '3d', info()['perso'])
    said = until(lambda: info()['parole'], 4); check('et dit bonjour à sa façon', bool(said) and words(said, 'hello'), said)
    c = bip('choices'); name = who.capitalize(); check('le menu le montre, le style grisé dit pourquoi', c[0]['pris'] == WHO.index(who) and not c[2]['actif'] and c[2]['pris'] == 0 and name in c[2]['bulle'], c[2]['bulle'])
    check('le style ne se change pas', bip('segment', 1, 2) == 'grisé' and info()['style'] == '3d'); check(f'« {name} parle »', bip.item(f'{name} parle') is not None)
    check('retenu pour la prochaine fois', bip('saved', 'hero') == who); voices[who] = bip('voice')
    check('son bonjour fini', until(lambda: info()['act'] != 'wave', 12))
    for corner in ('haut-gauche', 'haut-droite', 'bas-gauche', 'bas-droite'):
        bip('corner', corner); bip('follow', .4); b = info(); L = b['corps']
        check(f'{corner} : entier à l’écran', L[0] >= X0 and L[2] <= X1 and L[1] >= Y0 - 8 and L[3] <= Y1 and b['coin'] == 'en ' + corner.replace('-', ' à '), [round(v) for v in L])

story('ses bulles et ses cachettes')
for i in range(2): hook(i, 'UserPromptSubmit', prompt='a')
until(lambda: len(bip('rows')['ordre']) == 2, 5)
for who in WHO[1:]:
    pick(who); bip.far(); until(lambda: info()['act'] != 'wave', 12); wide = info()['corps'][2] - info()['corps'][0]
    for corner, edge in (('bas-droite', 'droite'), ('haut-gauche', 'haut'), ('bas-gauche', 'gauche'), ('bas-droite', 'bas')):
        bip('corner', corner); bip('follow', 1.2); T = bip('follow', .3); near = min(min(abs(b[0] - f['x']), abs(b[2] - f['x'])) for f in T for b in f['b'].values())
        ok = inside(T) and wide / 2 < near < wide / 2 + 30
        bip('hide', edge); until(lambda: bip('follow', .1)[-1]['cache'], 5); bip('follow', .6); T = bip('follow', 4); f = T[-1]; out = {'droite': f['x'] > X1 - 1, 'gauche': f['x'] < X0 + 1, 'bas': f['y'] < Y0, 'haut': f['y'] > Y1 - 14 * 8}[edge]
        check(f'{who}, {corner}, caché {edge}', ok and f['cache'] and out and gaps(T) <= 1.5 and inside(T) and apart(f) and bip('rows')['arc'], f'bulle à {near:.0f} pt, écart {gaps(T):.1f} pt'); bip('back'); bip('follow', 1.5)
p = ask(1); check('une demande : sa carte, entière', bool(bip.card(sid(1))) and inside(bip('follow', 1.5))); bip.ready(sid(1))
check('clic sur « Refuser »', bip('click', 'deny', sid(1)) == 'ok' and 'deny' in p.stdout.read()); bip.far()

story('il change pendant qu’il est caché'); bip('corner', 'haut-droite'); bip('follow', 1); bip('hide', 'haut'); bip('follow', 3); check('caché en haut', info()['cache'])
pick('ronin'); check('il sort dire bonjour', until(lambda: not info()['cache'] and info()['perso'] == 'ronin', 4)); until(lambda: info()['act'] != 'wave', 12)
bip('hide', 'haut'); bip('follow', 3); pick('bip'); b = until(lambda: (lambda b: b if not b['cache'] else None)(info()), 4) or info()
check('Bip revient, en Pixel comme avant', b['perso'] == 'bip' and b['style'] == 'pixel', b['style']); check('et à sa taille', abs((b['corps'][2] - b['corps'][0]) - (body[2] - body[0])) < .5)
check('son style se choisit de nouveau', bip('choices')[2]['actif'] and bip('segment', 0, 2) == 'ok' and info()['style'] == '3d')
for i in range(2): hook(i, 'SessionEnd')

story('leurs mots'); bip('item', 'English'); english = {}
for who in WHO: pick(who); english[who] = bip('voice')
bip('item', 'Français'); pick('bip')
for lang, V in (('français', voices), ('anglais', english)):
    check(f'{lang} : chacun en a pour chaque moment', all(L and all(L) for v in V.values() for L in v.values()) and len({tuple(sorted(v)) for v in V.values()}) == 1)
    check(f'{lang} : aucun ne parle comme un autre', all(not set(V[a]['chatter'] + V[a]['hello'] + V[a]['oops']) & set(V[b]['chatter'] + V[b]['hello'] + V[b]['oops']) for n, a in enumerate(WHO) for b in WHO[n + 1:]))
how = {'français': ('survol', 'souris'), 'anglais': ('hover', 'pointer')}
for lang, V in (('français', voices), ('anglais', english)):
    check(f'{lang} : en se cachant, il dit toujours comment le revoir', all(any(w in s.lower() for w in how[lang]) for v in V.values() for s in v['hide'] + v['hideHint']))
finish(bip)
