// Classic desktop for TempleOS 5.03. Run in a fresh terminal.
I64 cdPick=0;
Bool cdFramed=FALSE,cdPressed=FALSE;
Bool cdMenu=FALSE,cdShow=FALSE;
U8 *cdNames[7]={"Terminal","Files","Games","Music","Manual","System","Menu"};
U8 *cdInfo[7]={"Calico C command prompt","Browse local drives","Browse game sources","Open Calico Music","Read the welcome guide","View system resources","Personal Menu"};

Bool cdRead=FALSE;
I64 cdLine=0;

U0 CDBox(CDC *d,I64 x,I64 y,I64 w,I64 h,I64 c)
{
  d->color=c;
  GrRect(d,x,y,w,h);
}

I64 CDWidth(U8 *s)
{
  I64 w=0;
  while (*s) w+=cdAdvance[*s++-32+95];
  return w;
}

U8 cdShades[4]={15,7,8,0};
U0 CDLabel(CDC *d,I64 x,I64 y,U8 *s,I64 c,Bool bold=TRUE)
{
  I64 i,j,k,b,v;

  d->color=c;
  while (*s) {
    k=*s++-32+95*bold;
    for (j=0;j<20;j++) {
      b=cdRows[k*20+j];
      i=0;
      while (b) {
        v=b&3;
        if (!bold && c==BLACK && v) {
          d->color=cdShades[v];
          GrPlot(d,x+i-1,y+j-2);
        } else if (v>=2) GrPlot(d,x+i-1,y+j-2);
        b=b>>2;
        i++;
      }
    }
    x+=cdAdvance[k];
  }
}

U0 CDPanel(CDC *d,I64 x,I64 y,I64 w,I64 h,Bool down=FALSE)
{
  CDBox(d,x,y,w,h,BLACK+down*(WHITE-BLACK));
  CDBox(d,x,y,w-1,h-1,WHITE+down*(DKGRAY-WHITE));
  CDBox(d,x+1,y+1,w-2,h-2,DKGRAY+down*(LTGRAY-DKGRAY));
  CDBox(d,x+2,y+2,w-4,h-4,LTGRAY);
}

U0 CDIcon(CDC *d,I64 x,I64 y,I64 n)
{
  I64 i;
  switch (n) {
    case 0:
      CDPanel(d,x,y,36,26);
      CDBox(d,x+4,y+4,28,18,BLACK);
      d->color=LTGREEN;
      GrPrint(d,x+7,y+8,">_");
      CDBox(d,x+10,y+26,16,4,DKGRAY);
      CDBox(d,x+5,y+30,26,2,WHITE);
      break;
    case 1:
      CDBox(d,x,y+3,16,8,BROWN);
      CDBox(d,x,y+8,36,23,BLACK);
      CDBox(d,x+1,y+8,34,21,YELLOW);
      CDBox(d,x+3,y+11,30,13,WHITE);
      CDBox(d,x+1,y+15,34,14,BROWN);
      CDBox(d,x+1,y+16,33,12,YELLOW);
      break;
    case 2:
      CDPanel(d,x,y+5,36,24);
      CDBox(d,x+4,y+15,13,5,BLACK);
      CDBox(d,x+8,y+11,5,13,BLACK);
      CDBox(d,x+20,y+17,5,5,BLUE);
      CDBox(d,x+27,y+12,5,5,RED);
      break;
    case 3:
      CDBox(d,x+10,y+2,22,6,BLACK);
      for (i=0;i<2;i++) {
        CDBox(d,x+10+i*18,y+4,4,24,BLACK);
        CDBox(d,x+2+i*18,y+24,12,7,BLACK);
        CDBox(d,x+3+i*18,y+24,8,4,LTCYAN);
      }
      break;
    case 4:
      CDBox(d,x+5,y,26,33,BLACK);
      CDBox(d,x+6,y+1,23,30,WHITE);
      CDBox(d,x+6,y+1,4,30,BLUE);
      for (i=0;i<4;i++) CDBox(d,x+13,y+6+i*5,13,2,DKGRAY);
      break;
    case 6:
      CDPanel(d,x,y,36,32);
      CDBox(d,x+3,y+3,30,6,BLUE);
      for (i=0;i<3;i++) {
        CDBox(d,x+5,y+12+i*6,4,4,CYAN);
        CDBox(d,x+12,y+13+i*6,18,2,BLACK);
      }
      break;
    case 7:
    case 8:
      CDPanel(d,x+2,y,32,26);
      CDBox(d,x+6,y+4,24,18,BLACK);
      if (n==7) CDBox(d,x+7,y+5,22,16,CYAN);
      else CDBox(d,x+15,y+9,6,8,LTRED);
      CDBox(d,x+12,y+26,12,3,DKGRAY);
      CDBox(d,x+7,y+29,22,3,LTGRAY);
      break;
    case 5:
      CDPanel(d,x,y,36,32);
      for (i=0;i<3;i++) {
        CDBox(d,x+5,y+7+i*8,26,2,BLACK);
        CDPanel(d,x+7+i*8,y+4+i*8,7,8);
      }
      break;
  }
}

