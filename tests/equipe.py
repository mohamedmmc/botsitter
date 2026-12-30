"""L’encoche ouverte : un personnage par session, le détail de celle qu’on survole, et ses questions répondues là."""
from lib import *

home(); bip = Bip(ENCOCHE='dedans'); X0, Y0, X1, Y1 = bip.settled(); bip.far(); info = lambda: bip('bot'); T = lambda: bip('team'); MID = (X0 + X1) / 2
row = lambda i: bip.row(sid(i)) or {}
def inside(a, b): return a[0] >= b[0] - 1 and a[1] >= b[1] - 1 and a[2] <= b[2] + 1 and a[3] <= b[3] + 1
def who(): return {k.split('-')[1]: v['perso'] for k, v in T()['equipe'].items()}
def places(): return {k.split('-')[1]: v['place'] for k, v in T()['equipe'].items()}
def beside(): i = info(); return bip('mouse', i['x'], i['y'] + 12)
def knock(): beside(); return until(lambda: (lambda t: t if t['ouverte'] else None)(T()), 3)
def shut(t=3): return bool(until(lambda: not T()['ouverte'], t))
def leave(): bip.far(); return shut()
def chosen(i, t=2): return bool(until(lambda: T()['choisi'] == sid(i), t))
def work(i, tool='Edit', path='cart.js'): hook(i, 'UserPromptSubmit', prompt='a'); hook(i, 'PreToolUse', tool_name=tool, tool_input=dict(file_path='/x/' + path, command='true'))

def film(seconds=1):
    until(lambda: bip('noir')[1], 5, .005); end = time.time() + seconds; r = []
    while time.time() < end: r.append(bip('noir')); time.sleep(.01)
    return r

story('sans session'); bip('limits', 'Current session: 42% used · resets 3pm (Europe/Paris)\nCurrent week (all models): 78% used\nCurrent week (Fable): 12% used')
bip('mouse', MID, Y0 + 300); time.sleep(.5); check('la souris ailleurs : fermée', not T()['ouverte'])
t = knock(); check('la souris sur lui : elle s’ouvre', bool(t) and t['toute'] and t['fenetre']); check('lui seul, qui se repose', [(v['perso'], v['scene']) for v in t['equipe'].values()] == [('bip', 'rest')], t['equipe'])
check('et tes limites', [j[:2] for j in t['jauges']] == [['5 h', '42'], ['Semaine', '78'], ['Fable', '12']], t['jauges']); check('au milieu de l’encoche, collée en haut', abs((t['cadre'][0] + t['cadre'][2]) / 2 - MID) <= 1 and t['cadre'][3] == info()['haut'], t['cadre'])
ME = lambda: T()['equipe'].get('', {}); roam = lambda: ME().get('roam')
check('il te regarde (réveillé d’abord, s’il dormait : la nuit, il dort), puis s’assoit', roam() in ('standing', 'asleep', 'waking') and bool(until(lambda: roam() == 'sitting', 5)), ME())
check('un clic : il te salue', bip('teamclick', 'seul') == 'ok' and bool(until(lambda: roam() == 'waving', 2)) and bool(until(lambda: roam() != 'waving', 4)), ME())
check('la souris partie : elle se referme', leave()); check('puis sa fenêtre s’en va', bool(until(lambda: not T()['fenetre'], 2)))
bip('mouse', MID, info()['haut'] - 10); check('sur l’encoche même, elle s’ouvre aussi', bool(until(lambda: T()['ouverte'], 2))); leave()

