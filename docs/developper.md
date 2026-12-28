# Botsitter côté code

**Botsitter** est l'app, **Bip** le personnage qui y vit. Les identifiants gardent son premier nom (`local.bip.desktopbot`, `~/.bip`) : en changer ferait perdre à chacun ses réglages et ses autorisations.

Compiler, tester, publier et modifier Botsitter. Pour simplement l'utiliser, c'est [par ici](../README.fr.md).

## Compiler depuis les sources

Deux versions peuvent être installées, jamais à l'écran en même temps (ouvrir l'une ferme l'autre) :

```bash
./release.sh      # Botsitter, la release : la dernière version de main sur GitHub → ~/Applications/Botsitter.app
./build.sh        # Botsitter Debug : ce que tu développes, depuis ce dossier → ~/Applications/Botsitter Debug.app
```

Il faut `git clone` (pas « Download ZIP » : `release.sh` lit `main` avec git) et Xcode 26 ou ses Command Line Tools (`xcode-select --install`).

- **Botsitter** (`local.bip.desktopbot`) ne contient que ce qui est fusionné dans `main` : `release.sh` compile une copie exacte d'`origin/main`, quoi qu'il y ait dans ton dossier de travail. À relancer après chaque pull request fusionnée.
- **Botsitter Debug** (`local.bip.desktopbot.debug`) porte une étiquette **DEBUG** sous ses pieds et « debug » à côté de son icône dans la barre des menus ; sa branche et son commit sont en haut de son menu, et dans `version` de `curl -s 127.0.0.1:47823/state`. La première fois, il reprend les réglages de Bip ; ensuite chacun garde les siens. Ses autorisations macOS sont à donner une fois, comme pour Bip.
- **Seul un Bip compilé depuis `main` n'a pas d'étiquette** (`version` : « Botsitter · main 1a2b3c4 »). Tout autre la porte, même avec l'identifiant de la release : une image disque faite depuis une branche ne peut pas passer pour la release. `build.sh` refuse d'installer la release hors de `main` : c'est le rôle de `./release.sh`.

Au premier lancement, l'**installateur** s'ouvre (voir plus bas) : c'est lui qui demande, une par une et en expliquant pourquoi, les autorisations ci-dessous. Tant qu'il n'est pas terminé, Bip ne démarre pas du tout.

L'autorisation **Surveillance de l'entrée** : c'est elle qui laisse Bip suivre tes doigts pendant les swipes entre bureaux. Sans elle, il ne réagit qu'une fois le nouveau bureau arrivé (il le dit, et son menu propose « Suivre les swipes en direct : autoriser Botsitter… »).

Pour qu'elle ne se perde pas :
- il n'y a qu'**une** copie installée de chacun, toujours `~/Applications/Botsitter.app` et `~/Applications/Botsitter Debug.app` ; `build.sh` fait oublier à macOS les autres copies (anciens builds), sinon il peut rouvrir la mauvaise ;
- l'app est signée par son identifiant (`local.bip.desktopbot`, `local.bip.desktopbot.debug`) et non par l'empreinte du binaire, qui change à chaque compilation : l'autorisation reste valable d'un build à l'autre ;
- Bip est toujours relancé avec `open`, jamais en lançant le binaire depuis un terminal : il emprunterait alors les autorisations du terminal, et un oubli passerait inaperçu.

