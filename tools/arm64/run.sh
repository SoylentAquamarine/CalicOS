#!/bin/bash
# Compile the ARM64 programs in src/System/Arch/Arm64 with CalicOS's own compiler, start them in
# QEMU's virt board, and compare the language test with x86-64. See docs/ARM64.md.
#   tools/arm64/run.sh BASE.raw     BASE: a finished build tagged for QEMU's SATA disk
#   FAST=1: keep the compiler from the last run, for when only the programs changed
# Needs qemu-system-x86_64, qemu-system-aarch64, mtools. Results stay in $OUT (default: build/arm64).
set -u
cd "$(dirname "$0")/../.." || exit 1
BASE=${1:?which image?}; OUT=${OUT:-build/arm64}; mkdir -p "$OUT"
export MTOOLS_SKIP_CHECK=1
IMG=$OUT/disk.raw; C=$IMG@@$((63*512))

boot() { # boot STEP: run Steps.HC in the system on $IMG
  { echo "#define A64_STEP $1"; cat tools/arm64/Steps.HC; } > "$OUT/SelfBuild.HC"
  mcopy -o -i "$C" "$OUT/SelfBuild.HC" ::/Temp/SelfBuild.HC || exit 1
  rm -f "$OUT/step$1.serial"
  timeout $((160-110*($1-1))) qemu-system-x86_64 -machine q35 -accel kvm -smp 2 -m 2048 -display none -no-reboot \
    -drive id=d0,if=none,format=raw,file="$IMG",cache=writethrough -device ide-hd,drive=d0,bus=ide.0 \
    -serial file:"$OUT/step$1.serial" -monitor unix:"$OUT/mon",server,nowait & local p=$! t=0
  while kill -0 $p 2>/dev/null && ! grep -aq "^ARM64-END" "$OUT/step$1.serial" 2>/dev/null; do
    sleep 0.5; t=$((t+1))
    [ $t = $((300-220*($1-1))) ] && echo "screendump $OUT/step$1.ppm" | timeout 3 socat -t1 - "unix-connect:$OUT/mon" >/dev/null
  done
  kill $p 2>/dev/null; wait $p 2>/dev/null
  grep -aq "^ARM64-END" "$OUT/step$1.serial" || { echo "step $1 didn't finish: see $OUT/step$1.serial"; exit 1; }
}

put() { # put DIR: the source files of src/DIR, unpacked
  mmd -D s -i "$C" "::/$1" 2>/dev/null
  for f in src/$1/*.*; do
    n=${f#src/}; case $n in *.Z|*.BIN|*.MAP) continue;; esac
    mdel -i "$C" "::/$n.Z" 2>/dev/null; mcopy -o -i "$C" "$f" "::/$n" || exit 1
  done
}

if [ "${FAST:-0}" != 1 ]; then
  echo "== compiler"
  cp "$BASE" "$IMG" || exit 1
  put System/Compiler
  boot 1
  mcopy -n -i "$C" ::/Temp/CompilerNew.BIN "$OUT/Compiler.BIN" 2>/dev/null || rm -f "$OUT/Compiler.BIN"
  mcopy -o -i "$C" ::/Temp/CompilerNew.BIN "$OUT/Compiler.BIN" ||
    { echo "the compiler didn't compile:"; tail -c 1500 "$OUT/step1.serial"; exit 1; }
  mdel -i "$C" ::/System/Compiler/Compiler.BIN.Z
  mcopy -o -i "$C" "$OUT/Compiler.BIN" ::/System/Compiler/Compiler.BIN || exit 1
  mdel -i "$C" ::/Temp/CompilerNew.BIN
fi

echo "== programs"
mmd -D s -i "$C" ::/System/Arch 2>/dev/null
put System/Arch/Arm64
for f in Hello.IMG LangArm.IMG SysTest.IMG LangX86.TXT; do mdel -i "$C" ::/Temp/$f 2>/dev/null; rm -f "$OUT/$f"; done
boot 2
for f in Hello.IMG LangArm.IMG SysTest.IMG LangX86.TXT; do
  mcopy -n -i "$C" ::/Temp/$f "$OUT/$f" || { echo "$f wasn't made: see $OUT/step2.serial"; bad=1; }
done
[ -n "${bad:-}" ] && exit 1

arm() { timeout "${2:-20}" qemu-system-aarch64 -M virt -cpu cortex-a72 -m 512 -display none -monitor none ${3:-} \
    -serial file:"$OUT/$1.serial" -kernel "$OUT/$1.IMG"; }
echo "== start on ARM64"
arm Hello || { echo "Hello didn't switch itself off"; exit 1; }
cat "$OUT/Hello.serial"
# Without one-insn-per-tb QEMU never interrupts the middle of a calculation, and registers
# that are saved wrongly go unnoticed.
arm SysTest 30 "-accel tcg,one-insn-per-tb=on" || echo "SysTest didn't switch itself off"
cat "$OUT/SysTest.serial"
grep -q "^SYSTEST PASS" "$OUT/SysTest.serial" || sysbad=1
arm LangArm || echo "LangArm didn't switch itself off"
tr -d '\r' < "$OUT/LangArm.serial" > "$OUT/LangArm.TXT"
if cmp -s "$OUT/LangArm.TXT" "$OUT/LangX86.TXT"; then
  echo "language test: all $(wc -l < "$OUT/LangX86.TXT") lines the same as on x86-64"
else
  echo "language test: DIFFERENT (x86-64 left, ARM64 right)"
  diff "$OUT/LangX86.TXT" "$OUT/LangArm.TXT" | head -40; exit 1
fi
[ -z "${sysbad:-}" ] || { echo "system test: FAILED"; exit 1; }
