"""Le Dock est passé sur lui : une fois reparti, Bip a une fenêtre neuve. macOS 27 laissait la sienne coupée à la hauteur
du Dock, et seule une fenêtre neuve le rendait entier."""
from lib import *

home(); bip = Bip(); bip.settled(); bip.far()
win = lambda: bip('fenetre')
renewed = lambda n: until(lambda: (lambda w: w if w['refaite'] >= n else None)(win()), 4)

story('avant')
a = win()
x0, y0, x1, y1 = a['ecran']; ex = (a['cadre'][0] + a['cadre'][2]) / 2
if not check('sa fenêtre descend là où le Dock monte', a['cadre'][1] < y0 + 150, a):
    finish(bip)
check('à l’écran, avec lui dedans', a['a_l_ecran'] and a['lui'], a); check('jamais refaite', a['refaite'] == 0, a)

story('la souris touche le bas : le Dock monte')
bip('dock', 'bottom', 1)
bip('mouse', ex, y0 + 1); time.sleep(.3)
bip('mouse', ex, y0 + 60); time.sleep(2.2)
check('rien tant que la souris reste sur le Dock', win()['refaite'] == 0, win())
bip('press', 1); bip('mouse', ex, y0 + 400); time.sleep(2.2)
check('ni tant qu’un bouton est tenu', win()['refaite'] == 0, win())
bip('press', 0)
b = renewed(1)
check('le Dock reparti : une fenêtre neuve', b['refaite'] == 1 and b['numero'] != a['numero'], (a['numero'], b))
check('à la même place', b['cadre'] == a['cadre'], (a['cadre'], b['cadre']))
seen = until(lambda: (lambda w: w if w['a_l_ecran'] and w['pareilles'] == 1 else None)(win()), 2)
check('à l’écran, et l’ancienne n’y est plus', bool(seen), win())
check('dans son espace comme avant', b['dedans'] == a['dedans'], (a['dedans'], b['dedans']))
check('avec lui et ses bulles dedans', b['lui'], b)
o = bip('bot'); bip('mouse', o['x'], o['y'] + 30)
check('il prend toujours la souris', bool(until(lambda: bip('bot')['souris_prise'], 3)), bip('bot'))
bip.far(); time.sleep(2)
check('une seule fois', win()['refaite'] == 1, win())

story('un Dock qui ne se cache pas : rien')
bip('dock', 'bottom', 0)
bip('mouse', ex, y0 + 1); time.sleep(.3); bip.far(); time.sleep(2.5)
check('pas de fenêtre neuve', win()['refaite'] == 1, win())

story('le Dock sur un côté de l’écran, loin de lui')
c = win(); far_right = c['cadre'][2] < x1 - 150
if far_right or c['cadre'][0] > x0 + 150:
    side, edge = ('right', x1 - 1) if far_right else ('left', x0 + 1)
    bip('dock', side, 1)
    bip('mouse', ex, y0 + 1); time.sleep(.3); bip.far(); time.sleep(2.5)
    check('le bas de l’écran n’est plus le bord du Dock', win()['refaite'] == 1, win())
    bip('mouse', edge, (y0 + y1) / 2); time.sleep(.3); bip.far(); time.sleep(2.5)
    check(f'le Dock ({side}) n’a pas touché sa fenêtre : pas de fenêtre neuve', win()['refaite'] == 1, win())
else:
    print('(écran trop étroit : sa fenêtre touche les deux côtés)')
finish(bip)
