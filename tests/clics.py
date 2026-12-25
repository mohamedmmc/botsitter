"""Les boutons des cartes face au vrai Claude Code de ce Mac, dans un vrai terminal (pty) et un dossier personnel d'essai.
Un faux serveur lui répond à la place de l'API : aucun modèle, aucun compte, rien de dépensé."""
import fcntl, glob, http.server, pty, re, signal, struct, termios
from lib import *

# Le plus récent Claude Code installé ici (terminal ou app Claude).
real = os.path.expanduser('~')
number = lambda p: [int(x) for x in re.search(r'/(\d+\.\d+\.\d+)(/|$)', p)[1].split('.')]
found = [p for p in glob.glob(real + '/.local/share/claude/versions/*') + glob.glob(real + '/Library/Application Support/Claude/claude-code/*/**/claude', recursive=True)
         if re.search(r'/\d+\.\d+\.\d+(/|$)', p) and os.path.isfile(p) and os.access(p, os.X_OK)]
if not found: sys.exit('Claude Code n’est pas installé sur ce Mac : série impossible.')
CLAUDE = max(found, key=number); VERSION = '.'.join(map(str, number(CLAUDE)))
KEY = 'sk-ant-essai-' + '0' * 40        # une fausse clé, pour le faux serveur
print('     Claude Code', VERSION)

steps, results = {}, {}                 # par histoire : les outils que « Claude » appelle, et ce qu'ils ont donné

class API(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def out(self, body, kind='application/json'):
        self.send_response(200); self.send_header('content-type', kind); self.send_header('content-length', str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_HEAD(self): self.out(b'')
    def do_GET(self): self.out(b'{}')
    def do_POST(self):
        j = json.loads(self.rfile.read(int(self.headers.get('content-length', 0))) or b'{}')
        if 'count_tokens' in self.path: return self.out(b'{"input_tokens":10}')
        if '/v1/messages' not in self.path: return self.out(b'{}')
        m = re.search(r'HISTOIRE-([a-z]+)', json.dumps(j.get('messages', []))); step = dict(text='ok')
        if m and 'Write' in {t.get('name') for t in j.get('tools', [])}:
            done = [b for x in j['messages'] if isinstance(x['content'], list) for b in x['content'] if b.get('type') == 'tool_result']
            results[m[1]] = done; L = steps[m[1]]; step = L[len(done)] if len(done) < len(L) else dict(text='Fini.')
        if 'text' in step: block, delta, stop = dict(type='text', text=''), dict(type='text_delta', text=step['text']), 'end_turn'
        else: block, delta, stop = dict(type='tool_use', id='toolu_' + os.urandom(8).hex(), name=step['tool'], input={}), dict(type='input_json_delta', partial_json=json.dumps(step['input'])), 'tool_use'
        usage = dict(input_tokens=1200, cache_creation_input_tokens=800, cache_read_input_tokens=140000, output_tokens=40)
        msg = dict(id='msg_' + os.urandom(8).hex(), type='message', role='assistant', model=j.get('model'), content=[], stop_reason=None, stop_sequence=None, usage=usage)
        if not j.get('stream'):
            msg.update(content=[block | (dict(text=step['text']) if 'text' in step else dict(input=step['input']))], stop_reason=stop); return self.out(json.dumps(msg).encode())
        events = [dict(type='message_start', message=msg), dict(type='content_block_start', index=0, content_block=block), dict(type='content_block_delta', index=0, delta=delta),
                  dict(type='content_block_stop', index=0), dict(type='message_delta', delta=dict(stop_reason=stop, stop_sequence=None), usage=dict(output_tokens=40)), dict(type='message_stop')]
        self.out(''.join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events).encode(), 'text/event-stream')

server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), API); threading.Thread(target=server.serve_forever, daemon=True).start()

