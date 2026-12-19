#!/bin/bash
# Bip : relaie chaque événement Claude Code au bot, sur ce Mac uniquement (127.0.0.1).
# Ne gêne jamais Claude : pour les événements fréquents (outils, notifications…), déclaré `"async": true`,
# il tourne à côté sans le retenir. Pour les rares (message envoyé, fin de tour, erreur, Échap, fin de
# session), Claude l'attend une dizaine de millisecondes : ils arrivent dans l'ordre, et `claude -p` ne les
# coupe pas en s'arrêtant. Il n'écrit rien, rend toujours la main (exit 0), 1 seconde maximum.
# Un événement part par bash lui-même (`/dev/tcp`), sans lancer curl : deux fois moins long (7 ms au lieu de 16),
# et ni ~/.curlrc ni un proxy (http_proxy) ne s'en mêlent, rien ne sort du Mac. Seule une demande
# d'autorisation, qui attend longtemps, passe par curl (`-q --noproxy '*'`, pour la même raison).
# Chaque événement porte le numéro du processus Claude Code (CLAUDE_PID, Claude Code 2.1.214 et plus) :
# une session dont le processus a disparu sans SessionEnd (onglet fermé, plantage) ne reste pas affichée.
#
# `bip-hook.sh tty` (SessionStart et UserPromptSubmit seulement, pas les événements fréquents) : depuis
# Terminal ou iTerm2, Bip apprend aussi le terminal de la session (ttys003), pour qu'un clic sur sa bulle
# ramène cet onglet-là. L'événement part d'abord ; le terminal est cherché ensuite (`ps`), par un processus
# à part que Claude n'attend pas, qui l'envoie seul (`/tty`). Ailleurs, rien de plus.
#
# Une exception, `bip-hook.sh ask [secondes]` (événement PermissionRequest) : la demande d'autorisation
# s'affiche sur la carte de Bip avec Autoriser / Refuser, et le hook attend ta réponse (1 h dans les
# réglages que Bip installe, 5 min sans durée). Claude affiche sa propre demande en même temps : tu réponds
# où tu veux. Refuser dans Claude arrête le hook ; y autoriser ne l'arrête pas : c'est Bip qui le libère, dès
# qu'il voit l'outil démarrer ou finir. Un sous-agent en arrière-plan fait exception : dans un terminal,
# Claude n'affiche sa demande qu'une fois le hook terminé. Pour un sous-agent, le hook n'attend donc jamais
# plus de 5 min. Bip fermé, pas de réponse à temps, réponse non signée par Bip : le hook n'écrit rien et
# Claude garde sa demande. Il n'autorise jamais rien de lui-même.
# Personne devant la session (`claude -p`, un programme de l'Agent SDK) : pas de carte, le hook rend la
# main aussitôt, sans rien décider, et Claude fait comme sans lui (`claude -p` refuse ce qui n'est pas
# déjà permis) au lieu d'attendre. Ses autres événements le disent à Bip (X-Bip-Attended: 0), qui reste
# discret. Claude Code le dit à ses hooks par CLAUDE_CODE_SESSION_ATTENDED (0 : personne) ; à défaut
# (version plus ancienne), par son point d'entrée : sdk-cli (`claude -p`), sdk-ts, sdk-py. Ni l'un ni
# l'autre n'est documenté : absents ou autres, la session est traitée comme une autre.
case "${CLAUDE_CODE_SESSION_ATTENDED-}:${CLAUDE_CODE_ENTRYPOINT:-}" in
  0:*|:sdk-*) attended=0 ;;
  *) attended=1 ;;
