//DrawTime.HC - how long does it take to put a picture on the screen? (docs/VIDEO.md)
//  ExeFile("C:/Home/DrawTime.HC");		(its own line: a line is compiled first)
//  DrawTime;
//
//It shows the picture that is there once more: 20 times with nothing changed, 20 times with every dot
//written again. Then the screen sizes the firmware offered at this start, from TOSLOAD.TXT.
//It writes no file, changes no setting and no processor register, and the picture stays the same.
//While one picture is written nothing else runs on this processor: the longest time is printed.
//It gives the others their turn after each picture, and stops early when pictures are slow: after
//DT_LONG seconds of drawing at most one more picture comes.

#include "::/System/Boot/BootPath"

#define DT_TIMES	20
#define DT_LONG		2.0	//Seconds of drawing for one row of the table

F64 dt_most=0;	//The longest time nothing else could run

U0 DtWait()
{//Until the window manager isn't in the middle of a picture
  do Sleep(10);
  while (Bt(&sys_semas[SEMA_REFRESH_IN_PROGRESS],0));
}

F64 DtOne(Bool all)
{//Seconds for one picture. No turn for anyone between the two updates
  F64 t0,t1,t2;
  DtWait;
  t0=tS;
  if (!all) (*disp_drv->update)();	//So that nothing has changed for the one that counts
  t1=tS;
  if (all) VGAFlush;
  (*disp_drv->update)();
  t2=tS;
  if (t2-t0>dt_most) dt_most=t2-t0;
  return t2-t1;
}

U0 DtRow(U8 *name,Bool all)
{
  I64 n=0;
  F64 t,sum=0,least=1000,most=0;
  while (n<DT_TIMES && sum<DT_LONG) {
    t=DtOne(all);
    sum+=t;
    if (t<least) least=t;
    if (t>most) most=t;
    n++;
  }
  "%-20s %3d times: %9.3f ms least, %9.3f middle, %9.3f most\n",name,n,least*1000,sum/n*1000,most*1000;
}

U0 DtLine(U8 *log,U8 *start)
{//The line of the loader's log that begins with START
  U8 *p=StrMatch(start,log),*st;
  I64 n=0;
  if (!p) {
    "No line \"%s\" in TOSLOAD.TXT\n",start;
    return;
  }
  while (p[n] && p[n]!='\n' && p[n]!='\r') n++;
  st=CAlloc(n+1);
  MemCpy(st,p,n);
  "%s\n",st;
  Free(st);
}

U0 DtModes()
{
  U8 path[64],*log;
  BootFilePath(path,'C',"TOSLOAD.TXT");
  log=BootRead(path);
  if (log) {
    DtLine(log,"GOP modes");
    DtLine(log,"Using ");
    Free(log);
  } else
    "No %s\n",path;
}

public U0 DrawTime()
{
  F64 t0=tS;
  if (!disp_drv || disp_drv!=&disp_fb || gr_boot[0] || Gs->num) {
    "DrawTime: only on the desktop of a UEFI start, on the first processor.\n";
    return;
  }
  dt_most=0;
  "Drawn %d by %d, screen %d by %d, %d dots a line, layout %d, at %X\n",GR_WIDTH,GR_HEIGHT,
	efi_fb->width,efi_fb->height,efi_fb->pitch,efi_fb->format,efi_fb->fb;
  DtRow("Nothing changed",FALSE);
  DtRow("Everything changed",TRUE);
  "Held up the others for %0.3f ms at most. A picture is due every %0.1f ms.\n",dt_most*1000,WINMGR_PERIOD*1000;
  DtModes;
  "DrawTime: done in %0.1f s\n",tS-t0;
}
