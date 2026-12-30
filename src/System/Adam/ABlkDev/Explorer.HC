#help_index "File/Cmd Line (Typically)"
//Files uses the standard task frame and its vertical scroll control.
//Only the Files task does disk I/O. WinMgr draws a snapshot of one directory.
#define EX_SIDE 64
#define EX_TOP 60
#define EX_FOOT 32
#define EX_HISTORY 32

class CExplorer
{
  U8 *path,*history[EX_HISTORY],*clip,drives[DRVS_NUM+1];
  CDirEntry *head,**items;
  I64 count,sel,depth,cols,rows,cw,rh,top,first,drive_rows;
  Bool details,move,writable,reveal;
};

U8 *ex_labels[10]={"Back","Up","Details","Refresh","Tree",
		  "Copy","Move","Paste","Rename","Delete"};
U8 *ex_keys="bulgtcxvr-";

U0 ExRead(CExplorer *w)
{
  CDirEntry *p;
  CDrv *dv;
  I64 i,j=0,n=0;
  DirTreeDel(w->head);
  Free(w->items);
  w->head=NULL;
  w->items=NULL;
  w->head=FMChildren("*");
  w->count=LinkedLstCnt(w->head);
  if (w->count) {
    w->items=MAlloc(w->count*sizeof(CDirEntry *));
    for (i=1;i>=0;i--)
      for (p=w->head;p;p=p->next)
	if (ToBool(p->attr&RS_ATTR_DIR)==i)
	  w->items[j++]=p;
  }
  w->sel=MaxI64(0,MinI64(w->sel,w->count-1));
  w->reveal=TRUE;
  w->writable=FMCanWrite(w->path);
  for (i='A';i<='Z';i++) {
    dv=Let2Drv(i,FALSE);
    if (dv && dv->fs_type && !Bt(&dv->fs_type,FStf_DISABLE) &&
	  dv->fs_type!=FSt_UNKNOWN && dv->fs_type!=FSt_NTFS)
      w->drives[n++]=i;
  }
  w->drives[n]=0;
}

U0 ExGo(CExplorer *w,U8 *path,Bool back=FALSE)
{
  U8 *next;
  I64 i;
  if (!path || !*path) return;
  if ((path[1]==':' && !Let2Drv(*path,FALSE)) || !Cd(path)) {
    Cd(w->path);
    PopUpOk("Folder unavailable.");
    return;
  }
  next=DirCur;
  if (StrCmp(next,w->path)) {
    if (back) {
      Free(w->history[--w->depth]);
      Free(w->path);
    } else {
      if (w->depth==EX_HISTORY) {
	Free(w->history[0]);
	for (i=1;i<w->depth;i++) w->history[i-1]=w->history[i];
	w->depth--;
      }
      w->history[w->depth++]=w->path;
    }
    w->path=next;
    w->sel=w->first=0;
  } else Free(next);
  ExRead(w);
}

U0 ExLayout(CTask *task,CExplorer *w)
{
  I64 width=MaxI64(1,task->pix_width-EX_SIDE),last;
  CWinScroll *s=&task->vert_scroll;
  w->cols=MaxI64(1,width/128);
  w->rh=56;
  w->top=EX_TOP;
  if (w->details) {
    w->cols=1;
    w->rh=16;
    w->top+=16;
  }
  w->cw=width/w->cols;
  w->rows=MaxI64(1,(task->pix_height-EX_FOOT-w->top)/w->rh);
  w->drive_rows=MaxI64(1,(task->pix_height-EX_FOOT-EX_TOP-16)/16);
  s->min=0;
  s->max=MaxI64(0,(w->count+w->cols-1)/w->cols-w->rows);
  if (LBtr(&s->flags,WSSf_SET_TO_POS))
    w->first=s->pos;
  if (w->reveal) {
    last=w->sel/w->cols;
    w->first=MinI64(last,MaxI64(w->first,last-w->rows+1));
    w->reveal=FALSE;
  }
  s->pos=w->first=MaxI64(0,MinI64(w->first,s->max));
}

