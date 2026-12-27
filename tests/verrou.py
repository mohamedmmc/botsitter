"""Lui sur l'écran verrouillé : seulement si on l'a demandé, avec le nombre de sessions et jamais leur nom."""
from lib import *

home(); bip = Bip(); X0, Y0, X1, Y1 = bip.settled(); bip.far(); bip('spot', 3); until(lambda: bip('bot')['coin'] == 'en bas à droite' and bip('bot')['act'] != 'walk', 6)
info = lambda: bip('locked')
def lock(on=1, what='verrou'): bip('lock', what, on)
def mood(m, t=5): return until(lambda: info()['humeur'].startswith(m), t)
def says(s, t=5): return until(lambda: info().get('dit') == s, t)
SECRET = 'Rachat de la société Dupont'

story('sans l’option'); lock(); time.sleep(.4)
check('rien sur l’écran verrouillé', not info()['a_l_ecran'] and not info().get('visible')); lock(0)

story('avec'); hook(9, 'UserPromptSubmit', prompt=SECRET); hook(9, 'Stop', last_assistant_message='Fini.'); time.sleep(.5)
bip('switch', "Sur l'écran verrouillé"); bip('pageclose'); check('l’option seule ne montre rien', not info()['a_l_ecran']); lock()
check('il est là, en 3D, et fait coucou', bool(until(lambda: info()['a_l_ecran'] and info()['visible'], 3)) and info()['en_3d'] and info()['humeur'] == 'hello', info())
x0, y0, x1, y1 = info()['cadre']; check('dans son coin, en bas à droite', abs(x1 - X1) < 2 and y0 <= Y0 and x1 > x0, info()['cadre'])
check('les clics et le clavier le traversent', info()['clics_au_travers'] and not info()['clavier'])
check('une session finie avant : tu le sais déjà', info()['dit'] == '', info()['dit']); check('rien à dire : il dort', bool(mood('asleep')))

story('les sessions'); hook(1, 'UserPromptSubmit', prompt=SECRET); hook(1, 'PreToolUse', tool_name='Bash', tool_input=dict(command='echo ' + SECRET, description=SECRET))
check('une au travail : il code', bool(says('1 session au travail')) and bool(mood('coding')), info()['dit'])
hook(2, 'UserPromptSubmit', prompt=SECRET); check('deux', bool(says('2 sessions au travail')), info()['dit'])
p = ask(1, 20, command='rm ' + SECRET); check('une question : la main levée, vers le milieu de l’écran', bool(says("1 session t'attend · 1 au travail")) and info()['humeur'].startswith('asking(-1'), (info()['dit'], info()['humeur']))
words = ' '.join(info()['mots']); check('aucun nom, aucune commande', 'attend' in words and not any(w in words for w in ('Rachat', 'Dupont', 'projet', 'echo', 'rm ')), words)
check('sur le bureau, sa carte attend ton retour', bip.card(sid(1), .3) is None); p.kill(); hook(1, 'SessionEnd'); hook(2, 'Stop', last_assistant_message='Fini.')
check('une vient de finir : la fête', bool(says('1 session terminée')) and bool(mood('party', 1)), (info()['dit'], info()['humeur'])); check('puis il t’attend, debout', bool(mood('calm', 8)))

story('économiseur et veille')
for what in ('economiseur', 'veille'):
    lock(1, what); a = info(); time.sleep(.6); b = info(); check(f'{what} : parti, plus une image', not b['a_l_ecran'] and not b['visible'] and a['images'] == b['images'], (a['images'], b['images']))
    lock(0, what); check('de retour', bool(until(lambda: info()['a_l_ecran'], 2)) and says('1 session terminée', 1), info()['dit'])

