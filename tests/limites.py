"""Les limites d'usage du menu, avec un faux Claude Code (tests/faux-claude) qui répond à /usage."""
from lib import *

VERSIONS = HOME + '/.local/share/claude/versions'
LINES = ["Limites d'usage", 'Session de 5 heures', 'Semaine', 'Semaine · Opus']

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
check('rien à la première ouverture', not set(LINES) & set(before))
check('menu resté ouvert : elles arrivent dedans', [t for t in after if t in LINES] == LINES, after)
check('les autres lignes ne bougent pas', [t for t in after if t not in LINES] == before)
rows = [i for i in bip('menu') if i['titre'] in LINES[1:]]
if rows and rows[0].get('badge'):
    check('pourcentages', [i['badge'].replace('\u202f', ' ').replace('\xa0', ' ') for i in rows] == ['42 %', '78 %', '93 %'], [i['badge'] for i in rows])
    if rows[0].get('sous'): check('heures', all(i['sous'].startswith('Repart à zéro ') for i in rows) and 'le 22 déc.' in rows[1]['sous'], rows[1]['sous'])
check('cliquables, avec leur bulle', all(i['actif'] and i['bulle'] for i in rows))
again, later = bip('menulive', .5)
check('réouvert : déjà là, une seule fois', [t for t in again if t in LINES] == LINES and again == later)
check('une seule question posée', open(HOME + '/journal').read().count('LANCÉ') == 1)
bip.close()

for mode, name in (('sorti', 'sans compte'), ('panne', 'en panne'), (None, 'pas de Claude Code')):
    story(name); home(); program(mode); bip = Bip(); bip('menu')
    if mode: until(lambda: 'LANCÉ' in open(HOME + '/journal').read(), 5)
    note = lambda: bip.item("Limites d'usage")
    got = until(note, 3) if mode == 'sorti' else (time.sleep(.6), note())[1]
    check('rien dans le menu lui-même', not set(LINES) & {i['titre'] for i in bip('menu')})
    if mode == 'sorti': check('une ligne dans Réglages dit quoi faire', bool(got) and 'claude auth login' in got['bulle'] and not got['actif'], got)
    else: check('et aucune remarque', got is None, got or '')
    bip.close()
finish()