U0 ExItem(CDC *dc,CExplorer *w,I64 i)
{
  CDirEntry *p=w->items[i];
  U8 *name=StrLastOcc(p->full_name,"/")+1;
  I64 x=EX_SIDE+i%w->cols*w->cw,y=w->top+(i/w->cols-w->first)*w->rh,
	cx=x+w->cw/2,n=MinI64(StrLen(name),(w->cw-6)/8),ink=BLACK;
  Bool dir=ToBool(p->attr&RS_ATTR_DIR);
  if (i==w->sel) {
    WFBox(dc,x,y,w->cw,w->rh,BLUE);
    ink=WHITE;
  }
  if (w->details) {
    dc->color=ink;
    WFPrint(dc,x+4,y+4,name,(w->cw-208)/8);
    if (dir)
      GrPrint(dc,x+w->cw-200,y+4,"<DIR>");
    else
      GrPrint(dc,x+w->cw-200,y+4,"%12d",p->size);
    GrPrint(dc,x+w->cw-92,y+4,"%D",p->datetime);
  } else {
    if (dir) {
      WFBox(dc,cx-17,y+8,15,6,BROWN);
      WFBox(dc,cx-17,y+12,34,22,BROWN);
      WFBox(dc,cx-16,y+14,32,18,YELLOW);
      WFBox(dc,cx-15,y+15,30,2,WHITE);
    } else {
      WFBox(dc,cx-10,y+6,23,29,DKGRAY);
      WFBox(dc,cx-11,y+5,22,28,WHITE);
      WFBevel(dc,cx-11,y+5,22,28,TRUE);
      WFBox(dc,cx-7,y+12,14,2,BLUE);
      WFBox(dc,cx-7,y+17,14,2,DKGRAY);
      WFBox(dc,cx-7,y+22,9,2,DKGRAY);
    }
    dc->color=ink;
    WFPrint(dc,cx-4*n,y+40,name,n);
  }
}

U0 ExDraw(CTask *task,CDC *dc)
{
  CExplorer *w=task->user_data;
  I64 pw=task->pix_width,foot=task->pix_height-EX_FOOT,
	bw=pw/5,i,x,y,n;
  U8 *label,buf[STR_LEN];
  CDirEntry *p;
  if (!w) return;
  WFBox(dc,0,0,pw,task->pix_height,LTGRAY);
  if (pw<320 || foot<EX_TOP+56 || foot<EX_TOP+16+16*((StrLen(w->drives)+1)/2)) {
    dc->color=BLACK;
    GrPrint(dc,4,4,"Enlarge Files");
    return;
  }
  ExLayout(task,w);
  for (i=0;i<10;i++) {
    x=i%5*bw;
    y=i/5*20;
    label=ex_labels[i];
    if (i==2 && w->details) label="Icons";
    WFBevel(dc,x,y,bw,19);
    dc->color=BLACK;
    if ((!i && !w->depth) || (i>=5 && (!w->writable ||
	  (i==7 && !w->clip) || (i!=7 && !w->count)))) dc->color=DKGRAY;
    GrPrint(dc,x+bw/2-4*StrLen(label),y+5,"%s",label);
  }
  WFBevel(dc,0,40,EX_SIDE,19);
  dc->color=BLACK;
  if (!w->writable) dc->color=DKGRAY;
  GrPrint(dc,4,45,"New dir");
  WFBox(dc,EX_SIDE,40,pw-EX_SIDE,19,WHITE);
  WFBevel(dc,EX_SIDE,40,pw-EX_SIDE,19,TRUE);
  dc->color=BLACK;
  n=(pw-EX_SIDE-10)/8;
  WFPrint(dc,EX_SIDE+5,45,w->path+MaxI64(0,StrLen(w->path)-n),n);
  GrPrint(dc,4,EX_TOP+4,"Drives");
  for (i=0;w->drives[i];i++) {
    x=i/w->drive_rows*30;
    y=EX_TOP+16+i%w->drive_rows*16;
    dc->color=BLACK;
    if (*w->path==w->drives[i]) {
      WFBox(dc,x,y,30,16,BLUE);
      dc->color=WHITE;
    }
    GrPrint(dc,x+6,y+4,"%c:",w->drives[i]);
  }
  WFBox(dc,EX_SIDE,EX_TOP,pw-EX_SIDE,foot-EX_TOP,WHITE);
  if (w->details) {
    WFBox(dc,EX_SIDE,EX_TOP,pw-EX_SIDE,16,LTGRAY);
    dc->color=BLACK;
    GrPrint(dc,EX_SIDE+4,EX_TOP+4,"Name");
    GrPrint(dc,pw-200,EX_TOP+4,"Size (bytes)");
    GrPrint(dc,pw-92,EX_TOP+4,"Date");
  }
  for (i=w->first*w->cols;i<MinI64(w->count,(w->first+w->rows)*w->cols);i++)
    ExItem(dc,w,i);
  WFBevel(dc,0,foot,pw,EX_FOOT,TRUE);
  dc->color=BLACK;
  StrPrint(buf,"%d items",w->count);
  if (!w->writable) CatPrint(buf,"  Read only");
  if (w->clip) {
    if (w->move) CatPrint(buf,"  Move ");
    else CatPrint(buf,"  Copy ");
    CatPrint(buf,"%s",StrLastOcc(w->clip,"/")+1);
  }
  WFPrint(dc,5,foot+5,buf,(pw-10)/8);
  if (w->count) {
    p=w->items[w->sel];
    StrPrint(buf,"%d bytes  ",p->size);
    GrPrint(dc,5,foot+18,"%s",buf);
    n=StrLen(buf);
    WFPrint(dc,5+n*8,foot+18,StrLastOcc(p->full_name,"/")+1,(pw-10)/8-n);
  } else GrPrint(dc,5,foot+18,"Empty folder");
}

