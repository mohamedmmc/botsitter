"""Les questions de Claude, répondues sur la carte : un choix, plusieurs, tes propres mots, plusieurs questions à la suite."""
from lib import *

home(); bip = Bip(); X0, Y0, X1, Y1 = bip.settled(); S = sid(1)
def q(text, *labels, several=False, notes=True):
    return dict(question=text, header='Essai', multiSelect=several, options=[dict(label=l, description='Ce que donne ' + l if notes else '') for l in labels])
def asked(*qs, i=1):
    p = ask(i, 40, 'AskUserQuestion', questions=list(qs)); until(lambda: (lambda r: r.get('options_on') and r['place'][2] - r['place'][0] > 200)(bip.row(sid(i)) or {}), 5); return p
row = lambda i=1: bip.row(sid(i)) or {}
def click(what, i=1): return bip('click', what, sid(i)) == 'ok'
def told(p, t=5):
    """Ce que Claude reçoit : les réponses, et la question telle qu'il l'avait posée."""
    try: out = p.communicate(timeout=t)[0] if p.stdin is None or p.stdin.closed and not setattr(p, 'stdin', None) else ''
    except subprocess.TimeoutExpired: return None, None
    if not out.strip(): return None, None
    d = json.loads(out)['hookSpecificOutput']['decision']
    return (d['updatedInput']['answers'], d['updatedInput']['questions']) if d['behavior'] == 'allow' else (None, None)
def gone(p):
    """Claude arrête le hook : tu as répondu dans sa fenêtre."""
    tree = {}
    for l in subprocess.run(['ps', '-axo', 'pid=,ppid='], capture_output=True, text=True).stdout.split('\n'):
        if l.strip(): a, b = l.split(); tree.setdefault(int(b), []).append(int(a))
    def kill(pid):
        for c in tree.get(pid, []): kill(c)
        try: os.kill(pid, 15)
        except ProcessLookupError: pass
    kill(p.pid)
def silent(p): return p.poll() is None          # rien n'est encore parti
def same(a, b): return len(a) == len(b) > 0 and all(abs(x - y) <= 1 for x, y in zip(a, b))
BASE = q('Quelle base ?', 'SQLite', 'Postgres', 'MySQL')
TOOLS = q('Quels outils installer ?', 'Lint', 'Tests', 'Format', several=True)

story('une question, une réponse'); p = asked(BASE); r = row()
check('la question et ses réponses', r['corps'] == 'Quelle base ?' and r['options'] == ['SQLite', 'Postgres', 'MySQL'] and r['autre'] == 'Autre réponse…', r['options'])
check('ni « Envoyer » ni numéro', r['envoyer'] == '' and r['etape'] == ''); ok = click('option1'); a, qs = told(p)
check('un clic suffit', ok and a == {'Quelle base ?': 'Postgres'}, a); check('la question est rendue telle quelle', qs == [BASE])
check('la carte est partie', bool(until(lambda: row().get('mode') != 'card', 3)))

story('une longue question'); WHY = 'Pour la boutique, on garde les commandes dans un simple fichier sur le serveur, ou on passe tout de suite à une vraie base, quitte à payer un hébergement plus cher dès le premier mois alors que personne ne commande encore ?'
p = asked(q(WHY, 'Fichier', 'Base')); r = row(); tall = r['place'][3] - r['place'][1]; gone(p); until(lambda: row().get('mode') != 'card', 3); p = asked(q('Où ?', 'Fichier', 'Base')); r2 = row(); short = r2['place'][3] - r2['place'][1]; gone(p); until(lambda: row().get('mode') != 'card', 3)
check('elle s’affiche en entier', r['corps'] == WHY and tall - short > 4 * 14, f'{tall - short:.0f} pt de plus')

