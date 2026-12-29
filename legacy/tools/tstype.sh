#!/bin/sh
# TempleStorage only. Type one stdin line, press Enter, wait, screenshot to /tmp/tsx.png.
#   tstype.sh WAIT        wait WAIT seconds (default 5)
#   tstype.sh WAIT K      add Mk(K); to the line (or put K where the line says @MK@) and wait
#                         until "MK." reaches the VM's serial log (tools/Mk.HC), at most 3 x WAIT
V=${TV:-TempleStorage}
W=${1:-5}
K=${2:-}
LOG=/tmp/ts-com1.log
L=$(cat)
if [ -n "$K" ]; then
  case "$L" in
    *@MK@*) L=$(printf '%s' "$L" | sed "s/@MK@/$K/g") ;;
    *) L="$L;Mk($K);" ;;
  esac
fi
VBoxManage controlvm $V keyboardputstring "$L"
sleep 1
VBoxManage controlvm $V keyboardputscancode 1c 9c
if [ -n "$K" ]; then
  start=$(date +%s); end=$((start+W*3))
  until grep -qx "M$K\." "$LOG" 2>/dev/null; do
    if [ "$(date +%s)" -ge "$end" ]; then
      echo "step $K: no Mk after $((W*3)) s" >&2
      break
    fi
    sleep 1
  done
  echo "step took $(( $(date +%s)-start )) s (limit $((W*3)))" >&2
  sleep 1
else
  sleep "$W"
fi
VBoxManage controlvm $V screenshotpng /tmp/tsx.png