story('seul : sa sieste, puis il te suit'); bip.far(); time.sleep(.3)
DODO = bip('tiles').index('Dodo'); bip('tile', DODO); check('il s’endort dans son oreille', bool(until(lambda: info()['act'] == 'sleep', 3)), info()['act'])
time.sleep(2.7); t = knock()          # (plus de 2,5 s : hors de l'encoche, ta souris tout près l'aurait réveillé)
check('ta souris tout près : elle s’ouvre sur lui endormi', bool(t) and t['equipe'].get('', {}).get('roam') == 'asleep', t and t['equipe'])
check('il se réveille là, en s’étirant', bool(until(lambda: roam() == 'waking', 2)) and bool(until(lambda: roam() == 'standing', 3)), ME())
check('et pour de bon, une fois refermée', info()['act'] != 'sleep', info()['act'])
F = T()['cadre']; X = F[0] + 70; bip('mouse', X, info()['haut'] - 70)
check('ta souris à l’autre bout : il y va', bool(until(lambda: roam() == 'walking', 2)), ME())
check('jusque sous elle', bool(until(lambda: roam() == 'standing', 6)) and abs(ME()['pieds'] - X) < 16, [ME(), X])
check('elle ne bouge plus : il s’assoit', bool(until(lambda: roam() == 'sitting', 3)), ME())
bip('mouse', F[2] - 40, info()['haut'] - 70); check('au loin : il court, puis marche', bool(until(lambda: roam() == 'walking', 2)) and bool(until(lambda: roam() == 'standing', 6)), ME())
check('jamais hors du noir', F[0] <= ME()['pieds'] <= F[2], [ME(), F])
leave(); bip('reduce', 1); t = knock(); p0 = ME().get('pieds'); bip('mouse', F[0] + 70, info()['haut'] - 70); time.sleep(1.2)
check('« Réduire les animations » : il reste à sa place, sur son sol', bool(t) and ME().get('roam') in ('standing', 'sitting') and ME().get('pieds') == p0 and F[0] < p0 < F[2], [ME(), F]); leave(); bip('reduce', 0)

story('un personnage par session'); work(1); work(2, 'Read', 'route.ts'); work(3); hook(3, 'Stop'); until(lambda: row(3), 5); time.sleep(6); t = knock(); W = who()
check('trois sessions, trois personnages', len(W) == 3 and len(set(W.values())) == 3, W); check('la première est la sienne', W.get('1') == 'bip', W); check('ce que chacune fait', sorted(v['scene'] for v in t['equipe'].values()) == ['done', 'work', 'work'], t['equipe'])
check('tous dans le noir, côte à côte', all(inside(p, t['cadre']) for p in places().values()) and all(a[2] <= b[0] + 1 for a, b in zip(*(lambda v: (v, v[1:]))(sorted(places().values())))), places())
P = places(); bip('teamhover', sid(2)); check('survolée : son détail dessous', chosen(2) and bool(until(lambda: 'route.ts' in row(2).get('corps', ''), 2)), row(2)); c = row(2).get('place')
check('dans le noir, sous les personnages', bool(c) and inside(c, T()['cadre']) and c[3] <= min(p[1] for p in P.values()) + 1, [c, T()['cadre']]); check('les autres restent là', places() == P and len(T()['equipe']) == 3)
check('elle seule bouge', [k for k, v in T()['equipe'].items() if v['joue']] == [sid(2)], T()['equipe'])
bip('opened'); check('un clic ouvre sa session', bip('teamclick', sid(2)) == 'ok' and len(bip('opened')) == 1)
hook(2, 'Stop'); hook(1, 'PreToolUse', tool_name='Edit', tool_input=dict(file_path='/x/b.js')); time.sleep(.5); check('rien ne change de place sous la souris', who() == W and places() == P and T()['choisi'] == sid(2))
work(4); until(lambda: len(T()['equipe']) == 4, 4); check('une quatrième arrive', len(set(who().values())) == 4, who()); check('les trois autres gardent leur rôle', all(who()[k] == v for k, v in W.items()), who())
work(5); work(6); check('quatre au plus, les autres comptées', bool(until(lambda: T()['plus'] == '+2', 4)) and len(T()['equipe']) == 4, T()['plus']); G, P = who(), places()
t0 = bip('noir')[2]; bip('teamclick', 'more'); f = film(.8); d = f[-1][2]; seen = next((v for v in f if v[2] > t0 + 5 and v[3] > 0), None)
check('« +2 » : le noir descend en douceur, puis le détail revient dessous', d > t0 + 100 and any(t0 + 5 < v[2] < d - 20 for v in f) and (not seen or seen[2] > d - 20), [t0, d, seen])
check('toutes sont là, et « – » pour revenir', bool(until(lambda: len(T()['equipe']) == 6 and T()['plus'] == '–', 2)), [who(), T()['plus']]); time.sleep(.3)
W, Q, F = who(), places(), T()['cadre']; NEW = [k for k in W if k not in G]; LOW = min(p[1] for p in P.values())
check('les quatre premières n’ont pas bougé', all(W[k] == v for k, v in G.items()) and all(Q[k] == v for k, v in P.items()), [P, Q]); check('les deux autres dessous, dans le noir', len(NEW) == 2 and all(Q[k][3] <= LOW + 1 and inside(Q[k], F) for k in NEW), [Q, F])
bip('teamhover', sid(NEW[0])); check('survolée : son détail, sous les deux rangs', chosen(NEW[0]) and bool(until(lambda: row(NEW[0]).get('place') and row(NEW[0])['place'][3] <= Q[NEW[0]][1] + 1 and inside(row(NEW[0])['place'], T()['cadre']), 2)), [row(NEW[0]), Q])
bip('opened'); check('un clic ouvre la sienne aussi', bip('teamclick', sid(NEW[0])) == 'ok' and len(bip('opened')) == 1)
bip('teamclick', 'more'); check('« – » : les quatre d’avant, « +2 »', bool(until(lambda: who() == G and T()['plus'] == '+2', 2)) and places() == P, [who(), T()['plus']])
bip('teamclick', 'more'); until(lambda: len(T()['equipe']) == 6, 2); leave(); check('refermée : quatre points et « +2 »', bool(until(lambda: len(bip('notch')['points']) == 4 and bip('notch')['points_en_plus'] == 2, 3)) and 50 < bip('notch')['oreille_pt'] <= 66, bip('notch'))
check('rouverte : de nouveau quatre', bool(knock()) and len(T()['equipe']) == 4 and T()['plus'] == '+2', [who(), T()['plus']]); leave()
hook(5, 'SessionEnd', reason='other'); hook(6, 'SessionEnd', reason='other'); until(lambda: len(bip('rows')['rangs']) == 4, 4); check('quatre sessions : plus de « +2 »', bool(knock()) and bool(until(lambda: T()['plus'] == '', 3)))
leave()

