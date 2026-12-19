#!/bin/bash
# Installe la release de Botsitter : la dernière version de main sur GitHub (origin/main), rien d'autre.
# À lancer après chaque pull request fusionnée, depuis n'importe quel dossier du dépôt : ce qui traîne
# dans le dossier de travail (branche, modifications) n'y entre pas. Botsitter Debug, s'il tournait, s'arrête.
#
# ./release.sh               compile origin/main, installe ~/Applications/Botsitter.app et le lance
# ./release.sh --no-install  compile seulement, pour vérifier que main compile
set -euo pipefail
cd "$(dirname "$0")"

git fetch --quiet origin main
SHA=$(git rev-parse --short origin/main)
# Un clone partiel (--depth) compterait trop peu de versions.
[[ "$(git rev-parse --is-shallow-repository)" == false ]] || git fetch --quiet --unshallow origin main
# 2.0 est la première version de ce dépôt ; ensuite, une de plus à chaque fusion (pareil dans release.yml).
VERSION="2.$(($(git rev-list --count --first-parent origin/main) - 1))"
echo "→ Release : Botsitter $VERSION, main $SHA, « $(git log -1 --format=%s origin/main) »"

SRC=$(mktemp -d "${TMPDIR:-/tmp}/botsitter-release.XXXXXX")
trap 'rm -rf "$SRC"' EXIT
# Une copie exacte de main, sans les modèles Blender ni les vidéos (inutiles pour compiler).
git archive origin/main -- ':(exclude)blender' ':(exclude)videos' | tar -x -C "$SRC"

BIP_VARIANT=release BIP_REF="main $SHA" BIP_VERSION="$VERSION" "$SRC/build.sh" "$@"