// Five-pixel corner profile, drawn without a mask.
U0 CDRound(CDC *d,I64 x,I64 y,I64 w,I64 h,I64 c)
{
  CDBox(d,x+4,y,w-8,h,c);
  CDBox(d,x+2,y+1,w-4,h-2,c);
  CDBox(d,x+1,y+2,w-2,h-4,c);
  CDBox(d,x,y+4,w,h-8,c);
}

// Taskbar, Windows 95 size (docs/WINDOW-STYLE.md): a 30-pixel bar, 24-pixel buttons 3 from
// its edges. Everything below uses these, never numbers of its own.
#define CD_TBH	30
#define CD_TB	(GR_HEIGHT-CD_TBH)
#define CD_TBB	(CD_TB+3)		//Top of the buttons
#define CD_SBX	3			//Start button
#define CD_SBW	82
#define CD_TTX	(CD_SBX+CD_SBW+6)	//Task button
#define CD_TTW	176

//The Start button's cat: a calico head from branding/calico-cats.png, k black, o brown, w white.
U8 *cdCat[17]={
  ".k................k.",
  ".kk..............kk.",
  ".kok............kkk.",
  ".kook..........kkkk.",
  ".kowok........kkwkk.",
  ".kowwokkkkkkkkkwwkk.",
  "kooooowwwwwwwwkkkkkk",
  "koooowwwwwwwwwwkkkkk",
  "kooowkkwwwwwwkkwkkkk",
  "koowwkkwwwwwwkkwwkkk",
  "kwwwwwwwwwwwwwwwwwwk",
  "kwwwwwwwwoowwwwwwwwk",
  "kwwwwwwwwkkwwwwwwwwk",
  ".kwwwwwwkwwkwwwwwwk.",
  "..kwwwwwwwwwwwwwwk..",
  "...kkwwwwwwwwwwkk...",
  ".....kkkkkkkkkk....."};

U0 CDCat(CDC *d,I64 x,I64 y)
{
  I64 i,j;
  U8 c;
  for (j=0;j<17;j++)
    for (i=0;i<20;i++) {
      c=cdCat[j][i];
      if (c!='.') {
	if (c=='k') d->color=BLACK;
	else if (c=='o') d->color=BROWN;
	else d->color=WHITE;
	GrPlot(d,x+i,y+j);
      }
    }
}

U0 CDRPanel(CDC *d,I64 x,I64 y,I64 w,I64 h,Bool down=FALSE)
{//CDPanel with the slightly rounded corners of CDRound: the Start button.
  if (down) {
    CDRound(d,x,y,w,h,WHITE);
    CDRound(d,x,y,w-1,h-1,BLACK);
    CDRound(d,x+1,y+1,w-2,h-2,LTGRAY);
    CDRound(d,x+1,y+1,w-3,h-3,DKGRAY);
    CDRound(d,x+2,y+2,w-4,h-4,LTGRAY);
  } else {
    CDRound(d,x,y,w,h,BLACK);
    CDRound(d,x,y,w-1,h-1,WHITE);
    CDRound(d,x+1,y+1,w-2,h-2,DKGRAY);
    CDRound(d,x+1,y+1,w-3,h-3,LTGRAY);
  }
}

U8 cdClockTxt[16];
U8 *CDClockStr()
{//12-hour time without seconds, as Windows 95 showed it: "1:06 AM". Midnight is 12 AM.
  CDateStruct ds;
  I64 h;
  U8 *ap="AM";
  Date2Struct(&ds,Now);
  h=ds.hour;
  if (h>=12) ap="PM";
  h%=12;
  if (!h) h=12;
  StrPrint(cdClockTxt,"%d:%02d %s",h,ds.min,ap);
  return cdClockTxt;
}

//Taskbar buttons, one for each window with the standard frame (kernel/WinFrame.HC), shown or
//minimised. A click shows the window again and puts it in front.
#define CD_TB_N	3
#define CD_TBX	(CD_TTX+CD_TTW+6)
#define CD_TBW	88
CTask *cdTasks[CD_TB_N];

U0 CDTaskBtns(CDC *d)
{
  I64 j=0,n;
  CTask *task=sys_winmgr_task->next_task;
  U8 buf[16];
  MemSet(cdTasks,0,sizeof(cdTasks));
  while (task!=sys_winmgr_task && j<CD_TB_N) {
    if (TaskValidate(task) && task!=Fs && task!=adam_task && !Bt(&task->display_flags,DISPLAYf_NO_BORDER) &&
	  (Bt(&task->display_flags,DISPLAYf_SHOW) || WinFrameMinimised(task)))
      cdTasks[j++]=task;
    task=task->next_task;
  }
  for (j=0;j<CD_TB_N;j++)
    if (task=cdTasks[j]) {
      CDPanel(d,CD_TBX+j*(CD_TBW+4),CD_TBB,CD_TBW,24,task==sys_focus_task);
      n=0;
      while (n<10 && task->task_title[n]) {
	buf[n]=task->task_title[n];
	n++;
      }
      buf[n]=0;
      CDLabel(d,CD_TBX+j*(CD_TBW+4)+6,CD_TBB+4,buf,BLACK,FALSE);
    }
}

