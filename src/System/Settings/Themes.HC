#help_index "Settings"
//Themes.HC - Settings > Themes: the colors of the whole system (docs/THEMES.md).
//
//A theme is a name, 22 colors and a pattern, in a text file that is read and never run: Themes.TXT beside
//this file has those of Windows 3.1, ::/etc/Themes.TXT your own, ::/etc/Theme.TXT the one in use.
//A color that is missing or makes no sense is CalicOS's own.

#define TH_OWN_FILE	"::/etc/Themes.TXT"
#define TH_USE_FILE	"::/etc/Theme.TXT"
#define TH_MAX		80
#define TH_NAME		24

U8 *th_file=NULL;	//Themes.TXT, In the folder of the system that runs
U8 *th_keys[TH_NUM]={"desktop","workspace","window","window_text","menu","menu_text","title",
  "title_inactive","title_text","border","border_inactive","frame","scrollbar","button",
  "button_shadow","button_text","gray_text","select","select_text","title_inactive_text",
  "button_light","pattern_color"};
U8 *th_parts[TH_NUM]={"Desktop","Workspace","Window","Window text","Menu","Menu text",
  "Title of the front window","Title of other windows","Title text","Border of the front window",
  "Border of other windows","Thin dark lines","Scroll bar","Buttons and taskbar","Button shadow",
  "Button text","Gray text","Chosen line","Text of the chosen line","Title text of other windows",
  "Light edge of buttons","Pattern"};

class CTheme
{
  U8	name[TH_NAME];
  U32	rgb[TH_NUM];
  Bool	own;
  U64	pat;	//8 rows of 8 dots. 0: none
};

CTheme th_list[TH_MAX],th_now,th_before;	//In use, and the one before it
I64 th_n=0;

I64 ThHex(U8 *s,I64 n=6)
{//n hex digits as a number, -1 if it isn't one
  I64 i,res=0;
  for (i=0;i<n;i++) {
    res<<=4;
    if ('0'<=s[i]<='9') res+=s[i]-'0';
    else if ('A'<=s[i]<='F') res+=s[i]-'A'+10;
    else if ('a'<=s[i]<='f') res+=s[i]-'a'+10;
    else return -1;
  }
  if ('0'<=s[n]<='9' || 'A'<=s[n]<='Z' || 'a'<=s[n]<='z') return -1;
  return res;
}

U0 ThNew(CTheme *t,U8 *name)
{
  MemSet(t,0,sizeof(CTheme));
  StrCpy(t->name,name);
  MemCpy(t->rgb,th_dft,sizeof(th_dft));
}

I64 ThRead(U8 *file,CTheme *to,I64 max,Bool own)
{//How many themes were read
  U8 *buf,*s,*e,name[TH_NAME];
  I64 n=0,k,i,v;
  if (!FileFind(file) || !(buf=FileRead(file))) return 0;
  s=buf;
  while (*s) {
    if (*s=='[') {
      s++;
      k=0;
      while (k<TH_NAME-1 && (*s==' ' || *s=='-' || '0'<=*s<='9' || 'A'<=*s<='Z' || 'a'<=*s<='z'))
	name[k++]=*s++;
      name[k]=0;
      if (k && n<max) {
	ThNew(&to[n],name);
	to[n++].own=own;
      }
    } else if (n && *s!='#') {
      e=s;
      while (*e=='_' || 'a'<=*e<='z') e++;
      if (*e=='=') {
	*e++=0;
	if (!StrCmp(s,"pattern")) {
	  if ((v=ThHex(e,8))>=0 && e[8]=='-' && (i=ThHex(e+9,8))>=0) to[n-1].pat=v<<32|i;
	}
	v=ThHex(e);
	for (i=0;i<TH_NUM;i++)
	  if (v>=0 && !StrCmp(s,th_keys[i])) to[n-1].rgb[i]=v;
      }
      s=e;
    }
    while (*s && *s!='\n') s++;
    if (*s) s++;
  }
  Free(buf);
  return n;
}

U0 ThLoad()
{
  ThNew(&th_list[0],"CalicOS");
  th_n=1;
  th_n+=ThRead(th_file,&th_list[th_n],TH_MAX-th_n,FALSE);
  th_n+=ThRead(TH_OWN_FILE,&th_list[th_n],TH_MAX-th_n,TRUE);
}

