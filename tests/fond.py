"""Des tâches laissées en fond : la session reste au travail (orange) jusqu’à la dernière, puis elle a fini (vert)."""
from lib import *

home(); bip = Bip(); bip.settled(); bip.far()
S = lambda i: bip('session', sid(i))
state = lambda i, want, t=5: bool(until(lambda: S(i).get('etat') == want, t))
line = lambda i, want, t=5: bool(until(lambda: S(i).get('ligne') == want, t))
def shell(id, command='npm test', status='running'): return dict(id=id, type='shell', status=status, description='essai', command=command)
def agent(id): return dict(id=id, type='subagent', status='running', description='essai', agent_type='general-purpose')
def stop(i, *tasks, said='Fini.'): hook(i, 'Stop', last_assistant_message=said, background_tasks=list(tasks), session_crons=[])
def wake(i, id): hook(i, 'UserPromptSubmit', prompt=f'<task-notification>\n<task-id>{id}</task-id>\n<status>completed</status>\n</task-notification>')
def start(i): hook(i, 'UserPromptSubmit', prompt='a')

# Ce que le vrai Claude Code (2.1.358) envoie : chaque tâche qui finit réveille Claude, qui rend la main aussitôt.
story('trois tâches, qui finissent une à une'); start(1); stop(1, shell('a'), shell('b'), agent('c'), said='La lumière est prête.')
check('Claude rend la main : toujours au travail', state(1, 'working')); check('sa ligne dit ce qui tourne', line(1, '3 tâches en fond'), S(1)['ligne'])
check('Bip travaille avec elle', bool(until(lambda: bip('bot')['act'] == 'code', 5)), bip('bot')['act']); seen = set()
for id, left in (('a', [shell('b'), agent('c')]), ('b', [agent('c')])):
    wake(1, id); seen.add(S(1)['etat']); stop(1, *left); end = time.time() + 1
    while time.time() < end: seen.add(S(1)['etat']); time.sleep(.05)
check('une finit, puis une autre : jamais « fini »', seen == {'working'}, seen); check('il en reste une', line(1, '1 tâche en fond'), S(1)['ligne']); check('ni fête ni confettis', not bip('bot')['confettis'])
bip('passe', 1200); check('vingt minutes sans un mot : toujours au travail', S(1)['etat'] == 'working')
hook(1, 'Notification', notification_type='idle_prompt', message='Claude is waiting for your input'); time.sleep(.3); check('« Claude attend » ne l’arrête pas', S(1)['etat'] == 'working')
hook(1, 'PreToolUse', tool_name='Read', tool_input=dict(file_path='/tmp/a'), tool_use_id='t1', agent_id='c'); time.sleep(.3); check('un outil du sous-agent : sa ligne ne bouge pas', line(1, '1 tâche en fond'), S(1)['ligne'])
wake(1, 'c'); stop(1, said='Tout est prêt.'); check('la dernière finit : la session aussi', state(1, 'done')); check('avec son résumé', line(1, 'Tout est prêt.'), S(1)['ligne']); check('sa durée compte tout le travail', S(1)['depuis'] > 1200, S(1)['depuis'])

story('ce qui n’est pas du travail'); start(2); stop(2, shell('s', 'cd site && npm run dev')); check('un serveur laissé ouvert : finie tout de suite', state(2, 'done'), S(2))
check('elle le dit', line(2, 'Terminé · 1 tâche en fond'), S(2)['ligne'])
start(2); stop(2, shell('s', 'cd site && npm run dev'), shell('v')); check('avec une vraie tâche à côté : au travail', state(2, 'working')); check('le serveur ne compte pas', line(2, '1 tâche en fond'), S(2)['ligne'])
start(2); stop(2, shell('x', status='completed')); check('une tâche déjà finie ne compte pas', state(2, 'done'), S(2))
for command, server in (('npm run dev > /tmp/log 2>&1', True), ('exec python3 -m http.server 8771 --bind 127.0.0.1', True), ('exec node /tmp/serveur-dev.mjs /tmp', True), ('PORT=3000 npx vite --host', True), ('npm start', True),
                        ('npm test', False), ('npm run build', False), ('npx vite build', False), ('npx vitest run', False), ('npm run dev & sleep 5; npx playwright test', False), ('npm run dev-check', False), ('node server.test.js', False), ('until curl -s localhost:3000; do sleep 1; done', False)):
    check(f'{"serveur" if server else "travail"} : {command}', bip('serveur', command) == server)

story('un guetteur, jamais fini'); start(3); stop(3, shell('g', 'until pmset -g batt | grep -q 40%; do sleep 60; done')); check('d’abord au travail', state(3, 'working'))
bip('passe', 1800); check('après une demi-heure : toujours', S(3)['etat'] == 'working'); bip('passe', 1900); check('après une heure sans rien d’autre : finie', S(3)['etat'] == 'done', S(3))
start(3); stop(3, shell('g'), shell('h')); check('une nouvelle tâche : au travail', state(3, 'working')); wake(3, 'h'); stop(3, shell('g')); check('elle finit, il ne reste que le guetteur : finie', state(3, 'done'), S(3))

story('un sous-agent'); start(4); hook(4, 'SubagentStart', agent_id='z'); stop(4, agent('z')); check('il travaille : elle aussi', state(4, 'working'))
hook(4, 'SubagentStop', agent_id='z', background_tasks=[agent('z'), shell('y')]); time.sleep(.3); bip('passe', 300); check('il s’arrête en laissant sa propre commande : toujours au travail', S(4)['etat'] == 'working', S(4))
hook(4, 'SubagentStop', agent_id='z', background_tasks=[agent('z')]); time.sleep(.3); check('il finit : Claude va reprendre, pas encore « fini »', S(4)['etat'] == 'working'); bip('passe', 70); check('Claude ne reprend pas : finie', S(4)['etat'] == 'done', S(4))

story('sans tâche, comme avant'); start(5); stop(5, said='Voilà.'); check('finie', state(5, 'done') and line(5, 'Voilà.'), S(5))
start(5); hook(5, 'Stop', last_assistant_message='Voilà.'); check('un Claude Code qui ne dit rien des tâches : finie', state(5, 'done'), S(5))

def yes(i, p): bip.card(sid(i)); bip('hover', sid(i)); bip.ready(sid(i)); bip('click', 'allow', sid(i)); p.stdout.read(); bip.far()
story('une demande après la fin de son tour'); start(7); stop(7); state(7, 'done'); p = ask(7); state(7, 'waiting'); yes(7, p); check('tu réponds : elle est au travail', state(7, 'working'), S(7))
bip('passe', 70); check('une minute sans un mot : elle n’a pas fini pour autant', S(7)['etat'] == 'working', S(7)); bip('passe', 900); check('un quart d’heure : elle se repose, sans dire qu’elle a fini', S(7)['etat'] == 'idle', S(7))
start(8); stop(8, agent('q')); state(8, 'working'); p = ask(8); check('son sous-agent te demande quelque chose', state(8, 'waiting'), S(8)); yes(8, p); check('tu réponds : toujours sa tâche en fond', state(8, 'working') and line(8, '1 tâche en fond'), S(8)); stop(8); check('puis finie', state(8, 'done'))

story('Bip redémarre pendant ce temps'); start(6); stop(6, shell('k')); state(6, 'working'); bip.close(); bip = Bip(); bip.settled()
check('toujours au travail, avec sa tâche', S(6).get('etat') == 'working' and line(6, '1 tâche en fond'), S(6)); wake(6, 'k'); stop(6); check('puis finie', state(6, 'done'))
finish(bip)