def yes(i, p): bip('hover', sid(i)); bip.ready(sid(i)); bip('click', 'allow', sid(i)); p.stdout.read(); leave()
N = lambda: bip('notch'); dots = lambda: N()['points']
story('fermée'); bip.far(); n = N(); seen = [e.split(' · ')[2] for e in (knock(), N()['equipe'])[1]]; leave()
check('un point par session, dans l’ordre de l’équipe', len(n['points']) == 4 and n['points'] == seen, [n['points'], seen]); check('à peine plus large', 44 < n['oreille_pt'] <= 58, n['oreille_pt'])
hook(3, 'UserPromptSubmit', prompt='a'); check('il change avec elle', until(lambda: dots().count('work') == 3, 3), dots()); hook(3, 'Stop'); check('et de nouveau', until(lambda: dots().count('work') == 2, 3), dots())

story('sans te couper'); bip('tape', 3); t0 = time.time(); p = ask(1); check('tu tapes : elle attend, son point au rouge', bool(until(lambda: 'wait' in dots(), 3)) and (time.sleep(1) or not T()['ouverte']) and N()['attend_une_pause'], N())
check('à ta première pause, elle s’ouvre', bool(until(lambda: T()['ouverte'], 5)) and 4 < time.time() - t0 < 6, f'{time.time() - t0:.1f} s'); bip('tape', 2); time.sleep(1); check('ouverte, elle ne se referme pas quand tu tapes', T()['ouverte']); yes(1, p); check('répondu : fermée, plus de rouge', until(lambda: 'wait' not in dots(), 3), dots())
hook(3, 'UserPromptSubmit', prompt='a'); hook(3, 'Stop'); check('une autre vient de finir : ses bulles sortent', bool(until(lambda: N()['bulles'], 3))); bip('tape', 60); t0 = time.time(); p = ask(1); check('mais pas la carte qui attend', bool(until(lambda: N()['attend_une_pause'] and not N()['bulles'], 1)) and not any(N()['bulles'] for _ in range(20)), N()['bulles'])
check('sans pause : dix secondes, pas plus', bool(until(lambda: T()['ouverte'], 14)) and 9 < time.time() - t0 < 12, f'{time.time() - t0:.1f} s'); bip('tape', -1e6); yes(1, p)
bip('devant', sid(2), 'peut-être'); p = ask(2); until(lambda: 'wait' in dots(), 3); time.sleep(2); check('la session est peut-être sous tes yeux : elle reste fermée', not T()['ouverte'] and N()['attend_une_pause']); check('la souris l’ouvre tout de suite', bool(knock())); check('et elle se referme derrière elle', leave())
bip('devant'); check('tu vas dans une autre app : elle s’ouvre', bool(until(lambda: T()['ouverte'], 2))); yes(2, p)

