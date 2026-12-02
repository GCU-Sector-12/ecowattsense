#!/bin/bash
# Records the SMC keys and powermetrics at the same time while the CPU load jumps
# around, then prints how well they line up. Takes about 80 seconds, asks for the
# administrator password once (powermetrics needs it). Do not touch the Mac meanwhile.
#
#   Tools/sync-check/run.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../.."
out="${1:-$here/out}"
mkdir -p "$out"

(cd "$root" && swift build --product ewsprobe >/dev/null)
probe="$root/.build/debug/ewsprobe"

sudo -v
echo "Recording for about 75 seconds. Please do not touch the Mac."

"$probe" --smc-log 76 > "$out/smc.csv" &
python3 -I "$here/load.py" 68 &
sudo powermetrics --samplers cpu_power,gpu_power,ane_power -i 1000 -n 72 --format plist \
  | python3 -I "$here/stamp.py" > "$out/pm.csv"
wait

python3 -I "$here/analyze.py" "$out/smc.csv" "$out/pm.csv"
