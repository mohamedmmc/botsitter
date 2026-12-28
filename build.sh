#!/bin/bash
# Compile Botsitter, l'app où vit Bip (sans projet Xcode), et l'installe.
#
# Deux installés, jamais à l'écran en même temps (ouvrir l'un ferme l'autre) :
# - « Botsitter Debug » (~/Applications/Botsitter Debug.app, local.bip.desktopbot.debug) : ce qu'on développe, compilé
#   par ce script depuis le dossier de travail. Étiquette DEBUG sous ses pieds, « debug » dans la barre des
#   menus, branche et commit en haut de son menu.
# - « Botsitter », la release (~/Applications/Botsitter.app, local.bip.desktopbot) : seulement ce qui est fusionné dans
#   main, par ./release.sh (qui appelle ce script avec BIP_VARIANT=release sur une copie d'origin/main).
#
# Chacun est une seule copie installée, toujours au même endroit, lancée comme une vraie app :
# - macOS rattache les autorisations (Surveillance de l'entrée, pour suivre les swipes en direct) et les
#   relances automatiques à l'identifiant. Avec plusieurs copies du même (une par dossier de travail), il
#   peut rouvrir la mauvaise. Botsitter Debug a son propre identifiant : ses autorisations sont à donner une fois.
# - Lancé depuis un terminal, Bip emprunterait les autorisations du terminal : tout marcherait pendant les
#   essais, puis plus rien une fois ouvert normalement. D'où `open`, jamais le binaire directement.
#
# ./build.sh               compile Botsitter Debug, l'installe et le lance à la place de la release
# ./build.sh --no-install  compile seulement (build.noindex/Botsitter.app), sans toucher à ceux qui sont installés
set -euo pipefail
cd "$(dirname "$0")"

RELEASE_ID="local.bip.desktopbot"
if [[ "${BIP_VARIANT:-debug}" == "release" ]]; then
  ID="$RELEASE_ID"; NAME="Botsitter"; OLD="Bip"
else
  ID="$RELEASE_ID.debug"; NAME="Botsitter Debug"; OLD="Bip Debug"   # OLD : son nom jusqu'à la version 1.33
fi
DEST="$HOME/Applications/$NAME.app"
# Branche et commit, montrés dans son menu et par /state (release.sh les donne : sa copie de main n'est
# pas un dépôt git).
if [[ -n "${BIP_REF:-}" ]]; then
  REF="$BIP_REF"
else
  REF="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?') $(git rev-parse --short HEAD 2>/dev/null || echo '?')"
  [[ -z "$(git status --porcelain 2>/dev/null)" ]] || REF="$REF +modifs"
fi
# Son numéro, « 2.31 » : une version de plus à chaque fusion dans main (release.sh et GitHub le donnent). Sert à
# savoir si une plus récente est sortie (Sources/Updates.swift) ; ailleurs, celui d'Info.plist, sans importance.
VERSION="${BIP_VERSION:-$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)}"
# « main 1a2b3c4 » : ce que release.sh donne. Tout autre porte l'étiquette DEBUG (Sources/Variant.swift),
# même compilé avec l'identifiant de la release (image disque faite depuis une branche).
FROM_MAIN=0; [[ "$REF" =~ ^main\ [0-9a-f]{7,40}$ ]] && FROM_MAIN=1
if [[ "$ID" == "$RELEASE_ID" && "$FROM_MAIN" == 0 && "${1:-}" != "--no-install" ]]; then
  echo "✗ La release ne s'installe que depuis main sur GitHub : ./release.sh (ici : $REF)." >&2
  echo "  Pour essayer ce dossier : ./build.sh (Botsitter Debug)." >&2
  exit 1
fi
WORK="build.noindex"   # « .noindex » : Spotlight l'ignore, macOS ne le prend pas pour une app installée
APP="$PWD/$WORK/Botsitter.app"
BIN="$APP/Contents/MacOS/Botsitter"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

rm -rf "$WORK"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Pour la puce de ce Mac seulement (plus rapide), ou pour celles de BIP_PUCES : make-dmg.sh demande les deux, pour qu'une
# seule app aille aux Mac Apple et aux Mac Intel. Chacune dans son dossier : le nom du fichier est celui du module Swift.
read -ra PUCES <<< "${BIP_PUCES:-$(uname -m)}"
echo "→ Compilation (${PUCES[*]})…"
PIDS=()
for puce in "${PUCES[@]}"; do
  mkdir -p "$WORK/$puce"
  swiftc -O -swift-version 5 -target "$puce-apple-macos13.0" \
    -framework AppKit -framework SceneKit -framework Metal -framework ServiceManagement -framework ScreenCaptureKit -framework Intents \
    Sources/*.swift Sources/Lang/*.swift -o "$WORK/$puce/Botsitter" & PIDS+=($!)
done
for p in "${PIDS[@]}"; do wait "$p"; done
if [[ ${#PUCES[@]} -gt 1 ]]; then lipo -create "$WORK"/*/Botsitter -output "$BIN"; else mv "$WORK/${PUCES[0]}/Botsitter" "$BIN"; fi
for puce in "${PUCES[@]}"; do rm -rf "${WORK:?}/$puce"; done

cp Info.plist "$APP/Contents/Info.plist"
for kv in "CFBundleIdentifier=$ID" "CFBundleName=$NAME" "CFBundleDisplayName=$NAME" "BipBuildRef=$REF" \
  "CFBundleShortVersionString=$VERSION" "CFBundleVersion=${VERSION##*.}"; do
  plutil -replace "${kv%%=*}" -string "${kv#*=}" "$APP/Contents/Info.plist"