story('dans la bonne discussion'); says = lambda i: bip('rows')['mot'].get('id') == sid(i); on = lambda: N()['debout']; hand = lambda: info()['act'] == 'alert'
bip('devant', sid(2)); p = ask(2); check('sa question est déjà sous tes yeux : son point au rouge', bool(until(lambda: 'wait' in dots(), 3))); F = [(T()['ouverte'], on(), hand()) for _ in range(40) if not time.sleep(.05)]
check('et rien d’autre : ni ouverte, ni son personnage, ni la main levée', F == [(False, 'bip', False)] * len(F), sorted(set(F)))
bip('devant'); check('tu vas ailleurs : elle s’ouvre', bool(until(lambda: T()['ouverte'], 3)) and T()['choisi'] == sid(2)); check('la main levée', hand(), info()['act'])
bip('devant', sid(2)); check('tu y reviens : elle se referme', shut()); check('et lui revient', bool(until(lambda: on() == 'bip' and not hand(), 3)), [on(), info()['act']])
check('la souris l’ouvre sur elle', bool(knock()) and T()['choisi'] == sid(2) and bool(bip.card(sid(2)))); check('et elle se referme derrière elle', leave())
p2 = ask(1); check('une autre demande : elle s’ouvre, sur l’autre', bool(until(lambda: T()['ouverte'], 5)) and T()['choisi'] == sid(1), T()['choisi']); yes(1, p2)
hook(3, 'UserPromptSubmit', prompt='a'); hook(3, 'Stop'); check('une autre finit : elle le dit quand même, sans la carte', bool(until(lambda: N()['bulles'] and says(3), 3)) and row(2)['mode'] == 'orb', [bip('rows')['mot'].get('id'), row(2).get('mode')])
bip('devant'); until(lambda: T()['ouverte'], 5); yes(2, p); until(lambda: not N()['bulles'], 20)

story('le temps de lire'); told = lambda s: until(lambda: not N()['bulles'], s, .02)
hook(3, 'UserPromptSubmit', prompt='a'); hook(3, 'Stop'); until(lambda: N()['bulles'], 3); t0 = time.time(); told(20); check('ce qu’elle a fini reste une quinzaine de secondes', 14 < time.time() - t0 < 17, f'{time.time() - t0:.1f} s')
hook(3, 'UserPromptSubmit', prompt='a'); bip('devant', sid(3)); hook(3, 'Stop'); until(lambda: N()['bulles'], 3); t0 = time.time(); told(20); check('sous tes yeux : six, comme avant', 5 < time.time() - t0 < 8, f'{time.time() - t0:.1f} s'); bip('devant')
hook(3, 'UserPromptSubmit', prompt='a'); hook(3, 'Stop'); until(lambda: N()['bulles'], 3); time.sleep(8); bip('devant', sid(3)); t0 = time.time(); told(9); check('tu y vas : elle n’insiste pas', time.time() - t0 < 2, f'{time.time() - t0:.1f} s'); bip('devant')
p = ask(1); until(lambda: T()['ouverte'], 5); hook(3, 'UserPromptSubmit', prompt='a'); hook(3, 'Stop'); time.sleep(16); check('pendant une question, elle attend', T()['ouverte'] and T()['choisi'] == sid(1)); yes(1, p)
check('et le dit après ta réponse', bool(until(lambda: N()['bulles'] and says(3), 3)), bip('rows')['mot'].get('id')); t0 = time.time(); told(20); check('en entier', time.time() - t0 > 12, f'{time.time() - t0:.1f} s')

