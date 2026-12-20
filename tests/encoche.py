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
T = bip('drag', *DOOR, .8, 'garder'); check('de plus en plus petit, jamais d’un coup', T[-1][1] < .5 and all(b[1] <= a[1] + .001 and a[1] - b[1] < .2 for a, b in zip(T, T[1:])), f'{T[-1][1]:.2f}')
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
hook(1, 'UserPromptSubmit', prompt='a'); until(lambda: bip.row(sid(1)), 5); check('Claude travaille : il reste là, bulles rangées', bool(until(lambda: not N()['bulles'], 4)) and inside())
bip('over'); check('la souris sur lui : elles sortent', bool(until(lambda: N()['bulles'], 3))); B = bip('follow', .4)[-1]['b'][sid(1)]; check('sous la barre des menus', B[3] <= TOP - 30, B); bip.far(); check('et se rangent', bool(until(lambda: not N()['bulles'], 4)))
q = ask(1); c = bip.card(sid(1)); p = bip('follow', .6)[-1]['b'][sid(1)]; check('une question : sa carte s’ouvre sous l’encoche', bool(c) and N()['bulles'] and p[3] <= TOP - 30 and p[0] >= X0 and p[2] <= X1 and abs(p[0] - spot[0]) < 420, p)
bip.ready(sid(1)); r = bip('click', 'allow', sid(1)); check('on y répond', r == 'ok' and 'allow' in q.stdout.read(), r); check('elle se range', bool(until(lambda: bip.far() and not N()['bulles'], 12)))
hook(1, 'SessionEnd', reason='other'); bip('full', 'x'); bip('video', 1); check('une vidéo en plein écran : il s’efface', bool(until(lambda: info()['alpha'] == 0, 4))); bip('video', 0); bip('full', 0); check('puis revient', bool(until(lambda: info()['alpha'] > .95, 4)) and inside())
bip('reduce', 1); bip('tile', 1); bip('track', .4); check('« Réduire les animations » : il change de place d’un coup', not N()['dedans'] and N()['en_route'] == 'non'); bip('tile', 1); bip('track', .4); check('et revient de même', inside()); bip('reduce', 0)

story('se balader'); bip('switch', "Se balade sur l'écran"); land(); check('cochée de là-haut : il en sort', not N()['dedans'] and N()['taille'] == 1); bip('switch', "Se balade sur l'écran"); bip('track', .6)
check('hors de l’encoche, sa fenêtre reprend sa hauteur', N()['niveau'] < 24, N()['niveau']); bip.close()

story('au lancement suivant'); bip = Bip(ENCOCHE='dedans'); bip.settled(); check('il est déjà dans l’encoche', inside() and N()['oreille'], info()['corps']); bip.close()
bip = Bip(DEDANS='1'); bip.settled(); n = N(); check('sans écran à encoche : dans son coin, à sa taille', not n['dedans'] and n['taille'] == 1 and not n['oreille'] and info()['coin'], info()['coin'])
check('pas de case « Encoche »', len(tiles()) == 2, tiles()); bip('corner', 'bas-droite'); bip('track', 1); bip('drag', *at(.3, .3), .5); bip('track', 1.2); check('on l’y déplace : l’encoche reste chez lui pour quand elle revient', N()['chez_lui'], info()['coin'])
finish(bip)