class Claude:
    def __init__(self, name, todo, mode='default'):
        steps[name] = todo; self.name = name; self.cwd = f'{HOME}/travail/{name}'; os.makedirs(self.cwd, exist_ok=True); self.screen = b''
        c = HOME + '/.claude/.claude.json'; j = json.load(open(c)) if os.path.exists(c) else {}
        j.update(hasCompletedOnboarding=True, lastOnboardingVersion=VERSION, theme='dark', customApiKeyResponses=dict(approved=[KEY[-20:]], rejected=[]))
        j.setdefault('projects', {})[self.cwd] = dict(hasTrustDialogAccepted=True, hasCompletedProjectOnboarding=True); json.dump(j, open(c, 'w'))
        self.sid = '00000000-0000-4000-8000-' + os.urandom(6).hex()
        env = dict(HOME=HOME, CLAUDE_CONFIG_DIR=HOME + '/.claude', PATH=f'{HOME}/bin:/usr/bin:/bin:/usr/sbin:/sbin', TERM='xterm-256color', LANG='en_US.UTF-8', USER='essai', SHELL='/bin/bash',
                   ANTHROPIC_BASE_URL=f'http://127.0.0.1:{server.server_port}', ANTHROPIC_API_KEY=KEY, CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC='1', DISABLE_AUTOUPDATER='1', DISABLE_TELEMETRY='1',
                   __CFBundleIdentifier='com.apple.Terminal', TMPDIR=os.environ.get('TMPDIR', '/tmp'))
        self.pid, self.fd = pty.fork()
        if self.pid == 0: os.chdir(self.cwd); os.execve(CLAUDE, ['claude', '--session-id', self.sid, '--permission-mode', mode, f'HISTOIRE-{name} vas-y'], env)
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 50, 140, 0, 0)); threading.Thread(target=self.read, daemon=True).start()
    def read(self):
        while True:
            try: b = os.read(self.fd, 65536)
            except OSError: return
            if not b: return
            self.screen += b
    def done(self, n, t=12): return until(lambda: len(results.get(self.name, [])) >= n, t)
    def stop(self):
        try: os.kill(self.pid, signal.SIGTERM)
        except OSError: pass
        for _ in range(60):
            if os.waitpid(self.pid, os.WNOHANG)[0]: return
            time.sleep(.05)
        os.kill(self.pid, signal.SIGKILL); os.waitpid(self.pid, 0)

def write(path): return dict(tool='Write', input=dict(file_path=f'{HOME}/Projets/{path}', content='x\n'))
def bash(command): return dict(tool='Bash', input=dict(command=command, description='essai'))
def exists(path): return os.path.exists(f'{HOME}/Projets/{path}')
def card(c, t=25):
    r = until(lambda: (lambda r: r if r and r['mode'] == 'card' and (r['allow_on'] or r['options']) else None)(bip.row(c.sid)), t)
    if not r: print('     écran de Claude Code :', re.sub(r'\x1b\[[0-9;?<>=]*[A-Za-z]|\x1b\][^\x07]*\x07', '', c.screen[-3000:].decode(errors='replace'))[-900:])
    return r
def click(what, c): r = bip('click', what, c.sid); return check(f'clic : {what}', r == 'ok', '' if r == 'ok' else r)

home(); os.makedirs(HOME + '/bin', exist_ok=True)
open(HOME + '/bin/npm', 'w').write('#!/bin/sh\necho "npm $*" >> "$HOME/npm.log"; echo "fait : $*"\n'); os.chmod(HOME + '/bin/npm', 0o755)

