"""Ses bulles en arc autour de lui, visible ou caché ; quand il gêne, il se cache ; pendant une vidéo en plein écran, il disparaît."""
from lib import *
import urllib.request

home(); bip = Bip(); X0, Y0, X1, Y1 = bip.settled(); info = lambda: bip('bot')
for i in range(3): hook(i, 'UserPromptSubmit', prompt='a')
until(lambda: len(bip('rows')['ordre']) == 3, 5); time.sleep(.5)

def gaps(T):
    """De combien chaque bulle a bougé par rapport à lui, en x et en y."""
    g = {}
    for f in T:
        for k, b in f['b'].items(): g.setdefault(k, []).append((b[0] - f['x'], b[1] - f['y']))
    return [max(max(v[n] for v in L) - min(v[n] for v in L) for L in g.values()) for n in (0, 1)]
def moved(T): return max(abs(f['x'] - T[0]['x']) + abs(f['y'] - T[0]['y']) for f in T)
def discs(f): return list(f['b'].values()) + [b for b in (f['plus'], f['mot']) if b]
def inside(T): return all(b[0] >= X0 - 1 and b[2] <= X1 + 1 and b[1] >= Y0 - 1 and b[3] <= Y1 + 1 for f in T for b in discs(f))
def apart(f): return all(a[2] <= b[0] or b[2] <= a[0] or a[3] <= b[1] or b[3] <= a[1] or math.hypot(a[0] + a[2] - b[0] - b[2], a[1] + a[3] - b[1] - b[3]) / 2 >= 26 for n, a in enumerate(discs(f)) for b in discs(f)[n + 1:])
def peeks(seconds):
    """Ses coups d'œil : durées passées caché, puis dehors."""
    T = bip('follow', seconds); L = [(b['t'], b['oeil']) for a, b in zip(T, T[1:]) if a['oeil'] != b['oeil']]
    spans = lambda out: [round(b[0] - a[0], 1) for a, b in zip(L, L[1:]) if a[1] == out]
    return spans(False), spans(True), T
def hide(corner, edge):
    """Caché, ses bulles arrivées autour de lui : ce qu'on a vu en chemin."""
    bip('corner', corner); bip('follow', 1.5); bip('hide', edge); T = []
    until(lambda: T.extend(bip('follow', .1)) or T[-1]['cache'], 5, 0); return T + bip('follow', .6)
def reach(f, edge): return max({'bas': b[3] - Y0, 'haut': Y1 - b[1], 'droite': X1 - b[0], 'gauche': b[2] - X0}[edge] for b in discs(f))      # jusqu'où elles vont sur l'écran, depuis son bord

def head(f=None):
    """Le haut de sa tête, debout ; sur l'image f, même s'il court depuis."""
    i = info(); return i['corps'][3] - .8 * 8 + (f['y'] - i['y'] if f else 0)
def over(f, but=(), by=2): top = head(f); return all(b[1] >= top + by and b[3] < top + 60 and abs(b[0] + b[2] - 2 * f['x']) < 160 for k, b in f['b'].items() if k not in but)
def off(a, b): return a[2] <= b[0] or b[2] <= a[0] or a[3] <= b[1] or b[3] <= a[1]      # pas l'une sur l'autre, même d'un coin

for corner in ('bas-droite', 'bas-gauche', 'haut-gauche', 'haut-droite'):
    story(f'coin {corner}, visible'); bip.far(); bip('corner', corner); bip('follow', 1.2); T = bip('follow', .5); f = T[-1]; D = f['b'].values()
    check('ses bulles en arc au-dessus de sa tête, petites, entières', bip('rows')['arc'] and over(f) and apart(f) and inside(T) and all(abs(b[2] - b[0] - 26) < .1 for b in D)); check('des deux côtés', min(b[0] for b in D) < f['x'] - 30 and max(b[2] for b in D) > f['x'] + 30)
    a = bip('rows')['ordre'][1]; bip('hover', a); T = bip('follow', .8); f = T[-1]; check('survolée, sa ligne s’ouvre au-delà ; aucune ne bouge', bip('rows')['mot'].get('id') == a and inside(T) and max(gaps(T)) < .5 and all(off(f['mot'], b) for b in f['b'].values()) and f['mot'][1] > head() - 8)
    bip.far(); until(lambda: not bip('rows')['mot'], 3); p = ask(1); r = bip.card(sid(1)); bip('follow', .5); T = bip('follow', .5); f = T[-1]; B = f['b']
    check('une carte s’ouvre à côté de lui, les autres restent au-dessus de sa tête', bool(r) and bip('rows')['arc'] and over(f, [sid(1)]) and not over(f) and inside(T) and all(off(B[sid(1)], b) for k, b in B.items() if k != sid(1)))
    a = next(k for k in bip('rows')['ordre'] if k != sid(1)); bip('hover', a); T = bip('follow', .6); f = T[-1]; check('en survoler une autre : sa ligne n’est pas sur la carte', len(f['mot']) == 4 and all(off(f['mot'], b) for b in f['b'].values()) and inside(T) and max(gaps(T)) < .5); bip.far(); bip.ready(sid(1))
    check('clic sur « Refuser »', bip('click', 'deny', sid(1)) == 'ok' and 'deny' in p.stdout.read()); bip.far(); check('répondue, elle retourne dans l’arc', until(lambda: bip.row(sid(1))['mode'] == 'orb' and over(bip('follow', .05)[-1]), 4))

