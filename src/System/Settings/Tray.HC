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

//================================ Taskbar: which side of the screen

Bool bar_lock=FALSE;	//It can't be dragged
U8 *bar_sides[4]={"bottom","top","left","right"};

U0 BarUse()
{
  bar_lock=SetNum("taskbar_lock",0,0,1);
  WinAreaSet(SetNum("taskbar",0,0,3));
}

U0 BarPic(CDC *dc,I64 x,I64 y,I64)
{//A small screen with its taskbar
  IcwBox(dc,x+4,y+2,56,38,BLACK);
  IcwBox(dc,x+5,y+3,54,36,CYAN);
  switch (desk_side) {
    case 0: IcwBox(dc,x+5,y+32,54,7,LTGRAY); break;
    case 1: IcwBox(dc,x+5,y+3,54,7,LTGRAY); break;
    case 2: IcwBox(dc,x+5,y+3,12,36,LTGRAY); break;
    case 3: IcwBox(dc,x+47,y+3,12,36,LTGRAY); break;
  }
}

U0 BarStatus(U8 *st,I64)
{
  StrCpy(st,bar_sides[desk_side]);
}

U0 BarOpen(I64)
{
  CDoc *doc;
  I64 choice;
  U8 *st;
  do {
    st="no";
    if (bar_lock) st="yes";
    doc=SetMenu("Taskbar","Side of the screen  %s\nLocked in place     %s\n\n"
	  "Or drag an empty part of it to another side.\n",bar_sides[desk_side],st);
    DocPrint(doc,"$$MU,\"Bottom\",LE=1$$\n$$MU,\"Top\",LE=2$$\n$$MU,\"Left\",LE=3$$\n"
	  "$$MU,\"Right\",LE=4$$\n$$MU,\"Lock it, or not\",LE=5$$\n");
    choice=SetMenuRun(doc);
    if (1<=choice<=4) SetNumPut("taskbar",choice-1);
    if (choice==5) SetNumPut("taskbar_lock",!bar_lock);
    if (choice>0) BarUse;
  } while (choice>0);
}

BarUse;
SettingAdd("Taskbar","Which side of the screen, lock it",&BarPic,&BarOpen,&BarStatus);