story('le relais'); R = who() if knock() else {}; leave(); on = lambda: N()['debout']; check('au repos, c’est lui', until(lambda: on() == 'bip' and N()['alpha'] == 1, 3), on())
bip('tape', 4); p = ask(2); check('une session demande : son personnage prend sa place', bool(until(lambda: on() == R['2'] != 'bip', 3)), [on(), R]); time.sleep(.6); n = N(); check('lui n’y est plus, l’encoche attend ta pause', n['alpha'] == 0 and n['ouverte'] == 'non' and n['oreille_pt'] > 30, n)
check('puis elle s’ouvre sur ce personnage', bool(until(lambda: T()['ouverte'], 6)) and T()['choisi'] == sid(2) and T()['equipe'][sid(2)]['perso'] == R['2'], T()); yes(2, p); check('répondu : il revient', until(lambda: on() == 'bip' and N()['alpha'] == 1, 3), on())
t0 = time.time(); p = ask(3); seen = until(lambda: on() == R['3'] and not T()['ouverte'], 2, .01); until(lambda: T()['ouverte'], 4, .01); check('sans taper : on a le temps de le voir, sans attendre', bool(seen) and .6 < time.time() - t0 < 2, f'{time.time() - t0:.2f} s'); yes(3, p); until(lambda: on() == 'bip', 3)
p = ask(1); until(lambda: T()['ouverte'], 4); check('la sienne : personne d’autre', on() == 'bip'); yes(1, p)
bip('tape', 8); p = ask(2); until(lambda: on() == R['2'], 3); hook(2, 'Stop'); check('répondu ailleurs : il revient, sans s’ouvrir', bool(until(lambda: on() == 'bip', 3)) and not T()['ouverte'], on()); p.kill(); bip('tape', -1e6)
bip('barre', 10, 12); until(lambda: on() == 'personne', 3); p = ask(2); check('derrière l’encoche : personne n’en sort, elle s’ouvre quand même', bool(until(lambda: T()['ouverte'], 4)) and on() == 'personne', on()); check('ses points, eux, restent', len(dots()) == 4 and N()['oreille_pt'] < 20, N()['oreille_pt']); yes(2, p); bip('barre', 300, -1); until(lambda: on() == 'bip', 3)
bip('reduce', 1); bip('tape', 3); p = ask(2); check('« Réduire les animations » : il est là d’un coup', bool(until(lambda: on() == R['2'], 2))); until(lambda: T()['ouverte'], 6); yes(2, p); bip('reduce', 0)

