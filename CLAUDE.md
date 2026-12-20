# Botsitter : règles du projet

**Botsitter** est l'app, **Bip** son premier personnage. Les identifiants (`local.bip.desktopbot`, `~/.bip`, `BIP_…`) gardent le premier nom, pour ne faire perdre à personne ses réglages ni ses autorisations.

## Release et debug

- **Botsitter** (`~/Applications/Botsitter.app`, `local.bip.desktopbot`) est la release : uniquement ce qui est fusionné dans `main`, installé par `./release.sh` (il compile une copie d'`origin/main`). Ne jamais installer la release depuis une branche de travail.
- **Botsitter Debug** (`~/Applications/Botsitter Debug.app`, `local.bip.desktopbot.debug`) sert à essayer ce qu'on développe : `./build.sh` depuis le dossier de travail. Il porte « DEBUG » sous ses pieds et dans la barre des menus.
- Seul un Bip compilé depuis `main` (`version` : « Botsitter · main 1a2b3c4 ») est sans étiquette. Tout autre porte « DEBUG », même avec l'identifiant de la release (image disque faite depuis une branche), et `build.sh` refuse d'installer la release hors de `main`.
- Les deux ne tournent jamais ensemble : en ouvrir un ferme l'autre. Vérifier lequel tourne avec `curl -s 127.0.0.1:47823/state` → `version`.

## Toujours par pull request

- Ce dépôt a commencé le 19 décembre 2026 par un seul commit. L'historique d'avant (`mohamedmmc/clawd-widget`) ne doit jamais y être poussé : toute branche part d'`origin/main`, et un ancien travail se reporte avec `git cherry-pick`.
- Tout changement arrive sur `main` par une pull request GitHub (`mohamedmmc/botsitter`). Jamais de commit, de merge ni de push direct sur `main`.
- Dès qu'une pull request est fusionnée, lancer `./release.sh` : Mohamed doit toujours avoir en release la dernière version de `main`. Vérifier ensuite que `version` dans `/state` donne le commit de `main` qui vient d'être fusionné.
- La fusion publie aussi l'image disque en release GitHub (`.github/workflows/release.yml`, quelques minutes) : c'est ce que les autres téléchargent. Vérifier qu'elle est bien sortie (`gh release list`).
- Puis lancer `./signer.sh` : il attend cette image, la contrôle et signe sa fiche. Sans signature, « Mettre à jour Botsitter » refuse la version chez tout le monde et renvoie au téléchargement. La clé est dans le trousseau de ce Mac : ne jamais l'afficher, ni la mettre dans un fichier, dans le dépôt ou chez GitHub.
- Dans les scripts, écrire `${NOM}` quand un caractère non ASCII suit (« … », « é ») : en UTF-8, le bash de macOS le prend pour la suite du nom.
- Un changement de comportement se teste dans `tests/` (`./tests/run.sh`), sur ce Mac avant la pull request puis sur ceux de GitHub. `tests/installation.sh` ne tourne que chez GitHub.
- Une fonctionnalité finie qui reste sur une branche n'est pas livrée : proposer sa pull request plutôt que de la laisser dormir.
