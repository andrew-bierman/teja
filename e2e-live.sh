#!/bin/sh
set -eu

cd "$(dirname "$0")"

DRIVER="${CUA_DRIVER:-$HOME/.local/bin/cua-driver}"
SESSION="${TEJA_QA_SESSION:-Teja Live E2E}"

if [ ! -x "$DRIVER" ]; then
    echo "cua-driver not found at $DRIVER" >&2
    exit 1
fi

perms=$("$DRIVER" call check_permissions "{}")
python3 - "$perms" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
if not d.get("accessibility"):
    raise SystemExit("cua-driver lacks Accessibility permission")
PY

open -a Terminal
sleep 2
TERM_PID=$(pgrep -x Terminal)

"$DRIVER" call invoke_menu "{\"pid\":$TERM_PID,\"path\":[\"Shell\",\"New Window\"],\"session\":\"$SESSION\"}" >/dev/null
sleep 2

read_bounds() {
    "$DRIVER" call list_windows "{\"pid\":$TERM_PID,\"session\":\"$SESSION\"}" | python3 -c '
import json, sys
d = json.load(sys.stdin)
wins = [w for w in d.get("windows", []) if w.get("is_on_screen") and w.get("bounds", {}).get("width", 0) > 100]
if len(wins) < 2:
    raise SystemExit(f"Expected >=2 on-screen Terminal windows, got {len(wins)}")
wins.sort(key=lambda w: w["bounds"]["x"])
for w in wins[:2]:
    b = w["bounds"]
    print(w["window_id"], b["x"], b["y"], b["width"], b["height"])
'
}

BEFORE=$(read_bounds)
echo "Before swap:"
printf '%s\n' "$BEFORE"

W1=$(printf '%s\n' "$BEFORE" | sed -n '1p')
W2=$(printf '%s\n' "$BEFORE" | sed -n '2p')
set -- $W1
ID1=$1; X1=$2; Y1=$3; W_1=$4; H_1=$5
set -- $W2
ID2=$1; X2=$2; Y2=$3; W_2=$4; H_2=$5

python3 - "$X1" "$W_1" "$X2" <<'PY'
import sys
x1, w1, x2 = float(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3])
assert x1 + w1 <= x2 + 2, f"Windows overlap or are not tiled side-by-side: {x1}+{w1} > {x2}"
PY

SX=$(python3 -c "print($X1 + $W_1 / 2)")
SY=$(python3 -c "print($Y1 + 14)")
EX=$(python3 -c "print($X2 + $W_2 / 2)")
EY=$(python3 -c "print($Y2 + $H_2 / 2)")

"$DRIVER" call drag "{\"start\":{\"x\":$SX,\"y\":$SY},\"end\":{\"x\":$EX,\"y\":$EY},\"session\":\"$SESSION\"}" >/dev/null
sleep 2

AFTER=$(read_bounds)
echo "After drag-to-swap:"
printf '%s\n' "$AFTER"

python3 - "$ID1" "$AFTER" <<'PY'
import sys
id1 = int(sys.argv[1])
rows = [line.split() for line in sys.argv[2].strip().splitlines()]
pos = {int(r[0]): float(r[1]) for r in rows}
other = [float(r[1]) for r in rows if int(r[0]) != id1][0]
assert pos[id1] > other, f"Expected window {id1} to swap to the right, got {pos}"
PY

./bin/teja retile
sleep 1

"$DRIVER" call hotkey "{\"pid\":$TERM_PID,\"window_id\":$ID1,\"keys\":[\"command\",\"w\"],\"session\":\"$SESSION\"}" >/dev/null || true
"$DRIVER" call hotkey "{\"pid\":$TERM_PID,\"window_id\":$ID2,\"keys\":[\"command\",\"w\"],\"session\":\"$SESSION\"}" >/dev/null || true

echo "Live macOS E2E passed"
