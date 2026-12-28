#!/bin/bash
# L'image disque, installée comme chez quelqu'un : première installation, lancement, puis mise à jour par-dessus.
# Seulement sur un Mac neuf de GitHub. Il n'efface rien : si Bip ou ses réglages sont déjà là, il refuse.
#
# ./tests/installation.sh Botsitter.dmg "Botsitter · main 1a2b3c4"     l'image, et la version que /state doit donner
set -euo pipefail

DMG="$1"; WANT="$2"; ID=local.bip.desktopbot
APP=/Applications/Botsitter.app; PERSO="$HOME/Applications/Botsitter.app"; ANCIEN="$HOME/Applications/Bip.app"   # son nom jusqu'à la version 1.33
if [[ "${GITHUB_ACTIONS:-}" != true || -e "$APP" || -e "$PERSO" || -e "$ANCIEN" ]] || defaults read "$ID" >/dev/null 2>&1; then
  echo "✗ Cet essai demande un Mac neuf de GitHub, où Botsitter n'a jamais été installé. Rien n'a été touché." >&2; exit 1
fi
echo "macOS $(sw_vers -productVersion), $(uname -m)"

etat() {
  echo "--- état"; pgrep -fl 'Botsitter' || true; ls -d /Volumes/* "$APP" "$PERSO" "$ANCIEN" 2>/dev/null || true; defaults read "$ID" 2>/dev/null || true
  curl -s -m 3 127.0.0.1:47823/state | head -c 300 || true; echo
  find ~/Library/Logs/DiagnosticReports -iname '*Botsitter*' -exec head -c 3000 {} \; 2>/dev/null || true
}
verifie() { local quoi="$1"; shift; if "$@" >/dev/null 2>&1; then echo "ok   ${quoi}"; else echo "RATÉ ${quoi}"; etat; exit 1; fi; }
attends() {   # $1 : ce qu'on attend, puis la commande qui doit réussir (30 s au plus)
  local quoi="$1"; shift
  for _ in $(seq 150); do if "$@" >/dev/null 2>&1; then echo "ok   ${quoi}"; return 0; fi; sleep 0.2; done
  echo "RATÉ ${quoi}"; etat; exit 1
}
tourne()     { pgrep -f "^$1/Contents/MacOS/Botsitter\$"; }
arrete()     { ! tourne "$1"; }
quitte()     { pkill -f "^$1/Contents/MacOS/Botsitter\$" || true; attends "quitté : $(basename "$1")" arrete "$1"; }
version()    { curl -s -m 3 127.0.0.1:47823/state | python3 -c 'import json,sys; sys.exit(json.load(sys.stdin)["version"] != sys.argv[1])' "$WANT"; }
# Claude travaille (par le hook que l'app emporte) : Bip code, et dessine plusieurs images par seconde.
travaille()  { printf '{"hook_event_name":"UserPromptSubmit","session_id":"essai","cwd":"%s","prompt":"essai"}' "$HOME" | bash "$APP/Contents/Resources/bip-hook.sh"; }
rendu()      { curl -s -m 3 127.0.0.1:47823/state | python3 -c 'import json,sys; r = json.load(sys.stdin)["rendu"]; sys.exit(not ('"$1"'))'; }
muet()       { ! curl -s -m 3 127.0.0.1:47823/state; }
ejectee()    { [[ ! -d /Volumes/Botsitter ]]; }
reglage()    { [[ "$(defaults read "$ID" "$1" 2>/dev/null)" == "$2" ]]; }
absent()     { [[ ! -e "$1" ]]; }
sansmarque() { ! xattr -r "$1" | grep -q com.apple.quarantine; }
ouvre_image() {   # l'installateur s'ouvre directement à l'étape « Installation », qui copie Bip sans attendre de clic
  hdiutil attach -quiet -nobrowse "$DMG"
  defaults write "$ID" setupStep -int 1
  open "/Volumes/Botsitter/Install Botsitter.app"
}

echo "== première installation"
# Comme un fichier téléchargé par un navigateur, si ce Mac laisse ouvrir une app non signée par Apple.
if spctl --status 2>&1 | grep -q disabled; then
  xattr -w com.apple.quarantine "0081;$(printf %x "$(date +%s)");Safari;" "$DMG"; echo "     (image marquée « vient d'Internet »)"
fi
ouvre_image
attends "la copie installée a pris le relais" tourne "$APP"
attends "l'installateur de l'image s'est fermé" arrete "/Volumes/Botsitter/Install Botsitter.app"
attends "l'image disque est éjectée" ejectee
verifie "signature valide" codesign --verify --deep --strict "$APP"
verifie "aucune marque « vient d'Internet » sur la copie" sansmarque "$APP"
verifie "elle en est à l'étape Claude Code" reglage setupStep 2
verifie "Bip lui-même n'a pas encore démarré" muet

echo "== premier lancement"
quitte "$APP"
defaults write "$ID" setupDone -bool true
open "$APP"
attends "Bip tourne, en ${WANT}" version
travaille
# Une carte graphique qui ne suit pas ferait tomber l'app ici. Certains Mac de GitHub n'en ont pas : Bip y est en pixels.
if rendu 'r["couche_3d"].startswith("aucune")'; then echo "     (pas de carte graphique sur ce Mac : 3D pas essayée)"
else attends "il se dessine en 3D" rendu 'r["images_3d_par_s"] >= 1'; fi
verifie "et il tourne toujours" version

echo "== mise à jour d'une version déjà installée, dans ~/Applications et sous son ancien nom"
defaults write "$ID" style pixel
quitte "$APP"
mkdir -p "$HOME/Applications"; mv "$APP" "$ANCIEN"
/usr/libexec/PlistBuddy -c "Set :BipBuildRef ancien" "$ANCIEN/Contents/Info.plist"
ouvre_image
attends "Bip est revenu tout seul, en ${WANT}" version
verifie "là où il était installé" tourne "$PERSO"
verifie "jamais deux Bip" absent "$APP"
verifie "l'ancien nom a disparu" absent "$ANCIEN"
verifie "ses réglages sont gardés" reglage style pixel
verifie "pas d'étapes à refaire" reglage setupDone 1
attends "l'image disque est éjectée" ejectee
verifie "et il tourne toujours" version
echo "✓ Installation et mise à jour : tout passe"
