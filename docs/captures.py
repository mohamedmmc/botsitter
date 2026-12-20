"""Les captures du README : un Bip d'essai (celui des tests) sur un faux bureau, avec des sessions Claude inventées.
captures.py <dossier des images> <langue> [encoche]      (« encoche » : celle de l'encoche ouverte, seule)"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + '/tests')
from lib import *

OUT, LANG = sys.argv[1:3]
ONLY = sys.argv[3:] == ['encoche']
DONE, BUG, PAGE, SHOP, CART, SAID = {
    'en': ('Translate the site', 'Fix the cart bug', 'Redo the home page', 'shop', 'cart.js', 'Done.'),
    'fr': ('Traduire le site en anglais', 'Corriger le bug du panier', "Refaire la page d'accueil", 'boutique', 'panier.js', 'Fini.'),
}[LANG]
def says(i, event, title, project, **more):
    return json.dumps(dict(session_id=sid(i), hook_event_name=event, session_title=title, cwd=f'/tmp/{project}', **more))
def tell(*a, **more): subprocess.run(['/bin/bash', HOME + '/.bip/bip-hook.sh'], text=True, env=ENV, input=says(*a, **more))

def start(**env):
    """Un Bip d'essai tout neuf, et l'appareil photo pour lui."""
    global bip, cam
    shutil.rmtree(HOME, ignore_errors=True)         # celui d'avant
    home()
    claude = HOME + '/.local/share/claude/versions'; os.makedirs(claude); os.makedirs(HOME + '/.local/bin')
    shutil.copy(REPO + '/tests/faux-claude', claude + '/2.1.400'); os.symlink(claude + '/2.1.400', HOME + '/.local/bin/claude')
    open(HOME + '/mode', 'w').write('connecte'); open(HOME + '/journal', 'w').close()
    for f in os.listdir(DIR):
        if f.startswith('team-'): shutil.copy(f'{DIR}/{f}', os.path.dirname(BIN))      # son équipe, dessinée d'avance
    bip = Bip(LANGUE=LANG, **env); bip.settled(); bip.far()
    cam = subprocess.Popen([DIR + '/photographe', str(bip.p.pid)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
def stop(): cam.stdin.close(); bip.close()
def camera(order):
    cam.stdin.write(order + '\n'); cam.stdin.flush()
    l = cam.stdout.readline().strip()
    if l != 'ok': sys.exit(f'photo ratée ({order}) : {l}')
def asks(i, title, project, command):
    p = subprocess.Popen(['/bin/bash', HOME + '/.bip/bip-hook.sh', 'ask', '30'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=ENV)
    p.stdin.write(says(i, 'PermissionRequest', title, project, tool_name='Bash', tool_input=dict(command=command))); p.stdin.close()
    return p

def corner():
    start()
    camera('fond 0 0 640 330 262')
    tell(2, 'UserPromptSubmit', DONE, SHOP, prompt='a'); tell(2, 'Stop', DONE, SHOP, last_assistant_message=SAID)
    tell(1, 'UserPromptSubmit', BUG, SHOP, prompt='a')
    tell(1, 'PreToolUse', BUG, SHOP, tool_name='Edit', tool_use_id='t1', tool_input=dict(file_path=f'/tmp/{SHOP}/{CART}', old_string='a', new_string='b'))
    tell(0, 'UserPromptSubmit', PAGE, SHOP, prompt='a')
    until(lambda: len(bip('rows')['ordre']) == 3 and not bip('rows')['mot'] and not bip('bot')['parole'], 20)      # le résumé de la session finie s'est replié en ✓, et Bip se tait
    p = asks(0, PAGE, SHOP, 'npm test')
    bip.ready(sid(0)); time.sleep(1.6)
    camera(f'photo {OUT}/carte.png')
    bip('click', 'allow', sid(0)); p.wait(10); bip.far(); time.sleep(1.5)      # répondue, elle rejoint les autres au-dessus de sa tête
    camera('fond 0 0 500 400 222'); bip.far(); bip('hover', sid(1)); time.sleep(1.5); camera(f'photo {OUT}/bulle.png')
    bip.far(); bip('menulive', 1); camera('fond 0 218 500 400')
    t = threading.Thread(target=lambda: bip('menulive', 5)); t.start(); time.sleep(1.4); camera(f'photo {OUT}/menu.png menu'); t.join()
    stop()

def notch():
    """L'encoche ouverte : quatre sessions, et l'une d'elles qui demande."""
    start(ENCOCHE='dedans')
    ask_, look, test, done = {'en': ('Cart bug', 'Home page', 'Payments', 'Translation'), 'fr': ('Bug panier', 'Accueil', 'Paiement', 'Traduction')}[LANG]
    talk = HOME + '/.claude/projects/x'; os.makedirs(talk, exist_ok=True)       # ce que contient son contexte
    with open(talk + '/a.jsonl', 'w') as f: f.write(json.dumps(dict(type='assistant', message=dict(model='claude', usage=dict(input_tokens=84000)))) + '\n')
    for i, t in enumerate((ask_, look, test, done)): tell(i, 'UserPromptSubmit', t, SHOP, prompt='a', transcript_path=talk + '/a.jsonl')
    tell(1, 'PreToolUse', look, SHOP, tool_name='Edit', tool_use_id='t1', tool_input=dict(file_path=f'/tmp/{SHOP}/app.css', old_string='a', new_string='b'))
    tell(2, 'PreToolUse', test, SHOP, tool_name='Read', tool_use_id='t2', tool_input=dict(file_path=f'/tmp/{SHOP}/pay.ts'))
    tell(3, 'Stop', done, SHOP, last_assistant_message=SAID)
    until(lambda: len(bip('rows')['ordre']) == 4 and not bip('rows')['mot'], 20)
    bip('menulive', 1)          # ses limites
    camera('ecran 640 330')
    p = asks(0, ask_, SHOP, 'npm test'); bip.ready(sid(0))
    bip('teamhover', sid(0)); until(lambda: bip('team')['toute'], 5); time.sleep(1.2)
    camera(f'photo {OUT}/encoche.png')
    bip('hover', sid(0)); bip.ready(sid(0)); bip('click', 'allow', sid(0)); p.wait(10)
    stop()

if not ONLY: corner()
notch()
