"""Contrôler le Mac, ouvrir un site, choisir un dossier : l’app Claude attend sa propre réponse, et Bip le voit à l’appel
qui ne finit pas."""
from lib import *

home(); bip = Bip(); bip.settled(); bip.far()
CU, SITE, DIRECTORY = 'mcp__computer-use__', 'mcp__Claude_Browser__request_access', 'mcp__ccd_directory__request_directory'
S = lambda i: bip('session', sid(i))
row = lambda i: bip.row(sid(i)) or {}
state = lambda i, want, t=5: bool(until(lambda: S(i).get('etat') == want, t))
talk = lambda i: f'{HOME}/travail/{sid(i)}.jsonl'
def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'a') as f: f.write(text)
def start(i): write(talk(i), ''); hook(i, 'UserPromptSubmit', prompt='a', transcript_path=talk(i))
def call(i, tool, id, agent=None, event='PreToolUse', **given):
    if event == 'PreToolUse' and tool.startswith('mcp__'):      # Claude Code (2.1.354) écrit déjà le numéro de l’appel quand il commence
        write(talk(i) if not agent else f'{talk(i)[:-6]}/subagents/agent-{agent}.jsonl', json.dumps(dict(type='data-flow-records', v=1, sessionId=sid(i), records=[dict(tool_name=tool, tool_use_id=id)]), separators=(',', ':')) + '\n')
    hook(i, event, tool_name=tool, tool_use_id=id, tool_input=given, transcript_path=talk(i), **(dict(agent_id=agent) if agent else {}))
def end(i, tool, id, **more): call(i, tool, id, event='PostToolUse', **more)
def refused(path, id):      # ce que Claude Code écrit quand il refuse lui-même : aucun événement ne le dit
    write(path, json.dumps(dict(type='user', message=dict(role='user', content=[dict(type='tool_result', content='Permission denied', is_error=True, tool_use_id=id)])), separators=(',', ':')) + '\n')
def quiet(i, seconds):
    """Tout ce qu’a été la session pendant ce temps."""
    seen, stop = set(), time.time() + seconds
    while time.time() < stop: seen.add(S(i)['etat']); time.sleep(.05)
    return seen
NOTES = dict(apps=['com.apple.TextEdit', 'Notes'], reason='Remplir ta note de frais')

story('contrôler des apps'); start(1); call(1, CU + 'request_access', 'a', **NOTES); at = time.time()
check('la première seconde : au travail, il peut l’avoir déjà', quiet(1, .9) == {'working'}); check('puis elle t’attend', state(1, 'waiting', 4), f'{time.time() - at:.1f} s')
r = bip.card(sid(1)) or {}; check('la carte dit quoi, avec le nom des apps', r.get('corps') == 'Autoriser le contrôle de TextEdit, Notes', r.get('corps'))
check('sans bouton : la réponse se donne dans Claude', r['allow'] == '' and r['always'] == '' and r['options'] == [] and r['autre'] == '', r)
check('Bip t’appelle', bool(until(lambda: bip('bot')['act'] == 'alert', 4)), bip('bot')['act'])
bip('hover', sid(1)); check('survolée : la raison donnée par Claude', bool(until(lambda: 'Remplir ta note de frais' in row(1)['note'].replace('\n', ' '), 3)), row(1)['note']); bip.far()
call(1, 'Read', 'r', agent='z', file_path='/tmp/a'); end(1, 'Read', 'r', agent='z', file_path='/tmp/a'); call(1, 'Bash', 'b', command='ls'); time.sleep(.3)
check('un sous-agent ou un autre outil ne la range pas', S(1)['etat'] == 'waiting'); end(1, CU + 'request_access', 'a', **NOTES)
check('tu réponds dans Claude : au travail', state(1, 'working', 2)); check('la carte est partie', bool(until(lambda: row(1).get('mode') != 'card', 3)))

story('déjà accordé'); start(2); call(2, CU + 'request_access', 'a', **NOTES); time.sleep(.3); end(2, CU + 'request_access', 'a', **NOTES)
check('réponse aussitôt : jamais de carte', quiet(2, 3) == {'working'})

story('refusé par Claude lui-même'); start(3); call(3, CU + 'request_access', 'a', **NOTES); refused(talk(3), 'a'); check('aussitôt : jamais de carte', quiet(3, 3) == {'working'})
call(3, CU + 'request_access', 'b', **NOTES); check('en réfléchissant : la carte est là', state(3, 'waiting')); write(talk(3), '{"type":"system"}\n'); check('une autre ligne ne la range pas', quiet(3, .6) == {'waiting'})
refused(talk(3), 'b'); check('le refus la range', state(3, 'working', 2)); call(3, CU + 'request_access', 'c', **NOTES); check('une nouvelle demande la rouvre', state(3, 'waiting'))
hook(3, 'Interrupt'); check('Échap la range', state(3, 'idle', 2), S(3))

