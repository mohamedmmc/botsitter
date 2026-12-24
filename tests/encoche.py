"""Dans l’encoche : il y va par le menu, les réglages, la main ou un clic, en revient de même, et s’en souvient."""
from lib import *

def land(): return until(lambda: (lambda n: n if n['en_route'] == 'non' else None)(N()), 4)
home(); bip = Bip(ENCOCHE='1'); X0, Y0, X1, Y1 = bip.settled(); info = lambda: bip('bot'); N = lambda: bip('notch')
MID = (X0 + X1) / 2; TOP = info()['haut']; DOOR = (MID, TOP - 16)
def at(fx, fy): return X0 + (X1 - X0) * fx, Y0 + (Y1 - Y0) * fy
def inside(): n, i = N(), info(); return n['dedans'] and i['corps'][0] >= MID + 92 and i['corps'][1] >= TOP - 32 and i['corps'][3] <= TOP
def tiles(): return bip('tiles')

story('par le menu'); bip.far(); corner = info()['coin']
check('la case « Encoche », après « Viens ici »', tiles()[:2] == ['Viens ici', 'Encoche'] and len(tiles()) == 3, tiles())
bip('tile', 1); T = bip('voyage', 1.6); n = N(); beam = [f for f in T if f[1]]
check('il y est', inside(), info()['corps']); check('en moins d’une seconde', beam and beam[-1][0] - beam[0][0] < 1.05, f'{beam[-1][0] - beam[0][0] if beam else 0:.2f} s')
check('jamais un moment sans lui : ou lui, ou son image', all(f[4] > 0 or f[5] for f in beam))
check('l’oreille est ouverte, au-dessus de la barre des menus', n['oreille_pt'] > 30 and n['niveau'] > 24, n)
check('sa case le ramène', tiles()[1] == 'Son coin', tiles()); check('ses bulles rangées', not n['bulles'])
bip('tile', 1); T = bip('voyage', 1.6); check('de retour dans son coin, à sa taille', not N()['dedans'] and info()['coin'] == corner and N()['taille'] == 1 and not N()['oreille'], info()['coin'])
check('jamais un moment sans lui', all(f[4] > 0 or f[5] for f in T if f[1]))

story('à la main')
T = bip('drag', *DOOR, 3, 'garder'); check('de plus en plus petit, jamais d’un coup', T[-1][1] < .5 and all(b[1] <= a[1] + .001 and a[1] - b[1] < .2 for a, b in zip(T, T[1:])), f'{T[-1][1]:.2f}')
check('l’encoche s’ouvre avant qu’il arrive', T[-1][2] > 0 and any(f[2] > 0 for f in T[:-1]) and not T[0][2]); bip('drop'); land(); check('lâché : il est dedans', inside() and N()['chez_lui'], info()['corps'])
T = bip('drag', *at(.2, .3), .8); bip('track', 1.2); n = N(); check('tiré dehors : sa taille, et le coin le plus proche', not n['dedans'] and n['taille'] == 1 and info()['coin'] == 'en bas à gauche', [info()['coin'], n['taille']])
check('l’encoche s’est refermée', not n['oreille'] and not n['chez_lui']); check('tenu là où on l’a pris', T[-1][3] < 60, f'{T[-1][3]:.0f} pt')
bip('drag', *at(.5, .6), .5); bip('track', 1.2); check('lâché au milieu de l’écran : un coin, pas l’encoche', not N()['dedans'] and info()['coin'])

story('d’un clic, quand il te court après')
bip('mouse', *at(.52, .88)); bip('tile', 0); bip('track', 4, 1); r = bip('pet'); land(); check('en haut, au milieu : dans l’encoche', r == 'ok' and inside(), info()['corps'])
bip('mouse', *at(.4, .4)); bip('tile', 0); bip('track', 4, 1); i, n = info(), N(); check('appelé de l’encoche : il vient, à sa taille', not n['dedans'] and n['taille'] == 1 and math.hypot(i['x'] - at(.4, .4)[0], i['y'] + 88 - at(.4, .4)[1]) < 6, n['taille'])
bip.far(); back = until(inside, 14); check('laissé là, il y rentre', back)
bip('mouse', *at(.8, .85)); bip('tile', 0); bip('track', 4, 1); bip('pet'); bip('track', 1.2); check('en haut à droite : le coin, et c’est chez lui', not N()['dedans'] and not N()['chez_lui'] and info()['coin'] == 'en haut à droite', info()['coin'])

