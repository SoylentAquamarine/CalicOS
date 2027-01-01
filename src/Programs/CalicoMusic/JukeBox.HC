//JukeBox.HC - a list of songs: play them, rate them, choose one for the editor.
//
//A song is a program. It is never taken in here: SongPlay gives its text to the system, and it runs as a
//program of its own without any rights, in a window beside this list. See Ring3/Song.HC.

U0 PlaceSet(I64 num)
{//0: its own folder, PSM_EXAMPLES, or the number of a folder that the person picked
  if (psm_place>0 && psm_place!=num) PickClose(psm_place);
  psm_place=num;
}
U8 *PlaceNames()
{//The songs there, one a line. Free it
  U8 *res;
  if (!psm_place) return FileNames;
  if (psm_place==PSM_EXAMPLES) return StrNew("childish.HC\nnight.HC\nprosper.HC\n");
  if (!(res=PickNames(psm_place))) res=StrNew("");
  return res;
}
U8 *PlaceRead(U8 *name,I64 *_size)
{//One of them, or NULL
  U8 *st,*res=NULL;
  I64 num;
  *_size=0;
  if (!psm_place) return FileRead(name,_size);
  if (psm_place==PSM_EXAMPLES) {
    st=MStrPrint("Examples/%s",name);
    res=FileRead(st,_size);
    Free(st);
  } else if ((num=PickIn(psm_place,name))>0) {
    res=PickRead(num,_size);
    PickClose(num);
  }
  return res;
}
Bool PlaceWrite(U8 *name,U8 *buf,I64 size)
{//Change one. In a picked folder the system asks first
  I64 num;
  Bool res=FALSE;
  if (!psm_place) return FileWrite(name,buf,size);
  if (psm_place==PSM_EXAMPLES) PopUpOk("The examples stay as they are.\n");
  else if (num=PickSave(name,psm_place)) {
    res=PickWrite(num,buf,size);
    PickClose(num);
  }
  return res;
}

#define JB_COLS		5
#define JB_COL_W	15	//Letters
#define JB_TOP		9	//The first row with songs
class CJuke
{
  CJuke *next;
  U8	*name;		//The file
  U8	title[16];
  I64	color;
  U8	rating;
};
CJuke *jb_songs;
I64 jb_num,jb_cur,jb_top,jb_rows;
Bool jb_load,jb_all;

CJuke *JbAt(I64 i)
{
  CJuke *s=jb_songs;
  while (s && i--) s=s->next;
  return s;
}

U0 JbRead()
{//The list, from the files
  U8 *names=PlaceNames,*line,*st,*buf;
  CJuke *s,**_s=&jb_songs;
  I64 n,size;
  while (s=jb_songs) {
    jb_songs=s->next;
    Free(s->name);
    Free(s);
  }
  jb_num=0;
  for (line=names;*line;line=st) {
    for (st=line;*st && *st!='\n';st++);
    if (*st) *st++=0;
    n=StrLen(line);
    if (n>2 && !StrICmp(line+n-2,".Z")) n-=2;
    if (n>3 && !StrNICmp(line+n-3,".HC",3) && (buf=PlaceRead(line,&size))) {
      if (StrFind("Play(",buf)) {
	s=CAlloc(sizeof(CJuke));
	s->name=StrNew(line);
	MemCpy(s->title,line,MinI64(n-3,11));
	s->rating='0';
	if (StrLen(buf)>2 && '0'<=buf[2]<='9') s->rating=buf[2];
	line=StrFirstOcc(buf,"\n");
	if (line) *line=0;		//What it says about itself
	s->color=DKGRAY;
	if (StrFind("incomplete",buf)) s->color=BLACK;
	else if (StrFind("has graphics",buf)) s->color=GREEN;
	else if (StrFind("has words",buf)) s->color=BLUE;
	else if (StrFind("special",buf)) s->color=CYAN;
	else if (StrFind("no nothing",buf)) {
	  s->color=RED;
	  if (line) *line='\n';
	  if (line && !psm_place && StrFind("\\0",buf)) {//It got words since
	    s->color=BLUE;
	    names=MStrPrint("//%c has words%s",s->rating,line);
	    FileWrite(s->name,names,StrLen(names));
	    Free(names);
	  }
	}
	*_s=s;
	_s=&s->next;
	jb_num++;
      }
      Free(buf);
    }
  }
  if (jb_cur>jb_num) jb_cur=jb_num;
}