U0 ThWrite(U8 *file,CTheme *t,I64 n,Bool own)
{//The n themes from t; with own, only your own ones
  U8 *st=StrNew("# Read as text, never run. See Settings > Themes.\n"),*st2;
  I64 i,j;
  for (j=0;j<n;j++)
    if (!own || t[j].own) {
      st2=MStrPrint("%s\n[%s]\n",st,t[j].name);
      Free(st);
      st=st2;
      for (i=0;i<TH_NUM;i++) {
	st2=MStrPrint("%s%s=%06X\n",st,th_keys[i],t[j].rgb[i]);
	Free(st);
	st=st2;
      }
      st2=MStrPrint("%spattern=%08X-%08X\n",st,t[j].pat>>32,t[j].pat&0xFFFFFFFF);
      Free(st);
      st=st2;
    }
  FileWrite(file,st,StrLen(st));
  Free(st);
}

U0 ThWork(CTheme *t)
{//Everything takes these colors now, open windows too. Text windows have 16: the nearest.
  I64 attr,ink,old=th_attr;
  CTask *task;
  ThemeSet(t->rgb);
  th_pat[0]=t->pat;
  if (th_custom) {
    attr=ThC(TH_WINDOW);
    ink=ThC(TH_WINDOW_TEXT);
    if (ink==attr || ThInk(ink,attr,-1)<0) {
      ink=WHITE;
      if (ThLight(attr)>1275) ink=BLACK;
    }
    th_attr=attr<<4|ink;
  } else
    th_attr=WHITE<<4|BLUE;
  if (th_attr!=old) {
    if (wf_new_attr==old) wf_new_attr=th_attr;
    task=sys_winmgr_task->next_task;
    while (task!=sys_winmgr_task) {
      if (TaskValidate(task) && task->text_attr==old) task->text_attr=th_attr;
      task=task->next_task;
    }
  }
}

U0 ThUse(CTheme *t)
{
  CTheme c;
  MemCpy(&c,t,sizeof(CTheme));	//t may be th_before
  MemCpy(&th_before,&th_now,sizeof(CTheme));
  MemCpy(&th_now,&c,sizeof(CTheme));
  ThWork(&th_now);
  ThWrite(TH_USE_FILE,&th_now,1,FALSE);
}

//================================ The page

#define TP_W		576
#define TP_H		344
#define TP_ROWS		15
#define TP_SX		200	//The sample
#define TP_SY		8
#define TP_GX		200	//The colors to choose from
#define TP_GY		276
#define TP_BOXES	21

CTheme tp;		//What the sample shows
I64 tp_sel,tp_first,tp_part=0;

//The sample: part, x, y, w, h. A click takes the last box it is in.
I64 tp_box[TP_BOXES*5]={
  0,0,0,368,240,	//Desktop
  11,14,12,252,92,  10,15,13,250,90,  7,19,17,242,18,  2,19,35,242,64,	//The window behind
  11,39,55,304,156,  9,40,56,302,154,  6,44,60,294,18,			//The one in front
  4,44,78,294,18,  2,44,96,278,92,  12,322,96,16,92,  13,44,188,294,18,
  11,79,95,104,58,  4,80,96,102,56,  17,82,115,98,17,			//Its menu
  11,229,149,80,26,  20,230,150,78,24,  14,231,151,77,23,  13,231,151,76,22,	//A button
  14,322,96,1,92,  14,44,188,294,1};

#define TP_TEXTS	12
I64 tp_txt[TP_TEXTS*3]={19,24,18, 8,49,61, 5,52,79, 5,88,79, 5,124,79, 5,90,98, 18,90,115,
  16,90,133, 3,196,102, 3,196,122, 15,252,153, 15,50,189};
U8 *tp_words[TP_TEXTS]={"Window behind","Window in front","File","Edit","Help","Open","Copy",
  "Paste","Text in a","window","Yes","3 items"};

//48 colors to choose from, light to dark in columns
U32 tp_grid[48]={
  0xFF8080,0xFFFF80,0x80FF80,0x00FF80,0x80FFFF,0x0080FF,0xFF80C0,0xFF80FF,
  0xFFFFFF,0xE0E0E0,0xC0C0C0,0xAAAAAA,0xFFC080,0xC0DCC0,0xA6CAF0,0xFFFBF0,
  0xFF0000,0xFFFF00,0x80FF00,0x00FF40,0x00FFFF,0x0080C0,0x8080C0,0xFF00FF,
  0x804040,0xFF8040,0x00FF00,0x008080,0x004080,0x8080FF,0x800040,0xFF0080,
  0x800000,0xFF8000,0x008000,0x008040,0x0000FF,0x0000A0,0x800080,0x8000FF,
  0x400000,0x804000,0x004000,0x00AAAA,0x000080,0x000040,0x555555,0x000000};

