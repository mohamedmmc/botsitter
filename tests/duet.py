"""Claude Duet, lu dans sa fenêtre : au travail, qui attend, fini, et jamais pris pour une session Claude Code."""
from lib import *

ID, APP = 'claude-duet', 'com.anthropic.aibo.macOS'
def window(*inside, chat='Courses'): return json.dumps(dict(role='AXWindow', title=chat, children=[dict(role='AXGroup', children=list(inside))]))
STOP = dict(role='AXButton', id='Stop', label='Stop')
NEEDS = dict(role='AXLink', label='Needs input, Test the approval flow')
ANSWER = dict(role='AXButton', label='Answer: Approve')

home(); bip = Bip(DUET='1'); bip.settled(); bip.far()
order = lambda: bip('rows')['ordre']
def see(*inside, times=1, **k):
    for _ in range(times): bip('duet', window(*inside, **k))
def sessions(): return json.loads(subprocess.run(['curl', '-s', '-m', '3', f'http://127.0.0.1:{PORT}/state'], capture_output=True, text=True).stdout)['sessions']
def state(): return next((s['state'] for s in sessions() if s['id'] == ID), None)

story('éteint tant qu’on ne l’allume pas')
sw = bip.switch('Suivre Claude Duet'); check('dans ses réglages, éteint', sw == dict(on=False, actif=True), sw); bip('pageclose')

story('au travail')
see(STOP); check('une bulle pour Duet', bool(until(lambda: ID in order(), 5)), order())
r = bip.row(ID); check('la vague, sans bordure', r['vague'] and not r['anneau'], r)
hook(1, 'UserPromptSubmit', prompt='a'); until(lambda: sid(1) in order(), 5)
r = bip.row(sid(1)); check('une session Claude garde ses points, sans bordure', not r['vague'] and not r['anneau'], r)
check('elle seule est comptée comme session Claude', not any('2 sessions' in i['titre'] for i in bip.items()), [i['titre'] for i in bip.items()][:6])
hook(1, 'SessionEnd')

story('une tâche au travail, sans bouton Stop')
for sign in (dict(role='AXStaticText', value='Working'), dict(role='AXHeading', label='Test', value='Working'), dict(role='AXLink', label='Working on it, Test the approval flow')):
    see(sign, times=3); check(f'{sign["role"]} le dit', state() == 'working', state())

story('il t’attend')
see(NEEDS); check('il attend', state() == 'waiting', state())
check('et Bip le sait', bip('duet', window(NEEDS)) == 'waiting')
see(ANSWER); check('le bouton « Answer » suffit', state() == 'waiting', state())
see(STOP); check('répondu : au travail de nouveau', state() == 'working', state())

story('il te pose une question')
def card(question='Approve the second step?'):
    return dict(role='AXGroup', children=[dict(role='AXButton', label='Dismiss'), dict(role='AXHeading', label=question),
        dict(role='AXUnknown', label='Only a test.'), dict(role='AXButton', label='Not yet'), ANSWER])
see(card()); check('sa carte a ses réponses', bool(bip.card(ID)), bip.row(ID))
until(lambda: bip.row(ID)['options_on'], 5); time.sleep(1); bip('opened'); bip('click', 'option1', ID); got = []; until(lambda: got.extend(bip('opened')) or got, 5); check('un clic sur « Approve » le presse dans Duet', got == ['duet Approve'], got)
check('pas de « Autre réponse »', bip('click', 'other', ID) == 'absent')
see(STOP); check('répondu dans Duet : au travail', state() == 'working', state())

story('fini')
see(); check('un instant de calme ne suffit pas', state() == 'working', state())
see(); check('deux de suite : fini', state() == 'done', state())
bip('duet'); check('fenêtre fermée : sa coche reste', state() == 'done', state())
bip('opened'); check('un clic sur sa coche', bip('click', 'card', ID) == 'ok'); got = bip('opened'); check('ouvre Duet, et la coche part', got == [f'{APP} -'] and bool(until(lambda: ID not in order(), 3)), got)

story('plus suivi')
see(STOP); see(times=2); bip('duet', 'off'); check('éteint : sa coche part aussi', state() is None, state())

story('rien à affirmer')
see(STOP); see(times=2, chat='Autre conversation'); check('une autre conversation à l’écran : pas de « fini »', state() is None and ID not in order(), state())
see(STOP); bip('duet'); check('fenêtre fermée au travail : la bulle part', state() is None, state())
finish(bip)
