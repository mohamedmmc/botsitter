"""Les limites d'usage du menu et l'alerte de l'encoche, avec un faux Claude Code (tests/faux-claude) qui répond à /usage."""
from lib import *

VERSIONS = HOME + '/.local/share/claude/versions'
LINE = '5 h 42% · Sem. 78% · Opus 93%'
plain = lambda t: t.replace('\u202f', ' ').replace('\xa0', ' ')

def program(mode, delay=0):
    """Le Claude Code trouvé sur ce Mac : connecté, sorti de son compte, en panne, ou aucun."""
    shutil.rmtree(HOME + '/.local', ignore_errors=True)
    if mode is None: return
    os.makedirs(VERSIONS); os.makedirs(HOME + '/.local/bin')
    shutil.copy(REPO + '/tests/faux-claude', VERSIONS + '/2.1.400'); os.symlink(VERSIONS + '/2.1.400', HOME + '/.local/bin/claude')
    open(HOME + '/mode', 'w').write(mode); open(HOME + '/delai', 'w').write(str(delay)); open(HOME + '/journal', 'w').close()

story('connecté')
home(); program('connecte', 1.5); bip = Bip(); bip('bot')
before, after = bip('menulive', 3)
before, after = [[plain(t) for t in m] for m in (before, after)]
check('rien à la première ouverture', LINE not in before, before)
check('menu resté ouvert : elles arrivent dedans, sur une ligne', after.count(LINE) == 1, after)
check('les autres lignes ne bougent pas', [t for t in after if t != LINE] == before)
row = next((i for i in bip('menu') if plain(i['titre']) == LINE), {'titre': '', 'bulle': '', 'sous': '', 'actif': False}); full = plain(row['bulle'])
if row.get('sous'): check('quand la plus remplie repart à zéro, dessous', row['sous'].startswith('Repart à zéro '), row['sous'])
w = bip('menusize')[0]; check('le menu reste étroit', w <= 266, f'{w:.0f} pt')
check('tout le détail dans la bulle', all(t in full for t in ('Session de 5 heures : 42 %', 'Semaine : 78 %', 'Semaine · Opus : 93 %')) and full.count('Repart à zéro ') == 3 and any(d in full for d in ('le 18 déc.', 'le 22 déc.')), full)      # (celle du jour même n'a que l'heure)
check('cliquable', row['actif'])
again, later = [[plain(t) for t in m] for m in bip('menulive', .5)]
check('réouvert : déjà là, une seule fois', again.count(LINE) == 1 and again == later)
words = [plain(t) for t in bip('page', 3)['mots']]
check('dans ses réglages : une ligne chacune', [t for t in words if t in ('Session de 5 heures', 'Semaine', 'Semaine · Opus')] == ['Session de 5 heures', 'Semaine', 'Semaine · Opus'], words)
check('une seule question posée', open(HOME + '/journal').read().count('LANCÉ') == 1)
bip.close()

for mode, name in (('sorti', 'sans compte'), ('panne', 'en panne'), (None, 'pas de Claude Code')):
    story(name); home(); program(mode); bip = Bip(); bip('menu')
    if mode: until(lambda: 'LANCÉ' in open(HOME + '/journal').read(), 5)
    note = lambda: next((t for t in bip('page', 3)['mots'] if 'claude auth login' in t), None)
    got = until(note, 3) if mode == 'sorti' else (time.sleep(.6), note())[1]
    check('rien dans le menu', not any('%' in i['titre'] for i in bip('menu')))
    if mode == 'sorti': check('ses réglages disent quoi faire', bool(got), got)
    else: check('et aucune remarque', got is None, got or '')
    bip.close()

story('dans l’encoche : prévenir avant la limite'); home(); program('mesure'); asked = lambda: open(HOME + '/journal').read().count('LANCÉ')
def measure(five, week, hours=2):
    at = lambda h: time.strftime('%b %-d at %-I:%M%p', time.localtime(time.time() + h * 3600)).replace('AM', 'am').replace('PM', 'pm')
    with open(HOME + '/mesure', 'w') as f: f.write(f'Current session: {five}% used · resets {at(hours)} (Africa/Tunis)\\nCurrent week (all models): {week}% used · resets {at(70)} (Africa/Tunis)')