story('tes propres mots'); bip.far(); p = asked(BASE); before = row()['place']; click('other')
r = until(lambda: (lambda r: r if r.get('champ') else None)(row()), 3)
check('le champ prend la place des réponses, la carte ne bouge pas', bool(r) and r['options'] == [] and same(r['place'], before), (before, r and r['place']))
c, f = r['champ'], r['place']; check('dans la carte, au-dessus des boutons', f[0] < c[0] and f[1] + 50 < c[1] and c[2] < f[2] and c[3] < f[3] - 40, [round(x) for x in c])
check('le clavier n’est pas pris pendant les essais', not r['clavier']); time.sleep(.8); check('vide : rien à envoyer', not row()['envoyer_on'])
bip('type', S, 'touche', 'retour'); check('Entrée non plus', silent(p) and bool(row()['champ']))
TEXT = 'Plutôt « DuckDB », c’est l\'idéal ✨ $(rm) "x" \\n'
bip('type', S, TEXT); check('le texte s’écrit', row()['ecrit'] == TEXT, row()['ecrit']); check('« Envoyer » s’allume', bool(until(lambda: row()['envoyer_on'], 2)))
bip('type', S, 'touche', 'échap'); r = until(lambda: (lambda r: r if not r['champ'] else None)(row()), 2); check('Échap : retour aux réponses', bool(r) and len(r['options']) == 3 and silent(p))
time.sleep(.7); click('other'); until(lambda: row()['champ'], 3); check('le texte est resté', row()['ecrit'] == TEXT)
bip('type', S, 'touche', 'cmd+a'); check('tout sélectionner', bip('type', S, 'x') == 'ok' and row()['ecrit'] == 'x'); bip('type', S, 'touche', 'cmd+z'); check('annuler', row()['ecrit'] == TEXT, row()['ecrit'])
bip('type', S, 'touche', 'retour+maj'); bip('type', S, 'ligne 2'); bip('type', S, 'touche', 'retour'); a, _ = told(p)
check('Entrée envoie, Maj+Entrée va à la ligne', a == {'Quelle base ?': TEXT + '\nligne 2'}, a); check('le champ est fermé', not until(lambda: not row().get('champ'), 2) is False and not row().get('champ'))

story('plusieurs réponses'); p = asked(TOOLS); r = row()
check('« Envoyer » éteint tant que rien n’est coché', r['envoyer'] == 'Envoyer' and not r['envoyer_on']); time.sleep(.7); check('toujours éteint', not row()['envoyer_on'] and row()['options_on'])
click('option0'); click('option1'); click('option2'); check('trois cases cochées, rien de parti', row()['prises'] == [0, 1, 2] and silent(p)); until(lambda: row()['note'], 2); before = row()['place']
click('option1'); check('décocher', row()['prises'] == [0, 2]); check('la carte n’a pas bougé', bool(until(lambda: same(row()['place'], before), 1)), (before, row()['place']))
click('other'); until(lambda: row()['champ'], 3); check('« Ajouter »', row()['envoyer'] == 'Ajouter'); bip('type', S, 'Husky'); time.sleep(.7); click('send')
r = until(lambda: (lambda r: r if not r['champ'] else None)(row()), 2); check('tes mots s’ajoutent aux cases', bool(r) and r['autre'] == 'Husky' and r['prises'] == [0, 2] and silent(p)); time.sleep(.7)
click('send'); a, _ = told(p); check('tout part ensemble', a == {'Quels outils installer ?': 'Lint, Format, Husky'}, a)

story('plusieurs questions'); LAST = q('On déploie où ?', 'Vercel', 'OVH'); p = asked(BASE, TOOLS, LAST)
check('une à la fois', row()['etape'] == '1 sur 3' and row()['corps'] == 'Quelle base ?', row()['etape']); low = row()['place'][1]; click('option0')
r = row(); check('la suivante', r['etape'] == '‹ 2 sur 3' and r['corps'] == 'Quels outils installer ?' and r['envoyer'] == 'Suivant', r['etape'])
check('ses boutons attendent : un double clic n’y répond pas', not r['options_on'] and silent(p)); until(lambda: row()['options_on'], 2); check('le bas de la carte n’a pas bougé', abs(row()['place'][1] - low) <= 1)
check('retour en arrière', click('step') and row()['etape'] == '1 sur 3' and row()['prises'] == [0]); click('option2'); until(lambda: row()['options_on'], 2)
click('option1'); click('send'); check('la troisième', row()['etape'] == '‹ 3 sur 3' and silent(p)); until(lambda: row()['options_on'], 2)
click('fold'); bip.far(); check('rangée en chemin', bool(until(lambda: row()['mode'] != 'card', 3)) and silent(p)); click('card'); bip.card(S)
check('rouverte où tu en étais', row()['etape'] == '‹ 3 sur 3', row()['etape']); click('option1'); a, qs = told(p)
check('les trois réponses partent ensemble', a == {'Quelle base ?': 'MySQL', 'Quels outils installer ?': 'Tests', 'On déploie où ?': 'OVH'}, a); check('les trois questions aussi', qs == [BASE, TOOLS, LAST])

