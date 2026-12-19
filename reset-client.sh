#!/bin/bash
# Remet ce Mac dans l'état d'un nouveau client, pour essayer Botsitter de bout en bout comme lui :
# l'image disque (./make-dmg.sh), l'installateur, la connexion à Claude Code, les autorisations.
#
# Ce qu'il défait :
#   - la connexion à Claude Code : seules ses entrées sortent de ~/.claude/settings.json,
#     une copie de l'ancien fichier reste à côté ;
#   - le lancement à l'ouverture de session ;
#   - les autorisations macOS données à Botsitter (Surveillance de l'entrée, Enregistrement de l'écran…) ;
#   - ses réglages (taille, coin, langue, installation terminée…) ;
#   - les Botsitter.app installés (et Bip.app, son ancien nom) (~/Applications, /Applications) : mis à la Corbeille.
# Ce qu'il garde : ~/.bip (le script du hook, sa clé, les sessions que Bip suivait). Les sessions Claude déjà ouvertes gardent la
# configuration qu'elles ont lue au démarrage ; elles continuent donc d'appeler ce script sans erreur.
#
# Après l'essai, ./release.sh remet la release (et met à la Corbeille la copie d'essai de /Applications).
#
# Il prépare ensuite l'image disque (make-dmg.sh) : il ne reste qu'à l'ouvrir.
#
# ./reset-client.sh        demande confirmation
# ./reset-client.sh --yes  sans question
set -euo pipefail
cd "$(dirname "$0")"

ID="local.bip.desktopbot"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

if [[ "${1:-}" != "--yes" ]]; then
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
  read -r -p "Remettre ce Mac à zéro pour Botsitter ? [o/N] " answer
  [[ "$answer" =~ ^[oOyY]$ ]] || { echo "Rien n'a été touché."; exit 1; }
fi

# One built from these sources: an older installed one wouldn't know --reset-client (it would start).
BIP_VARIANT=release ./build.sh --no-install >/dev/null

echo "→ Bip s'arrête…"
RUNNING='(Botsitter|Bip)( Debug)?\.app/Contents/MacOS/(Botsitter|Bip)$'    # both, and « Install Botsitter.app » from the disk image
pkill -f "$RUNNING" 2>/dev/null || true
for _ in $(seq 50); do pgrep -f "$RUNNING" >/dev/null || break; sleep 0.1; done

echo "→ Claude Code et ouverture de session…"
build.noindex/Botsitter.app/Contents/MacOS/Botsitter --reset-client

echo "→ Autorisations macOS…"
tccutil reset All "$ID" >/dev/null 2>&1 && echo "  remises à zéro" || echo "  ! tccutil a refusé (Réglages › Confidentialité et sécurité)"

echo "→ Réglages de Bip…"
defaults delete "$ID" >/dev/null 2>&1 && echo "  effacés" || echo "  aucun"

echo "→ Copies installées…"
found=0
for app in "$HOME/Applications/Botsitter.app" /Applications/Botsitter.app "$HOME/Applications/Bip.app" /Applications/Bip.app; do
  [[ -d "$app" ]] || continue
  found=1
  "$LSREG" -u "$app" 2>/dev/null || true
  mv "$app" "$HOME/.Trash/Botsitter $(date +%Y-%m-%d\ %H.%M.%S) $RANDOM.app"
  echo "  $app mis à la Corbeille"
done
(( found )) || echo "  aucune"

echo "✓ Ce Mac voit Botsitter pour la première fois."
./make-dmg.sh --no-build
cat <<'NEXT'
Maintenant, comme un client :
  open build.noindex/Botsitter.dmg   → double-clique sur « Install Botsitter » : il fait le reste
Après l'essai, ./release.sh remet la release de main.
NEXT