story('les autres demandes')
for i, tool, given, want in ((4, CU + 'request_full_control', {}, 'Autoriser le contrôle de tout l\'écran'), (5, SITE, dict(url='https://exemple.fr'), 'Autoriser le site https://exemple.fr'),
                             (6, DIRECTORY, {}, 'Choisir un dossier à ouvrir à Claude'), (7, DIRECTORY, dict(path='/Users/Shared'), 'Autoriser l\'accès au dossier /Users/Shared'),
                             (8, CU + 'request_access', dict(apps=['A', 'B', 'C', 'D', 'E']), 'Autoriser le contrôle de A, B, C +2')):
    start(i); call(i, tool, 'a', **given); check(want, state(i, 'waiting') and S(i)['ligne'] == want, S(i)['ligne']); hook(i, 'Stop', last_assistant_message='Fini.'); check('la fin du tour la range', state(i, 'done', 2))
start(9); call(9, CU + 'app_click', 'a', app='Notes'); call(9, 'mcp__Claude_Browser__navigate', 'b', url='https://exemple.fr'); check('un outil ordinaire qui dure : au travail', quiet(9, 3) == {'working'})

ENV['CLAUDE_CODE_SESSION_ATTENDED'] = '0'; start(13); call(13, CU + 'request_access', 'a', **NOTES); ENV['CLAUDE_CODE_SESSION_ATTENDED'] = '1'
check('personne devant la session : pas de carte', quiet(13, 3) == {'working'})

story('un sous-agent'); own = talk(10)[:-6] + '/subagents/agent-z.jsonl'; start(10); hook(10, 'SubagentStart', agent_id='z'); write(own, ''); call(10, CU + 'request_access', 'a', agent='z', **NOTES)
check('sa demande t’attend aussi', state(10, 'waiting')); refused(own, 'a'); check('son refus est lu dans sa propre conversation', state(10, 'working', 2))

story('Claude Code l’annonce aussi : pas de boutons pour le contrôle du Mac'); start(11); at = time.time(); p = ask(11, 40, CU + 'request_access', **NOTES); call(11, CU + 'request_access', 'a', **NOTES)
said = p.wait(5) == 0 and p.stdout.read(); check('sa demande lui est rendue aussitôt, sans réponse', said == '' and time.time() - at < 2, f'{said!r} en {time.time() - at:.1f} s')
check('la carte vient quand l’appel dure', state(11, 'waiting', 4)); r = bip.card(sid(11)) or {}; check('sans bouton', r.get('corps') == 'Autoriser le contrôle de TextEdit, Notes' and r['allow'] == '' and r['always'] == '', r)
end(11, CU + 'request_access', 'a', **NOTES); check('répondu dans Claude : au travail', state(11, 'working', 2))
start(14); bip.far(); until(lambda: bip('bot')['act'] != 'alert', 6); p = ask(14, 40, CU + 'request_access', **NOTES); call(14, CU + 'request_access', 'a', **NOTES); time.sleep(.2); end(14, CU + 'request_access', 'a', **NOTES)
check('annoncé alors que tout est accordé : Bip ne dit rien', quiet(14, 3) == {'working'} and bip('bot')['act'] != 'alert', bip('bot')['act']); p.wait(5)

story('un site : la carte a ses boutons'); WEB = dict(url='https://exemple.fr'); start(15); call(15, SITE, 'a', **WEB); p = ask(15, 40, SITE, **WEB); check('Autoriser et Refuser', bool(bip.ready(sid(15))) and S(15)['etat'] == 'waiting')
time.sleep(2.2); check('ils restent', row(15)['allow'] == 'Autoriser', row(15)['allow']); bip('hover', sid(15)); check('Autoriser', bip('click', 'allow', sid(15)) == 'ok' and p.wait(5) == 0 and '"allow"' in p.stdout.read()); bip.far()
check('au travail', state(15, 'working', 2)); check('et si l’app Claude attend encore, la carte revient sans bouton', state(15, 'waiting', 4) and bool(until(lambda: row(15).get('mode') == 'card' and row(15)['allow'] == '', 3)), row(15)); end(15, SITE, 'a', **WEB); check('et c’est réglé', state(15, 'working', 2))

story('Bip redémarre pendant ce temps'); start(12); call(12, CU + 'request_access', 'a', **NOTES); state(12, 'waiting'); bip.close(); refused(talk(12), 'a'); bip = Bip(); bip.settled()
check('réglé entre-temps : la carte ne reste pas', state(12, 'working', 5), S(12))
finish(bip)