story('survoler une réponse'); LONG = 'Une réponse bien trop longue pour tenir sur un seul bouton de la carte'; p = asked(q('Laquelle ?', 'Courte', LONG)); r = row(); f = r['place']
def over(line): bip('mouse', (f[0] + f[2]) / 2, f[1] + 31 + 30 * line + 12)      # les boutons, du bas vers le haut
over(2); check('sa description', bool(until(lambda: row()['note'] == 'Ce que donne Courte', 2)), row()['note']); over(1); check('coupée : son nom entier aussi', bool(until(lambda: row()['note'] == LONG + '\nCe que donne ' + LONG, 2)), row()['note'])
over(0); check('rien sous « Autre réponse »', bool(until(lambda: row()['note'] == '', 2))); bip.far(); time.sleep(.5)
bip('opened'); click('gap'); check('entre deux boutons : rien ne s’ouvre', bip('opened') == [] and silent(p)); click('card'); check('sur le titre : la session s’ouvre', len(bip('opened')) == 1); gone(p)
until(lambda: row().get('mode') != 'card', 3)

story('dans la bonne discussion'); bip.far(); hand = lambda: bip('bot')['act'] == 'alert'; bip('devant', S); p = ask(1, 40, 'AskUserQuestion', questions=[BASE]); until(lambda: row().get('mode'), 3)
F = [(row().get('mode'), hand()) for _ in range(30) if not time.sleep(.05)]; check('la question est déjà sous tes yeux : une pastille, ni carte ni main levée', F == [('orb', False)] * len(F) and silent(p), sorted(set(map(str, F))))
bip('devant'); check('tu vas ailleurs : la carte s’ouvre', bool(bip.card(S, 3)) and row()['options'] == ['SQLite', 'Postgres', 'MySQL'] and hand(), row()['mode'])
bip('devant', S); check('tu y reviens : elle se range', bool(until(lambda: row()['mode'] == 'orb' and not hand(), 3)), row()['mode'])
click('card'); check('un clic sur sa pastille l’ouvre quand même', bool(bip.card(S, 3))); time.sleep(1); bip.far(); time.sleep(.8); check('et elle reste', row()['mode'] == 'card', row()['mode']); gone(p); until(lambda: row().get('mode') != 'card', 3)
p = ask(1, 40, 'AskUserQuestion', questions=[TOOLS]); until(lambda: bip('bot') and row().get('mode'), 3); time.sleep(.8); check('la question suivante, elle, ne s’ouvre pas', row()['mode'] == 'orb', row()['mode'])
bip('devant'); bip.card(S, 3); click('other'); until(lambda: row()['champ'], 3); bip('devant', S); time.sleep(1); check('ta réponse à moitié écrite : la carte reste', bool(row()['champ'])); bip('type', S, 'touche', 'échap'); bip.far(); check('le champ fermé, elle se range', bool(until(lambda: row()['mode'] == 'orb', 4)), row()['mode'])
bip('devant', S, 'peut-être'); check('pas sûr que tu l’aies sous les yeux : la carte est là', bool(bip.card(S, 3))); bip('devant'); gone(p); until(lambda: row().get('mode') != 'card', 3)
check('le nom de la discussion, dans le titre de la fenêtre de Claude', [bip('titre', t) for t in ('Panier qui se vide — Claude', 'a — b — Claude', 'Claude', ' — Claude', '')] == ['Panier qui se vide', 'a — b', '', '', ''])

