"""Les écrans changent (un câble, un adaptateur USB) : son espace à lui est refait, et sa fenêtre aussi, toujours à l'écran."""
from lib import *

home(); bip = Bip(); bip.settled(); bip.far()
space = lambda: bip('espace')

story('avant')
a = space(); w0 = bip('fenetre')
if not check('il vit dans son espace à lui', a['dedans'] and a['id'] != '', a):
    finish(bip)
check('à l’écran', a['a_l_ecran'], a); check('jamais refait', a['refait'] == 0, a)

story('un câble change : plusieurs changements de suite')
bip('ecrans', 3); time.sleep(.3)
check('rien tant que les écrans bougent encore', space()['refait'] == 0, space())
b = until(lambda: (lambda s: s if s['refait'] > 0 else None)(space()), 3)
check('puis refait une fois', b['refait'] == 1, b); check('un autre espace', b['id'] != a['id'], (a['id'], b['id']))
check('sa fenêtre y est passée', b['dedans'], b)
check('et reste à l’écran', bool(until(lambda: space()['a_l_ecran'], 2)), space())
w1 = bip('fenetre')
check('une fenêtre neuve, à la même place', w1['numero'] != w0['numero'] and w1['cadre'] == w0['cadre'] and w1['lui'], (w0, w1))
time.sleep(1.5); check('une seule fois pour toute la série', space()['refait'] == 1, space())

story('sur l’écran verrouillé aussi')
bip('switch', "Sur l'écran verrouillé"); bip('pageclose'); bip('lock', 'verrou', 1)
v = until(lambda: (lambda i: i if i['a_l_ecran'] and i.get('visible') else None)(bip('locked')), 3)
check('il y est', bool(v), bip('locked')); c = space()
bip('ecrans', 1); d = until(lambda: (lambda s: s if s['verrou_refait'] > 0 else None)(space()), 3)
check('son espace refait lui aussi', d['verrou_refait'] == 1 and d['verrou_id'] != c['verrou_id'], (c, d))
check('et lui toujours là', bool(bip('locked').get('visible')), bip('locked'))
bip('lock', 'verrou', 0)
finish(bip)