U0 JbDraw(CTask *,CDC *dc)
{
  CJuke *s;
  I64 i,x,y;
  jb_rows=Fs->win_height-JB_TOP-3;
  if (jb_rows<1) jb_rows=1;
  if (jb_cur/JB_COLS<jb_top) jb_top=jb_cur/JB_COLS;
  if (jb_cur/JB_COLS>=jb_top+jb_rows) jb_top=jb_cur/JB_COLS-jb_rows+1;
  for (s=jb_songs,i=0;i<=jb_num;i++) {//The last one is DONE
    y=JB_TOP+i/JB_COLS-jb_top;
    x=1+i%JB_COLS*JB_COL_W;
    if (JB_TOP<=y<JB_TOP+jb_rows) {
      dc->color=CYAN;
      if (s) dc->color=s->color;
      if (i==jb_cur) {
	GrRect(dc,x*FONT_WIDTH-2,y*FONT_HEIGHT,(JB_COL_W-1)*FONT_WIDTH,FONT_HEIGHT);
	dc->color=WHITE;
      }
      if (s) GrPrint(dc,x*FONT_WIDTH,y*FONT_HEIGHT,"%c %s",s->rating,s->title);
      else GrPrint(dc,x*FONT_WIDTH,y*FONT_HEIGHT,"DONE");
    }
    if (s) s=s->next;
  }
}

U0 JbHead()
{
  Fs->text_attr=WHITE<<4+BLACK;
  DocClear;
  "\n Key: $$GREEN$$Graphics $$BLUE$$Words $$RED$$No Nothing $$BLACK$$Incomplete $$CYAN$$Special$$BLACK$$\n\n"
	" $$GREEN$$<ENTER>$$BLACK$$ plays a song, $$GREEN$$<DEL>$$BLACK$$ deletes it, '$$GREEN$$0$$BLACK$$'-'$$GREEN$$9$$BLACK$$' rate it.\n"
	" '$$GREEN$$a$$BLACK$$' plays all of them, each twice.\n";
  if (jb_load)
    " $$GREEN$$<ESC>$$BLACK$$ loads it into Calico Music. Pictures and other extras of a song are lost there.\n"
	" $$GREEN$$<SHIFT-ESC>$$BLACK$$ goes back with the one you played last, or without one.\n";
}

F64 JbPlay(CJuke *s)
{//In a program of its own. How long it takes once, 0: it can't be played
  I64 size;
  F64 res=0;
  U8 *buf=PlaceRead(s->name,&size);
  if (buf) {
    if (SongPlay(s->title,buf,size)) {
      res=PsmSongTime(buf,size);
      if (res<1) res=1;
    }
    Free(buf);
  }
  if (!res) PopUpOk("It can't be played.\n");
  return res;
}

U0 JbRate(CJuke *s,U8 ch)
{
  I64 size;
  U8 *buf=PlaceRead(s->name,&size);
  if (buf && StrLen(buf)>2 && *buf=='/' && buf[1]=='/' && buf[2]!='\n') {
    buf[2]=ch;
    if (PlaceWrite(s->name,buf,size)) s->rating=ch;
  }
  Free(buf);
}