story('répondu dans Claude pendant que tu écris'); p = asked(BASE); click('other'); until(lambda: row()['champ'], 3); bip('type', S, 'abc')
gone(p); check('le champ se ferme, la carte aussi', bool(until(lambda: not row().get('champ') and row().get('mode') != 'card', 4)), row().get('mode'))
p = asked(BASE); check('une nouvelle question : on repart de zéro', len(row()['options']) == 3); click('other'); until(lambda: row()['champ'], 3); check('le champ est vide', row()['ecrit'] == '')
other = asked(BASE, i=2); check('une autre session demande : le champ suit sa carte', bool(until(lambda: (lambda r: r['champ'] and r['place'][1] < r['champ'][1] and r['champ'][3] < r['place'][3])(row()), 3)), row().get('champ'))
bip('rightclick'); check('le menu de Bip s’ouvre : le champ se ferme', bool(until(lambda: not row()['champ'], 2))); click('option0'); told(p); click('option0', 2); told(other)

story('dans un coin du haut'); bip('corner', 'haut-gauche'); bip('track', 1); p = asked(BASE, TOOLS); top = row()['place'][3]; click('other'); r = until(lambda: (lambda r: r if r['champ'] else None)(row()), 3)
check('le champ est dans la carte', bool(r) and r['place'][1] < r['champ'][1] and r['champ'][3] < r['place'][3]); bip('type', S, 'Redis'); time.sleep(.7); click('send'); check('le haut de la carte ne bouge pas', row()['etape'] == '‹ 2 sur 2' and abs(row()['place'][3] - top) <= 1)
until(lambda: row()['options_on'], 2); click('option0'); click('send'); a, _ = told(p); check('mots et case', a == {'Quelle base ?': 'Redis', 'Quels outils installer ?': 'Lint'}, a); bip('corner', 'bas-droite'); bip('track', 1)

story('appelé par « Viens ici »'); p = asked(BASE, TOOLS); at = X0 + (X1 - X0) * .5, Y0 + (Y1 - Y0) * .5; bip('mouse', *at); bip('tile', 0); bip('track', 4, 1)
here = lambda: (lambda i: (i['x'], i['y']))(bip('bot')); spot = here(); near = lambda: math.dist(here(), spot) < 2
def stays(what): T = bip('track', .8); return check(what, near() and all(distance(T[0], f) < 2 for f in T), [round(x) for x in here()])
click('option0'); stays('il reste après la première réponse'); click('option1'); stays('après une case'); click('other'); until(lambda: row()['champ'], 3); bip('type', S, 'Husky'); stays('pendant que tu écris')
bip('type', S, 'touche', 'retour'); time.sleep(.7); click('send'); a, _ = told(p); check('les réponses partent', a == {'Quelle base ?': 'SQLite', 'Quels outils installer ?': 'Tests, Husky'}, a); check('puis il file', bool(until(lambda: math.dist(here(), spot) > 100, 2)))

story('ce que la carte laisse à Claude'); bip.far()
for name, qs in (('deux fois la même question', [BASE, BASE]), ('deux réponses identiques', [q('Laquelle ?', 'A', 'A')]), ('une seule réponse', [q('Laquelle ?', 'A')])):
    p = ask(1, 40, 'AskUserQuestion', questions=qs); out = p.communicate(timeout=5)[0] if not setattr(p, 'stdin', None) else ''; check(name, out == '' and row()['options'] == [] and row()['autre'] == '')

# Seulement chez GitHub, ou si on le demande (CLAVIER=1 ./tests/run.sh questions) : le clavier de ce Mac est pris une seconde.
if os.environ.get('CLAVIER') or os.environ.get('GITHUB_ACTIONS'):
    story('le clavier, pour de vrai'); bip.close(); home(keep_key=True); bip = Bip(CLAVIER='1'); bip.settled(); p = asked(BASE); front = bip('keyboard')
    check('une carte seule ne le prend pas', not front['fenetre'] and not front['recue'], front); click('other')
    check('un clic sur « Autre réponse » : il va au champ', bool(until(lambda: row()['clavier'], 3))); k = bip('keyboard'); check('ton app reste devant', k['devant'] == front['devant'], k)
    if k['peut_taper']: check('une vraie touche arrive au champ', k['recue'])
    bip('type', S, 'touche', 'échap'); until(lambda: not row()['champ'], 2); k = bip('keyboard'); check('Échap : ton app le retrouve', not k['fenetre'] and not k['recue'] and k['devant'] == front['devant'], k); gone(p)
finish(bip)
