#!/usr/bin/env python3
"""NewDraw.HC: the drawing of this checkout's GrDisp.HC beside the one of the system that is running.

  python3 tools/hp/newdraw.py OUT.HC

Takes the new row drawing out of src/System/Adam/Gr/GrDisp.HC under other names and puts the measuring around
it. So what is measured is the driver's own text, and nothing has to be installed.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
NAMES = {"_SCRN_COPY": "_ND_COPY", "_SCRN_DONE": "_ND_DONE", "_SCRN_ROW8": "_ND_ROW8", "ScrnRow8": "NdRow8", "ScrnCopy": "NdCopy", "ScrnDone": "NdDone",
         "EfiFbPut": "NdPut", "EfiFbRows": "NdRows", "efi_line": "nd_line"}

HEAD = '''//Made by tools/hp/newdraw.py from GrDisp.HC. The new drawing beside that of the running system.
//  ExeFile("C:/Home/NewDraw.HC");	It starts by itself. Needs DrawTime.HC in C:/Home too.
//If ScrnWc.HC was loaded before it in the same session, the same once more with write combining, put back after.
//Writes no file and changes no setting. At the end the running system draws the whole picture once more.
#include "C:/Home/DrawTime"
#ifndef ND_LOADED
#define ND_LOADED	1
U32 *nd_line=NULL;
'''

TAIL = '''
U0 NdNew()
{
  NdRows(0,GR_HEIGHT);
}

U0 NdOld()
{
  (*disp_drv->update)();
}

U0 NdRow(U8 *name,U0 (*draw)(),Bool all,U8 *memory=NULL)
{//With MEMORY the picture goes there instead of to the screen: what the work costs without the screen
  I64 n=0;
  F64 t0,t1,t2,sum=0,least=1000,most=-1000;
  U8 *was=efi_fb_base;
  while (n<DT_TIMES && sum<DT_LONG) {
    DtWait;
    t0=tS;
    if (!all) (*draw)();
    if (memory) efi_fb_base=memory;	//No turn for anyone until it is back
    if (all) VGAFlush;
    t1=tS;
    (*draw)();
    t2=tS;
    efi_fb_base=was;
    if (memory) VGAFlush;	//The screen doesn't have that picture
    if (t2-t0>dt_most) dt_most=t2-t0;
    sum+=t2-t1;
    if (t2-t1<least) least=t2-t1;
    if (t2-t1>most) most=t2-t1;
    n++;
  }
  "%-28s %3d times: %9.3f ms least, %9.3f middle, %9.3f most\\n",name,n,least*1000,sum/n*1000,most*1000;
}

U0 NdCheck(U32 *b)
{//Is every dot on the screen the one it should be? Reading the screen is slow: once only
  I64 x,y,i,bad=0,n=0;
  F64 t0;
  U32 *scr=efi_fb_base;
  if (efi_w*efi_h>2000000) {
    "Not compared: too many dots to read back\\n";
    return;
  }
  DtWait;
  t0=tS;
  VGAFlush;
  NdNew;
  DtPicture(b);
  for (y=efi_y0;y<efi_y0+efi_h;y++)
    for (x=efi_x0;x<efi_x0+efi_w;x++) {
      i=y*efi_fb->pitch+x;
      n++;
      if ((scr[i]^b[i])&0xFFFFFF) bad++;
    }
  "New drawing, read back from the screen: %d wrong of %d dots, %0.3f s\\n",bad,n,tS-t0;
}

public U0 NewDraw()
{
  F64 t0=tS;
  U8 *b;
  if (!disp_drv || disp_drv!=&disp_fb || gr_boot[0] || Gs->num) {
    "NewDraw: only on the desktop of a UEFI start, on the first processor.\\n";
    return;
  }
  "\\nOld and new drawing, %d by %d on %d by %d\\n",GR_WIDTH,GR_HEIGHT,efi_fb->width,efi_fb->height;
  nd_line=CAlloc(efi_fb->width*sizeof(U32));
  b=MAlloc(efi_fb->pitch*efi_fb->height*4);
  dt_most=0;
  NdRow("Everything, running system",&NdOld,TRUE);
  NdRow("Everything, new",&NdNew,TRUE);
  NdRow("  in memory, running system",&NdOld,TRUE,b);
  NdRow("  in memory, new",&NdNew,TRUE,b);
  NdRow("Nothing, running system",&NdOld,FALSE);
  NdRow("Nothing, new",&NdNew,FALSE);
  NdCheck(b);
#ifdef SC_WC_LOADED
  if (ScWcOn) {
    "With write combining:\\n";
    NdRow("Everything, running system",&NdOld,TRUE);
    NdRow("Everything, new",&NdNew,TRUE);
    NdCheck(b);
    "Write combining OFF, all put back: %d\\n",ScWcOff;
  }
#endif
  "Held up the others for %0.3f ms at most, without the reading back\\n",dt_most*1000;
  VGAFlush;
  Free(b);
  Free(nd_line);
  nd_line=NULL;
  "NewDraw: done in %0.1f s\\n",tS-t0;
}
#endif
NewDraw;
'''


def text():
    s = (ROOT / "src/System/Adam/Gr/GrDisp.HC").read_text(encoding="latin-1")
    a, b = s.index("asm {\n_SCRN_COPY::"), s.index("public F64 efi_full_s")
    return HEAD + re.sub("|".join(rf"\b{n}\b" for n in NAMES), lambda m: NAMES[m[0]], s[a:b]) + TAIL


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    pathlib.Path(sys.argv[1]).write_text(text(), encoding="latin-1")