U0 CDClock(CDC *d)
{//The clock box, as wide as "12:59 PM" needs, at the right of the taskbar. Local time:
//the clock is set in the time zone chosen in Settings (NetTime.HC).
  I64 w=CDWidth("12:59 PM")+16,x=GR_WIDTH-CD_SBX-w;
  U8 *t=CDClockStr();
  CDPanel(d,x,CD_TBB,w,24,TRUE);
  CDLabel(d,x+w-8-CDWidth(t),CD_TBB+4,t,BLACK);
}

Bool pmOpen=FALSE;
I64 pmTab=0,pmItem=0;
U8 *pmTabs[4]={"Essentials","Explore","Games","Code"};
U8 *pmTitle[24]={
  "Welcome","Help index","Demo index","Applications","Home files","Original menu",
  "Graphics","Sound","Documents","Lectures","Games folder","Examples",
  "Titanium","Black Diamond","Flap Bat","Varoom","Flat Tops","Bomber Golf",
  "Kernel","Compiler","Adam","Assembly","Multicore","Startup file"};
U8 *pmSub[24]={
  "Read the guide","Look up commands","Browse examples","Installed programs","Your workspace","Classic Ctrl+M view",
  "Drawing & animation","Music & effects","DolDoc samples","Programming lessons","All game sources","Browse all demos",
  "Take flight","Mountain slopes","Dodge obstacles","Motor racing","Naval strategy","Aerial challenge",
  "System internals","Calico C toolchain","Desktop services","Low-level demos","Parallel examples","View StartOS.HC"};
U8 *pmPath[24]={
  "Welcome","HelpIndex","DemoIndex","::/Programs","~","",
  "::/Programs/Examples/Graphics","::/Programs/Examples/Snd","::/Programs/Examples/DolDoc","::/Programs/Examples/Lectures","::/Games","::/Programs/Examples",
  "Games/Titanium/Run","Games/BlackDiamond","Games/FlapBat",
  "Games/Varoom","Games/FlatTops","Games/BomberGolf",
  "::/System/Kernel","::/System/Compiler","::/System/Adam","::/Programs/Examples/Asm","::/Programs/Examples/MultiCore","::/StartOS.HC"};
U8 pmIcon[24]={4,4,4,1,1,6,1,3,4,4,2,1,2,2,2,2,2,2,1,1,1,0,0,4};

U0 PMDraw(CDC *d)
{
  I64 i,x,y,k,c;
  for (i=0;i<4;i++) {
    x=140+116*i;
    if (pmTab==i) {
      CDRound(d,x,84,112,30,BLUE);
      c=WHITE;
    } else c=BLACK;
    CDLabel(d,x+56-CDWidth(pmTabs[i])/2,91,pmTabs[i],c);
  }
  CDBox(d,142,121,460,1,LTGRAY);
  for (i=0;i<6;i++) {
    k=pmTab*6+i;
    x=141+i%2*234;
    y=132+i/2*81;
    CDRound(d,x,y,226,73,LTGRAY);
    CDRound(d,x+1,y+1,224,71,WHITE);
    CDIcon(d,x+10,y+20,pmIcon[k]);
    if (pmItem==i) {
      CDRound(d,x+52,y+9,166,26,BLUE);
      c=WHITE;
    } else c=BLACK;
    CDLabel(d,x+58,y+14,pmTitle[k],c);
    CDLabel(d,x+58,y+41,pmSub[k],BLACK,FALSE);
  }
  CDLabel(d,142,384,"Tab: category     Arrows: select     Enter: open     Esc: back",BLACK,FALSE);
}

U0 CDErr(U8 *what)
{//Something the desktop started failed: say so in the system log (Start > System > Messages),
//not on the desktop.
  SysLog("Desktop: %s failed, error %c at %P\n",what,Fs->except_ch,Fs->except_callers[0]);
  Fs->catch_except=TRUE;
}

U8 *cdTitle=NULL;
I64 cdWinN=0;

U0 CDOpen(U8 *cmd,U8 *title=NULL)
{//Start cmd in a standard window of its own (a new task): the desktop doesn't wait for it,
//so the rest of the desktop stays usable. The window has a border, so it gets the standard
//frame, and scroll bars; it closes when cmd ends.
  I64 k=cdWinN++%5*2;
  if (!title) title=cdTitle;
  if (!title) title=cdNames[cdPick];
  try
    User("WinBorder(ON);WinHorz(%d,%d);WinVert(%d,%d);Fs->title_src=TTS_LOCKED_CONST;"
	  "StrCpy(Fs->task_title,\"%s\");DocClear;%s;Exit;\n",
	  15+k,73+k,8+k,44+k,title,cmd);
  catch
    CDErr(cmd);
}

