"""Les limites d'usage du menu, avec un faux Claude Code (tests/faux-claude) qui répond à /usage."""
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
home(); program('connecte', .4); bip = Bip(); bip('bot')
before, after = bip('menulive', 1.5)
before, after = [[plain(t) for t in m] for m in (before, after)]
check('rien à la première ouverture', LINE not in before, before)
check('menu resté ouvert : elles arrivent dedans, sur une ligne', after.count(LINE) == 1, after)
check('les autres lignes ne bougent pas', [t for t in after if t != LINE] == before)
row = next((i for i in bip('menu') if plain(i['titre']) == LINE), {'titre': '', 'bulle': '', 'sous': '', 'actif': False}); full = plain(row['bulle'])
if row.get('sous'): check('quand la plus remplie repart à zéro, dessous', row['sous'].startswith('Repart à zéro '), row['sous'])
w = bip('menusize')[0]; check('le menu reste étroit', w <= 266, f'{w:.0f} pt')
check('tout le détail dans la bulle', all(t in full for t in ('Session de 5 heures : 42 %', 'Semaine : 78 %', 'Semaine · Opus : 93 %')) and full.count('Repart à zéro ') == 3 and 'le 22 déc.' in full, full)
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
finish()
