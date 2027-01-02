#!/bin/bash
# Run one job in CalicOS in a throw-away VM, with no typing. See docs/SQLITE-CALICO-C.md section 5.
#
#   tools/tests/sqlite/vm.sh base IMAGE OUT
#       Copy a finished build and tag its C: and D: kernels for QEMU's SATA disk.
#   tools/tests/sqlite/vm.sh run NAME BASE JOB.HC [-in HOST GUEST]... [-out GUEST HOST]... [-t SECONDS]
#         [-q QEMU-ARGUMENT]... [-stop SECONDS]
#       Copy BASE to build/sq/NAME.raw, put the files in, start it, run JOB.HC in a terminal,
#       copy the results out. GUEST is a path on C:, such as /Temp/x.TXT.
#       -q adds one argument to QEMU's command (file names are looked up in the work folder).
#       -stop kills the VM, as a crash would, SECONDS after the job printed SQ-GO; then only
#       the -out files are copied, and exit 0 means the VM was stopped that way.
#
# Exit 0 only if the job finished, its terminal text has no ERROR, and every -out file exists.
# The terminal's text is left in build/sq/NAME.job, the serial port's in build/sq/NAME.serial,
# and after a time limit a screenshot in build/sq/NAME.png. Run from anywhere.
set -u
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../../.." && pwd)
work=${SQ_WORK:-$top/build/sq}
export MTOOLS_SKIP_CHECK=1

die() { echo "vm.sh: $*" >&2; exit 2; }