U8 *JukeBox(Bool load=FALSE)
{//load: the name of the song that was chosen, or NULL. Free it
  I64 ch,sc,msg,i;
  U8 *res=NULL;
  CJuke *s;
  F64 end=0;
  Bool more=TRUE,play;
  U0 (*old_draw)(CTask *task,CDC *dc);
  CCtrl *c=psm_sliders;
  old_draw=Fs->draw_it;
  jb_load=load;
  jb_all=FALSE;
  c->flags&=~CTRLF_SHOW;
  DCFill;
  jb_cur=jb_top=0;
  JbRead;
  JbHead;
  Fs->draw_it=&JbDraw;
  while (more) {
    play=FALSE;
    Refresh;
    if (!(msg=ScanMsg(&ch,&sc,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN)) && jb_all && (tS>end || !SongRuns)) {
      if (jb_cur+1<jb_num) {	//The next one
	jb_cur++;
	play=TRUE;
      } else {
	jb_all=FALSE;
	SongStop;
      }
    }
    s=JbAt(jb_cur);
    if (msg==MSG_MS_L_DOWN) {
      i=((sc/FONT_HEIGHT)-JB_TOP+jb_top)*JB_COLS+(ch/FONT_WIDTH-1)/JB_COL_W;
      if (sc/FONT_HEIGHT>=JB_TOP && ch>=FONT_WIDTH && (ch/FONT_WIDTH-1)/JB_COL_W<JB_COLS && 0<=i<=jb_num) {
	jb_cur=i;
	s=JbAt(i);
	msg=MSG_KEY_DOWN;
	ch='\n';
      }
    }
    if (msg==MSG_KEY_DOWN) {
      if (ch!='a') jb_all=FALSE;
      if ('0'<=ch<='9') {
	if (s) JbRate(s,ch);
      } else
	switch (ch) {
	  case 0:
	    switch (sc.u8[0]) {
	      case SC_CURSOR_LEFT:  jb_cur--; break;
	      case SC_CURSOR_RIGHT: jb_cur++; break;
	      case SC_CURSOR_UP:
		if (sc&SCF_CTRL) jb_cur=0;
		else if (jb_cur>=JB_COLS) jb_cur-=JB_COLS;
		break;
	      case SC_CURSOR_DOWN:
		if (sc&SCF_CTRL) jb_cur=jb_num;
		else jb_cur+=JB_COLS;
		break;
	      case SC_PAGE_UP:	 jb_cur-=JB_COLS*jb_rows; break;
	      case SC_PAGE_DOWN: jb_cur+=JB_COLS*jb_rows; break;
	      case SC_HOME:	 jb_cur=0; break;
	      case SC_END:	 jb_cur=jb_num; break;
	      case SC_DELETE:
		if (s)
		  if (psm_place) PopUpOk("Only songs in your own folder can be deleted here. Files can do it.\n");
		  else if (Del(s->name)) JbRead;
		break;
	    }
	    jb_cur=ClampI64(jb_cur,0,jb_num);
	    break;
	  case 'a':
	    if (jb_num) {
	      jb_all=play=TRUE;
	      s=JbAt(jb_cur=0);
	    }
	    break;
	  case '\n':
	  case CH_SPACE:
	    if (s) play=TRUE;
	    else more=FALSE;	//DONE
	    break;
	  case CH_ESC:
	    if (s) {
	      Free(res);
	      res=StrNew(s->name);
	    }
	  case CH_SHIFT_ESC:
	    more=FALSE;
	}
    }
    if (play && s) {
      if (end=JbPlay(s)) {
	end=tS+2*end+1.5;	//It has to be compiled first
	Free(res);
	res=StrNew(s->name);
      } else
	jb_all=FALSE;
    }
  }
  SongStop;
  jb_num=0;
  while (s=jb_songs) {
    jb_songs=s->next;
    Free(s->name);
    Free(s);
  }
  Fs->draw_it=old_draw;
  c->flags|=CTRLF_SHOW;
  DocClear;
  if (!load) {
    Free(res);
    res=NULL;
  }
  return res;
}
