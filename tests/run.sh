#!/bin/bash
# Les essais de Bip : le vrai code, dans un Bip d'essai à part (son port, ses réglages en mémoire, un dossier
# personnel à lui). Ton Bip, tes réglages et ton Claude Code ne sont pas touchés ; un petit Bip apparaît à l'écran
# le temps des essais.
#
# ./tests/run.sh                  toutes les séries (environ 5 min)
# ./tests/run.sh sessions limites seulement celles-ci
# ./tests/run.sh clics            avec le vrai Claude Code de ce Mac, sans compte ni modèle (pas dans « toutes »)
# ./tests/run.sh --compiler DIR   compile seulement le Bip d'essai, dans DIR/bip-essai
# BIP_ESSAI=/chemin/bip-essai ./tests/run.sh …   avec un Bip d'essai déjà compilé
set -euo pipefail
cd "$(dirname "$0")/.."

compiler() {   # $1 : le programme à écrire
  local src; src="$(mktemp -d "${TMPDIR:-/tmp}/bip-src.XXXXXX")"
  python3 tests/preparer.py "$PWD" "$src/Sources"
  swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" "$src"/Sources/*.swift -o "$1"
  rm -rf "$src"
}

if [[ "${1:-}" == "--compiler" ]]; then
  mkdir -p "$2"; compiler "$2/bip-essai"; echo "✓ $2/bip-essai"; exit 0
fi

# Pas dans $TMPDIR : il passe par un lien (/var → /private/var), ce qu'un vrai dossier personnel ne fait pas, et Bip
# n'offre pas d'ouvrir un dossier atteint ainsi.
DIR="$(mktemp -d /private/tmp/bip-essais.XXXXXX)"
trap 'rm -rf "$DIR"' EXIT
if [[ -n "${BIP_ESSAI:-}" ]]; then cp "$BIP_ESSAI" "$DIR/bip-essai"; else echo "→ Compilation du Bip d'essai…"; compiler "$DIR/bip-essai"; fi
chmod +x "$DIR/bip-essai"

[[ $# -gt 0 ]] || set -- mise-a-jour limites reglages sessions duet finies fond questions acces viens encoche equipe cachette personnages verrou ecrans dock
BAD=()
for s in "$@"; do
  echo "━━ ${s}"
  BIP_ESSAIS="$DIR" PYTHONDONTWRITEBYTECODE=1 python3 "tests/${s}.py" || BAD+=("$s")
done
if [[ ${#BAD[@]} -gt 0 ]]; then echo "✗ En échec : ${BAD[*]}"; exit 1; fi
echo "✓ Tout passe : $*"