story('une question'); p = ask(1); f = film(); down = f[-1][2]; seen = next((v for v in f if v[3] > 0), None)
check('elle s’ouvre en douceur : le noir descend, puis sa carte paraît', any(v[2] < .6 * down for v in f) and bool(seen) and seen[2] > .85 * down, [round(x, 2) for x in (seen or [])[2:]] + [down])
t = until(lambda: (lambda t: t if t['ouverte'] else None)(T()), 5); check('elle s’ouvre d’elle-même', bool(t)); c = bip.card(sid(1)); time.sleep(.5); t = T()
check('sur celui qui t’attend, seul', not t['toute'] and [v['scene'] for v in t['equipe'].values()] == ['wait'] and t['choisi'] == sid(1), t); check('sa carte à côté de lui, dans le noir', inside(row(1)['place'], t['cadre']) and row(1)['place'][0] >= list(places().values())[0][2] - 8, [row(1)['place'], t['cadre']])
check('elle ne prend pas ta souris ailleurs', not t['prend']); time.sleep(1); check('elle reste tant que tu n’as pas répondu', T()['ouverte'])
f = T()['cadre']; bip('hover', sid(1)); time.sleep(.6); check('la souris sur sa carte : rien ne bouge', T()['cadre'] == f and not T()['toute'], [f, T()['cadre']])
bip('teamhover', sid(1)); check('la souris sur lui : les autres reviennent', bool(until(lambda: T()['toute'], 2)) and bool(until(lambda: len(T()['equipe']) == 4, 2)) and T()['choisi'] == sid(1))
bip('teamhover', sid(2)); check('on peut lire une autre session', chosen(2)); bip('teamhover', sid(1)); chosen(1); bip('hover', sid(1)); bip.ready(sid(1)); r = bip('click', 'allow', sid(1)); check('on y répond', r == 'ok' and 'allow' in p.stdout.read(), r); check('puis elle se referme', leave())
p = ask(2); until(lambda: T()['ouverte'], 5); bip.card(sid(2)); bip('hover', sid(2)); r = bip('click', 'fold', sid(2)); check('« – » la range', r == 'ok' and shut(), r); time.sleep(.8); check('et elle ne revient pas toute seule', not T()['ouverte'] and p.poll() is None)
bip.far(); time.sleep(.3); knock(); bip('teamhover', sid(2)); check('rouverte, sa carte est là', chosen(2) and bool(bip.card(sid(2)))); bip('hover', sid(2)); bip.ready(sid(2)); check('et on y répond', bip('click', 'allow', sid(2)) == 'ok' and 'allow' in p.stdout.read()); leave()

story('une réponse à écrire'); p = ask(3, 40, 'AskUserQuestion', questions=[dict(question='Quel nom ?', header='n', multiSelect=False, options=[dict(label='A', description=''), dict(label='B', description='')])])
until(lambda: T()['ouverte'], 5); bip.card(sid(3)); bip('hover', sid(3)); until(lambda: row(3).get('options_on'), 4); bip('click', 'other', sid(3)); check('le champ, dans le noir', bool(until(lambda: row(3).get('champ'), 3)) and inside(row(3)['champ'], T()['cadre']), row(3).get('champ'))
work(4, 'Read', 'z'); p2 = ask(4); time.sleep(1); bip.far(); time.sleep(1); check('une autre question ne prend pas sa place pendant que tu écris', T()['choisi'] == sid(3) and bool(row(3)['champ']), T()['choisi'])
bip('type', sid(3), 'Botsitter'); bip('type', sid(3), 'touche', 'retour'); o = p.stdout.read(); check('ta réponse part', 'Botsitter' in o, o[:200]); check('puis l’autre question se montre', chosen(4, 4)); bip('hover', sid(4)); bip.ready(sid(4)); bip('click', 'allow', sid(4)); p2.stdout.read(); check('et elle se referme', leave())

story('le sortir de là'); knock(); lead = next(k for k, v in T()['equipe'].items() if v['perso'] == 'bip'); other = next(k for k, v in T()['equipe'].items() if v['perso'] != 'bip')
r = bip('teamdrag', other, MID - 300, Y0 + 300); check('un autre que lui ne se prend pas', r == 'resté', r); bip.far(); shut(); knock(); r = bip('teamdrag', lead, MID - 300, Y0 + 300)
check('lui, oui : il suit ta main', isinstance(r, (int, float)) and r < 70, r); bip('track', 1.5); check('et va dans son coin, à sa taille', not bip('notch')['dedans'] and bip('notch')['taille'] == 1 and not T()['ouverte'], bip('notch'))
bip.far(); time.sleep(.5); r = bip.row(sid(1)); check('ses bulles sont de nouveau autour de lui', bip('notch')['bulles'] and r and r['place'][3] < info()['haut'] - 40, r); check('et sa fenêtre s’en va', bool(until(lambda: not T()['fenetre'], 2)))
bip('tile', 1); until(lambda: bip('notch')['dedans'] and bip('notch')['en_route'] == 'non', 4); bip('reduce', 1); bip.far(); check('« Réduire les animations » : elle s’ouvre, personne ne bouge', bool(knock()) and not any(v['joue'] for v in T()['equipe'].values())); bip('reduce', 0)
bip('tile', 1); check('rappelé dans son coin : elle se referme', shut())

