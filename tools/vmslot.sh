#!/bin/bash
# vmslot.sh: the sign-up sheet for virtual machines and builds on one computer. Every agent and person uses it,
# so that the computer is never overloaded and nobody's test fails because of another's. See AGENTS.md.
#   vmslot.sh list                      who runs and who waits, on this computer
#   vmslot.sh run COMMAND...            wait for a free place, run a command that starts ONE virtual machine
#   vmslot.sh build COMMAND...          wait for the build lock (one full build at a time), run it
#   vmslot.sh all COMMAND...            the whole computer: waits for the build lock and every place (VirtualBox)
#   vmslot.sh places [N]                show or set how many places this computer has
# First come, first served. A place is given back when the command ends, also when it is killed.
# VM_WHO=name says who signs up (default: the name of the folder you are in).
# VM_LIMIT=seconds ends a command that takes longer (default 900; builds and "all" 1800).
# The sheet is kept in ~/.vmslots on each computer. From another computer: ssh HOST tools/vmslot.sh list
D=${VMSLOT_DIR:-$HOME/.vmslots}; mkdir -p "$D/sheet"
[ -s "$D/places" ] || echo 2 > "$D/places"
N=$(cat "$D/places"); who=${VM_WHO:-$(basename "$PWD")}; cmd=${1:-list}; shift
sign() { echo "$who|$1|$(date +%s)|$2" > "$D/sheet/$$"; }
case $cmd in
list)
  echo "$(uname -n): $N places, load $(cut -d' ' -f1 /proc/loadavg), $(free -m | awk 'NR==2{print $7}') MB free"
  now=$(date +%s); for f in "$D"/sheet/*; do [ -e "$f" ] || continue; p=$(basename "$f")
    if kill -0 "$p" 2>/dev/null; then IFS='|' read -r w s t c < "$f"; printf '%-10s %-8s %5ss  %s\n' "$w" "$s" $((now-t)) "${c:0:90}"; else rm -f "$f"; fi
  done | sort -k2,2 -k3,3nr; exit 0;;
places) [ -n "$1" ] && echo "$1" > "$D/places"; cat "$D/places"; exit 0;;
run|build|all) [ $# -gt 0 ] || { echo "vmslot.sh $cmd COMMAND..." >&2; exit 2; };;
*) sed -n 2,13p "$0"; exit 2;;
esac
trap 'rm -f "$D/sheet/$$"' EXIT
sign waiting "$cmd: $*"
go() { sign "$1" "$cmd: ${*:3}"; timeout -k 20 "${VM_LIMIT:-${SLOT_LIMIT:-$2}}" "${@:3}" 7>&- 8>&- 9>&-; r=$?
       [ $r = 124 ] && echo "vmslot.sh: ended after its time limit" >&2; exit $r; }
if [ $cmd = build ]; then          # in the order of signing up: a numbered ticket, the oldest living one goes
  mkdir -p "$D/row"; t="$D/row/$(date +%s%N).$$"; : > "$t"; trap 'rm -f "$D/sheet/$$" "$t"' EXIT
  while true; do
    first=; for f in $(ls "$D/row"); do if kill -0 "${f##*.}" 2>/dev/null; then first=$f; break; else rm -f "$D/row/$f"; fi; done
    [ "$D/row/$first" = "$t" ] && break; sleep 2
  done
  exec 7>"$D/build.lock"; flock 7; go building 1800 "$@"
fi
if [ $cmd = all ]; then
  exec 7>"$D/build.lock"; flock 7; exec 8>"$D/queue"; flock 8
  for n in $(seq 1 8); do eval "exec $((10+n))>\"$D/$n\""; flock $((10+n)); done
  for i in $(seq 100); do pgrep -x qemu-system-x86 >/dev/null || break; sleep 3; done
  sign "all" "$cmd: $*"; timeout -k 20 "${VM_LIMIT:-1800}" "$@" 7>&- 8>&- 11>&- 12>&- 13>&- 14>&- 15>&- 16>&- 17>&- 18>&-; exit $?
fi
exec 8>"$D/queue"; flock 8          # only the first in the row looks for a place
while true; do
  for n in $(seq 1 "$(cat "$D/places")"); do exec 9>"$D/$n"; if flock -n 9; then exec 8>&-; go "place $n" 900 "$@"; fi; done
  sleep 1
done