def look(*m):
    """Ces chiffres-là, demandés : la languette dès qu'elle sort (sur un Mac lent, la question se voit parfois après elle)."""
    measure(*m); n = asked(); bip('dixminutes')
    t = until(lambda: plain(N()['languette']) or (asked() > n and '…'), 4)
    return (until(lambda: plain(N()['languette']), 1.5) if t == '…' else t) or ''
N = lambda: bip('notch'); gone = lambda: until(lambda: not N()['languette'], 8)
measure(70, 20); bip = Bip(ENCOCHE='dedans'); bip.settled(); bip.far(); until(lambda: N()['dedans'], 3)
check('personne ne travaille : rien n’est demandé', asked() == 0); hook(1, 'UserPromptSubmit', prompt='a'); check('une session travaille : une question, une seule', bool(until(lambda: asked() == 1, 4)) and not N()['languette'] and N()['anneau'] == 0)
b = bip('bot')['bornes']; NOTCH = (b[0] + b[2]) / 2, bip('bot')['haut'] - 10; wide = N()['oreille_pt']; t = look(93, 20); t0 = time.time(); check('93 % : une languette sous l’encoche', t.startswith('5 h : 93 % · reprend ') and (' à ' if time.localtime(time.time() + 7200).tm_mday == time.localtime().tm_mday else ' le ') in t, t)      # (après 22 h, elle repart demain)
check('un anneau rejoint les points', until(lambda: N()['anneau'] == 93 and N()['oreille_pt'] > wide, 2), [wide, N()['oreille_pt']]); gone(); check('elle remonte après six secondes', 5 < time.time() - t0 < 7, f'{time.time() - t0:.1f} s'); check('l’anneau reste', N()['anneau'] == 93)
t = look(96, 20); check('96 % : rien de plus, l’anneau suit', not t and N()['anneau'] == 96, t); t = look(100, 91); check('100 % : une autre', t.startswith('5 h : limite atteinte'), t); gone()
t = until(lambda: plain(N()['languette']), 3); check('et la semaine ensuite, chacune son tour', t.startswith('Semaine : 91 %') and ' le ' in t, t); time.sleep(.5); bip('mouse', *NOTCH); check('ouverte avant que tu aies pu la lire : elle revient ensuite', bool(until(lambda: N()['ouverte'] != 'non' and not N()['languette'], 3)) and bip.far() == 'ok' and bool(until(lambda: N()['languette'], 4)), N()['languette']); gone(); told = bip('dites'); bip.close()
bip = Bip(ENCOCHE='dedans', DITES=told); bip.settled(); bip.far(); check('relancé : l’anneau est là', until(lambda: N()['anneau'] == 100, 3), N()['anneau']); hook(1, 'UserPromptSubmit', prompt='a'); t = look(100, 91); check('déjà dit, pas redit', not t, t)
t = look(4, 91); check('repartie à zéro : l’anneau montre l’autre', not t and N()['anneau'] == 91, N()['anneau']); t = look(92, 91); check('et de nouveau pleine : redite', t.startswith('5 h : 92 %'), t)
bip('page', 2); check('dans ses réglages', (bip.switch('Prévenir avant la limite') or {}).get('on') is True); bip('switch', 'Prévenir avant la limite'); check('éteint : ni languette ni anneau', bool(until(lambda: N()['anneau'] == 0 and not N()['languette'], 3)))
n = asked(); measure(100, 100); bip('dixminutes'); time.sleep(1); check('et plus rien n’est demandé', asked() == n and not N()['languette'])
bip('switch', 'Prévenir avant la limite'); check('rallumé : il le dit', bool(until(lambda: N()['languette'], 4))); bip('plustard', 80 * 3600); check('l’heure passée, l’anneau s’en va, Claude au travail ou non', until(lambda: N()['anneau'] == 0, 2), N()['anneau'])
bip('tile', 1); until(lambda: not N()['dedans'] and N()['en_route'] == 'non', 4); n = asked(); bip('dixminutes'); time.sleep(1); check('dans son coin : il ne demande rien', asked() == n and not N()['languette']); bip.close()
finish()
