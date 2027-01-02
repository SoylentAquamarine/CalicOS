#!/bin/bash
# vmslot.sh: the sign-up sheet for virtual machines and builds on one computer. Every agent and person uses it,
# so that the computer is never overloaded and nobody's test fails because of another's. See AGENTS.md.
#   vmslot.sh list                      who runs and who waits, on this computer
#   vmslot.sh run COMMAND...            wait for a free place, run a command that starts ONE virtual machine
#   vmslot.sh build COMMAND...          wait for the build turn (one full build at a time), run it
#   vmslot.sh all COMMAND...            the whole computer: the build turn and every place (VirtualBox, timing)
#   vmslot.sh places [N]                show or set how many places this computer has (1 to 8)
# In the order of signing up, for each of the three. What is held is given back when the command has ended,
# also when it is ended by its time limit or when this tool gets TERM (it ends the command first).
# VM_WHO=name says who signs up (default: the name of the folder you are in).
# VM_PRIO=side (side projects): "run" and "build" start only when no other (core) one waits. Default: core.
# VM_PLACES=2: "run" takes two places at once, for a machine with four processors (one, if there is only one).
# VM_SHOW=text is listed instead of the command (fleet.py wraps its commands).
# VM_LIMIT=seconds ends a command that takes longer (default 900; builds and "all" 1800). Waiting doesn't count.
# Inside "all", run and build start at once. Inside "build", build starts at once.
# The sheet is kept in ~/.vmslots on each computer. From another computer: ssh HOST tools/vmslot.sh list
D=${VMSLOT_DIR:-$HOME/.vmslots}
BL="$D/build.lock"       # NOT the build script's own lock: the script takes that one itself, and would wait for us
die() { echo "vmslot.sh: $*" >&2; exit 1; }
mkdir -p "$D/sheet" "$D/row.run" "$D/row.build" "$D/row.run.side" "$D/row.build.side" || die "can't make $D"

start_of() { local s; s=$(cat "/proc/$1/stat" 2>/dev/null) || return 1; s=${s##*) }; set -- $s; [ "$1" = Z ] && return 1; echo "${20}"; }
alive() { [ -n "$2" ] && [ "$(start_of "$1")" = "$2" ]; }          # PID START: is it still that process?
put() { printf '%s\n' "$2" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"; } # FILE TEXT: all of it or nothing
places() { local n; n=$(cat "$D/places" 2>/dev/null); [[ $n =~ ^[1-8]$ ]] || n=2; echo "$n"; }

cmd=${1:-list}; [ $# -gt 0 ] && shift
who=${VM_WHO:-$(basename "$PWD")}; who=${who//[^A-Za-z0-9._-]/_}
ME=$(start_of $$); T=; CH=
case ${VM_PRIO:-core} in core) SIDE=;; side) SIDE=.side;; *) die "VM_PRIO: core or side";; esac

case $cmd in
list)
  echo "$(uname -n): $(places) places, load $(cut -d' ' -f1 /proc/loadavg), $(free -m | awk 'NR==2{print $7}') MB free"
  now=$(date +%s)
  for f in "$D"/sheet/*; do
    p=${f##*/}; [[ $p =~ ^[0-9]+$ ]] || continue
    w=; IFS='|' read -r w s t m c < "$f" 2>/dev/null; [[ $t =~ ^[0-9]+$ ]] || continue
    if [[ $m =~ ^[0-9]+$ ]]; then alive "$p" "$m" || { rm -f "$f"; continue; }
    else c="$m${c:+|$c}"; s=${s// /-}; kill -0 "$p" 2>/dev/null || { rm -f "$f"; continue; }; fi   # an older copy's line
    printf '%-10s %-9s %6ss  %s\n' "$w" "$s" $((now-t)) "${c:0:100}"
  done | sort -k2,2 -k3,3nr
  exit 0;;
places)
  if [ -n "$1" ]; then [[ $1 =~ ^[1-8]$ ]] || die "places: a number from 1 to 8"; put "$D/places" "$1" || die "can't write"; fi
  places; exit 0;;
run|build|all) [ $# -gt 0 ] || { echo "vmslot.sh $cmd COMMAND..." >&2; exit 2; };;
esac
case ${VM_LIMIT:-${SLOT_LIMIT:-1}} in ''|0*|*[!0-9]*) die "VM_LIMIT: whole seconds, 1 or more";; esac
case $cmd in
list|places|run|build|all) ;;
*) sed -n 2,16p "$0"; exit 2;;
esac
CMD=("$@")