def back(t=3): return bool(until(lambda: (lambda n, i: n['dedans'] and n['en_route'] == 'non' and i['act'] != 'dragged' and not n.get('tenu'))(bip('notch'), info()), t))
def where(): i = info(); return [i['act'], round(i['x']), round(i['y']), bip('notch')['dedans']]
story('un clic n’est pas une prise'); until(lambda: not bip('notch')['dedans'] and bip('notch')['en_route'] == 'non', 5); bip('tile', 1); until(lambda: bip('notch')['dedans'] and bip('notch')['en_route'] == 'non', 5); bip.far(); time.sleep(.5); knock(); time.sleep(.4); lead = next(k for k, v in T()['equipe'].items() if v['perso'] == 'bip')
bip('opened'); r = bip('geste', lead, 5, -4); check('un clic qui glisse un peu : sa session s’ouvre', r == 'ok' and len(bip('opened')) == 1, r); check('et il ne sort pas', back(.3), where()); bip.far(); time.sleep(.6); back()
knock(); time.sleep(.4); other = next(k for k, v in T()['equipe'].items() if v['perso'] != 'bip'); bip('opened'); r = bip('geste', other, 5, -4); check('pareil sur un autre que lui', r == 'ok' and len(bip('opened')) == 1, r); bip.far(); shut()
knock(); time.sleep(.4); bip('opened'); r = bip('geste', lead, 14, -14, 'double'); check('un double clic : une fois sa session, et il ne sort pas', r == 'ok' and len(bip('opened')) == 1 and back(.3), [r, where()]); bip.far(); time.sleep(.6); back()
knock(); time.sleep(.4); r = bip('geste', lead, 20, -30, 'perdu'); check('lâché sans que macOS le dise, près de l’encoche : il y rentre', r == 'ok' and back(), [r, where()]); bip.far(); time.sleep(.6); back()
knock(); time.sleep(.4); r = bip('geste', lead, 20, -30); check('lâché pour de bon, encore dans le noir : il y rentre aussi', r == 'ok' and back(), [r, where()]); bip.far(); time.sleep(.6)
if not back(.3): bip('tile', 1); time.sleep(1.5)

# Seulement chez GitHub, ou si on le demande (SOURIS=1 ./tests/run.sh equipe) : la souris de ce Mac est prise quelques secondes.
if os.environ.get('SOURIS') or os.environ.get('GITHUB_ACTIONS'):
    story('la souris, pour de vrai'); bip.far(); time.sleep(.5)
    for name, how, wants in (('un clic', (0, 0), 1), ('un clic qui glisse un peu', (5, -4), 1), ('un double clic qui glisse', (14, -14, 'double'), 1), ('sorti d’un rien, puis lâché', (20, -30), 0), ('sa fenêtre ne prend plus la souris en plein geste', (20, -30, 'sourde'), 0)):
        bip('opened'); r = bip('souris', lead, *how)
        if r == 'ne peut pas': break
        check(name + ' : il est chez lui', isinstance(r, dict) and back(1), [r, where()]); n = len(bip('opened')); check(name + (' : sa session s’ouvre' if wants else ' : rien ne s’ouvre'), n == wants, n); bip.far(); time.sleep(1)
        if not back(.3): bip('drop'); bip.close(); bip = Bip(ENCOCHE='dedans'); bip.settled(); work(1); work(2); time.sleep(1); knock(); time.sleep(.4); lead = next(k for k, v in T()['equipe'].items() if v['perso'] == 'bip'); bip.far(); time.sleep(.6)
finish(bip)