story('par les réglages'); bip('spot', 4); land(); check('l’encoche de l’écran en petit', inside() and N()['chez_lui']); bip('spot', 0); land(); bip('track', .6)
check('un coin : il y retourne', not N()['dedans'] and info()['coin'] is not None, info()['coin'])

story('dedans'); bip('tile', 1); land(); bip.far(); spot = info()['x'], info()['y']
hook(1, 'UserPromptSubmit', prompt='a'); until(lambda: bip.row(sid(1)), 5); check('Claude travaille : il reste là, bulles rangées', bool(until(lambda: not N()['bulles'], 4)) and inside() and N()['ouverte'] == 'non')
hook(1, 'SessionEnd', reason='other'); bip('full', 'x'); bip('video', 1); check('une vidéo en plein écran : il s’efface', bool(until(lambda: info()['alpha'] == 0, 4))); bip('video', 0); bip('full', 0); check('puis revient', bool(until(lambda: info()['alpha'] > .95, 4)) and inside())
bip('reduce', 1); bip('tile', 1); bip('track', .4); check('« Réduire les animations » : il change de place d’un coup', not N()['dedans'] and N()['en_route'] == 'non'); bip('tile', 1); bip('track', .4); check('et revient de même', inside()); bip('reduce', 0)

story('sans couvrir les menus'); side = lambda: (N()['cote'], N()['derriere']); row = lambda i: bip('cote', i)
def left(): n, i = N(), info(); return n['dedans'] and not n['derriere'] and i['corps'][2] <= MID - 92 and i['corps'][1] >= TOP - 32 and i['corps'][3] <= TOP
def barre(*room): bip.far(); bip('barre', *room); return until(lambda: N()['en_route'] == 'non' and not N()['change'], 3)
check('rien à couvrir : à droite', inside() and side() == ('droite', False), side()); bip('barre', 10, 200); T = bip('follow', 1)
check('des icônes à droite : il passe à gauche', left() and N()['oreille'] <= MID + 2, [info()['corps'], N()['oreille']])
xs = [f['x'] for f in T]; check('par-derrière l’encoche, jamais devant l’écran au milieu d’elle : il avance toujours du même côté ou attend', all(b <= a + 4 for a, b in zip(xs, xs[1:])), [round(x) for x in xs[::6]])
barre(10, 12); until(lambda: N()['derriere'], 3); n = N(); check('des menus aussi à gauche : il se glisse derrière', n['derriere'] and n['alpha'] == 0 and not n['oreille'], n['derriere']); check('toujours chez lui', n['dedans'] and n['chez_lui'])
bip('mouse', MID, TOP - 10); check('la souris sur l’encoche l’ouvre quand même', bool(until(lambda: N()['ouverte'] != 'non', 2))); bip.far(); until(lambda: N()['ouverte'] == 'non', 3)
bip('tile', 1); bip('voyage', 1.4); check('son coin, de derrière l’encoche', not N()['dedans'] and N()['alpha'] == 1 and info()['coin']); bip('tile', 1); bip('voyage', 1.4); check('et il y retourne : derrière, les menus y sont toujours', until(lambda: N()['derriere'], 3), side())
barre('cachée'); check('plein écran, pas de barre : il ne bouge pas', N()['derriere']); barre(10, -1); check('la gauche inconnue (sans l’autorisation) : à gauche, plutôt que sur des icônes', until(left, 3), side())
barre(300, -1); check('la droite de nouveau libre : il y revient', until(lambda: inside() and side() == ('droite', False), 3), info()['corps'])
bip('mouse', MID + 110, TOP - 45); bip('barre', 10, 200); time.sleep(.8); check('sous ta souris, il ne change pas de côté', side()[0] == 'droite'); bip.far(); check('il le fait une fois la souris partie', until(left, 3), side())
row(2); check('réglages, à droite : il y va, menus ou pas', until(inside, 3), side()); row(1); check('à gauche', until(left, 3), side()); a = bip('barre', 300, 300); time.sleep(.6); check('choisi à la main : il ne regarde plus la barre', bip('barre', 300, 300) == a and left()); row(0); check('automatique : de nouveau à droite', until(inside, 3), side())

story('cache-cache derrière la caméra'); barre(300, 300); x0 = info()['x']; EDGE = MID - 92.5        # (le bord gauche de l'encoche)
def hide_and_seek(s=4):
    until(lambda: (lambda i: i['act'] in ('idle', 'look', 'think') and not i['emotion'])(info()), 40)       # (il s'étire, fait la sieste ou boit son café tout seul : il n'y joue pas)
    bip('cachecache'); T, t0 = [], time.time()
    while time.time() - t0 < s: n = N(); T.append((round(time.time() - t0, 2), n['cachecache'], n['cote_oreille'], info()['x'], info()['act'], n['oreille']))
    return T
