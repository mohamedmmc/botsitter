#!/bin/bash
# Signe la dernière version publiée, pour « Mettre à jour Botsitter » : à lancer après chaque fusion, une fois ./release.sh
# passé. Sans cette signature, Bip refuse de s'installer et son menu propose le téléchargement à la main.
#
# Il attend que GitHub ait publié l'image disque, la télécharge, la contrôle, écrit sa fiche (version, empreinte, taille),
# la signe et l'ajoute à la release : Botsitter.update.json. Relancée chez GitHub, une publication est à signer de nouveau.
#
# La clé qui signe reste dans le trousseau de ce Mac : jamais affichée, jamais dans le dépôt, jamais chez GitHub. Sa moitié
# publique est dans Sources/SelfUpdate.swift. Perdue, chacun retélécharge une fois Botsitter à la main.
#
# ./signer.sh          signe la version d'origin/main
# ./signer.sh --cle    crée la clé s'il n'y en a pas encore, et donne sa moitié publique
set -euo pipefail
cd "$(dirname "$0")"

REPO="mohamedmmc/botsitter"; ID="local.bip.desktopbot"; FICHE="Botsitter.update.json"
SERVICE="Botsitter : signature des mises à jour"
W=$(mktemp -d "${TMPDIR:-/tmp}/botsitter-signature.XXXXXX"); chmod 700 "$W"
trap 'hdiutil detach -quiet "$W/disque" 2>/dev/null || true; rm -rf "$W"' EXIT
swiftc -O -swift-version 5 signer.swift -o "$W/signer"
cle() { security find-generic-password -s "$SERVICE" -a "$REPO" -w 2>/dev/null; }

if [[ "${1:-}" == "--cle" ]]; then
  if ! cle >/dev/null; then
    # Par l'entrée standard : en argument, une autre app pourrait la lire dans la liste des programmes.
    printf 'add-generic-password -s "%s" -a "%s" -l "%s" -w %s\n' "$SERVICE" "$REPO" "$SERVICE" "$("$W/signer" neuve)" | security -i >/dev/null
    echo "✓ Clé créée dans ton trousseau : « ${SERVICE} »" >&2
  fi
  cle | "$W/signer" publique
  exit 0
fi

PUBLIQUE=$(cle | "$W/signer" publique) || { echo "✗ Pas de clé dans ce trousseau : ./signer.sh --cle" >&2; exit 1; }
git fetch --quiet origin main
[[ "$(git rev-parse --is-shallow-repository)" == false ]] || git fetch --quiet --unshallow origin main
SHA=$(git rev-parse --short origin/main); VERSION="2.$(($(git rev-list --count --first-parent origin/main) - 1))"      # pareil dans release.sh
echo "→ Botsitter ${VERSION}, main ${SHA}, « $(git log -1 --format=%s origin/main) »"
git show origin/main:Sources/SelfUpdate.swift | grep -qF "\"$PUBLIQUE\"" || { echo "✗ Cette version attend une autre clé que celle de ce trousseau." >&2; exit 1; }

echo "→ Publication chez GitHub…"
for n in $(seq 120); do         # 40 min au plus
  gh release view "v$VERSION" --repo "$REPO" --json assets --jq '.assets[].name' 2>/dev/null | grep -qx Botsitter.dmg && break
  [[ "$n" == 120 ]] && { echo "✗ Botsitter $VERSION n'est pas publié : voir gh run list." >&2; exit 1; }
  sleep 20
done

echo "→ Contrôle de l'image…"
curl -fsSL -o "$W/Botsitter.dmg" "https://github.com/$REPO/releases/download/v$VERSION/Botsitter.dmg"
hdiutil verify -quiet "$W/Botsitter.dmg"
mkdir "$W/disque"; hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$W/disque" "$W/Botsitter.dmg"
APP="$W/disque/Install Botsitter.app"
codesign --verify --deep --strict -R="identifier \"$ID\"" "$APP"
lit() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
[[ "$(lit CFBundleIdentifier)" == "$ID" && "$(lit CFBundleShortVersionString)" == "$VERSION" && "$(lit BipBuildRef)" == "main $SHA"* ]] ||
  { echo "✗ L'image n'est pas Botsitter $VERSION de main ${SHA} : $(lit CFBundleShortVersionString), $(lit BipBuildRef)." >&2; exit 1; }
hdiutil detach -quiet "$W/disque"

cle | "$W/signer" fiche "$W/Botsitter.dmg" "$VERSION" > "$W/$FICHE"
gh release upload "v$VERSION" "$W/$FICHE" --repo "$REPO" --clobber >/dev/null
# Relue comme Bip la lira.
curl -fsSL -o "$W/relue" "https://github.com/$REPO/releases/download/v$VERSION/$FICHE"
[[ "$("$W/signer" verifie "$PUBLIQUE" "$W/relue" "$W/Botsitter.dmg")" == "$VERSION" ]]
echo "✓ Botsitter $VERSION est signé : « Mettre à jour Botsitter » marche."