U0 PMRun()
{
  I64 k=pmTab*6+pmItem;
  U8 *p=pmPath[k];
  CTask *t;
  U8 *c;
  if (k==5) {
    t=User;
    TaskMsg(t,0,MSG_KEY_DOWN,CH_CTRLM,0x43200000432,0);
  } else if (pmTab==2) {
    try
      User("#include \"::/%s\";Exit;\n",p);
    catch
      CDErr(p);
  } else {
    if (k<3)
      c=MStrPrint("Type(\"::/System/Help/%s.DD\");DocTop;View",p);
    else if (k==23)
      c=StrNew("Type(\"::/StartOS.HC\");DocTop;View");
    else
      c=MStrPrint("Cd(\"%s\");FileMgr",p);
    CDOpen(c,pmTitle[k]);
    Free(c);
  }
}

U0 PMInput(I64 msg,I64 x,I64 y)
{
  if (msg==MSG_KEY_DOWN) {
    if (x==CH_ESC || x==CH_SHIFT_ESC) pmOpen=FALSE;
    if (x=='\t') {
      pmTab=(pmTab+1)%4;
      pmItem=0;
    }
    if (y.u8[0]==SC_CURSOR_UP) pmItem=(pmItem+4)%6;
    if (y.u8[0]==SC_CURSOR_DOWN) pmItem=(pmItem+2)%6;
    if (y.u8[0]==SC_CURSOR_LEFT) pmItem=(pmItem+5)%6;
    if (y.u8[0]==SC_CURSOR_RIGHT) pmItem=(pmItem+1)%6;
    if (x=='\n' || x==13) PMRun;
  } else if (591<=x<614 && 46<=y<67) pmOpen=FALSE;
  else if (140<=x<604 && 84<=y<114) {
    pmTab=(x-140)/116;
    pmItem=0;
  } else if (141<=x<601 && 132<=y<367 &&
             (x-141)%234<226 && (y-132)%81<73) {
    pmItem=(y-132)/81*2+(x-141)/234;
    PMRun;
  }
}

//The taskbar sits at the bottom of the screen, whatever its size (video step 3).
//The windows keep their 640x480 places until the desktop step (docs/VIDEO.md, step 8).


//================ Start menu, laid out like Windows 95's: a banner down the left, big icons,
//submenus that open to the right, and Shut Down at the bottom.
#define SM_W	206
#define SM_ROW	40
#define SM_N	7
#define SM_H	(SM_N*SM_ROW+8+6)
#define SM_SROW	26
#define SM_SW	232
U8 *smNames[SM_N]={"Programs","Development","Control Panel","System","Help","Terminal",
  "Shut Down..."};
U8 smIcons[SM_N]={1,6,5,7,4,0,8};
U8 *smProg[6]={"Terminal","Files","Games","Music","Welcome guide","CalicOS Tools window"};
U8 *smProgCmd[6]={"!user","FileMgr;","Cd(\"::/Games\");FileMgr;",
  "#include \"::/Programs/CalicoMusic/Run\";","!read","!tools"};
U8 *smDev[8]={"Kernel source","Compiler source","Adam source","Demos","Assembly demos",
  "Multicore demos","Startup file","Personal Menu"};
U8 *smDevCmd[8]={"Cd(\"::/System/Kernel\");FileMgr;","Cd(\"::/System/Compiler\");FileMgr;",
  "Cd(\"::/System/Adam\");FileMgr;","Cd(\"::/Programs/Examples\");FileMgr;","Cd(\"::/Programs/Examples/Asm\");FileMgr;",
  "Cd(\"::/Programs/Examples/MultiCore\");FileMgr;","Type(\"::/StartOS.HC\");DocTop;View;","!pm"};
U8 *smSys[6]={"Task manager","Messages","Processors and drives","Memory","USB devices","Start-up log"};
U8 *smSysCmd[6]={"TaskMgr;","U8 *m=SysLogTxt;PutS(m);Free(m);DocTop;View;","CPURep;DrvRep;PressAKey;",
  "MemRep;PressAKey;","UsbRep;PressAKey;","Type(\"::/Logs/BootLog.TXT\");DocTop;View;"};
I64 smHi=-1,smSub=-1,smSubHi=-1,smMx=-1,smMy=-1;
Bool cdShut=FALSE,cdOff=FALSE,cdQuit=FALSE;
I64 sdSel=0;