story('« Mettre à jour la connexion », branché par un Bip plus ancien')
SETTINGS = HOME + '/.claude/settings.json'; fresh = json.load(open(SETTINGS))['hooks']; MISSING = ['PreCompact', 'SubagentStop']
other = dict(hooks=[dict(type='command', command='/usr/bin/true')]); old = {k: v for k, v in fresh.items() if k not in MISSING}; old['Stop'] = old['Stop'] + [other]
json.dump(dict(model='opus', hooks=old), open(SETTINGS, 'w'), indent=2); open(HOME + '/.bip/bip-hook.sh', 'w').write('#!/bin/bash\n# ancien\nexit 0\n')
for f in ('bip-hook.sh', 'settings-snippet.json'): shutil.copy(f'{REPO}/hooks/{f}', HOME + '/Applications/Bip/' + f)
bip = Bip(); up = bip.item('Mettre à jour la connexion')
if check('le menu le propose', bool(up)):
    check('clic', bip('item', up['titre']) == 'ok'); h = json.load(open(SETTINGS))
    check('événements manquants ajoutés', all(any('bip-hook.sh' in x['command'] for g in h['hooks'].get(e, []) for x in g['hooks']) for e in MISSING))
    check('ses autres hooks et réglages intacts', other in h['hooks']['Stop'] and h['model'] == 'opus')
    check('script à jour', open(HOME + '/.bip/bip-hook.sh').read() == open(REPO + '/hooks/bip-hook.sh').read()); check('copie de l’ancien fichier gardée', any('bip-backup' in f for f in os.listdir(HOME + '/.claude')))
    check('plus rien à mettre à jour', bip.item('Mettre à jour la connexion') is None)
home(keep_key=True); os.makedirs(HOME + '/Projets/api')       # Claude ne propose d'ouvrir qu'un dossier qui existe

story('ouvrir un dossier, en « accept edits »'); c = Claude('dossier', [write('api/a.txt'), write('api/b.txt'), write('autre/c.txt')], 'acceptEdits')
if check('la carte arrive', bool(r := card(c))):
    check('bouton exact', r['always'] == 'Ouvrir ~/Projets/api · cette session', r['always']); click('always', c); c.done(2)
    check('les deux fichiers du dossier écrits, une seule demande', exists('api/a.txt') and exists('api/b.txt')); check('un autre dossier : il redemande', bool(card(c, 10)) and not exists('autre/c.txt'))
c.stop()
story('« Autoriser » ne vaut qu’une fois, puis « Refuser »'); c = Claude('fois', [write('fois/a.txt'), write('fois/b.txt')], 'acceptEdits')
if check('la carte arrive', bool(card(c))):
    click('allow', c); c.done(1); check('il redemande', bool(card(c, 10))); click('deny', c); c.done(2); R = results['fois']
    check('refus reçu par Claude', len(R) == 2 and bool(R[1].get('is_error')) and exists('fois/a.txt') and not exists('fois/b.txt')); until(lambda: bip.row(c.sid) and bip.row(c.sid)['mode'] != 'card', 5)
    bip('opened'); click('card', c); o = bip('opened'); check('clic sur la session : ouvre son terminal, cet onglet', len(o) == 1 and o[0].startswith('com.apple.Terminal /dev/ttys'), o)
c.stop()
story('ranger la carte avec « – »'); c = Claude('normal', [write('normal/a.txt')])
if check('la carte arrive', bool(r := card(c))):
    check('pas de « toujours » (Claude y joint un changement de mode)', r['always'] == '', r['always']); click('fold', c)
    check('rangée, rien n’est décidé', bool(until(lambda: bip.row(c.sid)['mode'] != 'card', 5)) and not results.get('normal') and not exists('normal/a.txt')); bip.far()
    click('card', c); check('un clic, elle revient', bool(card(c, 6))); click('allow', c); check('autorisé : fichier écrit', bool(until(lambda: exists('normal/a.txt'), 10)))
c.stop()
story('« Toujours npm run »'); c = Claude('regle', [bash('npm run build'), bash('npm run test')])
if check('la carte arrive', bool(r := card(c))):
    check('bouton exact', r['always'] == 'Toujours Bash(npm run *) · ce projet', r['always']); click('always', c); c.done(2); log = HOME + '/npm.log'
    check('les deux commandes lancées, une seule demande', os.path.exists(log) and open(log).read().split('\n')[-3:-1] == ['npm run build', 'npm run test'])
    f = c.cwd + '/.claude/settings.local.json'; check('règle gardée dans ce projet seulement', os.path.exists(f) and json.load(open(f))['permissions']['allow'] == ['Bash(npm run *)'])