if [ "${1:-}" = base ]; then
  [ $# = 3 ] || die "base IMAGE OUT"
  mkdir -p "$(dirname "$3")"
  cp --sparse=always "$2" "$3" || exit 1
  # Patched in place: a BIOS start reads the kernel by block number, so the file must not move.
  # The copy on the EFI partition (sector 616448 up) is left alone, as ~/mkbase.sh does.
  python3 -I - "$3" <<'PY'
import mmap, sys
with open(sys.argv[1], 'r+b') as f:
    m = mmap.mmap(f.fileno(), 0)
    i = m.find(b'CALICOS-DEV-USB!'); n = 0
    while 0 <= i < 616448 * 512:
        m[i:i + 16] = b'CALICOS-DEV-SATA'; n += 1
        i = m.find(b'CALICOS-DEV-USB!', i + 16)
    print('tagged', n); sys.exit(n < 2)
PY
  exit
fi

[ "${1:-}" = run ] && [ $# -ge 4 ] || die "run NAME BASE JOB.HC [-in HOST GUEST]... [-out GUEST HOST]... [-t SECONDS]"
name=$2 base=$3 job=$4; shift 4
ins=() outs=() extra=() limit=60 stop=
while [ $# -gt 0 ]; do
  case $1 in
    -in)  [ $# -ge 3 ] || die "-in HOST GUEST"; ins+=("$2" "$3"); shift 3;;
    -out) [ $# -ge 3 ] || die "-out GUEST HOST"; outs+=("$2" "$3"); shift 3;;
    -q)   [ $# -ge 2 ] || die "-q ARGUMENT"; extra+=("$2"); shift 2;;
    -stop) [ $# -ge 2 ] || die "-stop SECONDS"; stop=$2; shift 2;;
    -t)   [ $# -ge 2 ] || die "-t SECONDS"; limit=$2; shift 2;;
    *)    die "unknown argument $1";;
  esac
done
[ -f "$base" ] || die "no base image $base"
[ -f "$job" ] || die "no job $job"

# This computer is shared: start this through tools/vmslot.sh, which says when there is a place (AGENTS.md).
# Without it at most two of our VMs run. 6 GB must stay free after this 2 GB one.
mkdir -p "$work"
[ -n "${VMSLOT_HELD:-}" ] || [ "$(pgrep -fc -- '^qemu-system-x86_64 -name sq-')" -lt 2 ] || die "two sq- VMs are already running"
for ((i = 0; ; i++)); do	# other jobs come and go: wait up to five minutes for memory
  avail=$(awk '/^MemAvailable:/{print int($2/1048576)}' /proc/meminfo)
  [ "$avail" -ge "${SQ_FREE:-8}" ] && break
  [ $i -lt 100 ] || die "only $avail GB of memory available, need ${SQ_FREE:-8}"
  sleep 3
done

img=$work/$name.raw
disk=$img@@$((63*512))		# C:
pidfile=$work/$name.pid
[ -f "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2>/dev/null &&
  grep -q "sq-$name" "/proc/$(cat "$pidfile")/cmdline" 2>/dev/null && die "sq-$name is already running"
for ext in raw serial sock pid job png ppm; do rm -f "${work:?}/${name:?}.$ext"; done
cp --sparse=always "$base" "$img" || exit 2

put() { # put HOST GUEST. A packed copy of the same name would be read instead: remove it.
  case $2 in *.Z) ;; *) mdel -i "$disk" "::$2.Z" >/dev/null 2>&1;; esac
  mcopy -o -i "$disk" "$1" "::$2" || die "can't copy $1 to $2"
}
for ((i=0;i<${#ins[@]};i+=2)); do put "${ins[i]}" "${ins[i+1]}"; done
put "$job" /Temp/Job.HC
put "$here/Run.HC" /Temp/SelfBuild.HC

monitor() { # monitor COMMAND: send one line to QEMU's monitor
  python3 -I - "$work/$name.sock" "$1" <<'PY' 2>/dev/null
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.settimeout(5); s.connect(sys.argv[1])
s.recv(4096); s.send(sys.argv[2].encode() + b'\n'); time.sleep(1)
PY
}

# Relative file names inside -drive and friends would break on a comma in the path: run in $work.
cd "$work" || exit 2
start=$SECONDS
qemu-system-x86_64 -name "sq-$name" -machine q35 -accel kvm -smp 2 -m 2048 \
  -drive id=d0,if=none,format=raw,file="$name.raw",cache="${SQ_CACHE:-writethrough}" -device ide-hd,drive=d0,bus=ide.0 \
  -nic none -display none -serial file:"$name.serial" \
  -monitor unix:"$name.sock",server,nowait -daemonize -pidfile "$pidfile" "${extra[@]}" ||
  die "QEMU didn't start"
qpid=$(cat "$pidfile")

stop_vm() { # quit through the monitor; only ever the process in our own pid file
  local i
  kill -0 "$qpid" 2>/dev/null || return 0
  monitor quit
  for ((i=0;i<50;i++)); do kill -0 "$qpid" 2>/dev/null || return 0; sleep 0.2; done
  kill "$qpid" 2>/dev/null; sleep 2; kill -9 "$qpid" 2>/dev/null
  while kill -0 "$qpid" 2>/dev/null; do sleep 0.2; done
}
trap 'stop_vm' EXIT
trap 'exit 130' INT TERM

fail=0 stopped=0
until grep -aq "^SQ-DONE" "$name.serial" 2>/dev/null; do
  if ! kill -0 "$qpid" 2>/dev/null; then echo "vm.sh: the VM stopped by itself"; fail=1; break; fi
  if ((SECONDS-start>=limit)); then
    echo "vm.sh: no SQ-DONE after $limit s; screenshot in $work/$name.png"
    monitor "screendump $work/$name.ppm"	# absolute: QEMU as a daemon works in /
    python3 -I -c "from PIL import Image; import sys; Image.open(sys.argv[1]).save(sys.argv[2])" \
      "$name.ppm" "$name.png" 2>/dev/null && rm -f "$name.ppm"
    fail=1; break
  fi
  if [ -n "$stop" ] && grep -aq "^SQ-GO" "$name.serial" 2>/dev/null; then
    sleep "$stop"; kill -9 "$qpid" 2>/dev/null
    while kill -0 "$qpid" 2>/dev/null; do sleep 0.1; done
    stopped=1; break
  fi
  sleep 0.2
done
took=$((SECONDS-start))
stop_vm
cd "$OLDPWD" || exit 2

if [ -n "$stop" ]; then		# a crash on purpose: no terminal text to look at
  [ $stopped = 1 ] || { echo "vm.sh: the job ended before it could be stopped"; fail=1; }
  for ((i=0;i<${#outs[@]};i+=2)); do
    rm -f -- "${outs[i+1]:?}"
    mcopy -n -i "$disk" "::${outs[i]}" "${outs[i+1]}" 2>/dev/null
  done
  exit $fail
fi

# The terminal's text holds compile errors. It is there only if the job came to an end.
if mcopy -n -i "$disk" ::/Temp/Job.DD "$work/$name.job" 2>/dev/null; then
  if grep -aq "ERROR" "$work/$name.job"; then
    echo "vm.sh: ERROR in the terminal's text ($work/$name.job):"
    grep -a -B2 -A2 "ERROR" "$work/$name.job" | tr -cd '\11\12\40-\176' | head -20
    fail=1
  fi
else
  echo "vm.sh: no terminal text came back"; fail=1
fi
grep -aq "^SQ-DONE 1" "$work/$name.serial" || fail=1
for ((i=0;i<${#outs[@]};i+=2)); do
  rm -f -- "${outs[i+1]:?}"
  mcopy -n -i "$disk" "::${outs[i]}" "${outs[i+1]}" 2>/dev/null ||
    { echo "vm.sh: ${outs[i]} wasn't made"; fail=1; }
done
echo "vm.sh: sq-$name $([ $fail = 0 ] && echo passed || echo FAILED) in $took s"
exit $fail
