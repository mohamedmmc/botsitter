"""Ce que partagent les séries d'essais : lancer le Bip d'essai, lui parler, jouer une session Claude, vérifier."""
import json, math, os, shutil, socket, subprocess, sys, threading, time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR = os.environ.get('BIP_ESSAIS') or sys.exit('À lancer par ./tests/run.sh')
NAME = os.path.basename(sys.argv[0])[:-3]
HOME = f'{DIR}/{NAME}'                  # le dossier personnel de l'essai : jamais le tien
BIN = HOME + '/Applications/Bip/bip-essai'
with socket.socket() as s:
    s.bind(('127.0.0.1', 0)); PORT = str(s.getsockname()[1])
ENV = dict(HOME=HOME, PATH='/usr/bin:/bin', CLAUDE_CODE_SESSION_ATTENDED='1')
N = str(os.getpid())
started, bad = time.time(), 0


def story(title): print('== ' + title, flush=True)

def check(name, ok, info=''):
    global bad
    bad += not ok
    print('ok  ' if ok else 'RATÉ', name, f'({info})' if info != '' else '', flush=True)
    return ok

def finish(bip=None):
    if bip: bip.close()
    print('TOUT PASSE' if not bad else f'{bad} ÉCHEC(S)', f'en {time.time() - started:.0f} s', flush=True)
    sys.exit(bool(bad))

def until(f, timeout=15, every=.05):
    """La première réponse utile de f, ou la dernière si le temps est écoulé."""
    end = time.time() + timeout
    while time.time() < end:
        r = f()
        if r: return r
        time.sleep(every)
    return f()


def home(keep_key=False):
    """Un dossier personnel neuf, Bip déjà branché à Claude Code. keep_key : avec la clé que Bip a créée en démarrant."""
    key = open(HOME + '/.bip/key').read() if keep_key else None
    for d in ('.claude', '.bip', 'Projets', 'travail'):
        shutil.rmtree(f'{HOME}/{d}', ignore_errors=True); os.makedirs(f'{HOME}/{d}')
    os.makedirs(os.path.dirname(BIN), exist_ok=True)
    if not os.path.exists(BIN): shutil.copy(DIR + '/bip-essai', BIN)
    os.chmod(HOME + '/.bip', 0o700)
    if key:
        with open(os.open(HOME + '/.bip/key', os.O_CREAT | os.O_WRONLY, 0o600), 'w') as f: f.write(key)
    with open(HOME + '/.bip/bip-hook.sh', 'w') as f: f.write(open(REPO + '/hooks/bip-hook.sh').read().replace('47823', PORT))
    os.chmod(HOME + '/.bip/bip-hook.sh', 0o755)
    shutil.copy(REPO + '/hooks/settings-snippet.json', HOME + '/.claude/settings.json')


class Bip:
    """Le Bip d'essai (tests/swift/Main.swift) : bip('commande', …) donne sa réponse."""
    def __init__(self, **env):
        self.errors = HOME + '/bip.err'
        self.p = subprocess.Popen([BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=open(self.errors, 'w'), text=True,
                                  env=dict(HOME=HOME, CFFIXED_USER_HOME=HOME, PATH='/usr/bin:/bin', PORT=PORT, TMPDIR=os.environ.get('TMPDIR', '/tmp'), **env))
        self.lock = threading.Lock()

    def __call__(self, *command):
        with self.lock:
            try: self.p.stdin.write(json.dumps([str(x) for x in command]) + '\n'); self.p.stdin.flush()
            except BrokenPipeError: pass
            for line in self.p.stdout:
                if line.startswith('{"r"'): return json.loads(line)['r']
        sys.exit('Le Bip d’essai s’est arrêté : ' + open(self.errors).read()[-1500:])

    def row(self, sid): return self('rows')['rangs'].get(sid)
    def card(self, sid, timeout=5): return until(lambda: (lambda r: r if r and r['mode'] == 'card' else None)(self.row(sid)), timeout)
    def ready(self, sid, timeout=5): return until(lambda: (self.row(sid) or {}).get('allow_on'), timeout)
    def far(self): return self('mouse', -5000, -5000)
    def items(self):
        def flat(m): return [x for i in m for x in [i] + flat(i.get('menu', []))]
        return flat(self('menu'))
    def item(self, start): return next((i for i in self.items() if i['titre'].startswith(start)), None)
    def switch(self, title):
        """Cet interrupteur de ses réglages : {on, actif}, ou None."""
        return next((s[title] for s in (self('page', n)['interrupteurs'] for n in range(5)) if title in s), None)
    def settled(self):
        """Son bonjour fini : les bords de l'écran (x0, y0, x1, y1)."""
        return until(lambda: (lambda b: b if b['act'] != 'wave' else None)(self('bot')), 12)['bornes']
    def close(self): self.p.stdin.close(); self.p.wait(8)


# Une session Claude, jouée par le vrai script des hooks.
def sid(i): return f'essai-{i}-{N}'

def hook(i, event, app=None, **more):
    """app : l'identifiant de l'app où la session tourne (Terminal, l'app Claude…)."""
    subprocess.run(['/bin/bash', HOME + '/.bip/bip-hook.sh'], text=True, env=ENV | (dict(__CFBundleIdentifier=app) if app else {}),
                   input=json.dumps(dict(session_id=sid(i), hook_event_name=event, cwd=f'/tmp/projet{i}', **more)))

def ask(i, wait=40, tool='Bash', **given):
    """Claude demande l'autorisation de lancer « npm test » (ou cet outil) : ce que le hook répondra est dans .stdout."""
    p = subprocess.Popen(['/bin/bash', HOME + '/.bip/bip-hook.sh', 'ask', str(wait)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=ENV)
    p.stdin.write(json.dumps(dict(session_id=sid(i), hook_event_name='PermissionRequest', cwd=f'/tmp/projet{i}', tool_name=tool, tool_input=given or dict(command='npm test'))))
    p.stdin.close()
    return p

def distance(a, b): return math.hypot(a[1] - b[1], a[2] - b[2])      # entre deux images de « track »