done
# The Claude Code hook travels inside the app: « Connecter à Claude Code » installs it from here (Sources/ClaudeHook.swift).
cp hooks/bip-hook.sh hooks/settings-snippet.json "$APP/Contents/Resources/"
# One folder per language listed in Info.plist (CFBundleLocalizations): macOS then offers Bip's language
# in System Settings › Language & Region › Applications. The words themselves are in Sources/Lang.
for l in $(/usr/libexec/PlistBuddy -c "Print :CFBundleLocalizations" Info.plist | grep -v '[{}]'); do
  mkdir -p "$APP/Contents/Resources/$l.lproj"
  echo "\"CFBundleDisplayName\" = \"$NAME\";" > "$APP/Contents/Resources/$l.lproj/InfoPlist.strings"
done

echo "→ Images de l'installateur…"
"$BIN" --art "$APP/Contents/Resources" & PIDS=($!)
for h in bip ronin rivet omega; do "$BIN" --team "$APP/Contents/Resources" "$h" & PIDS+=($!); done   # Sources/TeamArt.swift
for p in "${PIDS[@]}"; do wait "$p"; done

echo "→ Icône…"
"$BIN" --icon "$WORK/icon_1024.png"
ICONSET="$WORK/Bip.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$WORK/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$WORK/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Bip.icns"

echo "→ Signature locale…"
# Sans certificat, macOS reconnaît l'app à l'empreinte de son binaire, qui change à chaque compilation :
# les autorisations seraient perdues à chaque build. On la désigne par son identifiant, qui ne change pas.
codesign --force --sign - --identifier "$ID" \
  --requirements "=designated => identifier \"$ID\"" "$APP" >/dev/null
"$LSREG" -u "$APP" 2>/dev/null || true

if [[ "${1:-}" == "--no-install" ]]; then
  echo "✓ $APP compilé (non installé)."
  exit 0
fi

echo "→ Installation dans ${DEST}…"
# Deux installations en même temps (deux sessions qui lancent release.sh) : chacune son tour, sinon l'une
# effacerait l'app pendant que l'autre la copie.
LOCK="$HOME/Library/Caches/local.bip.install.lock"
mkdir -p "$(dirname "$LOCK")"
mkdir "$LOCK" 2>/dev/null || {
  echo "  une autre installation est en cours : attend son tour…"
  for _ in $(seq 1200); do mkdir "$LOCK" 2>/dev/null && break; sleep 0.1; done   # 2 min au plus
}
trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT
# Les deux, et toute autre copie lancée (celle d'une image disque par exemple, ou d'avant le changement de nom) : arrêtés.
# Seulement l'app lancée, sans arguments : pas le compilateur d'une autre compilation en cours (`swiftc … -o
# …/Botsitter.app/Contents/MacOS/Botsitter`), ni `Botsitter --icon` qu'elle lance pour l'icône.
RUNNING='^/([^ ]| [^-])*/(Botsitter|Bip)( Debug)?\.app/Contents/MacOS/(Botsitter|Bip)$'
pkill -f "$RUNNING" 2>/dev/null || true
for _ in $(seq 50); do pgrep -f "$RUNNING" >/dev/null || break; sleep 0.1; done
# The copy installed from the disk image (a try « as a client », same identifier), and those under its old name: to the
# Trash, so one copy stays.
for other in "/Applications/$NAME.app" "/Applications/$OLD.app" "$HOME/Applications/$OLD.app"; do
  [[ -d "$other" ]] && [[ "$(defaults read "$other/Contents/Info" CFBundleIdentifier 2>/dev/null)" == "$ID" ]] || continue
  "$LSREG" -u "$other" 2>/dev/null || true
  mv "$other" "$HOME/.Trash/$(basename "$other" .app) $(date +%Y-%m-%d\ %H.%M.%S).app"
  echo "  $other mis à la Corbeille"
done
rm -rf build Bip.app   # anciens emplacements du build, dans le dossier du projet
mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
ditto "$APP" "$DEST"
rm -rf "$APP"

# Toute autre copie que macOS connaît encore (anciens builds dans les dossiers de travail ou
# temporaires) : oubliée, pour qu'il n'ouvre que celle-ci. Les fichiers eux-mêmes ne sont pas touchés.
"$LSREG" -dump 2>/dev/null | awk -v id="$ID" '
  /^-+$/ { p = "" }
  /^path:/ { p = $0; sub(/^path: +/, "", p); sub(/ \(0x[0-9a-f]+\)$/, "", p) }
  /^identifier:/ { i = $0; sub(/^identifier: +/, "", i); if (i == id && p != "") print p }' |
  sort -u | while IFS= read -r p; do
    [[ "$p" == "$DEST" ]] || "$LSREG" -u "$p" 2>/dev/null || true
  done
"$LSREG" -f "$DEST"

# La première fois, Botsitter Debug reprend les réglages de la release (taille, style, sa place…).
if [[ "$ID" != "$RELEASE_ID" ]] && ! defaults read "$ID" >/dev/null 2>&1 && defaults read "$RELEASE_ID" >/dev/null 2>&1; then
  defaults export "$RELEASE_ID" - | defaults import "$ID" -
fi

open "$DEST"
echo "✓ $NAME installé et lancé ($REF) : $DEST"
