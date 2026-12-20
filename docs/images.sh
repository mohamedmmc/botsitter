#!/bin/bash
# Refait toutes les images du README (docs/images/) avec le vrai code de Bip. À relancer quand il change de tête.
# Il faut macOS 14, l'autorisation « Enregistrement de l'écran » pour le Terminal, et « brew install webp ».
# Celles où il y a des mots sont faites dans chaque langue : docs/images/en, docs/images/fr.
# Un Bip d'essai passe quelques secondes en bas à gauche de l'écran ; seules ses fenêtres sont photographiées.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v img2webp >/dev/null || { echo "Il manque img2webp : brew install webp"; exit 1; }
VERSION="${BIP_VERSION:-2.$(($(git rev-list --count --first-parent origin/main) - 1))}"
W="$(mktemp -d /private/tmp/bip-essais.XXXXXX)"
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/dessin" "$W/anim" "$W/fixes"

echo "→ Compilation…"
cp Sources/*.swift Sources/Lang/*.swift "$W/dessin/"; cp docs/images.swift "$W/dessin/main.swift"
# Le Bip d'essai des tests, sans son étiquette DEBUG et avec le numéro de la dernière version.
python3 tests/preparer.py "$PWD" "$W/essai"
sed -i '' 's/static let tagged = isDebug || !fromMain/static let tagged = false/' "$W/essai/Variant.swift"
sed -i '' "s/\"1\.31\"/\"$VERSION\"/" "$W/essai/Updates.swift"
# Sa langue est celle de l'image, avec l'heure comme on l'écrit dans cette langue ; pas celles de ce Mac.
sed -i '' 's/^Language\.choice = \.french$/Language.choice = Language(rawValue: ProcessInfo.processInfo.environment["LANGUE"]!)/' "$W/essai/main.swift"
sed -i '' 's/(Locale\.current\.region\.map { "_" + \$0\.identifier } ?? "")/(Language.current == .french ? "_FR" : "_US")/' "$W/essai/ClaudeLink.swift"
grep -q '"LANGUE"' "$W/essai/main.swift" && grep -q '"_FR" : "_US"' "$W/essai/ClaudeLink.swift" || { echo "Langue ou heure introuvables dans les sources : ce script est à mettre à jour"; exit 1; }
pids=()
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 "$W"/dessin/*.swift -o "$W/images" & pids+=($!)
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 "$W"/essai/*.swift -o "$W/bip-essai" & pids+=($!)
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 docs/captures.swift -o "$W/photographe" & pids+=($!)
for p in "${pids[@]}"; do wait "$p"; done; pids=()

echo "→ Bip en images…"
"$W/images" "$W" portraits
"$W/images" "$W" & pids+=($!)
for h in bip ronin rivet omega; do "$W/images" "$W" equipe "$h" & pids+=($!); done
for l in en fr; do "$W/images" "$W" mots -AppleLanguages "($l)" & pids+=($!); done
for p in "${pids[@]}"; do wait "$p"; done
echo "→ Captures…"
for l in en fr; do BIP_ESSAIS="$W" PYTHONDONTWRITEBYTECODE=1 python3 docs/captures.py "$W/fixes/$l" "$l"; done
echo "→ WebP…"
rm -rf docs/images; mkdir -p docs/images/en docs/images/fr
(cd "$W/fixes"; find . -name '*.png') | while read -r f; do cwebp -quiet -q 88 -alpha_q 100 "$W/fixes/$f" -o "docs/images/${f%.png}.webp"; done
(cd "$W/anim"; find . -name 000.png -exec dirname {} \;) | xargs -P 4 -I {} sh -c 'img2webp -loop 0 -lossy -q 80 -m 4 -d 50 "$1"/anim/{}/*.png -o docs/images/{}.webp >/dev/null' _ "$W"
find docs/images -name '*.webp' -exec du -ch {} + | sort -h