I64 SMTop() {return CD_TB-SM_H;}
I64 SMItemY(I64 i) {return SMTop+3+i*SM_ROW+(i==SM_N-1)*8;}
I64 SMCount(I64 m)
{
  switch (m) {
    case 0: return 6;
    case 1: return 8;
    case 2: return set_icon_num+1;
    case 3: return 6;
  }
  return 0;
}
U8 *SMName(I64 m,I64 i)
{
  switch (m) {
    case 0: return smProg[i];
    case 1: return smDev[i];
    case 2: if (!i) return "All settings"; return set_icons[i-1].name;
    case 3: return smSys[i];
  }
  return "";
}
I64 SMSubY()
{
  I64 y=SMItemY(smSub)-3,h=SMCount(smSub)*SM_SROW+6;
  if (y+h>CD_TB) y=CD_TB-h;
  if (y<0) y=0;
  return y;
}
I64 SMAt(I64 x,I64 y,I64 *_sub)
{//Top item under (x,y), or with *_sub set, a submenu item. -1 if none.
  I64 i,sy;
  *_sub=-1;
  if (smSub>=0) {
    sy=SMSubY;
    if (SM_W-1<=x<SM_W-1+SM_SW && sy+3<=y<sy+3+SMCount(smSub)*SM_SROW) {
      *_sub=(y-sy-3)/SM_SROW;
      return smSub;
    }
  }
  if (2<=x<2+SM_W)
    for (i=0;i<SM_N;i++)
      if (SMItemY(i)<=y<SMItemY(i)+SM_ROW)
	return i;
  return -1;
}

U0 SMArrow(CDC *d,I64 x,I64 y,I64 c)
{
  I64 k;
  for (k=0;k<4;k++) CDBox(d,x+k,y+k,1,7-2*k,c);
}

U0 SMDraw(CDC *d)
{
  I64 i,j,y,t=SMTop,n,c,sub;
  U8 *banner="CalicOS";
  if (ms.pos.x!=smMx || ms.pos.y!=smMy) {	//Hovering opens a submenu, as in Windows 95
    smMx=ms.pos.x; smMy=ms.pos.y;
    i=SMAt(smMx,smMy,&sub);
    if (sub>=0)
      smSubHi=sub;
    else if (i>=0) {
      smHi=i;
      if (i<4) {
	if (smSub!=i) {smSub=i; smSubHi=-1;}
      } else
	smSub=-1;
    }
  }
  CDPanel(d,2,t,SM_W,SM_H);
  CDBox(d,5,t+3,24,SM_H-6,DKGRAY);
  d->color=WHITE;
  n=StrLen(banner);
  for (j=0;j<n;j++)
    GrPrint(d,13,t+SM_H-14-(n-1-j)*11,"%c",banner[j]);
  for (i=0;i<SM_N;i++) {
    y=SMItemY(i);
    c=BLACK;
    if (i==smHi) {CDBox(d,31,y,SM_W-32,SM_ROW,BLUE); c=WHITE;}
    CDIcon(d,36,y+4,smIcons[i]);
    CDLabel(d,80,y+12,smNames[i],c,FALSE);
    if (i<4) SMArrow(d,SM_W-14,y+16,c);
  }
  CDBox(d,32,SMItemY(SM_N-1)-5,SM_W-34,1,DKGRAY);
  CDBox(d,32,SMItemY(SM_N-1)-4,SM_W-34,1,WHITE);
  if (smSub>=0) {
    y=SMSubY; n=SMCount(smSub);
    CDPanel(d,SM_W-1,y,SM_SW,n*SM_SROW+6);
    for (j=0;j<n;j++) {
      c=BLACK;
      if (j==smSubHi) {CDBox(d,SM_W+2,y+3+j*SM_SROW,SM_SW-6,SM_SROW,BLUE); c=WHITE;}
      CDLabel(d,SM_W+14,y+8+j*SM_SROW,SMName(smSub,j),c,FALSE);
    }
  }
}

U8 *sdOpt[3]={"Shut down the computer","Restart the computer",
  "Close the desktop and use the terminal"};
U0 SDDraw(CDC *d)
{//"Shut Down CalicOS", as in Windows 95
  I64 i,x=(GR_WIDTH-380)/2,y=(CD_TB-210)/2;
  CDPanel(d,x,y,380,210);
  CDBox(d,x+3,y+3,374,22,BLUE);
  CDLabel(d,x+9,y+6,"Shut Down CalicOS",WHITE);
  CDIcon(d,x+16,y+40,8);
  CDLabel(d,x+66,y+40,"Are you sure you want to:",BLACK,FALSE);
  for (i=0;i<3;i++) {
    CDBox(d,x+66,y+72+i*26,13,13,DKGRAY);
    CDBox(d,x+67,y+73+i*26,11,11,WHITE);
    if (i==sdSel) CDBox(d,x+70,y+76+i*26,5,5,BLACK);
    CDLabel(d,x+88,y+69+i*26,sdOpt[i],BLACK,FALSE);
  }
  CDPanel(d,x+104,y+166,80,28);
  CDLabel(d,x+132,y+172,"Yes",BLACK,FALSE);
  CDPanel(d,x+196,y+166,80,28);
  CDLabel(d,x+227,y+172,"No",BLACK,FALSE);
}

Bool cdOldLb=FALSE;

