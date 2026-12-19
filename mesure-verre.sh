#!/bin/bash
# Coût du verre des bulles posé sur la 3D : CPU de WindowServer pendant que Bip code, sans bulle puis avec une bulle.
# À lancer écran déverrouillé, Botsitter Debug en 3D, sans toucher à la souris (loin de Bip) pendant ~80 s.
W=$(pgrep -x WindowServer); B=$(pgrep -f "Botsitter( Debug)?.app/Contents/MacOS/Botsitter$" | head -1)
cpu() { ps -o time= -p "$1" | python3 -c "import sys; p=sys.stdin.read().strip().split(':'); print(sum(float(x)*60**i for i,x in enumerate(reversed(p))))"; }
tape() { for i in 1 2 3; do curl -s 127.0.0.1:47823/test/emo-tape >/dev/null; sleep 12; done; }
run() {  # $1 = nom
  local w0=$(cpu $W) b0=$(cpu $B) t0=$(python3 -c "import time; print(time.time())"); tape; local w1=$(cpu $W) b1=$(cpu $B) t1=$(python3 -c "import time; print(time.time())")
  python3 -c "d=$t1-$t0; print('%-22s WindowServer %5.2f %%   Bip %5.2f %%' % ('$1', 100*($w1-$w0)/d, 100*($b1-$b0)/d))"
}
curl -s 127.0.0.1:47823/state | python3 -c "import json,sys; d=json.load(sys.stdin); print(d['version'], '·', d['rendu'])"
sleep 2; run "Bip code, sans bulle"
curl -s -X POST 127.0.0.1:47823/event -d '{"hook_event_name":"UserPromptSubmit","session_id":"verre","cwd":"/tmp/verre"}' >/dev/null
sleep 2; run "Bip code, une bulle"
curl -s -X POST 127.0.0.1:47823/event -d '{"hook_event_name":"SessionEnd","session_id":"verre","cwd":"/tmp/verre"}' >/dev/null
echo "Écart WindowServer = coût du verre recalculé à chaque image de Bip (au-dessus de ~1 point : écarter la colonne de bulles ou rétrécir la couche 3D)."
