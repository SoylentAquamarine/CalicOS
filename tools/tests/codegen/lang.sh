#!/bin/bash
# Run the language tests with a new compiler:
#   tools/tests/codegen/lang.sh IMAGE COMPILER.BIN.Z TEST.HC...
# Each test runs in a VM of its own with this tree's OpCodes.DD and KernelA.HH, writes
# C:/Temp/Test.TXT and ends it with PASS. Results: build/sq/lang/NAME.TXT, NAME.job.
# LIMIT=n: give each test n seconds (60).
set -u
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../../.." && pwd)
work=${SQ_WORK:-$top/build/sq}
[ $# -ge 3 ] || { sed -n 2,6p "$0"; exit 2; }
image=$1 compiler=$2; shift 2
out=$work/lang
mkdir -p "$out" || exit 2
for f in System/Compiler/OpCodes.DD System/Kernel/KernelA.HH; do
  python3 -I -c '
import sys; sys.path.insert(0, sys.argv[1])
from calicos_compress import compress
open(sys.argv[3], "wb").write(compress(open(sys.argv[2], "rb").read()))' \
    "$top/tools" "$top/src/$f" "$out/${f##*/}.Z" || exit 2
done
fail=0
for test in "$@"; do
  name=$(basename "$test" .HC)
  rm -f "${out:?}/${name:?}.TXT" "${out:?}/${name:?}.job"
  # vm.sh's own verdict is not used: tests that have the compiler refuse things print ERROR.
  "$here/../sqlite/vm.sh" run "lang-$name" "$image" "$test" \
    -in "$compiler" /System/Compiler/Compiler.BIN.Z \
    -in "$out/OpCodes.DD.Z" /System/Compiler/OpCodes.DD.Z \
    -in "$out/KernelA.HH.Z" /System/Kernel/KernelA.HH.Z \
    -out /Temp/Test.TXT "$out/$name.TXT" -t "${LIMIT:-60}" > "$out/$name.log" 2>&1
  cp "$work/lang-$name.job" "$out/$name.job" 2>/dev/null
  if [ "$(tail -n 1 "$out/$name.TXT" 2>/dev/null)" = PASS ]; then
    echo "lang: $name passed ($(tail -n 2 "$out/$name.TXT" | head -n 1))"
  else
    echo "lang: $name FAILED"; cat "$out/$name.TXT" "$out/$name.log" 2>/dev/null; fail=1
  fi
done
exit $fail