U0 CDClickThrough(CTask *task)
{//While another window has the focus, the window manager sends clicks only to it. A click on
//a part of the desktop that no window covers (icons, Start, taskbar) is passed to the desktop
//here, so the desktop stays usable with windows open. (Called 30 times a second.)
  I64 cx=ms.pos.x/FONT_WIDTH,cy=ms.pos.y/FONT_HEIGHT;
  if (cdOldLb && !ms.lb && sys_focus_task!=task &&
	0<=cx<TEXT_COLS && 0<=cy<TEXT_ROWS &&
	gr.win_z_buf[cy*TEXT_COLS+cx]==task->win_z_num)
    TaskMsg(task,0,MSG_MS_L_UP,ms.pos.x,ms.pos.y,0);
  cdOldLb=ms.lb;
}

U0 CDDraw(CTask *task,CDC *d)
{
  I64 i,y;
  CDClickThrough(task);
  if (cdOff) {
    CDBox(d,0,0,GR_WIDTH,GR_HEIGHT,BLACK);
    CDLabel(d,(GR_WIDTH-CDWidth("It's now safe to turn off"))/2,GR_HEIGHT/2-24,
	  "It's now safe to turn off",BROWN);
    CDLabel(d,(GR_WIDTH-CDWidth("your computer."))/2,GR_HEIGHT/2+4,"your computer.",BROWN);
    return;
  }
  CDBox(d,0,0,GR_WIDTH,GR_HEIGHT,CYAN);
  for (i=0;i<7;i++) {
    y=5+60*i;
    CDIcon(d,40,y,i);
    if (i==cdPick) CDBox(d,4,y+36,108,20,BLUE);
    CDLabel(d,59-CDWidth(cdNames[i])/2,y+40,cdNames[i],BLACK);
    CDLabel(d,58-CDWidth(cdNames[i])/2,y+39,cdNames[i],WHITE);
  }
  if (cdFramed || cdRead || pmOpen) {
    CDRound(d,124,42,504,367,BLACK);
    CDRound(d,120,38,504,367,WHITE);
    CDRound(d,122,40,502,365,DKGRAY);
    CDRound(d,122,40,500,363,LTGRAY);
    CDRound(d,125,43,494,27,BLUE);
    if (pmOpen && cdFramed) CDLabel(d,136,49,pmTitle[pmTab*6+pmItem],WHITE);
    else if (pmOpen) CDLabel(d,136,49,"Personal Menu",WHITE);
    else if (cdTitle) CDLabel(d,136,49,cdTitle,WHITE);
    else CDLabel(d,136,49,cdNames[cdPick],WHITE);
    CDPanel(d,591,46,23,21,cdPressed);
    CDLabel(d,597,49,"X",BLACK);
    CDPanel(d,130,74,484,308,TRUE);
    CDBox(d,132,76,480,304,WHITE);
    if (pmOpen && !cdFramed) PMDraw(d);
    else if (cdRead) {
      CDLabel(d,145,85,"Welcome to CalicOS",BLUE);
      CDBox(d,145,106,452,1,LTGRAY);
      for (i=0;i<12 && i+cdLine<CD_LINES;i++)
        CDLabel(d,145,113+i*22,cdLines[cdLine+i],BLACK,FALSE);
      d->color=BLACK;
      GrPrint(d,136,389,"Arrows: scroll   Enter: original   Esc: close");
    } else {
    d->color=BLACK;
    if (pmOpen) GrPrint(d,136,389,"Personal Menu  /  %s",pmTabs[pmTab]);
    else if (cdTitle) GrPrint(d,136,389,"CalicOS  /  %s",cdTitle);
    else GrPrint(d,136,389,"CalicOS  /  %s",cdInfo[cdPick]);
    GrPrint(d,520,389,"Esc: close");
    }
    if (cdFramed && ms.lb)
      cdPressed=591<=ms.pos.x<614 && 46<=ms.pos.y<67;
    else if (cdPressed) {
      cdPressed=FALSE;
      if (591<=ms.pos.x<614 && 46<=ms.pos.y<67 && TaskValidate(task->popup_task))
        TaskMsg(task->popup_task,0,MSG_KEY_DOWN,CH_ESC,0,0);
    }
  } else if (cdShow) {
    CDRound(d,168,85,418,262,BLACK);
    CDRound(d,164,81,418,262,DKGRAY);
    CDRound(d,164,81,416,260,WHITE);
    CDRound(d,166,83,414,258,LTGRAY);
    CDRound(d,168,85,410,24,BLUE);
    CDLabel(d,176,90,"CalicOS Tools",WHITE);
    CDPanel(d,551,87,23,20);
    CDBox(d,556,101,12,2,BLACK);
    CDPanel(d,174,119,398,186,TRUE);
    CDBox(d,176,121,394,182,WHITE);
    for (i=0;i<6;i++) {
      y=122+i*30;
      if (i==cdPick) CDBox(d,177,y,392,29,BLUE);
      CDLabel(d,186,y+7,cdNames[i],(i==cdPick)*WHITE);
      d->color=(i==cdPick)*WHITE;
      CDLabel(d,304,y+7,cdInfo[i],(i==cdPick)*WHITE,FALSE);
    }
    d->color=BLACK;
    GrPrint(d,180,320,"Enter: open    Space: Start    Esc: close");
  }
  // The taskbar: Start, the task button and the clock share a 24px face in the 30px bar.
  CDPanel(d,0,CD_TB,GR_WIDTH,CD_TBH);
  CDBox(d,0,CD_TB+1,GR_WIDTH,1,WHITE);
  CDRPanel(d,CD_SBX,CD_TBB,CD_SBW,24,cdMenu);
  CDCat(d,CD_SBX+7,CD_TBB+4);
  CDLabel(d,CD_SBX+31,CD_TBB+4,"Start",BLACK);
  CDPanel(d,CD_TTX,CD_TBB,CD_TTW,24,cdShow);
  CDLabel(d,CD_TTX+10,CD_TBB+4,"CalicOS Tools",BLACK);
  CDTaskBtns(d);
  CDClock(d);
  if (cdMenu) SMDraw(d);
  if (cdShut) SDDraw(d);
}