I64 ExClick(CExplorer *w,I64 x,I64 y,I64 msg)
{
  I64 pw=Fs->pix_width,i;
  if (pw<320 || Fs->pix_height<EX_FOOT+EX_TOP+56 ||
	Fs->pix_height<EX_FOOT+EX_TOP+16+16*((StrLen(w->drives)+1)/2) ||
	x<0 || x>=pw || y<0 || y>=Fs->pix_height-EX_FOOT) return 0;
  if (y<40) {
    if (x<5*(pw/5)) return ex_keys[y/20*5+x/(pw/5)];
  } else if (y<EX_TOP) {
    if (x<EX_SIDE) return 'd';
    return 'a';
  } else if (x<EX_SIDE) {
    if (y>=EX_TOP+16 && x<60 && y<EX_TOP+16+w->drive_rows*16) {
      i=x/30*w->drive_rows+(y-EX_TOP-16)/16;
      if (i<StrLen(w->drives)) return w->drives[i];
    }
  } else if (y>=w->top && y<w->top+w->rows*w->rh && x-EX_SIDE<w->cw*w->cols) {
    i=(w->first+(y-w->top)/w->rh)*w->cols+(x-EX_SIDE)/w->cw;
    if (i<w->count) {
      w->sel=i;
      if (msg==MSG_MS_L_D_DOWN) return CH_SPACE;
      if (msg==MSG_MS_R_UP) return 'm';
    }
  }
  return 0;
}

I64 ExKey(CExplorer *w,I64 ch,I64 sc)
{
  I64 i=w->sel;
  if (sc&SCF_ALT && sc.u8[0]==SC_CURSOR_LEFT) return 'b';
  if (sc&SCF_ALT && sc.u8[0]==SC_CURSOR_UP) return 'u';
  switch (sc.u8[0]) {
    case SC_F1: return 'h';
    case SC_F2: return 'r';
    case SC_F5:
      if (sc&SCF_SHIFT) return 'j';
      return 'i';
    case SC_DELETE: return '-';
    case SC_INS:
      if (sc&SCF_SHIFT) return 'v';
      if (sc&SCF_CTRL) return 'c';
      break;
    case SC_HOME: i=0; break;
    case SC_END: i=w->count-1; break;
    case SC_CURSOR_LEFT: i--; break;
    case SC_CURSOR_RIGHT: i++; break;
    case SC_CURSOR_UP: i-=w->cols; break;
    case SC_CURSOR_DOWN: i+=w->cols; break;
    case SC_PAGE_UP: i-=w->cols*w->rows; break;
    case SC_PAGE_DOWN: i+=w->cols*w->rows; break;
    default:
      switch (ch) {
	case CH_CTRLL: return 'a';
	case CH_CTRLC: return 'c';
	case CH_CTRLX: return 'x';
	case CH_CTRLV: return 'v';
	case CH_CTRLY: return '-';
	case CH_BACKSPACE: return 'u';
	case '\n': return CH_SPACE;
      }
      return ch;
  }
  w->sel=MaxI64(0,MinI64(w->count-1,i));
  w->reveal=TRUE;
  return 0;
}