//Patterns to begin with, our own. The first is none.
#define TP_PATS		12
U64 tp_pats[TP_PATS]={0,0x0000001000000000,0x5500AA005500AA00,0x8040201008040201,
  0x0F0F0F0FF0F0F0F0,0xFF010101FF101010,0x00182442810000FF,0x0066FFFF7E3C1800,
  0x0010107C10100000,0x003C3C18DB5A2400,0x8142241818244281,0x44AA110011AA4400};
Bool tp_dots=FALSE;	//The pattern's editor is shown instead of the colors

U0 TpShow()
{//The sample takes tp's colors
  ThemeSet(tp.rgb,TRUE);
  th_pat[1]=tp.pat;
}

U0 TpButton(CDC *dc,I64 x,I64 y,I64 w,U8 *text,Bool on=TRUE)
{
  I64 c=TH_BUTTON_TEXT;
  if (!on) c=TH_GRAY_TEXT;
  WFBox(dc,x,y,w,22,TH_BUTTON);
  WFBevel(dc,x,y,w,22);
  WFPrint(dc,x+(w-GrSmoothLen(text,FALSE))/2,y+3,text,w,c);
}

U0 TpDraw(CTask *,CDC *dc)
{
  I64 i,x,y,c;
  U8 st[80];
  WFBox(dc,0,0,TP_W,TP_H,TH_BUTTON);
  WFBox(dc,8,8,184,TP_ROWS*16,TH_WINDOW);
  WFBevel(dc,7,7,186,TP_ROWS*16+2,TRUE);
  for (i=0;i<TP_ROWS && i+tp_first<th_n;i++) {
    c=TH_WINDOW_TEXT;
    if (i+tp_first==tp_sel) {
      WFBox(dc,8,8+i*16,184,16,TH_SELECT);
      c=TH_SELECT_TEXT;
    }
    WFPrint(dc,14,8+i*16,th_list[i+tp_first].name,172,c);
  }
  WFBevel(dc,TP_SX-1,TP_SY-1,370,242,TRUE);
  for (i=0;i<TP_BOXES;i++) {
    if (i==1) ThPattern(dc,TP_SX,TP_SY,368,240,TRUE);
    WFBox(dc,TP_SX+tp_box[i*5+1],TP_SY+tp_box[i*5+2],tp_box[i*5+3],tp_box[i*5+4],
	  TH_FIRST+TH_SAMPLE+tp_box[i*5]);
  }
  for (i=0;i<TP_TEXTS;i++)
    WFPrint(dc,TP_SX+tp_txt[i*3+1],TP_SY+tp_txt[i*3+2],tp_words[i],200,
	  TH_FIRST+TH_SAMPLE+tp_txt[i*3]);
  WFBox(dc,TP_SX,254,18,16,TH_FIRST+TH_SAMPLE+tp_part);
  WFBevel(dc,TP_SX,254,18,16,TRUE);
  if (tp_dots) StrCpy(st,"Click dots, or take a pattern to begin with.");
  else StrPrint(st,"%s, %06X. Click a part, then a color.",th_parts[tp_part],tp.rgb[tp_part]);
  WFPrint(dc,TP_SX+24,254,st,344);
  if (tp_dots) {
    for (i=0;i<64;i++) {
      c=TH_DESKTOP+TH_SAMPLE;
      if (Bt(&tp.pat,i/8*8+7-i%8)) c=TH_PATTERN+TH_SAMPLE;
      WFBox(dc,TP_GX+i%8*8,TP_GY-4+i/8*8,7,7,c);
    }
    for (i=0;i<TP_PATS;i++) {
      x=TP_GX+78+i%6*48;
      y=TP_GY-4+i/6*32;
      WFBox(dc,x,y,44,29,TH_FRAME);
      WFBox(dc,x+1,y+1,42,27,TH_DESKTOP+TH_SAMPLE);
      th_pat[1]=tp_pats[i];
      ThPattern(dc,x+1,y+1,42,27,TRUE);
    }
    th_pat[1]=tp.pat;
  } else for (i=0;i<48;i++) {
    x=TP_GX+i%16*23;
    y=TP_GY+i/16*20;
    WFBox(dc,x,y,21,18,TH_FRAME);
    Gr32Rect(dc,x+1,y+1,19,16,tp_grid[i]);
  }
  TpButton(dc,8,256,88,"Use");
  TpButton(dc,104,256,88,"Go back",*th_before.name!=0);
  TpButton(dc,8,284,88,"Save as");
  TpButton(dc,104,284,88,"Delete",th_list[tp_sel].own);
  if (tp_dots) TpButton(dc,8,312,88,"Colors");
  else TpButton(dc,8,312,88,"Pattern");
  TpButton(dc,104,312,88,"Close");
}

