#!/usr/bin/env python3
"""The repair of '..' entries in the folders of C:/ that name the main folder's own cluster (known problem 90).

python3 -B tools/tests/dotdot_vm.py build/calicos-REV.raw

The guest makes three folders and spoils their entries itself: two as older versions wrote them, and one that
points to a strange cluster. DirUpFix repairs the first two, leaves the third alone, and touches nothing else.
"""
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests.ssh_guest import Guest  # noqa: E402

HELP = r'''
I64 UpAt(U8 *name,I64 set=-1)
{//The cluster in the folder's '..'. set: write this one there
  CDirEntry de;
  CFAT32DirEntry s[16];
  CDrv *dv=Let2Drv('C');
  I64 blk;
  MemSet(&de,0,sizeof(CDirEntry));
  if (!FileFind(name,&de,FUF_JUST_DIRS)) return -1;
  Free(de.full_name);
  blk=Clus2Blk(dv,de.clus);
  BlkRead(dv,s,blk,1);
  if (set>=0) {
    s[1].clus_lo=set&0xFFFF;
    s[1].clus_hi=set>>16;
    BlkWrite(dv,s,blk,1);
  }
  return s[1].clus_lo|s[1].clus_hi<<16;
}
'''


def main():
    folder = ROOT / "build/dotdot"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    bad = 0

    def say(ok, text):
        nonlocal bad
        bad += not ok
        print("ok  " if ok else "FAIL", text, flush=True)

    g = Guest(Path(sys.argv[1]).resolve(), folder, extra=[("Home/Up.HC", HELP.encode())])
    try:
        g.ask('ExeFile("::/Home/Up");DirMk("C:/UpA");DirMk("C:/UpB");DirMk("C:/UpB/In");DirMk("C:/UpC");'
              'FileWrite("C:/UpA/Kept.TXT","still here",10);rb=StrNew("made");')
        root = g.num("Let2Drv('C')->root_clus")
        fresh = [g.num(f'UpAt("C:/{n}")') for n in ("UpA", "UpB", "UpC")]
        say(fresh == [0, 0, 0], f"new folders are right from the start: {fresh}")
        inside = g.num('UpAt("C:/UpB/In")')
        before = g.num("DirUpFix('C')")
        say(before == 0, f"a new image has none of them: {before}")
        spoiled = [g.num(f'UpAt("C:/{n}",{v})') for n, v in (("UpA", root), ("UpB", root), ("UpC", 9))]
        say(spoiled == [root, root, 9], f"spoiled: {spoiled}")
        text = g.do("DiskCheck('C');", 120)
        (folder / "check-before.txt").write_text(text)
        say(text.count("'..' points to") == 3, f"DiskCheck sees all three: {text.count(chr(39) + '..' + chr(39) + ' points to')}")
        say(g.num("DirUpFix('C')") == 2, "only looking: it counts the two it can repair")
        say(g.num('UpAt("C:/UpA")') == root, "and changes nothing")
        say(g.num("DirUpFix('C',TRUE)") == 0, "repaired: none left")
        after = [g.num(f'UpAt("C:/{n}")') for n in ("UpA", "UpB", "UpC", "UpB/In")]
        say(after == [0, 0, 9, inside], f"the two are 0, the strange one and the inner folder are as they were: {after}")
        say(g.ask('rb=FileRead("C:/UpA/Kept.TXT");').startswith("still here"), "the file in the folder can be read")
        text = g.do("DiskCheck('C');", 120)
        (folder / "check-after.txt").write_text(text)
        say(text.count("'..' points to") == 1 and "UpC" in text, "DiskCheck now only speaks of the strange one")
        say("UpA" in g.do('Cd("C:/UpA");Cd("..");Dir("Up*");', 30), "Cd(\"..\") leads to the main folder")
    finally:
        g.stop()
    print(f"{bad} failed, see {folder}" if bad else "all passed")
    return bool(bad)


if __name__ == "__main__":
    sys.exit(main())
