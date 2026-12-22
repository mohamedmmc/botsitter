"""La croix d’une session finie : elle la fait disparaître, sans t’emmener dans Claude."""
from lib import *

home(); bip = Bip(); X0, Y0, X1, Y1 = bip.settled(); bip.far()
order, word, T = lambda: bip('rows')['ordre'], lambda: bip('rows')['mot'], lambda: bip('team')
LONG = 'Le panier garde maintenant ses articles après un rechargement, et les tests passent tous, y compris ceux du paiement.'
def work(i): hook(i, 'UserPromptSubmit', prompt='a')
def done(i, said='Fini.'): work(i); hook(i, 'Stop', last_assistant_message=said); return until(lambda: sid(i) in order(), 5)
def quiet(): bip.far(); return until(lambda: not word(), 12)          # plus rien d'ouvert, ce qui vient de finir l'a dit
def says(i):
    """La souris sur sa pastille : la ligne, ou le résumé, qui s'ouvre au-delà de l'arc."""
    bip('hover', sid(i)); return until(lambda: (lambda m: m if m.get('id') == sid(i) else None)(word()), 3) or {}
def inside(a, b): return len(a) == 4 and a[0] >= b[0] and a[1] >= b[1] and a[2] <= b[2] and a[3] <= b[3]
def holds(r, p, by=9): return r[0] - by <= p[0] <= r[2] + by and r[1] - by <= p[1] <= r[3] + by
def middle(r): return (r[0] + r[2]) / 2, (r[1] + r[3]) / 2

story('sa ligne'); work(1); done(2); done(3, LONG); work(4); hook(4, 'StopFailure', error='server_error', last_assistant_message='API Error: 500'); quiet()
m = says(1); check('au travail : pas de croix', m and not m['croix'], m.get('croix')); m = says(2); check('finie : une croix, au bout de sa ligne', m.get('mode') == 'capsule' and inside(m['croix'], m['place']) and m['place'][2] - m['croix'][2] < 14, m)
check('rien de coupé', m.get('titre', '').endswith('Fini.'), m.get('titre'))
bip('opened'); check('un clic dessus', bip('click', 'close', 'mot') == 'ok'); check('elle disparaît', bool(until(lambda: sid(2) not in order(), 3)), order()); check('Claude ne s’ouvre pas', bip('opened') == []); check('les autres restent', set(order()) == {sid(1), sid(3), sid(4)}, order())
check('sa ligne s’en va avec elle', bool(until(lambda: not word(), 3)), word()); bip.far(); time.sleep(.6); check('rien ne la ramène', sid(2) not in order())
work(2); check('au travail de nouveau : elle revient', bool(until(lambda: sid(2) in order(), 5))); hook(2, 'SessionEnd')

story('son résumé, une erreur'); quiet(); m = says(3); check('un long résumé : la croix en haut à droite', m.get('mode') == 'note' and inside(m['croix'], m['place']) and m['place'][3] - m['croix'][3] < 14 and m['place'][2] - m['croix'][2] < 14, m)
check('un clic à côté ouvre toujours la session', bip('click', 'card', 'mot') == 'ok' and len(bip('opened')) == 1 and bool(until(lambda: sid(3) not in order(), 3)))
quiet(); m = says(4); check('arrêtée sur une erreur : la croix aussi', bool(m.get('croix')) and bip('click', 'close', 'mot') == 'ok' and bool(until(lambda: sid(4) not in order(), 3)) and bip('opened') == [], m)

for corner, edge in (('bas-droite', 'droite'), ('bas-gauche', 'gauche')):
    story(f'en colonne, caché derrière le bord {edge}'); quiet(); done(5); quiet(); bip('corner', corner); bip('track', 1.2); p = ask(1); bip.card(sid(1)); bip('hide', edge)
    column = until(lambda: not bip('rows')['arc'] and bip('bot')['cache'], 6); bip('track', .8); at = middle(bip.row(sid(5))['place']); bip('hover', sid(5))
    r = until(lambda: (lambda r: r if r['mode'] == 'capsule' else None)(bip.row(sid(5))), 3) or bip.row(sid(5))
    check('sa ligne s’ouvre sous la souris, la croix pas sous elle', bool(column) and bool(r['croix']) and holds(r['place'], at, 0) and not holds(r['croix'], at), [column, at, r]); check('dans sa ligne', inside(r['croix'], r['place']), r)
    check('elle disparaît, sans ouvrir Claude ni toucher à la carte', bip('click', 'close', sid(5)) == 'ok' and bool(until(lambda: sid(5) not in order(), 3)) and bip('opened') == [] and bip.row(sid(1))['mode'] == 'card' and p.poll() is None)
    bip.far(); bip('back'); bip.ready(sid(1)); bip('click', 'deny', sid(1)); p.wait(10); hook(1, 'PostToolUse', tool_name='Bash'); quiet()
bip.close()

story('dans l’encoche ouverte'); home(keep_key=True); bip = Bip(ENCOCHE='dedans'); bip.settled(); bip.far(); work(1); done(2, LONG); done(3); time.sleep(6.5); i = bip('bot'); bip('mouse', i['x'], i['y'] + 12)
check('elle s’ouvre', bool(until(lambda: T()['ouverte'], 4)))
def pick(i): bip('teamhover', sid(i)); return until(lambda: T()['choisi'] == sid(i) and (lambda r: r if r and r['mode'] == 'note' and r['place'] else None)(bip.row(sid(i))), 3) or {}
r = pick(1); check('au travail : pas de croix', bool(r) and not r['croix'], r)
for i in (2, 3):
    r = pick(i); check('finie : la croix en haut à droite de son détail', inside(r.get('croix', []), r.get('place', [])) and r['place'][2] - r['croix'][2] < 14, r); bip('opened')
    check('elle disparaît, son personnage avec, l’encoche reste ouverte', bip('click', 'close', sid(i)) == 'ok' and bool(until(lambda: sid(i) not in T()['equipe'], 3)) and bip('opened') == [] and T()['ouverte'], T()['equipe'].keys())
check('l’autre est toujours là', list(T()['equipe']) == [sid(1)], T()['equipe'].keys())
finish(bip)