esac
if [ "$1" = ask ]; then
  [ $attended = 1 ] || { cat >/dev/null; exit 0; }
  wait=${2:-300}
  # Clé créée par Bip (lisible par toi seul) : un autre programme qui se ferait passer pour Bip sur ce
  # port ne peut pas signer de réponse. Le jeton change à chaque demande : une réponse ne sert qu'une fois.
  key=$(cat "$HOME/.bip/key" 2>/dev/null) && [ -n "$key" ] || exit 0
  nonce=$(openssl rand -hex 16 2>/dev/null) && [ -n "$nonce" ] || exit 0
  body=$(</dev/stdin)
  # La demande d'un sous-agent : 5 min au plus (voir plus haut).
  [[ $body == *'"agent_id":"'* ]] && [ "$wait" -gt 300 ] 2>/dev/null && wait=300
  reply=$(printf '%s' "$body" | curl -q --noproxy '*' -sf -m "$wait" -o - -X POST \
    -H "Content-Type: application/json" \
    -H "Expect:" \
    -H "X-Bip-App: ${__CFBundleIdentifier:-}" \
    -H "X-Bip-PID: ${CLAUDE_PID:-0}" \
    -H "X-Bip-Nonce: $nonce" \
    -H "X-Bip-Wait: $wait" \
    --data-binary @- http://127.0.0.1:47823/ask 2>/dev/null) || exit 0
  [ -n "$reply" ] || exit 0
  # Réponse : la signature, puis la décision (JSON, une ligne). La signature couvre la clé, le jeton,
  # la demande exacte envoyée et la décision : elle ne vaut que pour cette demande.
  sig=${reply%%$'\n'*}
  answer=${reply#*$'\n'}
  asked=$(printf '%s' "$body" | openssl dgst -sha256 2>/dev/null)
  check=$(printf '%s\n%s\n%s\n%s' "$key" "$nonce" "${asked##* }" "$answer" | openssl dgst -sha256 2>/dev/null)
  [ ${#sig} -eq 64 ] && [ "$sig" = "${check##* }" ] && printf '%s\n' "$answer"
  exit 0
fi

# En octets (${#body}), et sans message d'erreur : Claude montrerait ce que le hook écrit.
LC_ALL=C
exec 2>/dev/null
body=$(</dev/stdin)

# Envoie un corps ($3) à Bip, sur ce chemin ($1), avec ces en-têtes de plus ($2) ; vrai si Bip l'a reçu.
# Un sous-processus se connecte, envoie et attend la réponse ; le hook n'attend que lui, 1 seconde au plus, même
# si Bip est figé au point de ne plus accepter de connexion (bash ne sait pas limiter une connexion).
post() {
  local r=
  read -r -t 1 r < <(
    trap '' PIPE
    exec 3<>/dev/tcp/127.0.0.1/47823 || { echo fermé; exit; }
    printf 'POST %s HTTP/1.1\r\nHost: 127.0.0.1:47823\r\n%sContent-Length: %d\r\n\r\n%s' "$1" "$2" ${#3} "$3" >&3
    read -r -t 1 r <&3
    [[ $r == 'HTTP/1.1 200'* ]] && echo reçu || echo refusé
  ) || return 2
  [ "$r" = reçu ]
}

send() {
  # Rien que des caractères sûrs dans un en-tête.
  local app=${__CFBundleIdentifier:-} pid=${CLAUDE_PID:-0} headers
  printf -v headers 'X-Bip-App: %s\r\nX-Bip-PID: %s\r\nX-Bip-Attended: %s\r\n' \
    "${app//[^A-Za-z0-9._-]/}" "${pid//[^0-9]/}" $attended
  post /event "$headers" "$body"
  local done=$?
  # Pas de réponse en 1 seconde : le sous-processus resté en attente ne traîne pas.
  [ $done = 2 ] && pkill -P $$
  return $done
}

case "$1:${__CFBundleIdentifier:-}" in
  tty:com.apple.Terminal|tty:com.googlecode.iterm2)
    # Sa session : celle que Claude Code donne à ses hooks (CLAUDE_CODE_SESSION_ID) ; à défaut, lue dans
    # l'événement. Bip fermé : rien à lui dire de plus.
    sid=${CLAUDE_CODE_SESSION_ID:-}
    send || exit 0
    if ! [[ $sid =~ ^[A-Za-z0-9._-]{1,128}$ ]]; then
      re='"session_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9._-]{1,128})"'
      [[ $body =~ $re ]] || exit 0
      sid=${BASH_REMATCH[1]}
    fi
    # Le terminal du processus Claude (CLAUDE_PID, Claude Code 2.1.214 et plus) ; sinon celui du parent, ou du
    # grand-parent si le hook est lancé à part. Dans son propre groupe de processus (`set -m`), entrées et
    # sorties fermées : Claude ne l'attend pas, et ne l'arrête pas avec le hook.
    set -m
    (
      set -f    # sans terminal, ps écrit « ?? », que bash remplacerait par les noms de deux lettres du dossier
      tty=
      case "${CLAUDE_PID:-}" in
        ''|*[!0-9]*)
          pid=$PPID
          for _ in 1 2 3; do
            set -- $(ps -o tty= -o ppid= -p "$pid" 2>/dev/null)
            case "$1" in ttys[0-9]*) tty=$1; break ;; esac
            [ -n "$2" ] && [ "$2" -gt 1 ] 2>/dev/null || break
            pid=$2
          done ;;
        *)
          set -- $(ps -o tty= -p "$CLAUDE_PID" 2>/dev/null)
          tty=${1:-} ;;
      esac
      case "$tty" in
        ttys[0-9]*)
          printf -v headers 'X-Bip-Session: %s\r\nX-Bip-TTY: %s\r\n' "$sid" "$tty"
          post /tty "$headers" '' ;;
      esac
    ) </dev/null >/dev/null 2>&1 &
    exit 0 ;;
esac

send
exit 0