WIDE=; [ "$cmd" = run ] && [ "$VM_PLACES" = 2 ] && WIDE=" x2"
sign() { local c="${VM_SHOW:-${CMD[*]}}"; c=${c//$'\n'/ }; put "$D/sheet/$$" "$who|$1|$(date +%s)|$ME|$cmd${SIDE:+ side}$WIDE: ${c//|/ }"; }
trap 'rm -f "$D/sheet/$$" "$D/sheet/$$.tmp.$$" "$T"' EXIT
trap 'if [ -n "$CH" ]; then kill -TERM "$CH" 2>/dev/null; wait "$CH" 2>/dev/null; fi; exit 143' TERM INT HUP

lock() {                 # FD FILE: open it and wait for its lock. A signal can end the wait
  eval "exec $1>\"\$2\"" || die "can't open $2"
  local r
  while true; do
    flock -w 5 -E 99 "$1"; r=$?
    [ $r = 0 ] && return 0
    [ $r = 99 ] || die "no lock on $2 (flock said $r)"
  done
}

oldest() {               # ROW-FOLDER: sets F to the oldest living ticket in it (dead ones go), fails if none
  local f rest p st
  for f in "$1"/*; do
    [ -e "$f" ] || continue
    rest=${f##*/}; rest=${rest#*.}; p=${rest%%.*}; st=${rest#*.}
    if alive "$p" "$st"; then F=$f; return 0; fi
    rm -f "$f"
  done
  F=; return 1
}
yields() { [ -n "$SIDE" ] && oldest "$D/row.$1"; }   # ROW: we are a side job and a core one waits: its turn

ticket() {               # ROW: take a number and wait until ours is the oldest living one (of our priority)
  local row="$D/row.$1$2" n
  lock 6 "$D/seq.lock"
  n=$(cat "$D/seq" 2>/dev/null); [[ $n =~ ^[0-9]+$ ]] || n=0; n=$((n+1)); put "$D/seq" "$n" || die "can't write $D/seq"
  T="$row/$(printf '%012d' "$n").$$.$ME"; : > "$T" || die "can't write a ticket"
  exec 6>&-
  while true; do
    oldest "$row"
    [ "$F" = "$T" ] && return 0
    [ -e "$T" ] || die "the ticket $T is gone"
    sleep 1
  done
}
served() { rm -f "$T"; T=; }       # we hold what we waited for: the next one's turn

go() {                   # STATE SECONDS: run the command with its time limit
  local lim=${VM_LIMIT:-${SLOT_LIMIT:-$2}} r t0=$SECONDS
  sign "$1"
  # "timeout" keeps our locks open and only the command has them closed: if this tool is killed outright, what we
  # hold stays held until the command has ended. Nothing the command starts can keep a place after it
  VMSLOT_HELD=$cmd timeout -k 20 "$lim" bash -c 'exec "$@" 6>&- 7>&- 8>&- 9>&- 11>&- 12>&- 13>&- 14>&- 15>&- 16>&- 17>&- 18>&-' vmslot.sh "${CMD[@]}" <&0 &
  CH=$!
  wait "$CH"; r=$?
  while kill -0 "$CH" 2>/dev/null; do wait "$CH"; r=$?; done
  if { [ $r = 124 ] || [ $r = 137 ]; } && [ "$lim" != 0 ] && [ $((SECONDS-t0)) -ge "${lim%%.*}" ]; then
    echo "vmslot.sh: ended after its time limit of $lim s" >&2
    kill -KILL -- "-$CH" 2>/dev/null       # what the command left running in its group
  fi
  CH=; exit $r
}

case $cmd in
run)
  [ "$VMSLOT_HELD" = all ] && exec "${CMD[@]}"
  sign waiting; ticket run $SIDE
  while true; do
    if ! yields run; then
      all=$(places); need=1; [ -n "$WIDE" ] && [ "$all" -gt 1 ] && need=2
      got=
      for n in $(seq 1 "$all"); do
        if [ -z "$got" ]; then
          exec 9>"$D/$n" || die "can't open $D/$n"
          flock -n 9 && got=$n
        else
          exec 8>"$D/$n" || die "can't open $D/$n"
          flock -n 8 && got="$got+$n"
        fi
        case $need:$got in 1:?*|2:*+*) served; go "place-$got" 900;; esac
      done
      exec 9>&- 8>&-       # not enough: hold nothing while waiting
    fi
    sleep 1
  done;;
build)
  case "$VMSLOT_HELD" in build|all) exec "${CMD[@]}";; esac
  sign waiting; ticket build $SIDE
  if [ -z "$SIDE" ]; then lock 7 "$BL"
  else                     # not waiting inside flock: a core build that signs up meanwhile goes first
    exec 7>"$BL" || die "can't open $BL"
    while yields build || ! flock -n 7; do sleep 1; done
  fi
  served
  go building 1800;;
all)
  [ -z "$VMSLOT_HELD" ] || die "'all' inside another sign-up would wait for itself"
  sign waiting; ticket build; lock 7 "$BL"; served
  ticket run
  lock 8 "$D/queue"                        # older copies of this tool line up on this one
  for n in 1 2 3 4 5 6 7 8; do lock $((10+n)) "$D/$n"; done
  served
  if [ -z "$VMSLOT_DIR" ] || [ -z "$VMSLOT_TRIAL" ]; then      # (a trial of this tool on a sheet of its own leaves it out)
    for i in $(seq 100); do pgrep -x qemu-system-x86 >/dev/null || break; sleep 3; done
    pgrep -x qemu-system-x86 >/dev/null && die "a QEMU machine that didn't sign up is still running: not started"
  fi
  go all 1800;;
esac