U0 TpPick(I64 i)
{
  if (!(0<=i<th_n)) return;
  tp_sel=i;
  if (tp_first>i) tp_first=i;
  if (tp_first<i-TP_ROWS+1) tp_first=i-TP_ROWS+1;
  MemCpy(&tp,&th_list[i],sizeof(CTheme));
  TpShow;
}

I64 TpFind(U8 *name)
{
  I64 i;
  for (i=0;i<th_n;i++)
    if (!StrICmp(th_list[i].name,name)) return i;
  return -1;
}

I64 TpAsk(U8 *buf)
{//Runs in a small window of its own. Enter ends it, Esc leaves buf empty.
  U8 *st;
  WinHorz(TEXT_COLS/2-20,TEXT_COLS/2+20);
  WinVert(TEXT_ROWS/2-8,TEXT_ROWS/2+2);
  WinToTop;
  WinFocus;
  "A name for these colors, then Enter.\n\n";
  if (st=GetStr("Name: ")) {
    MemCpy(buf,st,MinI64(StrLen(st)+1,79));
    Free(st);
  }
  return 0;
}

U0 TpSave()
{
  U8 st[80],name[TH_NAME],*s=MStrPrint("WinTallNew;WinTitle(\"Save as\");TpAsk(0x%X);",st);
  I64 i,n=0;
  MemSet(st,0,80);
  PopUp(s,Fs);
  Free(s);
  s=st;
  while (*s && n<TH_NAME-1) {
    if ('0'<=*s<='9' || 'A'<=*s<='Z' || 'a'<=*s<='z' || *s=='-' || *s==' ' && n) name[n++]=*s;
    s++;
  }
  while (n && name[n-1]==' ') n--;
  name[n]=0;
  if (!n) return;
  i=TpFind(name);
  if (i>=0 && !th_list[i].own) {
    PopUpOk("That name is taken by a theme that came with CalicOS.\n");
    return;
  }
  if (i<0) {
    if (th_n==TH_MAX) {
      PopUpOk("There are too many themes. Delete one first.\n");
      return;
    }
    i=th_n++;
  }
  StrCpy(tp.name,name);
  tp.own=TRUE;
  MemCpy(&th_list[i],&tp,sizeof(CTheme));
  ThWrite(TH_OWN_FILE,th_list,th_n,TRUE);
  TpPick(i);
}

U0 TpDel()
{
  I64 i;
  if (!th_list[tp_sel].own || !PopUpNoYes("Delete this theme?\n")) return;
  for (i=tp_sel;i<th_n-1;i++)
    MemCpy(&th_list[i],&th_list[i+1],sizeof(CTheme));
  th_n--;
  ThWrite(TH_OWN_FILE,th_list,th_n,TRUE);
  TpPick(MinI64(tp_sel,th_n-1));
}

U0 TpBack()
{
  I64 i;
  if (!*th_before.name) return;
  ThUse(&th_before);
  if ((i=TpFind(th_now.name))>=0) TpPick(i);
  MemCpy(&tp,&th_now,sizeof(CTheme));	//It may be changed and not saved
  TpShow;
}