story('verrouillé par l’économiseur'); lock(0); check('ce qu’il a coûté est noté', info()['duree_s'] > 3 and info()['images'] > 30, info()); until(lambda: not info()['en_3d'], 2); hook(4, 'UserPromptSubmit', prompt=SECRET); time.sleep(.3)
lock(1, 'economiseur'); lock(); time.sleep(.8); check('l’économiseur a l’écran : il n’y est pas', not info()['a_l_ecran'] and not info().get('visible'), info())
hook(4, 'Stop', last_assistant_message='Fini.'); time.sleep(.5); lock(1, 'heure'); q = until(lambda: info()['a_l_ecran'] and info()['visible'], 1)
check('l’heure et le mot de passe arrivent, l’économiseur tourne encore : il est là', bool(q) and info()['economiseur'], info()); check('et dit ce qui a fini pendant', says('1 session terminée', 1), info()['dit'])
lock(0, 'heure'); time.sleep(.5); check('il ne clignote pas pendant le déverrouillage', info()['a_l_ecran']); check('l’heure s’en va, l’économiseur reprend l’écran : parti', bool(until(lambda: not info()['a_l_ecran'] and not info()['visible'], 2)), info())
lock(1, 'heure'); check('elle revient : lui aussi', bool(until(lambda: info()['a_l_ecran'], 1))); lock(1, 'veille'); check('écrans en veille : parti', not info()['a_l_ecran']); lock(0, 'veille'); check('rallumés : de retour', bool(until(lambda: info()['a_l_ecran'], 1)))
lock(0, 'heure'); lock(0, 'economiseur'); lock(0); check('déverrouillé : plus rien', bool(until(lambda: not info()['visible'] and not info()['en_3d'], 2)), info())
time.sleep(1.1); lock(1, 'economiseur'); lock(); time.sleep(.3); lock(0, 'economiseur'); time.sleep(.2); seen = info()['a_l_ecran']; lock(0); time.sleep(.5); check('Touch ID pendant l’économiseur : il ne se montre pas pour rien', not seen and not info()['a_l_ecran'], (seen, info()))
lock(1, 'economiseur'); lock(); time.sleep(.2); lock(0, 'economiseur'); check('l’économiseur s’arrête, l’écran reste verrouillé : il arrive', bool(until(lambda: info()['a_l_ecran'], 2))); lock(1, 'heure'); lock(0, 'heure'); time.sleep(1.3); check('sans économiseur, l’heure s’en va : il reste', info()['a_l_ecran'])

story('en haut à gauche'); lock(0); bip('spot', 0); until(lambda: bip('bot')['coin'] == 'en haut à gauche' and bip('bot')['act'] != 'walk', 6); lock(); until(lambda: info()['visible'], 3)
f = info()['cadre']; check('dans ce coin, sous la batterie et le Wi-Fi', f[0] == X0 and 20 < bip('bot')['haut'] - f[3] < 60, f)

story('déverrouillé'); lock(0); check('parti, sa 3D rendue', bool(until(lambda: not info()['visible'] and not info()['en_3d'], 2)), info())
lock(); check('reverrouillé : ce qui a fini est déjà connu', bool(until(lambda: info()['a_l_ecran'], 3)) and info()['dit'] == '', info()['dit'])
bip('lockstill', 1); hook(3, 'UserPromptSubmit', prompt='a'); says('1 session au travail'); hook(3, 'Stop', last_assistant_message='Fini.'); check('« Réduire les animations » : un coucou, pas de fête', bool(says('1 session terminée')) and info()['humeur'] == 'hello', info()['humeur'])
lock(0); bip.close()

story('il vit dans l’encoche : il y reste'); bip = Bip(ENCOCHE='dedans'); bip.settled(); bip.far(); MID, TOP = (X0 + X1) / 2, bip('bot')['haut']
bip('switch', "Sur l'écran verrouillé"); bip('pageclose'); until(lambda: bip('notch')['dedans'], 4); body = bip('bot')['corps']; lock(); until(lambda: info()['a_l_ecran'], 3); q = info(); f = q['cadre']
check('à la même place que sur le bureau', q['ou'] == 'encoche' and abs((f[0] + f[2]) / 2 - (body[0] + body[2]) / 2) < 2 and f[3] >= TOP and f[1] >= TOP - 40, (f, body))
check('l’oreille noire autour de lui, sans point ni languette', len(q['oreille']) == 2 and q['oreille'][1] > MID + 92 and q['points'] == [] and q['languette'] == '', (q['oreille'], q['points'], q['languette']))
check('les clics traversent tout', q['sous_les_clics'] and not q['clavier'])
hook(1, 'UserPromptSubmit', prompt=SECRET); hook(2, 'UserPromptSubmit', prompt=SECRET); check('deux au travail : deux points, pas de languette', bool(until(lambda: info()['points'] == ['work', 'work'], 5)) and info()['languette'] == '', info()['points'])
p = ask(1, 20, command='rm ' + SECRET); check('une question : la languette descend, le point rouge d’abord', bool(until(lambda: info()['languette'] == "1 session t'attend · 1 au travail", 5)) and info()['points'] == ['wait', 'work'], (info()['languette'], info()['points']))
check('la main levée, sans bond ni confettis', info()['humeur'].startswith('asking(1'), info()['humeur']); check('elle remonte, le point reste', bool(until(lambda: info()['languette'] == '', 8)) and info()['points'] == ['wait', 'work'])
lock(1, 'veille'); check('écrans en veille : plus rien à l’écran', bool(until(lambda: info()['fenetres'] == 0, 2)), info()['fenetres']); p.kill(); hook(1, 'SessionEnd'); hook(2, 'Stop', last_assistant_message='Fini.'); time.sleep(.5); check('une nouvelle pendant la veille n’y change rien', info()['fenetres'] == 0)
lock(0, 'veille'); check('l’écran revient : la languette dit ce qui s’est passé', bool(until(lambda: info()['languette'] == '1 session terminée', 3)) and info()['points'] == ['done'], (info()['languette'], info()['points']))
lock(0); check('déverrouillé : plus rien', bool(until(lambda: info()['fenetres'] == 0 and not info()['en_3d'], 2)), info()['fenetres']); check('sur le bureau, il est toujours dans l’encoche', bip('notch')['dedans'] and bip('notch')['oreille'])
hook(5, 'UserPromptSubmit', prompt=SECRET); time.sleep(.3); lock(1, 'economiseur'); lock(); hook(5, 'Stop', last_assistant_message='Fini.'); time.sleep(.6); check('verrouillé par l’économiseur : rien à l’écran', info()['fenetres'] == 0, info()['fenetres'])
lock(1, 'heure'); check('l’heure arrive : dans l’encoche, sa languette dit ce qui a fini', bool(until(lambda: info()['languette'] == '1 session terminée', 2)) and info()['ou'] == 'encoche' and info()['points'] == ['done'], (info()['languette'], info()['ou'], info()['points'])); lock(0, 'economiseur'); lock(0); until(lambda: info()['fenetres'] == 0, 2)
IN = "Verrouillé, toujours dans l'encoche"; bip('switch', IN); bip('pageclose'); lock(); check('sans « toujours dans l’encoche » : il y vit, il y reste', until(lambda: info()['a_l_ecran'], 3) and info()['ou'] == 'encoche', info()['ou']); lock(0); bip.close()