story('une demande pendant que ta souris est sur une bulle, lui visible'); bip('hover', sid(0)); bip('follow', .3); p = ask(1); r = bip.card(sid(1)); T = bip('follow', .8); g = [(f['b'][sid(0)][0], f['b'][sid(0)][1]) for f in T]
check('une autre : sa carte s’ouvre, celle sous la souris ne bouge pas', bool(r) and len(set(g)) == 1 and over(T[-1], [sid(1)])); bip.far(); bip.ready(sid(1)); bip('click', 'deny', sid(1)); p.wait(10); bip.far(); until(lambda: over(bip('follow', .05)[-1]), 4)
bip('hover', sid(1)); bip('follow', .3); p = ask(1); bip('follow', 1); check('celle-ci : un « ? » tant que la souris y est', bip.row(sid(1))['mode'] == 'orb'); bip.far(); check('puis sa carte', bool(bip.card(sid(1)))); bip.ready(sid(1))
check('rangée avec « – » : un « ? » dans l’arc', bip('click', 'fold', sid(1)) == 'ok' and not bip.far() is None and bool(until(lambda: over(bip('follow', .05)[-1]), 4))); check('un clic la rouvre', bip('click', 'card', sid(1)) == 'ok'); bip.far(); check('à côté de lui', bool(bip.card(sid(1)))); bip.ready(sid(1)); bip('click', 'deny', sid(1)); p.wait(10); bip.far(); until(lambda: over(bip('follow', .05)[-1]), 4)

for corner, edge in (('bas-droite', 'droite'), ('bas-gauche', 'gauche'), ('haut-droite', 'droite'), ('bas-droite', 'bas'), ('haut-gauche', 'haut')):
    story(f'coin {corner}, caché derrière le bord {edge}'); bip.far(); way = hide(corner, edge); T = bip('follow', 6); dx, dy = gaps(T)
    check('il se cache', T[-1]['cache'], info()['act']); check('les bulles restent collées à lui', bip('rows')['arc'] and dx <= 1.5 and dy <= 1.5, f'{dx:.1f} et {dy:.1f} pt'); check('petites, sans se toucher', all(abs(b[2] - b[0] - 26) < .1 for b in T[-1]['b'].values()) and apart(T[-1]))
    check('entières à l’écran, en chemin aussi', inside(way + T)); bip('back'); T = bip('follow', .6); check('il revient, les bulles avec lui', not T[-1]['cache'] and inside(T), info()['act'])
    T = bip('follow', 1.4); check('de nouveau au-dessus de sa tête', bip('rows')['arc'] and over(T[-1]) and max(gaps(T)) <= 1.5 and apart(T[-1]))

story('cinq sessions, à toutes les tailles')
for i in (3, 4): hook(i, 'UserPromptSubmit', prompt='a')
until(lambda: bip('rows')['plus'], 5)
for size in (0, 2, 3, 1):
    bip('segment', size, 1)
    for corner in ('bas-droite', 'haut-gauche'):
        bip('corner', corner); bip('follow', 1.2); f = bip('follow', .1)[-1]; check(f'taille {size + 1}, {corner}, visible : quatre et « +1 », en arc, entières', len(discs(f)) >= 5 and bip('rows')['arc'] and apart(f) and inside([f]))
    for corner, edge in (('bas-droite', 'bas'), ('bas-gauche', 'gauche')):
        hide(corner, edge); f = bip('follow', .1)[-1]; check(f'taille {size + 1}, bord {edge} : quatre et « +1 », en arc, entières', len(discs(f)) >= 5 and apart(f) and inside([f]))
