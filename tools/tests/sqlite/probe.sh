#!/bin/bash
# The language probe (docs/SQLITE-CALICO-C.md step 5). Run from anywhere.
#
#   tools/tests/sqlite/probe.sh BASE            run Probe.HC; results in build/sq/probe/Probe.TXT
#   tools/tests/sqlite/probe.sh BASE big LINES  run Big.HC of that size; results in BigLINES.TXT
#
# BASE is the image made by "vm.sh base". vm.sh's own verdict is not used for Probe.HC: it
# has the compiler refuse things, which prints ERROR. The probe passed if it reached its end.
set -u
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../../.." && pwd)
work=${SQ_WORK:-$top/build/sq}
P=$work/probe
[ $# = 1 ] || { [ $# = 3 ] && [ "$2" = big ]; } || { sed -n 2,8p "$0"; exit 2; }
base=$1
mkdir -p "$P" || exit 2

if [ $# = 1 ]; then
  python3 "$here/probe.py" "$P" || exit 2
  rm -f "$P/Probe.TXT"
  "$here/vm.sh" run probe "$base" "$here/Probe.HC" \
    -in "$here/ProbeTab.HC" /Temp/ProbeTab.HC -in "$here/ProbeTabA.HC" /Temp/ProbeTabA.HC \
    -in "$P/Fpu.HC" /Temp/Fpu.HC -in "$P/ProbeBig.HC" /Temp/ProbeBig.HC \
    -out /Temp/Test.TXT "$P/Probe.TXT" -t 90 > "$P/Probe.log" 2>&1
  rm -f "$work/probe.raw"
  cat "$P/Probe.TXT" 2>/dev/null
  grep -qx PROBE-END "$P/Probe.TXT" 2>/dev/null || { cat "$P/Probe.log"; echo "probe: didn't finish"; exit 1; }
  exit 0
fi

n=$3
want=$(python3 "$here/big.py" "$n" "$P" | cut -d' ' -f6) || exit 2
wanta=$(python3 "$here/big.py" "$n" "$P" "BigA$n" aot | cut -d' ' -f6) || exit 2
grep '^#' "$P/BigA$n.HC" > "$P/Hdr.HC"	# the headers alone, to time them
cat > "$P/job$n.HC" <<HC
U8 out[0x4000];
I64 bg_on=1,bg_peak=0;

U0 BgSample(I64)
{//On the other core: the highest use of the block pool seen. All heaps take from it
 //(there is no separate data pool in a machine of this size).
  while (bg_on) {
    bg_peak=MaxI64(bg_peak,sys_code_bp->used_u8s);
    Yield;
  }
  bg_on=2;
}

U0 BgStart()
{
  bg_on=1;
  bg_peak=0;
  Spawn(&BgSample,NULL,"Sample",mp_cnt-1);
  Sleep(20);
}

U0 BgStop()
{
  bg_on=0;
  while (bg_on!=2)
    Sleep(5);
}

U0 BgSave()
{
  FileWrite("C:/Temp/Test.TXT",out,StrLen(out));
}

I64 bg_size,bg_d0,bg_r,bg_err;
F64 bg_t;
U8 *bg_prog=FileRead("C:/Temp/Big$n.BIN",&bg_size);
bg_d0=sys_code_bp->used_u8s;
BgStart;
bg_t=tS;
ExeFile("C:/Temp/Big$n.HC");
bg_t=tS-bg_t;
BgStop;
CatPrint(out,"MEM compile %9.3f s, peak +%d, kept +%d\n",bg_t,bg_peak-bg_d0,
      sys_code_bp->used_u8s-bg_d0);
CHashFun *bg_f=HashFind("Big$n",Fs->hash_table,HTT_FUN);
CatPrint(out,"MEM code block %d bytes\n",MSize(bg_f->exe_addr));
bg_r=ExePrint("Big$n(%d);",bg_prog);
CatPrint(out,"MEM result %d want $want\n",bg_r);
BgSave;

bg_t=tS;
Cmp("C:/Temp/Hdr.HC",,"C:/Temp/Hdr");
CatPrint(out,"AOT headers alone %9.3f s\n",tS-bg_t);
bg_d0=sys_code_bp->used_u8s;
BgStart;
bg_t=tS;
bg_err=Cmp("C:/Temp/BigA$n.HC",,"C:/Temp/BigA$n");
bg_t=tS-bg_t;
BgStop;
CatPrint(out,"AOT compile %9.3f s, peak +%d, errors %d\n",bg_t,bg_peak-bg_d0,bg_err);
U8 *bg_bin=FileRead("C:/Temp/BigA$n.BIN.Z",&bg_size);
CatPrint(out,"AOT BIN %d bytes\n",bg_size);
BgSave;
bg_t=tS;
Load("C:/Temp/BigA$n");
CatPrint(out,"AOT load %9.3f s\n",tS-bg_t);
ExePrint("extern I64 BigA$n(U8 *p);");
bg_r=ExePrint("BigA$n(%d);",bg_prog);
CatPrint(out,"AOT result %d want $wanta\n",bg_r);
BgSave;
HC
rm -f "$P/Big$n.TXT"
"$here/vm.sh" run "big$n" "$base" "$P/job$n.HC" \
  -in "$P/Big$n.HC" "/Temp/Big$n.HC" -in "$P/Big$n.BIN" "/Temp/Big$n.BIN" \
  -in "$P/Hdr.HC" /Temp/Hdr.HC -in "$P/BigA$n.HC" "/Temp/BigA$n.HC" \
  -out /Temp/Test.TXT "$P/Big$n.TXT" -t 600
ok=$?
rm -f "$work/big$n.raw"
cat "$P/Big$n.TXT" 2>/dev/null
grep -a "Code:\|WARN\|Warn:\|ERROR" "$work/big$n.job" | tr -cd '\11\12\40-\176' | head
[ $ok = 0 ] && grep -q "^MEM result $want want $want\$" "$P/Big$n.TXT" &&
  grep -q "^AOT result $wanta want $wanta\$" "$P/Big$n.TXT"
