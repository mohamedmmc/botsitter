#!/bin/bash
# Fabrique build.noindex/Botsitter.dmg : ce qu'un client télécharge. À l'ouverture, une fenêtre avec une seule
# icône, « Install Botsitter » : un double-clic, et l'installateur fait tout (copie dans Applications,
# Claude Code, autorisations), sans rien glisser. Bip n'apparaît qu'à la fin.
#
# La mise en page de la fenêtre passe par Finder (AppleScript) : la première fois, macOS demande s'il
# peut piloter Finder. Refusé, l'image disque reste bonne, simplement sans le joli fond.
#
# Pas de signature Apple (Developer ID) ici : ouverte sur ce Mac, l'image disque passe ; envoyée à
# quelqu'un d'autre, macOS la bloquerait tant qu'elle n'est pas signée et notariée.
set -euo pipefail
cd "$(dirname "$0")"

WORK="build.noindex"
APP="$WORK/Botsitter.app"
STAGE="$WORK/dmg"
RW="$WORK/Botsitter-rw.dmg"
OUT="$WORK/Botsitter.dmg"

# --no-build: the Botsitter.app already in build.noindex (reset-client.sh has just built it).
# The release (local.bip.desktopbot), built from this folder: what a client gets.
# One app for both chips: Apple silicon and Intel.
[[ "${1:-}" == "--no-build" ]] || BIP_PUCES="arm64 x86_64" BIP_VARIANT=release ./build.sh --no-install

echo "→ Contenu de l'image disque…"
rm -rf "$STAGE" "$RW" "$OUT"
mkdir -p "$STAGE/.background"
# The same app, named for what it does from here: it installs itself as Botsitter.app in Applications.
ditto "$APP" "$STAGE/Install Botsitter.app"
"$APP/Contents/MacOS/Botsitter" --dmg-background "$STAGE/.background"
# One TIFF holding both sizes: Finder picks the sharp one on a Retina screen.
tiffutil -cathidpicheck "$STAGE/.background/background.png" "$STAGE/.background/background@2x.png" \
  -out "$STAGE/.background/background.tiff" >/dev/null 2>&1
rm "$STAGE/.background/"background*.png
cp "$APP/Contents/Resources/Bip.icns" "$STAGE/.VolumeIcon.icns"

hdiutil create -quiet -volname "Botsitter" -srcfolder "$STAGE" -fs HFS+ -format UDRW -size 80m -ov "$RW"
ATTACH=$(hdiutil attach -readwrite -noverify -noautoopen "$RW")
DEV=$(echo "$ATTACH" | awk -F'\t' '/Apple_HFS/ { gsub(/ +$/, "", $1); print $1 }')
MOUNT=$(echo "$ATTACH" | awk -F'\t' '/Apple_HFS/ { print $NF }')
DISK=$(basename "$MOUNT")    # « Botsitter », ou « Botsitter 1 » si une autre image est déjà ouverte

# The volume shows Bip's face instead of a grey drive.
SetFile -a C "$MOUNT" 2>/dev/null || true

echo "→ Mise en page de la fenêtre (Finder)…"
if osascript <<OSA
tell application "Finder"
  tell disk "$DISK"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 140, 840, 568}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Install Botsitter.app" of container window to {320, 212}
    update without registering applications
    delay 1
    close
  end tell
end tell
OSA
then
  echo "  fenêtre mise en page"
else
  echo "  ! Finder n'a pas pu être piloté : image disque sans mise en page (autorise-le dans Réglages ›"
  echo "    Confidentialité et sécurité › Automatisation, puis relance ./make-dmg.sh)"
fi

chmod -Rf go-w "$MOUNT" 2>/dev/null || true
sync
# Le Finder ou Spotlight le tient parfois encore un instant (« Resource busy », code 16).
for try in 1 2 3 4 5; do
  hdiutil detach -quiet "$DEV" && break
  sleep 2
  [[ "$try" == 5 ]] && hdiutil detach -quiet -force "$DEV"
done
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT"
rm -f "$RW"
rm -rf "$STAGE"
echo "✓ $(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT") ($(du -h "$OUT" | cut -f1 | tr -d ' '))"
