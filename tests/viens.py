"""« Viens ici » : Bip court après la souris, reste à ses pieds, file au premier clic, où qu’il soit, dans le coin le plus proche, rentre sans clic."""
from lib import *

home(); bip = Bip(); X0, Y0, X1, Y1 = bip.settled(); info = lambda: bip('bot')
def at(fx, fy): return X0 + (X1 - X0) * fx, Y0 + (Y1 - Y0) * fy         # un point de l'écran, en fractions
def here(): i = info(); return i['x'], i['y']
def gap(a, b): return math.hypot(a[0] - b[0], a[1] - b[1])
def under(p): return gap(here(), (p[0], p[1] - 88)) < 5                 # 88 pt : sa tête juste sous la pointe de la souris
def call(p): bip('mouse', *p); bip('tile', 0); return bip('track', 6, 1)
def arrival(T): return max([b[0] for a, b in zip(T, T[1:]) if distance(a, b) > .3], default=99)
def travel(T): return max(distance(T[0], f) for f in T)

story('il court après la souris'); p = at(.85, .8); start = here(); T = call(p)
check('il arrive sous la souris', under(p), f'{gap(start, here()):.0f} pt plus loin'); pace = travel(T) / arrival(T) / max(1050, (X1 - X0) * .7); check('vite, mais on le voit courir', .6 < pace < 1.1, f'{travel(T):.0f} pt en {arrival(T):.2f} s')
check('il dit qu’on peut cliquer', info()['parole'].startswith('Clique, et'), info()['parole'])
bip('mouse', p[0] - 40, p[1] - 50); check('la souris vient vers lui : il ne fuit pas', travel(bip('track', .6)) < 1)
p = at(.3, .5); bip('mouse', *p); check('elle repart : il la suit', bool(until(lambda: under(p), 3)))

story('un clic sur lui : dans le coin le plus proche')
for name, p in (('en haut à droite', at(.75, .85)), ('en bas à gauche', at(.25, .3)), ('en haut à gauche', at(.25, .85)), ('en bas à droite', at(.75, .3))):
    call(p); ok = under(p); r = bip('pet'); T = bip('track', 1.2); check(name, ok and r == 'ok' and info()['coin'] == name, f'{r}, {info()["coin"]}')
    check('d’un bond', arrival(T) < .9 and max(f[3] for f in T) > 2, f'{arrival(T):.2f} s, {max(f[3] for f in T):.0f} pt de haut')
    bip('mouse', *at(.5, .5)); check('la poursuite est finie', travel(bip('track', .6)) < 1)
call(at(.5, .5)); check('l’astuce n’est plus répétée', not info()['parole'].startswith('Clique, et'), info()['parole']); bip('pet'); bip('track', 1); bip('mouse', *at(.5, .9))

story('un clic ailleurs : pareil')
for name, p in (('en haut à gauche', at(.3, .8)), ('en bas à droite', at(.7, .35))):
    call(p); ok = under(p); bip('clickat', p[0] + 45, p[1] + 10); T = bip('track', 1.2); check(name, ok and info()['coin'] == name and arrival(T) < .9, f'{info()["coin"]}, {arrival(T):.2f} s')
bip('mouse', *at(.1, .9)); bip('tile', 0); bip('track', .5); bip('clickat', *at(.1, .9)); T = bip('track', 1.2); check('en pleine course aussi', travel(bip('track', .5)) < 1 and info()['act'] != 'walk', info()['coin'])
bip('corner', 'bas-droite'); bip('track', 1)

story('sans clic, il rentre'); den = here(); corner = info()['coin']; call(at(.5, .5)); t = time.time()
back = until(lambda: gap(here(), den) < 2, 13); s = time.time() - t
check('dans son coin à lui', back and info()['coin'] == corner, corner); check('au bout de huit secondes', 5.5 < s < 11, f'{s:.1f} s')

story('pendant que Claude travaille'); call(at(.5, .5)); hook(1, 'UserPromptSubmit', prompt='a'); until(lambda: bip.row(sid(1)), 5)
check('il ne s’assoit pas au milieu de l’écran', info()['act'] != 'code', info()['act']); p = at(.3, .7); bip('mouse', *p); check('il suit toujours', bool(until(lambda: under(p), 3)))
bip('pet'); check('au clic, il file travailler dans son coin', bool(until(lambda: info()['act'] == 'code', 5)) and info()['coin'] == 'en haut à gauche', info()['coin'])

story('une carte attend ta réponse'); q = ask(1); bip.card(sid(1)); p = at(.5, .5); call(p); spot = here(); check('appelé, il apporte la carte', under(p) and bool(bip.card(sid(1))))
bip('mouse', *at(.9, .2)); check('et reste là tant que tu n’as pas répondu', travel(bip('track', 9)) < 1, info()['act'])
r = bip('click', 'allow', sid(1)); check('clic sur « Autoriser »', r == 'ok' and 'allow' in q.stdout.read(), r)
check('répondu : il file dans un coin', bool(until(lambda: gap(here(), spot) > 100, 2)) and travel(bip('track', 1.5)) >= 0 and travel(bip('track', .5)) < 1, info()['coin'])

story('ses bulles, pendant qu’il est à tes pieds')
for i in (2, 3): hook(i, 'UserPromptSubmit', prompt='a')
until(lambda: len(bip('rows')['ordre']) == 3, 5); p = at(.5, .5); call(p); B = bip('follow', .6)[-1]['b']
check('en arc au-dessus de ta souris, aucune dessous : ton clic n’ouvre pas une session', under(p) and bip('rows')['arc'] and len(B) == 3 and all(b[1] > p[1] + 2 for b in B.values()) and not bip('rows')['mot'], [round(b[1] - p[1]) for b in B.values()])
q = ask(2); check('une carte s’ouvre à côté de lui', bool(bip.card(sid(2)))); B = bip('follow', .6)[-1]['b']; check('les autres restent au-dessus de ta souris', under(p) and all(b[1] > p[1] + 2 for k, b in B.items() if k != sid(2)))
x0, y0, x1, y1 = B[sid(2)]; bip('mouse', x0 + 6, y1 - 6); bip('track', .4); check('la souris dans un coin de la carte : elle est sur la carte, il reste là', under(p) and info()['act'] != 'walk', info()['act'])
bip.ready(sid(2)); check('clic sur « Refuser »', bip('click', 'deny', sid(2)) == 'ok' and 'deny' in q.stdout.read()); bip('track', 2)
for i in (2, 3): hook(i, 'SessionEnd', reason='other')

story('autre chose demandé en route'); hook(1, 'SessionEnd', reason='other'); until(lambda: not bip('rows')['ordre'], 5)
den = here(); call(at(.5, .5)); bip('pill', 0, 'Danse'); check('« Danse » : de retour dans son coin, il danse', bool(until(lambda: info()['act'] == 'dance' and gap(here(), den) < 2, 3)), info()['act'])

story('il se balade'); bip('switch', "Se balade sur l'écran"); p = at(.5, .6); call(p); check('appelé, il vient aussi', under(p))
spot = here(); r = bip('pet'); check('un clic : caressé sur place', r == 'ok' and travel(bip('track', .8)) < 1 and gap(here(), spot) < 1, r)
finish(bip)