story('il vit dans un coin, sur un Mac à encoche'); bip = Bip(ENCOCHE='1'); bip.settled(); bip.far(); bip('spot', 2); until(lambda: bip('bot')['coin'] == 'en bas à gauche' and bip('bot')['act'] != 'walk', 6)
def where(): lock(); until(lambda: info()['a_l_ecran'], 3); q = info(); return q['ou'], q
def unlock(): lock(0); return until(lambda: info()['fenetres'] == 0, 2)
home_ = lambda: (bip('bot')['coin'], bip('notch')['dedans'], bip('notch')['chez_lui']); before = home_()
bip('switch', "Sur l'écran verrouillé"); bip('pageclose'); ou, q = where(); f = q['cadre']
check('verrouillé : dans l’encoche, sans rien cocher', ou == 'encoche' and f[3] >= TOP and f[1] >= TOP - 40 and abs((f[0] + f[2]) / 2 - MID) < 140, (ou, f)); check('avec son oreille noire', len(q['oreille']) == 2, q['oreille'])
hook(1, 'UserPromptSubmit', prompt=SECRET); check('et un point par session', bool(until(lambda: info()['points'] == ['work'], 5)), info()['points']); hook(1, 'SessionEnd')
check('déverrouillé : plus rien là-haut', unlock()); check('sur le bureau, il n’a pas quitté son coin', home_() == before and before == ('en bas à gauche', False, False), home_())
for i, side in ((1, -1), (2, 1)): bip('cote', i); bip('pageclose'); f = where()[1]['cadre']; check('à gauche de l’encoche si tu l’as choisi' if side < 0 else 'à droite de même', ((f[0] + f[2]) / 2 - MID) * side > 0, f); unlock()
bip('switch', IN); bip('pageclose'); ou, q = where(); check('option décochée : il reste dans son coin', ou == 'bas-gauche' and q['cadre'][0] == X0 and q['oreille'] == [], (ou, q['cadre'], q['oreille'])); unlock()
bip('spot', 1); until(lambda: bip('bot')['coin'] == 'en haut à droite' and bip('bot')['act'] != 'walk', 6); check('ou dans celui où tu l’as mis', where()[0] == 'haut-droite', info()['ou']); unlock()
bip('switch', "Se balade sur l'écran"); bip('pageclose'); bip('drag', X0 + (X1 - X0) * .25, Y0 + (Y1 - Y0) * .3, .5); bip.far(); ou = where()[0]; b = bip('bot')
check('en balade, posé en bas à gauche : le coin le plus proche', ou == 'bas-gauche' and b['x'] < MID, (ou, b['x'], b['y'])); unlock(); bip('switch', "Se balade sur l'écran")
bip('switch', IN); bip('pageclose'); check('recochée : de nouveau dans l’encoche', where()[0] == 'encoche', info()['ou']); unlock()
finish(bip)