Pour qu'il voie s'il cache quelque chose ([« Oups, pardon ! »](details.md#ce-quil-fait)), il demande aussi **Enregistrement de l'écran et de l'audio système**. Une fois cochée, quitte et rouvre Bip (macOS ne la lui donne qu'au lancement suivant). Sans elle, il ne bouge simplement pas.

Si l'autorisation semble cochée mais que `/state` dit `autorisation_surveillance_entree: non` (entrée laissée par un ancien build), supprime Botsitter de la liste (bouton −) ou lance `tccutil reset ListenEvent local.bip.desktopbot`, puis relance Bip : il la redemande.

`./build.sh --no-install` compile seulement, dans `build.noindex/Botsitter.app` ; `./release.sh --no-install` vérifie que `main` compile.

### Installateur

Sur un Mac où Bip n'a jamais été installé (ou remis à zéro), et chaque fois qu'il est ouvert depuis l'image disque, l'app est un **installateur** et rien d'autre : une fenêtre, une icône dans le Dock, un menu pour quitter. Bip lui-même (le personnage, l'écoute de Claude Code, son menu) ne démarre qu'avec le dernier bouton, « Lancer Botsitter ». Fermer la fenêtre avant quitte l'installateur sans rien lancer ; à la prochaine ouverture, il reprend à la même étape, au même endroit.

Les étapes défilent à gauche, comme l'installateur du Mac, à côté de **Bip en 3D, en direct**, qui vit chaque étape : il arrive en courant et salue, court sur place pendant la copie, tape sur son portable pour Claude Code, lève la main pour une autorisation, a les yeux en cœur quand elle est donnée, danse sous les confettis à la fin ; il suit la souris des yeux et saute à chaque choix. Il n'est dessiné que quand il bouge (30 à 60 images/s au plus) et plus du tout quand la fenêtre est cachée ; tout s'arrête avec l'installateur.

1. **Bienvenue** : choix de la langue (appliquée tout de suite).
2. **Installation** : il se copie dans `/Applications` (ou `~/Applications` si `/Applications` est fermé en écriture), en arrêtant un Bip déjà lancé. Rien à glisser. Puis la copie installée prend le relais dans la même fenêtre, au même endroit, et éjecte l'image disque.
3. **Claude Code** : « Connecter » (ou « Mettre à jour ») en un clic, état affiché ; « Plus tard » possible (ce n'est pas une autorisation macOS).
4. **Swipes** et 5. **Écran** : **obligatoires**, pas de « Plus tard » : « Continuer » n'apparaît qu'une fois l'interrupteur allumé. Une petite fenêtre Réglages dessinée montre l'interrupteur à allumer. « Ouvrir Réglages » ajoute Botsitter à la liste de macOS et ouvre la bonne page ; la fenêtre de l'installateur se réduit alors en une petite carte collée à Réglages, toujours au-dessus (elle ne disparaît jamais) : quoi activer, Bip qui lève la main vers Réglages, son icône à glisser dans la liste s'il n'y est pas. Dès que c'est autorisé, elle reprend sa taille, cochée. La vérification se fait une fois par seconde par une copie neuve du binaire (`Botsitter --check-access`), car macOS ne prévient une app déjà lancée de certaines autorisations qu'après un redémarrage. Si macOS propose « Quitter et rouvrir », « Plus tard » suffit ; s'il rouvre quand même, l'installateur reprend à cette page.
6. **À ton goût** : taille, style, ouverture de session, son, bulles (appliqués au lancement).

Puis « Lancer Botsitter » : Bip démarre pour la première fois, en vrai, et dit bonjour dans son coin.

Les images fixes de Bip (aperçus, Mac sans Metal) sont rendues par `build.sh` depuis la scène 3D (`setup-*.png` dans Resources, `Sources/SetupArt.swift`). Aperçu de toutes les pages, en français et en anglais, clair et sombre : `build.noindex/Botsitter.app/Contents/MacOS/Botsitter --setup-preview dossier`. Planche des mouvements de Bip dans l'installateur, image par image : `… --setup-bip planche.png`.

Les personnages de l'encoche ouverte aussi (`team-*.heic`, `Sources/TeamArt.swift`) : cinq petites boucles chacun, une seconde environ, et cinq scènes pour celui qui est seul (endormi, le bâillement joué une fois, la marche à 30 images/s, le regard levé, assis), 1,8 Mo en tout, dessinées depuis les mêmes scènes 3D par quatre processus à la fois (`… --team dossier bip`), une dizaine de secondes de plus à la compilation. Vivant, chacun coûterait environ 70 Mo et un accroc de 160 à 450 ms à sa première image ; en boucle, c'est macOS qui tourne les pages, et seul celui que tu regardes bouge.

### Essayer comme un client

```bash
./reset-client.sh   # ce Mac redevient celui d'un nouveau client (demande confirmation), puis prépare l'image disque
open build.noindex/Botsitter.dmg
```

`./make-dmg.sh` seul refait l'image disque sans rien remettre à zéro.

- `make-dmg.sh` fabrique l'image disque : une fenêtre avec une seule icône, « Install Botsitter » (la même app, renommée), à double-cliquer, sur un fond dessiné par l'app (`--dmg-background`). Pas de dossier Applications ni de glisser-déposer : l'installateur s'en charge. La mise en page passe par Finder : la première fois, macOS demande s'il peut être piloté. Refusé, l'image disque marche quand même, sans le joli fond.
- `reset-client.sh` défait la connexion à Claude Code (seules les entrées de Bip, avec une copie du fichier), l'ouverture de session, les autorisations macOS, les réglages de Bip, et met les Botsitter.app installés à la Corbeille. Il garde `~/.bip`, que les sessions Claude déjà ouvertes continuent d'appeler.
- L'app de l'image disque contient les deux puces, Apple et Intel (`BIP_PUCES="arm64 x86_64"`, réunies par `lipo`) : un seul téléchargement, une seule mise à jour, environ 1 Mo de plus. Partout ailleurs, `build.sh` ne compile que pour la puce de ce Mac, deux fois plus vite. Sur un Mac Apple, la moitié Intel s'essaie par Rosetta : `arch -x86_64 build.noindex/Botsitter.app/Contents/MacOS/Botsitter --art dossier`. Sur une pull request, GitHub installe aussi l'image sur un vrai Mac Intel (`macos-26-intel`).
- L'image disque contient la release (`local.bip.desktopbot`), compilée depuis ce dossier : faite depuis une branche, Bip y porte l'étiquette **DEBUG** et sa branche, pour qu'on ne la prenne pas pour la release. Après l'essai, `./release.sh` remet la release de `main` dans `~/Applications` et met à la Corbeille la copie d'essai de `/Applications`, pour qu'il n'y ait toujours qu'une copie de chacun.
- L'image disque n'est pas signée par Apple (Developer ID) : ouverte sur ce Mac, elle passe ; téléchargée, macOS la bloque une fois et il faut l'autoriser (voir [le README](../README.fr.md#-questions)). L'app copiée dans Applications ne garde pas la marque « vient d'Internet » de l'image : on n'a pas à l'autoriser deux fois.

Bip n'a pas d'icône dans le Dock : il se contrôle depuis son icône dans la barre des menus, ou par clic droit sur lui.

## Tests et publication

```bash
./tests/run.sh                    # toutes les séries, environ 8 minutes
./tests/run.sh sessions limites   # seulement celles-ci
```

Un Bip d'essai à part, fait du vrai code : son port, ses réglages en mémoire, son propre dossier personnel. Ton Bip, tes réglages et ton Claude Code ne sont pas touchés. Les clics passent par sa vraie fenêtre, et les réponses par le vrai script des hooks.

- `mise-a-jour` : l'avis de nouvelle version et « Mettre à jour Botsitter », avec un faux GitHub et une fausse app : la bonne version, puis tout ce qui doit être refusé sans rien changer (autre clé, fichier abîmé, version plus ancienne, réseau coupé…).
- `limites` : les limites d'usage, dans le menu, les réglages et l'encoche (l'alerte à 90 %, puis à 100 %), avec un faux Claude Code.
- `reglages` : le menu, qui doit rester étroit, et chaque choix de la fenêtre de réglages (ouverte hors de l'écran).
- `sessions` : menu, trajets, cartes autorisées et refusées, écran verrouillé, balade.
- `finies` : la croix d'une session finie ou arrêtée sur une erreur (au-dessus de sa tête, en colonne quand il est caché, dans l'encoche) : elle part sans ouvrir Claude, et la croix ne s'ouvre jamais sous la souris.
- `fond` : des tâches laissées en fond, avec ce que le vrai Claude Code envoie : au travail jusqu'à la dernière, un serveur ou un guetteur qui ne comptent pas, un sous-agent, un redémarrage de Bip.
- `questions` : les questions de Claude sur la carte (un choix, plusieurs, tes propres mots, plusieurs questions), et la carte rangée tant que tu as cette discussion sous les yeux. Avec `CLAVIER=1`, et toujours chez GitHub, elle vérifie aussi que le champ prend vraiment le clavier puis le rend : celui de ce Mac est pris une seconde.
- `acces` : contrôler le Mac (jamais de boutons), ouvrir un site, choisir un dossier : la carte quand l'app Claude attend ta réponse, rien si c'est déjà accordé ou refusé par Claude, et tout ce qui la range.
- `viens` : « Viens ici », la poursuite, le clic qui l'envoie dans un coin, le retour sans clic.
- `encoche` : y aller et en revenir (menu, réglages, à la main, d'un clic), au lancement suivant, de quel côté selon la place dans la barre des menus, la cache-cache derrière la caméra (et quand il n'y joue pas). L'encoche est fausse, la même sur tous les Mac ; l'île des MacBook Pro de fin 2026 aussi.
- `equipe` : l'encoche fermée (les points, l'ouverture qui attend une pause, la discussion que tu as sous les yeux, le temps de lire ce qui a fini, le relais) et ouverte (un personnage par session, le détail de celle qu'on survole, les questions répondues là, lui qu'on en sort, et seul : sa sieste, son réveil, puis lui qui suit ta souris). Un clic qui glisse, un double clic et un bouton relâché sans que macOS le dise ne le laissent jamais sous l'encoche. Avec `SOURIS=1`, et toujours chez GitHub, elle refait ces gestes avec la vraie souris : celle de ce Mac est prise une vingtaine de secondes.
- `cachette` : bulles en arc autour de lui, visible ou caché, cartes à côté de lui, coups d'œil, vidéo en plein écran.
- `verrou` : lui sur l'écran verrouillé (rien sans l'option, le compte des sessions et jamais leur nom, l'économiseur et le retour devant lui, la veille, le déverrouillage ; dans un coin, puis dans l'encoche avec ses points et sa languette ; « toujours dans l'encoche » ou non), sur un faux verrouillage.
- `personnages` : le choix dans les réglages, et pour chacun sa taille, ses coins, ses cachettes, ses bulles et ses phrases.

`tests/preparer.py` détourne ce qui toucherait au Mac (souris, réglages, fenêtres ouvertes). Si le code qu'il cherche a changé, il s'arrête et dit lequel.

À chaque pull request, GitHub (`.github/workflows/release.yml`) fabrique l'image disque, l'installe puis la met à jour sur des Mac neufs (macOS 15 et 26, `tests/installation.sh`), et y lance toutes ces séries. À chaque fusion dans `main`, il refait l'image, la réinstalle de la même façon sur macOS 26, puis publie la [release](https://github.com/mohamedmmc/botsitter/releases) `2.N`, une de plus à chaque fusion (2.0 est la première version de ce dépôt).

```bash
./signer.sh         # après chaque fusion : signe la version publiée, pour « Mettre à jour Botsitter »
./signer.sh --cle   # une fois : crée la clé dans le trousseau, et donne sa moitié publique
```

`signer.sh` attend que GitHub ait publié l'image, la télécharge, vérifie que c'est bien `main` et la bonne version, puis ajoute à la release une fiche signée (`Botsitter.update.json` : version, taille, empreinte SHA-256, signature Ed25519, par `signer.swift`). L'app la vérifie avec la clé publique écrite dans `Sources/SelfUpdate.swift`, sans bibliothèque à ajouter (CryptoKit). La clé privée reste dans le trousseau du Mac qui publie : ni dans le dépôt, ni chez GitHub. Une version pas signée n'est jamais installée toute seule. La clé perdue, il faut en créer une autre : les versions déjà installées refusent alors la suite, et chacun retélécharge une fois l'image à la main.

## Les images du README

`./docs/images.sh` les refait toutes (`docs/images/`), avec le vrai moteur 3D de Bip, son installateur et de vraies captures d'un Bip d'essai sur un faux bureau. Les images où il y a des mots existent dans chaque langue (`docs/images/en`, `docs/images/fr`). À relancer quand il change de tête. Il faut macOS 14 et `brew install webp`.

Le README est en anglais (`README.md`) et en français (`README.fr.md`) : un changement dans l'un se fait aussi dans l'autre.

## Personnaliser

- Textes : `Sources/Lang/French.swift` et `Sources/Lang/English.swift` ; ce que dit chaque personnage : `FrenchVoices.swift` et `EnglishVoices.swift`, à côté
- Ajouter une langue : copier `English.swift` et `EnglishVoices.swift`, tout traduire, ajouter la langue dans `Language` (`Sources/Lang/Texts.swift`) et son code dans `CFBundleLocalizations` (`Info.plist`). Le compilateur refuse une traduction incomplète.
- Ajouter un personnage : un cas dans `Hero` (`Sources/Hero.swift`) avec ses mesures (`Build` : sa tête, sa largeur, jusqu'où il se cache derrière un bord), une classe `HeroRig` qui le construit et l'anime (`HeroRonin.swift`, `HeroRivet.swift` et `HeroOmega.swift` servent d'exemples, `HeroKit.swift` a les formes et les matières), et sa voix dans chaque langue. Le compilateur réclame ce qui manque ; le menu et les essais le prennent tout seuls
- Couleurs de Bip : `Palette` dans `Sources/Sprite.swift`
- Dessin du bot (grille 14 × 9) : `Sprite.draw` dans `Sources/Sprite.swift`
- Comportements et probabilités : `nextActivity` dans `Sources/Bot.swift` (ce qu'il a choisi parmi ses trois derniers choix, hors repos, est trois fois moins probable)

Relance `./build.sh` après chaque modification (Botsitter Debug), puis `./release.sh` une fois la pull request fusionnée (Botsitter).

Aperçu de toutes les poses : `~/Applications/Botsitter.app/Contents/MacOS/Botsitter --preview poses.png` (3D, course et regard vers le haut compris : `--snapshot3d poses3d.png`, suivi de `ronin`, `rivet` ou `omega` pour un autre ; émotions avant / après : `--emotions3d dossier`)

## Consommation

Bip ne dessine une image que quand il bouge vraiment à l'écran (plus d'un demi-pixel) : 60 images/s quand il saute, danse ou court, quand il code une image par touche enfoncée ou relâchée et par coup d'œil (environ 8 par seconde, 6 une fois plus de 3 minutes au travail, ta souris loin : il relit alors un peu plus longtemps entre deux rafales ; environ 5 quand il lit, où ses yeux vont de mot en mot et sa tête ne tourne que deux fois par ligne, aucune quand il attend une commande), au repos environ 4 quand ta souris est près de lui (ses bras se balancent un peu) et moins d'une toutes les deux secondes quand elle est loin (seuls sa respiration et ses clignements le font bouger), aucune endormi. Sa respiration est un léger étirement de sa couche, fait par le compositeur de macOS, sans redessiner la 3D. Entre deux images, sa pose est calculée à chaque tour de boucle mais SceneKit n'est pas touché : ses nœuds ne sont écrits que pour une image à dessiner, ce qui divise environ par deux le calcul de la 3D à chaque tour au repos. La 3D passe par une couche Metal (le chemin d'affichage le plus direct de macOS), et les images intermédiaires du lissage ne quittent pas la puce graphique (7 Mo de moins en dessinant, 17 en Énorme) ; son ombre au sol est un polygone flou calculé à la main (pas de passe d'ombre), ses reflets viennent d'une petite image de 128 pixels. Les confettis de la fête sont une seule géométrie construite au lancement, que la carte graphique fait tomber : plus rien n'est recalculé à chaque image (environ 30 % de calcul en moins pendant une fête). Sa boucle tourne à 60 Hz quand il bouge, 30 quand ta souris est à moins de 160 points de lui, qu'il cligne ou que sa bulle de parole apparaît ou s'efface (pas entre les deux : son verre ne bouge pas), 15 sinon. Un bouton de souris tenu loin de lui (une sélection de texte, une fenêtre déplacée à l'autre bout de l'écran) n'y change rien ; à moins de 160 points, elle passe à 60, pour qu'il s'efface à temps devant ce que tu fais glisser. Quand Claude attend ta réponse, il agite la main 6 s puis la tient levée : le rendu retombe à environ 4 images/s.

**Endormi, sans personne devant le Mac** : après 5 minutes sans une touche, un clic ni un mouvement de souris, il ne fait plus de z et sa respiration s'arrête : plus rien ne bouge à l'écran, et sa boucle tourne 4 fois par seconde, assez pour qu'une seule touche le réveille (moins de 0,3 s après) ; sa respiration reprend là où elle s'était arrêtée. Pareil s'il s'est endormi caché derrière un bord. Pendant une vidéo en plein écran, il n'est pas là du tout : rien n'est dessiné, et sa boucle fait un tour toutes les 2 secondes, comme quand l'écran est verrouillé. Avant, endormi, un z partait toutes les 8 s (2,4 s de boucle à 30 Hz et de calque redessiné 20 fois par seconde) et sa respiration changeait la couche 5 à 7 fois par seconde (11 en Énorme). `esquive.comportement.absence.sieste` dans `/state` le dit.

**Écran verrouillé, écrans en veille ou autre session ouverte** : personne ne le voit, il ne dessine plus rien et sa boucle tourne une fois toutes les 2 s (il continue de suivre tes sessions Claude et de faire la sieste). Ses bulles ne sont plus touchées, même quand une session change : ce qui s'est passé entre-temps (nouvelle carte, session finie) s'affiche en une fois dès que l'écran revient, et les boutons d'une carte attendent alors 0,6 s. Il regarde sous lui dès que l'écran revient.

**Avec « Sur l'écran verrouillé »** (`Sources/LockScreen.swift`), celui du bureau se repose de la même façon : c'est un autre lui qui se montre, dans sa propre fenêtre, faite au verrouillage ; dans l'encoche, avec le même noir (`NotchEar`) et la même languette (`NotchTongue`) que sur le bureau, chacun dans une fenêtre à part. Elle ne reçoit que des nombres, donc aucun nom ne peut y arriver. macOS range l'écran verrouillé dans un espace de niveau 300 et ses notifications juste au-dessus, à 400 : elle va dans un espace à 400 (`FixedSpace`, comme sa place au-dessus des bureaux, à 20). 60 images par seconde pour un geste, 30 quand il code ou attend, 15 endormi, aucune pendant l'économiseur ou la veille des écrans (macOS n'annonce la fin de l'économiseur, `screensaver.didstop`, qu'une fois le mot de passe accepté : c'est `screenLockUIIsShown`, envoyé quand l'heure et le champ s'affichent, qui le fait revenir) ; sa 3D est rendue au déverrouillage. `ecran_verrouille` de `/state` garde les chiffres de la dernière fois (où, durée, images, part d'un cœur), pour les lire une fois déverrouillé.

Mesuré sur M3 Pro. Bip entier, écran verrouillé : 34 Mo, 0,1 % d'un cœur (0,2 % pendant que des sessions Claude envoient leurs événements). La 3D seule, sur un banc d'essai : 158 Mo en codant (211 avant), au repos 80 Mo en moyenne souris loin (157 souris près), 57 Mo endormi (le pilote graphique rend sa mémoire une seconde après la dernière image : moins il dessine, plus souvent il la rend), GPU 0,6 % en codant, 0,04 % au repos souris loin, 0 endormi. Style Pixel : environ 2 % d'un cœur, 35 Mo ; il garde en mémoire ses 64 dernières poses dessinées, pas plus (9 Mo à la taille par défaut, 37 Mo en Énorme ; sans limite, elles montaient jusqu'à 86 Mo, 340 Mo en Énorme, puis étaient toutes redessinées d'un coup), la tête qui tourne comprise (une cinquantaine de dessins, au lieu d'un nouveau à chaque tour). Chaque image affichée coûte aussi un peu au compositeur de macOS (WindowServer), d'où le rendu adaptatif.

Au repos, ses clignements étaient l'essentiel de ce que la 3D dessinait : chacun réveillait le pilote graphique, qui gardait alors une quarantaine de Mo de plus (mesuré : 120 Mo en clignant, 80 sans). Maintenant, dès qu'il est immobile depuis une seconde, ses yeux fermés sont dessinés une fois hors écran, par une seconde caméra qui voit des yeux fermés là où la première voit les yeux ouverts, et gardés en petite image posée sur ses yeux (la paupière). Un clignement ne fait plus que la montrer 0,13 s, sans rien dessiner : 74 Mo en moyenne au repos, aucune image 3D, et le même clignement à l'œil. Dès que quelque chose d'autre bouge, la paupière est oubliée et il cligne en 3D comme avant. `rendu.clignements_sans_3d` de `/state` les compte.

Les autres personnages suivent les mêmes règles : rien n'est dessiné quand rien de leur corps ne bouge, flotter ne redessine rien (macOS déplace l'image), et ce qui peut durer (une commande, Claude qui t'attend) vient par petites touches espacées. Mesuré sur l'app installée pendant que Claude travaille, l'esquive coupée : Bip 1,9 % d'un cœur, Omega 2,9 %, Ronin 3,1 %, Rivet 3,5 %. La 3D seule, sur un banc d'essai : au repos, autant que Bip (1 ms de processeur par seconde) ; endormis, aucune image.

Dans l'encoche, la cache-cache coûte environ 15 % d'un cœur pendant ses 3,2 s, toutes les 3 à 6 minutes : moins de 0,2 % en moyenne ; au repos, rien de plus (0,5 à 0,85 %, contre 0,95 avant). Ouverte, sans session, il ne coûte rien de plus immobile (0,7 à 1,2 %) et environ 4 % pendant qu'il te suit sans arrêt (mesuré sur le Bip d'essai).

Une bulle réduite en pastille ne touche son verre (teinte, arrondi, texte) que quand ce qu'elle montre change vraiment : une session qui enchaîne les outils ne le fait pas recalculer (compteurs dans `verre` de `/state` ; `matiere` : passages du flou au verre).

En 3D, la couche où il est dessiné s'arrête juste après ce qu'il dessine du côté de ses bulles (ses bras, son portable, l'ombre de la lumière à sa droite), et la colonne de bulles commence au-delà : le verre n'a plus rien sous lui qui change à chaque image. Mesuré pendant qu'il code, une bulle posée sur cette couche coûtait à WindowServer un point de CPU de plus (5,75 % → 6,78 %), autant que Bip lui-même. Ses bulles de session en arc et sa bulle de parole, elles, sont au-dessus de sa tête, là où la couche montait aussi (il saute, il lève les bras) : tant qu'il ne bouge pas jusque-là, la couche est coupée juste sous le verre, et rendue entière dès qu'il saute, lève la main ou fait la fête. L'arc s'écarte assez de sa tête pour qu'aucune pastille ne descende plus bas qu'elle (`Perch.clear`) ; seule exception, cinq pastilles autour d'un Bip minuscule dans un coin du haut, où la place manque. Mesuré avec quatre sessions au travail, en alternance avec l'ancienne colonne : pas de différence visible, ni pour Bip ni pour WindowServer. Seuls les confettis, qui tombent un peu plus large, reprennent toute la largeur le temps qu'ils durent. `rendu.couche_3d` de `/state` donne la largeur de la couche, le côté où elle s'arrête et si elle est coupée au-dessus de sa tête. Pendant une longue course (« Viens ici », une balade), ses bulles de session sont rangées et reviennent à l'arrivée : leur verre serait recalculé à chaque pas ; pas si Claude a besoin de toi, ni pour un petit pas de côté. La zone de Bip est aussi assez large, en taille Énorme, pour son ombre et son portable, qui y étaient coupés à droite.

Le hook ne fait presque jamais attendre Claude : les événements fréquents partent en arrière-plan (`"async": true`) ; Claude n'attend que les rares (message envoyé, fin de tour, erreur, Échap, fin de session), moins de 10 ms chacun, et les demandes d'autorisation, qui attendent ta réponse sur la carte. Un événement part par `bash` lui-même, sans lancer `curl` : 7 ms au lieu de 16, et 4 ms de processeur au lieu de 11 (mesuré, 100 événements de 1,5 Ko). Au-delà de 1 Mo (un énorme fichier écrit), `bash` est plus lent que `curl` (39 ms au lieu de 18 pour 1 Mo), en arrière-plan. Chaque événement coûte quelques millisecondes à Bip, hors de son fil principal (celui qui l'anime) : il y est lu et décodé à part, dans l'ordre d'arrivée, et le fil principal ne reçoit que les quelques champs qui servent. Le résultat d'un outil (un fichier lu ou écrit en entier, la sortie d'une commande) n'est même pas décodé, seulement sauté : 6 ms pour 8 Mo, au lieu de 27 pour le décoder. Le texte d'une carte d'autorisation (lignes ajoutées, fichier réécrit) n'est préparé que quand Claude demande vraiment l'autorisation, une seule fois par demande, plus à chaque outil ni à chaque événement des autres sessions.

Une demande d'autorisation en attente ne coûte rien non plus : côté hook, un `curl` endormi sur une connexion locale ; côté Bip, une connexion ouverte et, pour une commande seulement, un coup d'œil toutes les 2 s aux processus lancés par Claude (une fraction de milliseconde).

« Oups, pardon » ne coûte rien entre deux changements de fenêtre : rien ne tourne en continu. À chaque changement, une seule capture de **son coin** (sans lui, un pixel par point, en gris, environ 360 × 360 points) est analysée hors du fil principal en moins d'une milliseconde ; un clic ailleurs ne coûte qu'un coup d'œil à la liste des fenêtres, et un défilement ne fait que noter l'heure (la capture vient une fois la page arrêtée), et seulement si la fenêtre qui défile touche son coin : un défilement loin de lui ne déclenche rien. Une longue lecture ne le fait pas regarder à chaque pause : après deux regards de suite qui n'ont rien changé, il attend 2 s entre deux s'il est dans son coin ; poussé ou caché, où un regard ne sert plus qu'à savoir s'il peut revenir, 3 s, puis 10. Tout autre changement (app, bureau, fenêtre, clic) le fait regarder tout de suite et remet ce compte à zéro. Et quand un regard ne peut servir à rien (option décochée, mode balade, écran verrouillé), il n'écoute plus les défilements du tout ; l'écoute revient d'elle-même (`esquive.defilements` de `/state` : `ecoute`, `ecart_entre_deux_regards_s`). Les calculs comptent par cases de 4 points dans un tampon rendu au système aussitôt après : la mémoire ne grossit pas d'une vérification à l'autre. Il compte les petits contours (lettres, icônes, images) et ignore les longues lignes droites (bords de fenêtres, séparateurs).

Caché derrière un bord, il n'en dépasse qu'un liseré : il n'est redessiné qu'une fois par seconde, et sa fenêtre ne bouge, avec ses bulles, que le quart de seconde où il sort jeter un œil ou rentre (leur arc se resserre autour de ce qui dépasse de lui pendant ce même quart de seconde : `Sources/Perch.swift`). Mesuré avec trois sessions au travail : environ 2 images par seconde, 1,8 % d'un cœur caché contre 2,1 % dans son coin. Une vidéo en plein écran n'est cherchée que si une app est en plein écran : un regard par seconde, 0,08 ms tant qu'aucun lecteur ne joue. Son humeur, ses heures habituelles et le mode discret n'ajoutent ni minuterie ni écoute : une lecture du compteur de frappe de macOS par seconde et quelques calculs par minute, dans la boucle qui tourne déjà (écrits dans ses réglages au plus toutes les 5 minutes), plus un coup d'œil à la liste des fenêtres à chaque changement d'app ou de bureau.