hide('bas-droite', 'bas'); until(lambda: not bip('follow', .05)[-1]['oeil'], 8); f = bip('follow', .5)[-1]
check('en bas, elles tiennent dans le bas de l’écran', reach(f, 'bas') < 60, f'{reach(f, "bas"):.0f} pt, 220 en colonne'); D = f['b'].values(); check('des deux côtés de sa tête', min(b[0] for b in D) < f['x'] - 30 and max(b[2] for b in D) > f['x'] + 30)

story('souris sur l’une d’elles, en arc'); first = bip('rows')['ordre'][0]; bip('hover', first); T = bip('follow', 1.2); r = bip('rows')
check('sa ligne s’ouvre au-delà de l’arc', r['mot'].get('id') == first and r['mot']['mode'] == 'capsule' and apart(T[-1]) and inside(T), r['mot'].get('titre')); check('aucune ne bouge, il reste caché', max(gaps(T)) < .5 and T[-1]['cache'])
other = r['ordre'][2]; bip('hover', other); bip('follow', .2); check('une autre : sa ligne à elle', bip('rows')['mot'].get('id') == other); bip('hover', 'mot'); bip('follow', .8); check('la ligne reste ouverte sous la souris', bip('rows')['mot'].get('id') == other)
bip('opened'); check('un clic dessus ouvre la session', bip('click', 'card', 'mot') == 'ok' and len(bip('opened')) == 1); bip('hover', first); bip('follow', .2); p = ask(int(first.split('-')[1])); bip('follow', 1); r = bip('rows')
check('une demande arrive sous la souris : rien ne bouge', r['arc'] and r['rangs'][first]['mode'] == 'orb'); bip.far(); check('la souris partie, la carte s’ouvre', bool(bip.card(first)) and not bip('rows')['arc']); bip.ready(first)
check('rangée avec « – » : un « ? » dans l’arc', bip('click', 'fold', first) == 'ok' and not bip.far() is None and bool(until(lambda: bip('rows')['arc'], 3))); bip('follow', .5); check('un clic la rouvre', bip('click', 'card', first) == 'ok'); bip.far(); check('en carte', bool(bip.card(first))); bip.ready(first)
r = bip('click', 'deny', first); check('clic sur « Refuser »', r == 'ok' and 'deny' in p.stdout.read(), r if r == 'ok' else (r, info(), bip.row(first))); bip.far(); check('répondu : l’arc revient', until(lambda: bip('rows')['arc'], 4))
# (Un point d'écart au plus : sa fenêtre se pose au point près, et il rentre peut-être encore d'un coup d'œil. Posé, zéro.)
bip('follow', .5); hook(1, 'Stop', last_assistant_message='Fini.'); T = bip('follow', 1.5); G = max(gaps([f for f in T if f['t'] > .6])); check('une session finit : elle le dit au-delà de l’arc, aucune ne bouge', bip('rows')['mot'].get('id') == sid(1) and G <= 1 and inside(T), [bip('rows')['mot'].get('id') == sid(1), round(G, 2), inside(T)]); check('puis se tait', until(lambda: not bip('rows')['mot'], 8))
for i in (3, 4): hook(i, 'SessionEnd')
hook(1, 'UserPromptSubmit', prompt='a'); bip('back'); bip('follow', 1.5)

story('coups d’œil'); hide('bas-droite', 'droite'); bip('follow', 3); ins, outs, T = peeks(45)
check('un toutes les 3 à 6 s, sans s’espacer', len(ins) >= 5 and all(2.7 <= x <= 6.6 for x in ins), ins); check('chacun dure 1,3 à 2,4 s', all(1.1 <= x <= 2.8 for x in outs), outs)
check('les bulles suivent chacun', max(gaps(T)) <= 1.5, f'{max(gaps(T)):.1f} pt'); bip('full', 'com.essai'); outs = peeks(20)[1]; check('dans une app en plein écran aussi', len(outs) >= 2, outs); bip('full', 0)
story('souris posée sur une bulle à l’instant où il sort jeter un œil, ou rentre')
for out in (True, False, True):
    bip.far(); until(lambda: bip('follow', .02)[-1]['oeil'] != out, 9, 0); until(lambda: bip('follow', .02)[-1]['oeil'] == out, 9, 0); bip('hover', sid(1)); T = bip('follow', 1.5)[3:]
    check('il sort : la bulle s’arrête sous la souris' if out else 'il rentre : pareil', moved(T) < .5 and all(f['cache'] for f in T) and T[-1]['mot'], f'{moved(T):.1f} pt')