c.stop()
story('question à choix'); c = Claude('question', [dict(tool='AskUserQuestion', input=dict(questions=[dict(question='Quelle base ?', header='Base', multiSelect=False, options=[dict(label=x, description='d ' + x) for x in ('SQLite', 'Postgres', 'MySQL')])]))])
if check('la carte arrive', bool(r := card(c))):
    check('les réponses sont sur la carte', len(r['options']) >= 3, r['options']); time.sleep(.8); click('option1', c); c.done(1); got = json.dumps(results.get('question', [])); check('Claude reçoit « Postgres »', 'Postgres' in got and 'SQLite' not in got)
c.stop()
story('plusieurs questions, plusieurs choix, tes propres mots')
def asks(text, *labels, several=False): return dict(question=text, header='Essai', multiSelect=several, options=[dict(label=x, description='d ' + x) for x in labels])
c = Claude('suite', [dict(tool='AskUserQuestion', input=dict(questions=[asks('Quels outils ?', 'Lint', 'Tests', 'Format', several=True), asks('Quelle base ?', 'SQLite', 'Postgres'), asks('Où ?', 'Vercel', 'OVH')]))])
if check('la carte arrive', bool(r := card(c))):
    ready = lambda step: until(lambda: (lambda r: r['etape'] == step and r['options_on'])(bip.row(c.sid)), 4)
    check('la première question', ready('1 sur 3')); click('option0', c); click('option2', c); click('send', c); check('la deuxième', ready('‹ 2 sur 3')); click('other', c); until(lambda: bip.row(c.sid)['champ'], 3)
    bip('type', c.sid, 'Plutôt « DuckDB »'); bip('type', c.sid, 'touche', 'retour'); check('la troisième', ready('‹ 3 sur 3')); check('rien n’est parti avant la fin', not results.get('suite')); click('option1', c); c.done(1)
    R = results.get('suite', []); got = json.dumps(R, ensure_ascii=False); check('Claude reçoit les trois réponses', all(x in got for x in ('Lint, Format', 'Plutôt « DuckDB »', 'OVH')) and 'Tests' not in got and not R[0].get('is_error'), got[:400])
c.stop()
story('des commandes laissées en fond : au travail jusqu’à la dernière'); later = lambda n: dict(tool='Bash', input=dict(command=f'npm run attendre; sleep {n}', description='essai', run_in_background=True))
os.makedirs(HOME + '/travail/fond/.claude', exist_ok=True); json.dump(dict(permissions=dict(allow=['Bash(*)'])), open(HOME + '/travail/fond/.claude/settings.local.json', 'w'))
c = Claude('fond', [later(5), later(10)]); S = lambda: bip('session', c.sid); seen = []
check('les deux tournent', bool(until(lambda: S().get('ligne') == '2 tâches en fond', 25)), S()); end = time.time() + 25
while time.time() < end and S().get('etat') != 'done': x = (S()['etat'], S()['ligne']); seen += [x] if x not in seen[-1:] else []; time.sleep(.05)
check('la première finit : toujours au travail', all(e == 'working' for e, _ in seen) and any(l == '1 tâche en fond' for _, l in seen), seen); check('la dernière : finie', S()['etat'] == 'done' and S()['ligne'] == 'Fini.', S())
c.stop()
story('« +N » et clic droit'); bip.far()
for i in range(6): hook(i, 'UserPromptSubmit', prompt='a')
until(lambda: bip('rows')['plus'], 5)
for name, r in (('clic sur « +N »', bip('click', 'more')), ('clic droit sur Bip', bip('rightclick'))): check(f'{name} : le menu s’ouvre', 'menu de' in r and int(r.split()[-2]) > 10, r)
for i in range(6): hook(i, 'SessionEnd')
finish(bip)