T = hide_and_seek(); seen = list(dict.fromkeys(v[1] for v in T if v[1]))
check('il file derrière la caméra, sort de l’autre côté, puis revient chez lui', seen == ['hide', 'cross', 'peek', 'back', 'home', 'out'], seen)
peek = [v for v in T if v[1] == 'peek' and v[0] - next(w[0] for w in T if w[1] == 'peek') > .35]
check('à gauche, à moitié sorti, dans le noir', bool(peek) and all(v[2] == 'gauche' and abs(v[3] - EDGE) < 8 and v[5] > 0 for v in peek), [(v[2], round(v[3] - EDGE), v[5]) for v in peek[:3]])
check('surpris, puis il te fait coucou', any(v[4] == 'wave' for v in peek), sorted(set(v[4] for v in peek)))
left_open = [v[0] for v in T if v[2] == 'gauche' and v[5] > 0]; check('l’autre côté couvert moins de 2 s', bool(left_open) and left_open[-1] - left_open[0] < 2, left_open[-1:] and left_open[-1] - left_open[0])
check('de retour à sa place, son oreille à droite', not T[-1][1] and abs(T[-1][3] - x0) < 1 and T[-1][2] == 'droite' and T[-1][5] > 0, T[-1])
xs = [v[3] for v in T]; check('jamais plus loin que derrière la caméra : il ne traverse pas devant', all(not (EDGE + 36 < x < EDGE + 149) for x in xs), [round(min(xs) - EDGE), round(max(xs) - EDGE)])
barre(300, 10); T = hide_and_seek(1); check('des menus de l’autre côté : pas de cache-cache', not any(v[1] for v in T))
barre(300, 300); bip('mouse', MID + 110, TOP - 45); T = hide_and_seek(1); check('ta souris tout près : pas non plus', not any(v[1] for v in T)); bip.far()
bip('reduce', 1); T = hide_and_seek(1); check('« Réduire les animations » : jamais', not any(v[1] for v in T)); bip('reduce', 0)
bip('cachecache'); until(lambda: N()['cachecache'] == 'peek', 2); bip('mouse', MID, TOP - 10)
check('l’encoche ouverte en pleine cache-cache : elle s’ouvre, il est rentré', bool(until(lambda: N()['ouverte'] != 'non', 2)) and not N()['cachecache'] and N()['cote_oreille'] == 'droite')
bip.far(); until(lambda: N()['ouverte'] == 'non', 3); check('refermée : à sa place', bool(until(lambda: abs(info()['x'] - x0) < 1, 2)) and N()['oreille'] > 0, info()['x'] - x0)

story('se balader'); bip('switch', "Se balade sur l'écran"); land(); check('cochée de là-haut : il en sort', not N()['dedans'] and N()['taille'] == 1); bip('switch', "Se balade sur l'écran"); bip('track', .6)
check('hors de l’encoche, sa fenêtre reprend sa hauteur', N()['niveau'] < 24, N()['niveau']); bip.close()

story('au lancement suivant'); bip = Bip(ENCOCHE='dedans'); bip.settled(); check('il est déjà dans l’encoche', inside() and N()['oreille'], info()['corps']); bip.close()
bip = Bip(DEDANS='1'); bip.settled(); n = N(); check('sans écran à encoche : dans son coin, à sa taille', not n['dedans'] and n['taille'] == 1 and not n['oreille'] and info()['coin'], info()['coin'])
check('pas de case « Encoche »', len(tiles()) == 2, tiles()); bip('corner', 'bas-droite'); bip('track', 1); bip('drag', *at(.3, .3), .5); bip('track', 1.2); check('on l’y déplace : l’encoche reste chez lui pour quand elle revient', N()['chez_lui'], info()['coin'])
check('ni de réglage pour son côté', bip('cote', 0) == 'absente'); bip.close()

story('sur l’île des MacBook Pro de fin 2026'); bip = Bip(ENCOCHE='ile', DEDANS='1'); bip.settled(); n = N()
check('pas une encoche : dans son coin, pas de case', not n['dedans'] and info()['coin'] and len(tiles()) == 2 and bip('cote', 0) == 'absente', tiles()); check('mais on sait ce que c’est', n['ecran'] == 'island 58 × 31', n['ecran'])
bip('opened'); bip('pill', 4, 'Signaler un problème…'); o = bip('opened'); check('et « Signaler un problème » le dit', 'island%2058' in o[0], o)
finish(bip)