bip.far(); bip('follow', 2)
story('souris sur une bulle'); bip('hover', sid(1)); bip('follow', 1.8); T = bip('follow', 9); check('rien ne bouge sous la souris', moved(T) < .5, f'{moved(T):.1f} pt en 9 s')
bip.far(); ins, outs, T = peeks(12); check('la souris partie, les coups d’œil reprennent', bool(ins or outs), '' if ins or outs else (T[0]['oeil'], T[-1]['oeil'], info(), json.load(urllib.request.urlopen(f'http://127.0.0.1:{PORT}/state', timeout=5))))

def arrive(x, y, way=(-600, 0)):
    """La souris lancée vers (x, y) : 600 points en 0,15 s."""
    t = time.time()
    while (k := (time.time() - t) / .15) < 1: bip('mouse', x + way[0] * (1 - k), y + way[1] * (1 - k)); time.sleep(.004)
    bip('mouse', x, y)
def came(seconds):
    """En combien de temps il sort, None s'il reste caché."""
    return next((round(f['t'], 2) for f in bip('follow', seconds) if not f['cache']), None)
def behind(corner='bas-droite', edge='droite'): bip.far(); bip('back'); bip.settled(); hide(corner, edge); until(lambda: not bip('follow', .05)[-1]['oeil'], 8); b = info(); return b['x'], b['y'] + 22

story('la souris l’appelle, caché')
for corner, edge in (('bas-droite', 'droite'), ('bas-gauche', 'gauche'), ('bas-droite', 'bas'), ('haut-gauche', 'haut')):
    x, y = behind(corner, edge); arrive(*{'droite': (X1 - 1, y), 'gauche': (X0, y, (600, 0)), 'bas': (x, Y0 + 1, (0, 500)), 'haut': (x, Y1 - 1, (0, -500))}[edge])
    t = came(2); check(f'lancée contre le bord {edge} : il sort', t is not None and t <= .5, t or ((x, y), info(), bip('follow', .02)[-1]))
x, y = behind(); arrive(info()['corps'][0] - 3, y); t = came(2); check('arrêtée juste à côté de lui : il sort', t is not None and t <= .5, t)
x, y = behind(); arrive(X1 - 6, y); t = time.time(); t = until(lambda: bip('mouse', X1 - 6, y + 15 * math.sin(30 * (time.time() - t))) and not bip('follow', .02)[-1]['cache'], 2, 0); check('la main bouge encore : il sort', t)
x, y = behind(); arrive(X1 - 6, y + 300, (0, 1)); arrive(X1 - 6, y - 300, (0, 600)); bip.far(); check('elle ne fait que passer : il reste caché', came(1) is None)
x, y = behind(); bip('mouse', X1 - 1, y + 300); bip('press', 1); bip('follow', .1); arrive(X1 - 1, y, (0, 300)); t = came(1); bip('press', 0); check('une barre de défilement tirée, puis lâchée : il reste caché', t is None and came(1) is None)
bip.far(); bip('follow', .2); arrive(X1 - 1, y); check('repartie puis revenue : il sort', came(2) is not None)
bip('mouse', X1 - 1, y); hide('bas-droite', 'droite'); check('déjà là quand il se cache : il le reste', came(2.5) is None); bip.far(); bip('back'); bip.settled(); hide('bas-droite', 'droite')

story('une demande pendant qu’il est caché'); until(lambda: not bip('follow', .05)[-1]['oeil'], 8); bip('follow', .5); p = ask(1); T = bip('follow', 3)
B = [(f['t'], f['b'][sid(1)], sid(1) in f['on']) for f in T if sid(1) in f['b']]
last = max((b[0] for a, b in zip(B, B[1:]) if abs(a[1][0] - b[1][0]) + abs(a[1][1] - b[1][1]) > 2), default=0); lit = next((t for t, _, o in B if o), None)
check('il sort regarder, la carte glisse avec lui', last > 0 and T[-1]['oeil']); check('boutons éteints 0,6 s après le dernier mouvement', lit is not None and lit - last >= .55, f'{(lit or 0) - last:.2f} s')
check('la carte est entière à l’écran', bool(bip.card(sid(1))) and inside(bip('follow', 1.5))); bip.ready(sid(1)); T = bip('follow', 6); check('et immobile pendant l’attente', moved(T) < .5 and T[-1]['oeil'])
check('clic sur « Refuser »', bip('click', 'deny', sid(1)) == 'ok'); check('réponse reçue', 'deny' in p.stdout.read()); bip.far(); bip('back'); bip('follow', 1.5)

