#!/bin/bash
# Make a new compiler without a full build, three times over (docs/SQLITE-CALICO-C.md 1.1):
#   tools/tests/codegen/newcc.sh IMAGE OUTDIR [SRCDIR]
# puts SRCDIR's compiler sources (default: this tree's src) and KernelA.HH into a copy of IMAGE
# and lets the image's compiler build C1, C1 build C2 and C2 build C3, each after a restart.
# Fails unless C2 equals C3. Results: OUTDIR/C1.BIN.Z, C2.BIN.Z, C3.BIN.Z.
set -u
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../../.." && pwd)
work=${SQ_WORK:-$top/build/sq}
[ $# -ge 2 ] || { sed -n 2,6p "$0"; exit 2; }
image=$1 out=$2 src=${3:-$top/src}
vm=${NAME:-newcc}
mkdir -p "$out/in" || exit 2
for n in 1 2 3; do rm -f "${out:?}/C$n.BIN.Z"; done

# The files go on the disk packed, as tools/build.sh puts them there.
ins=()
for f in "$src"/System/Compiler/* "$src"/System/Kernel/KernelA.HH; do
  rel=${f#"$src"}; z=$out/in/${f##*/}.Z
  python3 -I -c '
import sys; sys.path.insert(0, sys.argv[1])
from calicos_compress import compress
open(sys.argv[3], "wb").write(compress(open(sys.argv[2], "rb").read()))' "$top/tools" "$f" "$z" || exit 2
  ins+=(-in "$z" "$rel.Z")
done
# MAlloc hands out zeros, or the gaps in the compiler differ from run to run (see SafeDump.HC).
printf 'sys_heap_init_val=0;\nsys_heap_init_flag=TRUE;\nCmp("/System/Compiler/Compiler","C:/Temp/Compiler","C:/Temp/CompilerNew");;\n' > "$out/Job.HC"

prev=()
for n in 1 2 3; do
  "$here/../sqlite/vm.sh" run "$vm" "$image" "$out/Job.HC" "${ins[@]}" "${prev[@]}" \
    -out /Temp/CompilerNew.BIN.Z "$out/C$n.BIN.Z" -t 120 > "$out/C$n.log" 2>&1 ||
    { echo "newcc: compile $n failed"; cat "$out/C$n.log"; exit 1; }
  cp "$work/$vm.job" "$out/C$n.job"
  echo "newcc: C$n $(stat -c %s "$out/C$n.BIN.Z") bytes, $(grep -ao 'Errs:[0-9]* Warns:[0-9]*' "$out/C$n.job" | tr '\n' ' ')"
  prev=(-in "$out/C$n.BIN.Z" /System/Compiler/Compiler.BIN.Z)
done
cmp "$out/C2.BIN.Z" "$out/C3.BIN.Z" || { echo "newcc: C2 differs from C3"; exit 1; }
echo "newcc: C2 equals C3"