U0 ExCommand(CExplorer *w,I64 key)
{
  CDirEntry *p=NULL;
  U8 root[4],*dst;
  CEdFileName fn;
  if (w->count) p=w->items[w->sel];
  switch (key) {
    case 'A'...'Z':
      if (!StrOcc(w->drives,key)) return;
      StrPrint(root,"%c:/",key);
      ExGo(w,root);
      return;
    case 'a':
      *fn.name=0;
      if (StrLen(w->path)<sizeof(CEdFileName.name)) StrCpy(fn.name,w->path);
      if (DocForm(&fn,,,"Folder path. Esc accepts, Shift-Esc cancels.\n"))
	ExGo(w,fn.name);
      return;
    case 'b':
      if (w->depth) ExGo(w,w->history[w->depth-1],TRUE);
      return;
    case 'u':
      ExGo(w,"..");
      return;
    case 'l':
      w->details=!w->details;
      w->reveal=TRUE;
      return;
    case 'g': break;
    case 'h':
      Ed("::/System/Help/Explorer.DD");
      break;
    case CH_CTRLM:
      PutKey(CH_CTRLM,0x43200000432);
      break;
    case 'm':
    case 't':
      if (p) FileMgr(,,p->full_name,key=='m');
      else FileMgr;
      break;
    case CH_SPACE:
    case CH_SHIFT_SPACE:
    case 'i':
    case 'j':
      if (!p) return;
      if (p->attr&RS_ATTR_DIR) {
	if (key==CH_SPACE) ExGo(w,p->full_name);
	return;
      }
      if (key=='i') PopUpFile(p->full_name);
      else if (key=='j') AdamFile(p->full_name);
      else if (key==CH_SHIFT_SPACE) Plain(p->full_name);
      else Ed(p->full_name);
      break;
    case 'd':
      FMNameDialog(w->path);
      break;
    case 'r':
      if (p) FMNameDialog(w->path,p);
      break;
    case '-':
      if (p) FMRemove(p->full_name,ToBool(p->attr&RS_ATTR_DIR));
      break;
    case 'c':
    case 'x':
      if (p && FMWriteCheck(w->path)) {
	Free(w->clip);
	w->clip=StrNew(p->full_name);
	w->move=key=='x';
      }
      return;
    case 'v':
      if (!FMWriteCheck(w->path)) return;
      if (!w->clip) {
	PopUpOk("Choose Copy or Move first.");
	return;
      }
      dst=FMJoin(w->path,StrLastOcc(w->clip,"/")+1);
      if (FMTransfer(w->clip,dst,w->move) && w->move) {
	Free(w->clip);
	w->clip=NULL;
      }
      Free(dst);
      break;
    default: return;
  }
  if (!Cd(w->path)) {
    Free(w->path);
    w->path=DirCur;
  }
  ExRead(w);
}

U8 *exMenu=
	"File {"
	"  Open(,CH_SPACE);"
	"  OpenAsText(,CH_SHIFT_SPACE);"
	"  Run(,,SC_F5);"
	"  AdamInclude(,,SC_F5|SCF_SHIFT);"
	"  NewFolder(,'d');"
	"  Rename(,,SC_F2);"
	"  Delete(,,SC_DELETE);"
	"  Exit(,CH_ESC);"
	"}"
	"Edit {"
	"  Copy(,CH_CTRLC);"
	"  Move(,CH_CTRLX);"
	"  Paste(,CH_CTRLV);"
	"}"
	"View {"
	"  Back(,'b');"
	"  Up(,CH_BACKSPACE);"
	"  GoTo(,CH_CTRLL);"
	"  DetailsOrIcons(,'l');"
	"  Refresh(,'g');"
	"  Tree(,'t');"
	"}"
	"Help {"
	"  Help(,,SC_F1);"
	"}";

public U0 Explorer()
{//Desktop Files. Keep FileMgr available for its tree, menus and picker modes.
  CExplorer w;
  I64 a,b,msg,key,old_data=Fs->user_data;
  CDoc *doc=DocNew,*put=DocPut,*display=DocDisplay;
  CMenu *menu=MenuPush(exMenu);
  MemSet(&w,0,sizeof(CExplorer));
  SettingsPush;
  AutoComplete;
  doc->parent_doc=put;
  Fs->put_doc=Fs->display_doc=doc;
  w.path=DirCur;
  try {
    ExRead(&w);
    while (TRUE) {
      DocCursor;
      DocScroll;
      LBtr(&Fs->vert_scroll.flags,WSSf_SET_TO_POS);
      ExLayout(Fs,&w);
      Fs->user_data=&w;
      Fs->draw_it=&ExDraw;
      do {
	msg=GetMsg(&a,&b,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN|
	      1<<MSG_MS_L_D_DOWN|1<<MSG_MS_R_UP);
	if (msg==MSG_KEY_DOWN)
	  key=ExKey(&w,a,b);
	else
	  key=ExClick(&w,a,b,msg);
      } while (!key);
      Fs->draw_it=NULL;
      Refresh;
      Fs->user_data=old_data;
      if (key==CH_ESC || key==CH_SHIFT_ESC) break;
      DocScroll(ON);
      DocCursor(ON);
      Fs->cur_menu=menu->next;	//What a file opens in has its own menu
      ExCommand(&w,key);
      Fs->cur_menu=menu;
      DocClear;
    }
  } catch
    Fs->catch_except=TRUE;
  Fs->draw_it=NULL;
  Refresh;
  Fs->user_data=old_data;
  Fs->put_doc=put;
  Fs->display_doc=display;
  SettingsPop;
  Fs->cur_menu=menu;
  MenuPop;
  DocDel(doc);
  DirTreeDel(w.head);
  Free(w.items);
  Free(w.path);
  Free(w.clip);
  while (w.depth) Free(w.history[--w.depth]);
}