U0 CDTerm()
{//A terminal in a standard window that leaves the desktop icons free, titled Terminal.
  I64 k=cdWinN++%5*2;
  try
    User("WinBorder(ON);WinHorz(%d,%d);WinVert(%d,%d);Fs->title_src=TTS_LOCKED_CONST;"
	  "StrCpy(Fs->task_title,\"Terminal\");DocClear;Type(\"::/System/Help/Start.DD\");Dir;\n",15+k,71+k,6+k,46+k);
  catch
    CDErr("Terminal");
}

U0 CDLaunch()
{
  cdMenu=FALSE;
  switch (cdPick) {
    case 6: pmOpen=TRUE; break;
    case 0: CDTerm; break;
    case 1: CDOpen("FileMgr;"); break;
    case 2: CDOpen("Cd(\"::/Games\");FileMgr;"); break;
    case 3: CDOpen("#include \"::/Programs/CalicoMusic/Run\";"); break;
    case 4: cdLine=0; cdRead=TRUE; break;
    case 5: CDOpen("CPURep;DrvRep;PressAKey;"); break;
  }
}

U0 CDOpenT(U8 *title,U8 *cmd)
{
  cdTitle=title;
  CDOpen(cmd);
  cdTitle=NULL;
}

U0 SMRun(I64 m,I64 i)
{//Start menu: top item m (0-3 have submenus, then item i), else top item m alone.
  U8 *cmd,*t;
  cdMenu=FALSE; smSub=-1; smSubHi=-1;
  if (m==2) {
    if (!i)
      CDOpenT("Control Panel","Settings;");
    else {
      t=MStrPrint("(*set_icons[%d].open)(set_icons[%d].data);",i-1,i-1);
      CDOpenT(set_icons[i-1].name,t);
      Free(t);
    }
    return;
  }
  switch (m) {
    case 0: cmd=smProgCmd[i]; t=smProg[i]; break;
    case 1: cmd=smDevCmd[i]; t=smDev[i]; break;
    case 3: cmd=smSysCmd[i]; t=smSys[i]; break;
    case 4: CDOpenT("Help","Guide;"); return;
    case 5: CDTerm; return;
    case 6: cdShut=TRUE; sdSel=0; return;
    default: return;
  }
  if (!StrCmp(cmd,"!user")) CDTerm;
  else if (!StrCmp(cmd,"!read")) {cdLine=0; cdRead=TRUE;}
  else if (!StrCmp(cmd,"!tools")) cdShow=TRUE;
  else if (!StrCmp(cmd,"!pm")) pmOpen=TRUE;
  else CDOpenT(t,cmd);
}

U0 SDDo()
{
  cdShut=FALSE;
  switch (sdSel) {
    case 0: cdOff=TRUE; gr.fp_draw_ms=NULL; break;
    case 1: Reboot; break;
    case 2: cdQuit=TRUE; break;
  }
}

U0 SDInput(I64 msg,I64 x,I64 y)
{
  I64 x0=(GR_WIDTH-380)/2,y0=(CD_TB-210)/2;
  if (msg==MSG_KEY_DOWN) {
    if (x==CH_ESC || x==CH_SHIFT_ESC) cdShut=FALSE;
    else if (x=='\n' || x==13) SDDo;
    else if (y.u8[0]==SC_CURSOR_UP) sdSel=(sdSel+2)%3;
    else if (y.u8[0]==SC_CURSOR_DOWN) sdSel=(sdSel+1)%3;
  } else {
    if (x0+60<=x<x0+370 && y0+68<=y<y0+146) sdSel=(y-y0-68)/26;
    else if (x0+104<=x<x0+184 && y0+166<=y<y0+194) SDDo;
    else if (x0+196<=x<x0+276 && y0+166<=y<y0+194) cdShut=FALSE;
  }
}