story('vidéo en plein écran'); bip('video', 1); T = bip('follow', 1.5); b = info(); check('Bip et ses bulles disparaissent', T[-1]['alpha'] == 0); check('plus aucun clic pour lui', not b['souris_prise'])
bip('mouse', b['x'], b['y'] + 30); time.sleep(2.5); check('même la souris dessus', not info()['souris_prise']); bip.far()
hook(0, 'Stop', last_assistant_message='Fini.'); time.sleep(1); b = info(); check('une session finit : rien ne s’affiche', b['alpha'] == 0 and not b['pastille'])
p = ask(2); check('Claude attend : une pastille', bool(until(lambda: info()['pastille'], 4))); f = bip('markframe'); check('et seulement elle', info()['alpha'] == 0); check('au bord, loin des boutons du lecteur', (f[0] < 40 or X1 - f[0] - f[2] < 40) and f[1] > 120, f)
check('clic sur la pastille', bip('clickmark') == 'ok'); r = bip.card(sid(2), 4); check('la carte arrive, boutons en attente', bool(r) and not r['allow_on']); bip.far(); bip.ready(sid(2)); b = info(); check('carte visible, pastille partie', b['alpha'] > .9 and not b['pastille'])
bip('follow', 3); check('elle reste tant qu’elle attend', info()['alpha'] > .9); check('clic sur « Refuser »', bip('click', 'deny', sid(2)) == 'ok'); check('réponse reçue', 'deny' in p.stdout.read()); bip.far(); check('répondu : il repart', until(lambda: info()['alpha'] == 0, 4))
p = ask(2); until(lambda: info()['pastille'], 4); bip('clickmark'); bip.card(sid(2), 4); bip.far(); bip('follow', .8); check('carte rangée avec « – »', bip('click', 'fold', sid(2)) == 'ok'); bip.far(); check('il repart, la pastille revient', until(lambda: info()['alpha'] == 0 and info()['pastille'], 5))
bip('unseen', 1); time.sleep(.3); bip('unseen', 0); time.sleep(.5); check('écran verrouillé puis rendu : toujours parti', info()['alpha'] == 0)
bip('video', 0); check('vidéo finie : il revient', until(lambda: info()['alpha'] > .95 and not info()['pastille'], 4)); check('ses bulles aussi', len(bip('rows')['ordre']) == 3)
p.kill(); hook(2, 'SessionEnd'); until(lambda: not bip.row(sid(2)), 5)

story('vidéo alors qu’il est déjà caché'); hide('bas-droite', 'droite'); bip('follow', 3); bip('video', 1); check('il disparaît', until(lambda: info()['alpha'] == 0, 3)); T = bip('follow', 8); check('rien ne reparaît pendant 8 s', max(f['alpha'] for f in T) == 0)
bip('video', 0); check('il revient à sa cachette', until(lambda: info()['alpha'] > .95 and info()['cache'], 4)); ins, outs, T = peeks(14); check('et ses coups d’œil reprennent', bool(ins or outs))

story('en balade, appelé tout en haut de l’écran'); WANDER = "Se balade sur l'écran"; bip('back'); bip('follow', 1)
for i in range(2): hook(i, 'Stop', last_assistant_message='Fini.')
until(lambda: not bip('rows')['mot'], 12); bip('switch', WANDER); bip('mouse', X1 - 3, Y1 - 2); bip('tile', 0); bip('track', 15, 1); T = bip('follow', .5)
check('ses bulles ont leur place au-dessus de sa tête', Y1 - T[-1]['y'] < 250 and over(T[-1], by=0) and apart(T[-1]) and inside(T), f'{Y1 - T[-1]["y"]:.0f} pt sous le haut'); p = ask(1)
check('une carte aussi, entière à côté de lui', bool(bip.card(sid(1))) and inside(bip('follow', 1)[-10:])); bip.ready(sid(1)); check('clic sur « Refuser »', bip('click', 'deny', sid(1)) == 'ok' and 'deny' in p.stdout.read()); bip.far(); bip('switch', WANDER)
for i in range(2): hook(i, 'SessionEnd')
until(lambda: not bip('rows')['ordre'], 5)

story('souris immobile à côté de lui'); x, y = behind(); bip('mouse', info()['corps'][0] - 28, y); T = bip('follow', 9)
check('il jette un œil sous elle et rentre : elle ne l’appelait pas', any(f['oeil'] for f in T) and all(f['cache'] for f in T))
finish(bip)
