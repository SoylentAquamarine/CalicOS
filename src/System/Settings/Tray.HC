//Tray.HC - the small icons beside the clock. A part of the system adds its own with TrayAdd()
//when it is loaded. The rule (Steve, 30 Dec 2026): an icon is there only while the thing itself
//works on this computer and is switched on. The desktop (Desktop/Classic.HC) draws them.
//
//The functions there, pic, tip, wheel and panel_draw run in the window manager's task, 30 times a
//second: never wait or write a file in them. Set tray_save instead, then save() runs in the
//desktop's own task.

#define TRAY_MAX	8
#define TRAY_W		24	//One icon's room; the picture is 18 by 16

class CTrayIcon
{
  U8	*name;
  Bool	(*there)();
  U0	(*pic)(CDC *dc,I64 x,I64 y);
  U0	(*tip)(U8 *st);			//The line shown when the pointer rests on it, 63 letters
  U8	*title,*cmd;			//Double-click: the page in a window. May be NULL
  U0	(*wheel)(I64 n);		//May be NULL
  U0	(*save)();			//After a change. May be NULL
  I64	pw,ph;				//The panel a click opens. 0: none, a click opens the page
  U0	(*panel_draw)(CDC *dc,I64 x,I64 y);
  U0	(*panel_ms)(I64 x,I64 y,Bool first);	//The button is down in the panel, or was at first
};

CTrayIcon tray[TRAY_MAX];
I64 tray_num=0,tray_open=-1;	//Whose panel is open
Bool tray_save=FALSE;

public CTrayIcon *TrayAdd(U8 *name)
{//A cleared entry to fill in; "there" last. One with the same name is used again.
  I64 i=0;
  while (i<tray_num && StrCmp(tray[i].name,name)) i++;
  if (i==TRAY_MAX) return NULL;
  MemSet(&tray[i],0,sizeof(CTrayIcon));
  tray[i].name=name;
  if (i==tray_num) tray_num++;
  return &tray[i];
}

Bool TrayThere(I64 i)
{
  if (!(0<=i<tray_num) || !tray[i].there) return FALSE;
  return (*tray[i].there)();
}

I64 TrayWidth()
{
  I64 i,n=0;
  for (i=0;i<tray_num;i++)
    if (TrayThere(i)) n++;
  return n*TRAY_W;
}

I64 TrayLeft(I64 k,I64 right)
{//Where icon k starts when they end at right. The first added is nearest to the clock.
  I64 i;
  for (i=0;i<=k;i++)
    if (TrayThere(i)) right-=TRAY_W;
  return right;
}

I64 TrayAt(I64 x,I64 right)
{//Which icon is at x, or -1
  I64 i;
  for (i=0;i<tray_num;i++)
    if (TrayThere(i) && TrayLeft(i,right)<=x<TrayLeft(i,right)+TRAY_W) return i;
  return -1;
}