U0 SMInput(I64 msg,I64 x,I64 y)
{
  I64 i,sub,n;
  if (msg==MSG_KEY_DOWN) {
    if (x==CH_ESC || x==CH_SHIFT_ESC || x==CH_SPACE) {
      if (smSubHi>=0 && x!=CH_SPACE) {smSubHi=-1; smSub=-1;}
      else cdMenu=FALSE;
    } else if (x=='\n' || x==13) {
      if (smSub>=0 && smSubHi>=0) SMRun(smSub,smSubHi);
      else if (0<=smHi<4) {smSub=smHi; smSubHi=0;}
      else if (smHi>=4) SMRun(smHi,0);
    } else if (y.u8[0]==SC_CURSOR_RIGHT) {
      if (0<=smHi<4) {smSub=smHi; smSubHi=0;}
    } else if (y.u8[0]==SC_CURSOR_LEFT) {
      smSubHi=-1; smSub=-1;
    } else if (y.u8[0]==SC_CURSOR_UP || y.u8[0]==SC_CURSOR_DOWN) {
      if (smSub>=0 && smSubHi>=0) {
	n=SMCount(smSub);
	if (y.u8[0]==SC_CURSOR_UP) smSubHi=(smSubHi+n-1)%n;
	else smSubHi=(smSubHi+1)%n;
      } else {
	if (smHi<0) smHi=0;
	else if (y.u8[0]==SC_CURSOR_UP) smHi=(smHi+SM_N-1)%SM_N;
	else smHi=(smHi+1)%SM_N;
	smSub=-1;
      }
    }
    return;
  }
  i=SMAt(x,y,&sub);
  if (sub>=0) SMRun(i,sub);
  else if (0<=i<4) {smHi=i; smSub=i;}
  else if (i>=4) SMRun(i,0);
  else {cdMenu=FALSE; smSub=-1;}
}

U0 ClassicDesk()
{
  I64 x,y,msg,n,i;
  F64 last=-1;
  SettingsPush;
  AutoComplete;
  WinBorder;
  WinMax;
  WinVert(0,TEXT_ROWS-1);
  DocCursor;
  DocClear;
  Fs->win_inhibit=WIG_TASK_DFT-WIF_SELF_FOCUS-WIF_SELF_BORDER;
  Fs->draw_it=&CDDraw;
  try {
    while (TRUE) {
      msg=GetMsg(&x,&y,1<<MSG_KEY_DOWN+1<<MSG_MS_L_UP);
      if (cdOff) {
      } else if (cdShut) SDInput(msg,x,y);
      else if (cdMenu && (msg==MSG_KEY_DOWN || y<CD_TB)) SMInput(msg,x,y);
      else if (pmOpen) PMInput(msg,x,y);
      else if (cdRead) {
        if (msg==MSG_KEY_DOWN) {
          if (x==CH_ESC || x==CH_SHIFT_ESC) cdRead=FALSE;
          if (y.u8[0]==SC_CURSOR_DOWN && cdLine+12<CD_LINES) cdLine++;
          if (y.u8[0]==SC_CURSOR_UP && cdLine>0) cdLine--;
          if (x=='\n' || x==13) {
            cdRead=FALSE;
            CDOpen("Type(\"::/System/Help/Welcome.DD\");DocTop;View;");
            cdRead=TRUE;
          }
        } else if (591<=x<614 && 46<=y<67) cdRead=FALSE;
      } else if (msg==MSG_KEY_DOWN) {
        if (x==CH_ESC || x==CH_SHIFT_ESC) {//Esc closes what's open, never the desktop:
          if (cdMenu) cdMenu=FALSE;	//leave it with Start > Shut Down
          else cdShow=FALSE;
        }
        if (x==CH_CTRLM) {cdPick=6; CDLaunch;}
        if (x==CH_SPACE) {cdMenu=TRUE; smHi=-1; smSub=-1; smSubHi=-1;}
        if (x=='\n' || x==13) CDLaunch;
        if (y.u8[0]==SC_CURSOR_UP) cdPick=(cdPick+6)%7;
        if (y.u8[0]==SC_CURSOR_DOWN) cdPick=(cdPick+1)%7;
      } else if (y>=CD_TB) {
        if (x<CD_SBX+CD_SBW) {
	  cdMenu=!cdMenu; smHi=-1; smSub=-1; smSubHi=-1; smMx=ms.pos.x; smMy=ms.pos.y;
	}
        else {
          cdMenu=FALSE;
          if (CD_TTX<=x<CD_TTX+CD_TTW) cdShow=!cdShow;
          for (i=0;i<CD_TB_N;i++)
            if (CD_TBX+i*(CD_TBW+4)<=x<CD_TBX+i*(CD_TBW+4)+CD_TBW && cdTasks[i])
              WinFrameRestore(cdTasks[i]);
        }
      } else if (cdShow && 551<=x<574 && 87<=y<107)
        cdShow=FALSE;
      else if (cdShow && 177<=x<569 && 122<=y<302) {
        cdPick=(y-122)/30;
        CDLaunch;
      } else if (x<112 && 5<=y<425) {
        n=(y-5)/60;
        if (cdPick==n && tS-last<0.5) CDLaunch;
        cdPick=n;
        last=tS;
      }
      if (cdQuit) break;
    }
  } catch
    CDErr("the desktop");
  Fs->draw_it=NULL;
  SettingsPop;
}
ClassicDesk;