Bool TpClick(I64 x,I64 y)
{//TRUE: close
  I64 i,*b;
  if (8<=x<192 && 8<=y<8+TP_ROWS*16) TpPick(tp_first+(y-8)/16);
  else if (TP_SX<=x<TP_SX+368 && TP_SY<=y<TP_SY+240) {
    x-=TP_SX;
    y-=TP_SY;
    for (i=0;i<TP_BOXES;i++) {
      b=&tp_box[i*5];
      if (b[1]<=x<b[1]+b[3] && b[2]<=y<b[2]+b[4]) tp_part=b[0];
    }
    for (i=0;i<TP_TEXTS;i++) {
      b=&tp_txt[i*3];
      if (b[1]<=x<b[1]+GrSmoothLen(tp_words[i],FALSE) && b[2]<=y<b[2]+16) tp_part=b[0];
    }
  } else if (TP_SX<=x && 254<=y<270) tp_part=(tp_part+1)%TH_NUM;	//Some are too thin to hit
  else if (tp_dots && TP_GX<=x && TP_GY-4<=y<TP_GY+60) {
    y-=TP_GY-4;
    x-=TP_GX;
    if (x<64) {
      Btc(&tp.pat,y/8*8+7-x/8);
      tp_part=TH_PATTERN-TH_FIRST;
    } else if (78<=x<78+6*48) tp.pat=tp_pats[y/32*6+(x-78)/48];
    TpShow;
  } else if (TP_GX<=x<TP_GX+16*23 && TP_GY<=y<TP_GY+60) {
    tp.rgb[tp_part]=tp_grid[(y-TP_GY)/20*16+(x-TP_GX)/23];
    TpShow;
  } else if (256<=y<278) {
    if (8<=x<96) ThUse(&tp);
    else if (104<=x<192) TpBack;
  } else if (284<=y<306) {
    if (8<=x<96) TpSave;
    else if (104<=x<192) TpDel;
  } else if (312<=y<334) {
    if (8<=x<96) {
      tp_dots=!tp_dots;
      if (tp_dots) tp_part=TH_PATTERN-TH_FIRST;	//Its color is on the other side
    } else if (104<=x<192) return TRUE;
  }
  return FALSE;
}

U0 ThemesOpen(I64)
{
  I64 a1,a2,i;
  Bool quit=FALSE;
  a1=MaxI64(1,MinI64(Fs->win_left,TEXT_COLS-2-TP_W/8));
  WinHorz(a1,a1+TP_W/8-1);
  WinVert(Fs->win_top,Fs->win_top+TP_H/8-1);
  ThLoad;
  tp_first=0;
  if ((i=TpFind(th_now.name))<0) i=0;
  TpPick(i);
  MemCpy(&tp,&th_now,sizeof(CTheme));
  TpShow;
  DocClear;
  DocCursor(OFF);
  Fs->draw_it=&TpDraw;
  while (!quit)
    switch (GetMsg(&a1,&a2,1<<MSG_KEY_DOWN|1<<MSG_MS_L_UP)) {
      case MSG_MS_L_UP:
	quit=TpClick(a1,a2);
	break;
      case MSG_KEY_DOWN:
	if (a1==CH_ESC || a1==CH_SHIFT_ESC) quit=TRUE;
	else if (a1=='\n' || a1=='u') ThUse(&tp);
	else if (a1=='b') TpBack;
	else if (a1=='s') TpSave;
	else if (!a1) {
	  switch (a2.u8[0]) {
	    case SC_CURSOR_UP: TpPick(tp_sel-1); break;
	    case SC_CURSOR_DOWN: TpPick(tp_sel+1); break;
	    case SC_DELETE: TpDel; break;
	  }
	}
	break;
    }
  Fs->draw_it=NULL;
  DocCursor(ON);
}

U0 ThemesPic(CDC *dc,I64 x,I64 y,I64)
{//Three cards of colors, one over the other
  IcwBox(dc,x+6,y+2,30,24,BLACK);
  IcwBox(dc,x+7,y+3,28,22,CYAN);
  IcwBox(dc,x+17,y+8,30,24,BLACK);
  IcwBox(dc,x+18,y+9,28,22,YELLOW);
  IcwBox(dc,x+28,y+14,30,24,BLACK);
  IcwBox(dc,x+29,y+15,28,22,RED);
  IcwBox(dc,x+29,y+15,28,6,BLACK);
  IcwBox(dc,x+33,y+26,16,3,WHITE);
}

U0 ThemesStatus(U8 *st,I64)
{
  StrCpy(st,th_now.name);
  st[14]=0;
}

U0 ThemesInit()
{
  th_file=FileNameAbs("Themes.TXT");
  ThNew(&th_now,"CalicOS");
  MemSet(&th_before,0,sizeof(CTheme));
  ThRead(TH_USE_FILE,&th_now,1,FALSE);
  ThWork(&th_now);
  SettingAdd("Themes","The colors of the desktop and the windows",&ThemesPic,&ThemesOpen,&ThemesStatus);
}
ThemesInit;
