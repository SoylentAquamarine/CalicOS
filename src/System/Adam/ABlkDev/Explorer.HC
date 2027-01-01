#help_index "File/Cmd Line (Typically)"
//Files uses the standard task frame and its vertical scroll control.
//Only the Files task does disk I/O. WinMgr draws a snapshot of one directory.
#define EX_SIDE 64
#define EX_BTN	(WF_LETTER+8)	//A row of buttons: the letters and room above and below
#define EX_TOP	(3*EX_BTN)
#define EX_FOOT	(2*WF_LETTER+6)
#define EX_HISTORY 32
#define EX_DRAG_MIN 8	//Pixels the mouse moves before a press is a drag
#define EX_DROP 0x1000	//Command: something was dropped on w->drop
#define EX_FOR_GOOD 0x1001	//Command: Shift+Delete
//Places that aren't folders, in w->place. w->path is then one of the names below.
#define EX_COMPUTER 1	//One level above the drives
#define EX_BIN 2
#define EX_COMPUTER_NAME "My Computer"
#define EX_BIN_NAME "Recycle Bin"
//What is under the mouse while dragging: a number in items, or
#define EX_ON_NONE -1
#define EX_ON_UP -2
#define EX_ON_HERE -3	//The folder shown in another Files window
#define EX_ON_DRV -100	//This minus the number of the drive

class CExplorer
{
  U8 *path,*history[EX_HISTORY],*clip,drives[DRVS_NUM+1];
  CDirEntry *head,**items;
  I64 count,sel,depth,cols,rows,cw,rh,top,first,drive_rows;
  Bool details,move,writable,reveal;
  I64 drag,drag_x,drag_y,drop; //drag: item pressed plus one, 0 none
  U8 *drop_dir;		//Dropped on another Files window: the folder there,
  CTask *drop_task;	//its task and that task's number
  I64 drop_num,place;
  I64 hidden;	//Files left out of the list
  I64 ids[DRVS_NUM];	//The DrvId of each letter when the list was read: see FMSameDisk
  I64 clip_id,drop_id;	//The same for clip and drop_dir
};

CTask *ex_drag_task=NULL;	//The Files window something is being dragged from

U8 *ex_labels[10]={"Back","Up","Details","Refresh","Tree",
		  "Copy","Move","Paste","Rename","Delete"};
U8 *ex_keys="bulgtcxvr-";
U8 *ex_bin_labels[10]={"Back","Up","Details","Refresh","",
		  "Put back","","Empty","","Delete"};

I64 ExPlace(U8 *path)
{
  if (!StrICmp(path,EX_COMPUTER_NAME)) return EX_COMPUTER;
  if (!StrICmp(path,EX_BIN_NAME)) return EX_BIN;
  return 0;
}

I64 ExId(CExplorer *w,U8 *path)
{//Which disk was it when the list was read?
  I64 i=ToUpper(*path)-'A';
  if (0<=i<DRVS_NUM) return w->ids[i];
  return 0;
}

Bool ExSameDisks(CExplorer *w)
{//For what goes to all drives
  I64 i;
  for (i='A';i<='Z';i++)
    if (DrvId(i)!=w->ids[i-'A']) {
      PopUpOk("Disks were plugged in or pulled out meanwhile. Nothing was changed.\n");
      return FALSE;
    }
  return TRUE;
}

U8 *ExName(CExplorer *w,CDirEntry *p)
{
  if (w->place) return p->name;	//A drive, or what it was called before it was deleted
  return StrLastOcc(p->full_name,"/")+1;
}

U0 ExFree(CExplorer *w)
{
  if (w->place==EX_BIN) BinFree(w->head);
  else DirTreeDel(w->head);
  Free(w->items);
  w->head=NULL;
  w->items=NULL;
  w->count=0;
}

CDirEntry *ExDrives(U8 *drives)
{//The drives as folders, for My Computer.
  CDirEntry *head=NULL,**link=&head,*p;
  CDrv *dv;
  I64 i,usb=0,(*usb_let)();
  CBlkDev *bd=NULL;
  U8 *kind;
  if (usb_let=FMKernelFun("UsbLet")) usb=(*usb_let)();	//Declared by Once.HC only
  if (usb) {
    dv=Let2Drv(usb);
    bd=dv->bd;
  }
  for (i=0;drives[i];i++) {
    dv=Let2Drv(drives[i]);
    kind="Disk";
    if (dv->bd==bd) kind="USB";
    else if (dv->bd->type==BDT_RAM) kind="RAM";
    else if (dv->fs_type==FSt_ISO9660) kind="CD";
    p=CAlloc(sizeof(CDirEntry));
    p->attr=RS_ATTR_DIR;
    p->full_name=MStrPrint("%c:/",drives[i]);
    StrPrint(p->name,"%s %c:",kind,drives[i]);
    *link=p;
    link=&p->next;
  }
  return head;
}

CDirEntry *ExBins(U8 *drives)
{//What is in the bins of all the drives.
  CDirEntry *head=NULL,**link=&head,*p;
  I64 i;
  for (i=0;drives[i];i++) {
    if (BinHas(drives[i])) BinRepair(drives[i]);
    *link=BinRead(drives[i]);
    while (p=*link) link=&p->next;
  }
  return head;
}

U0 ExHideBin(CExplorer *w)
{//The bin's folder at the top of a drive isn't for browsing.
  CDirEntry **link=&w->head,*p;
  if (StrLen(w->path)>3) return;
  while (p=*link)
    if (!StrICmp(p->name,BIN_DIR)) {
      *link=p->next;
      DirEntryDel(p);
    } else
      link=&p->next;
}

public Bool ex_show_hidden=FALSE;	//View > Show hidden files. Kept as the setting show_hidden

I64 ExHidden(CExplorer *w)
{//Take hidden files and folders out of the list. How many?
  CDirEntry **link=&w->head,*p;
  I64 n=0;
  while (p=*link)
    if (p->attr&RS_ATTR_HIDDEN) {
      *link=p->next;
      DirEntryDel(p);
      n++;
    } else
      link=&p->next;
  return n;
}

U0 ExRead(CExplorer *w)
{
  CDirEntry *p;
  CDrv *dv;
  I64 i,j=0,n=0;
  ExFree(w);
  w->hidden=0;
  for (i='A';i<='Z';i++) {
    w->ids[i-'A']=DrvId(i);	//Before anything is read
    dv=Let2Drv(i,FALSE);
    if (dv && dv->fs_type && !Bt(&dv->fs_type,FStf_DISABLE) &&
	  dv->fs_type!=FSt_UNKNOWN && dv->fs_type!=FSt_NTFS)
      w->drives[n++]=i;
  }
  w->drives[n]=0;
  w->place=ExPlace(w->path);
  switch (w->place) {
    case EX_COMPUTER: w->head=ExDrives(w->drives); break;
    case EX_BIN: w->head=ExBins(w->drives); break;
    default:
      w->head=FMChildren("*");
      ExHideBin(w);
      if (!ex_show_hidden) w->hidden=ExHidden(w);
  }
  w->count=LinkedLstCnt(w->head);
  if (w->count) {
    w->items=MAlloc(w->count*sizeof(CDirEntry *));
    for (i=1;i>=0;i--)
      for (p=w->head;p;p=p->next)
	if (ToBool(p->attr&RS_ATTR_DIR)==i)
	  w->items[j++]=p;
  }
  w->sel=MaxI64(0,MinI64(w->sel,w->count-1));
  w->drag=0;
  w->reveal=TRUE;
  w->writable=FALSE;
  if (!w->place) w->writable=FMCanWrite(w->path);
}

U0 ExGo(CExplorer *w,U8 *path,Bool back=FALSE)
{
  U8 *next;
  I64 i;
  if (!path || !*path) return;
  if (!ExPlace(path) && ((path[1]==':' && !Let2Drv(*path,FALSE)) || !Cd(path))) {
    if (!w->place) Cd(w->path);
    PopUpOk("Folder unavailable.");
    return;
  }
  switch (ExPlace(path)) {
    case EX_COMPUTER: next=StrNew(EX_COMPUTER_NAME); break;
    case EX_BIN: next=StrNew(EX_BIN_NAME); break;
    default: next=DirCur;
  }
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

Bool ExTooSmall(CTask *task,CExplorer *w)
{
  I64 foot=task->pix_height-EX_FOOT;
  return task->pix_width<320 || foot<EX_TOP+56 ||
	foot<EX_TOP+16+16*((StrLen(w->drives)+1)/2);
}

I64 ExItemAt(CExplorer *w,I64 x,I64 y)
{//Number of the item at x,y or -1.
  I64 i;
  if (x<EX_SIDE || y<w->top || y>=w->top+w->rows*w->rh ||
	x-EX_SIDE>=w->cw*w->cols) return -1;
  i=(w->first+(y-w->top)/w->rh)*w->cols+(x-EX_SIDE)/w->cw;
  if (i<w->count) return i;
  return -1;
}

I64 ExDriveAt(CExplorer *w,I64 x,I64 y)
{//Number of the drive at x,y or -1.
  I64 i;
  if (x<0 || x>=60 || y<EX_TOP+16 || y>=EX_TOP+16+w->drive_rows*16) return -1;
  i=x/30*w->drive_rows+(y-EX_TOP-16)/16;
  if (i<StrLen(w->drives)) return i;
  return -1;
}

Bool ExDragging(CExplorer *w,I64 x,I64 y)
{//Has the mouse moved far enough from where an item was pressed?
  return w->drag && AbsI64(x-w->drag_x)+AbsI64(y-w->drag_y)>=EX_DRAG_MIN;
}

Bool ExMouseOn(CTask *task,I64 x,I64 y)
{//Is screen pixel x,y in this window, with no other window over it?
  return WinInside(x,y,task) && !IsPixCovered0(task,x,y);
}

I64 ExDropAt(CTask *task,CExplorer *w,I64 x,I64 y)
{//Where the dragged item would go: a folder, a drive or the Up button.
  I64 i,bw=task->pix_width/5;
  i=ExItemAt(w,x,y);
  if (i>=0 && w->place!=EX_BIN) {
    if (i!=w->drag-1 && w->items[i]->attr&RS_ATTR_DIR) return i;
    return EX_ON_NONE;
  }
  i=ExDriveAt(w,x,y);
  if (i>=0) return EX_ON_DRV-i;
  if (0<=y<EX_BTN && bw<=x<2*bw && !w->place && StrLen(w->path)>3) return EX_ON_UP;
  return EX_ON_NONE;
}

U0 ExText(CDC *dc,I64 x,I64 y,U8 *s,I64 max_w=2000)
{//Smooth text in dc->color, cut off after max_w dots. y: where an 8-dot letter would start.
  WFPrint(dc,x,y-4,s,max_w,dc->color&0x1FF);
}

U0 ExDriveIcon(CDC *dc,I64 x,I64 y,I64 kind)
{//A drive, 36 by 26: a box with a slot and a light. kind: first letter of ExDrives' word.
  I64 light=LTGREEN;
  WFBox(dc,x,y+4,36,22,BLACK);
  WFBox(dc,x+1,y+5,34,20,LTGRAY);
  WFBevel(dc,x+1,y+5,34,20);
  if (kind=='U') light=LTBLUE;
  if (kind=='C') {
    WFBox(dc,x+5,y+10,26,3,DKGRAY);
    WFBox(dc,x+5,y+13,26,2,WHITE);
  } else
    WFBox(dc,x+5,y+11,26,2,BLACK);
  WFBox(dc,x+26,y+18,5,3,light);
}

Bool ExGrey(CExplorer *w,I64 i)
{//Does button i do nothing now?
  if (!i && !w->depth) return TRUE;
  switch (w->place) {
    case EX_COMPUTER: return i==1 || i>3;
    case EX_BIN: return i>4 && !w->count;
  }
  return i>=5 && ((i!=5 && !w->writable) || (i==7 && !w->clip) || (i!=7 && !w->count));
}

U0 ExItem(CDC *dc,CExplorer *w,I64 i)
{
  CDirEntry *p=w->items[i];
  U8 *name=ExName(w,p);
  I64 x=EX_SIDE+i%w->cols*w->cw,y=w->top+(i/w->cols-w->first)*w->rh,
	cx=x+w->cw/2,n=MinI64(GrSmoothLen(name,FALSE),w->cw-6),ink=TH_WINDOW_TEXT;
  Bool dir=ToBool(p->attr&RS_ATTR_DIR);
  U8 st[64];
  if (i==w->sel) {
    WFBox(dc,x,y,w->cw,w->rh,TH_SELECT);
    ink=TH_SELECT_TEXT;
  } else if (i==w->drop) {
    WFBox(dc,x,y,w->cw,w->rh,LTCYAN);
    ink=BLACK;
  } else if (w->drop==EX_ON_HERE)
    ink=BLACK;
  else if (p->attr&RS_ATTR_HIDDEN && w->place!=EX_BIN)
    ink=TH_GRAY_TEXT;
  if (w->details) {
    dc->color=ink;
    ExText(dc,x+4,y+4,name,w->cw-208);
    if (w->place==EX_COMPUTER)
      ExText(dc,x+w->cw-200,y+4,"Drive");
    else if (dir)
      ExText(dc,x+w->cw-200,y+4,"Folder");
    else {
      StrPrint(st,"%d",p->size);	//Under each other: right-aligned
      ExText(dc,x+w->cw-104-GrSmoothLen(st,FALSE),y+4,st);
    }
    if (w->place!=EX_COMPUTER) {
      StrPrint(st,"%D",p->datetime);
      ExText(dc,x+w->cw-92,y+4,st);
    }
  } else {
    if (w->place==EX_COMPUTER) ExDriveIcon(dc,cx-18,y+6,*p->name);
    else if (Gr32On) {
      if (dir) GrIconFolder(dc,cx-18,y+6);
      else GrIconSheet(dc,cx-12,y+4,24,31);
    } else if (dir) {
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
    ExText(dc,cx-n/2,y+40,name,n);
  }
}

U0 ExTag(CDC *dc,CExplorer *w,I64 x,I64 y)
{//The name of what is dragged from w, beside the mouse.
  U8 *label;
  I64 n;
  if (!w->drag) return;
  label=ExName(w,w->items[w->drag-1]);
  n=MinI64(GrSmoothLen(label,FALSE),200);
  WFBox(dc,x+12,y+10,n+8,18,YELLOW);
  dc->color=BLACK;
  ExText(dc,x+16,y+15,label,n);
}

U0 ExDraw(CTask *task,CDC *dc)
{
  CExplorer *w=task->user_data;
  I64 pw=task->pix_width,foot=task->pix_height-EX_FOOT,
	bw=pw/5,i,x,y,n,mx,my;
  U8 *label,buf[STR_LEN];
  CDirEntry *p;
  if (!w) return;
  WFBox(dc,0,0,pw,task->pix_height,TH_BUTTON);
  if (ExTooSmall(task,w)) {
    dc->color=TH_BUTTON_TEXT;
    ExText(dc,4,4,"Enlarge Files");
    return;
  }
  ExLayout(task,w);
  mx=ms.pos.x-task->pix_left-task->scroll_x;
  my=ms.pos.y-task->pix_top-task->scroll_y;
  w->drop=EX_ON_NONE;
  if (ms.lb && ExDragging(w,mx,my)) {
    ex_drag_task=task;
    if (ExMouseOn(task,ms.pos.x,ms.pos.y))
      w->drop=ExDropAt(task,w,mx,my);
  } else if (ex_drag_task==task)
    ex_drag_task=NULL;
  else if (ms.lb && ex_drag_task && TaskValidate(ex_drag_task) &&
	ExMouseOn(task,ms.pos.x,ms.pos.y)) {	//Dragged here from another window
    w->drop=ExDropAt(task,w,mx,my);
    if (w->drop==EX_ON_NONE && !w->place) w->drop=EX_ON_HERE;
  }
  for (i=0;i<10;i++) {
    x=i%5*bw;
    y=i/5*EX_BTN;
    label=ex_labels[i];
    if (w->place==EX_BIN) label=ex_bin_labels[i];
    if (i==2 && w->details) label="Icons";
    WFBevel(dc,x,y,bw,EX_BTN-1,i==1 && w->drop==EX_ON_UP);
    dc->color=TH_BUTTON_TEXT;
    if (ExGrey(w,i)) dc->color=TH_GRAY_TEXT;
    ExText(dc,x+bw/2-GrSmoothLen(label,FALSE)/2,y+(EX_BTN-1-WF_LETTER)/2+4,label);
  }
  WFBevel(dc,0,2*EX_BTN,EX_SIDE,EX_BTN-1);
  dc->color=TH_BUTTON_TEXT;
  if (!w->writable) dc->color=TH_GRAY_TEXT;
  ExText(dc,4,2*EX_BTN+(EX_BTN-1-WF_LETTER)/2+4,"New dir");
  WFBox(dc,EX_SIDE,2*EX_BTN,pw-EX_SIDE,EX_BTN-1,TH_WINDOW);
  WFBevel(dc,EX_SIDE,2*EX_BTN,pw-EX_SIDE,EX_BTN-1,TRUE);
  dc->color=TH_WINDOW_TEXT;
  label=w->path;	//The end of a long path is what matters
  while (*label && GrSmoothLen(label,FALSE)>pw-EX_SIDE-10) label++;
  ExText(dc,EX_SIDE+5,2*EX_BTN+(EX_BTN-1-WF_LETTER)/2+4,label);
  dc->color=TH_BUTTON_TEXT;
  ExText(dc,4,EX_TOP+4,"Drives");
  for (i=0;w->drives[i];i++) {
    x=i/w->drive_rows*30;
    y=EX_TOP+16+i%w->drive_rows*16;
    dc->color=TH_BUTTON_TEXT;
    if (!w->place && *w->path==w->drives[i]) {
      WFBox(dc,x,y,30,16,TH_SELECT);
      dc->color=TH_SELECT_TEXT;
    } else if (w->drop==EX_ON_DRV-i) {
      WFBox(dc,x,y,30,16,LTCYAN);
      dc->color=BLACK;
    }
    StrPrint(buf,"%c:",w->drives[i]);
    ExText(dc,x+6,y+4,buf);
  }
  if (w->drop==EX_ON_HERE) i=LTCYAN;
  else i=TH_WINDOW;
  WFBox(dc,EX_SIDE,EX_TOP,pw-EX_SIDE,foot-EX_TOP,i);
  if (w->details) {
    WFBox(dc,EX_SIDE,EX_TOP,pw-EX_SIDE,16,TH_BUTTON);
    dc->color=TH_BUTTON_TEXT;
    ExText(dc,EX_SIDE+4,EX_TOP+4,"Name");
    ExText(dc,pw-104-GrSmoothLen("Size (bytes)",FALSE),EX_TOP+4,"Size (bytes)");
    if (w->place==EX_BIN) ExText(dc,pw-92,EX_TOP+4,"Deleted");
    else ExText(dc,pw-92,EX_TOP+4,"Date");
  }
  for (i=w->first*w->cols;i<MinI64(w->count,(w->first+w->rows)*w->cols);i++)
    ExItem(dc,w,i);
  WFBevel(dc,0,foot,pw,EX_FOOT,TRUE);
  dc->color=TH_BUTTON_TEXT;
  StrPrint(buf,"%d items",w->count);
  if (w->hidden) CatPrint(buf,", %d hidden",w->hidden);
  if (!w->place && !w->writable) CatPrint(buf,"  Read only");
  if (w->clip) {
    if (w->move) CatPrint(buf,"  Move ");
    else CatPrint(buf,"  Copy ");
    CatPrint(buf,"%s",StrLastOcc(w->clip,"/")+1);
  }
  ExText(dc,5,foot+6,buf,pw-10);
  if (w->count) {
    p=w->items[w->sel];
    if (w->place==EX_COMPUTER) *buf=0;
    else if (w->place==EX_BIN) StrCpy(buf,"Was  ");
    else StrPrint(buf,"%d bytes  ",p->size);
    ExText(dc,5,foot+6+WF_LETTER,buf);
    n=GrSmoothLen(buf,FALSE);
    label=ExName(w,p);
    if (w->place==EX_BIN) label=p->user_data;
    ExText(dc,5+n,foot+6+WF_LETTER,label,pw-10-n);
  } else if (w->place==EX_BIN) ExText(dc,5,foot+6+WF_LETTER,"The Recycle Bin is empty");
  else ExText(dc,5,foot+6+WF_LETTER,"Empty folder");
  if (ms.lb && ExDragging(w,mx,my))
    ExTag(dc,w,mx,my);
  else if (w->drop!=EX_ON_NONE && ex_drag_task->draw_it==&ExDraw)	//From another window
    ExTag(dc,ex_drag_task->user_data,mx,my);
}

Bool ExOther(CExplorer *w,I64 x,I64 y)
{//Let go at screen pixel x,y, outside this window. On another Files window? Then set drop_dir
//to the folder there. The other task can't run meanwhile: interrupts are off.
  CTask *task;
  CExplorer *o;
  I64 on,old_flags=GetRFlags;
  Free(w->drop_dir);
  w->drop_dir=NULL;
  CLI
  task=sys_winmgr_task->last_task;
  while (task!=sys_winmgr_task && TaskValidate(task)) {
    if (task!=Fs && task->draw_it==&ExDraw && ExMouseOn(task,x,y) && (o=task->user_data)) {
      if (!ExTooSmall(task,o)) {
	on=ExDropAt(task,o,x-task->pix_left-task->scroll_x,y-task->pix_top-task->scroll_y);
	if (on==EX_ON_UP) {
	  w->drop_dir=StrNew(o->path);
	  *StrLastOcc(w->drop_dir,"/")=0;
	  if (StrLen(w->drop_dir)<3) CatPrint(w->drop_dir,"/"); //As in ExDropped
	} else if (on<=EX_ON_DRV)
	  w->drop_dir=MStrPrint("%c:/",o->drives[EX_ON_DRV-on]);
	else if (on>=0)
	  w->drop_dir=StrNew(o->items[on]->full_name);
	else if (!o->place)
	  w->drop_dir=StrNew(o->path);
	if (w->drop_dir) w->drop_id=ExId(o,w->drop_dir);
	w->drop_task=task;
	w->drop_num=task->task_num;
      }
      break;
    }
    task=task->last_task;
  }
  SetRFlags(old_flags);
  if (w->drop_dir && !StrCmp(w->drop_dir,w->path)) {	//It is there already
    Free(w->drop_dir);
    w->drop_dir=NULL;
  }
  return w->drop_dir!=NULL;
}

I64 ExClick(CExplorer *w,I64 x,I64 y,I64 msg)
{
  I64 pw=Fs->pix_width,i;
  if (msg==MSG_MS_L_UP) {
    w->drop=EX_ON_NONE;
    if (ExDragging(w,x,y)) {
      if (ExMouseOn(Fs,x+Fs->pix_left+Fs->scroll_x,y+Fs->pix_top+Fs->scroll_y))
	w->drop=ExDropAt(Fs,w,x,y);
      else if (ExOther(w,x+Fs->pix_left+Fs->scroll_x,y+Fs->pix_top+Fs->scroll_y))
	w->drop=EX_ON_HERE;
    }
    i=w->drag;
    w->drag=0;
    if (w->drop==EX_ON_NONE) return 0;
    w->sel=i-1;
    return EX_DROP;
  }
  w->drag=0;
  if (ExTooSmall(Fs,w) || x<0 || x>=pw || y<0 || y>=Fs->pix_height-EX_FOOT) return 0;
  if (y<2*EX_BTN) {
    if (x<5*(pw/5)) {
      i=y/EX_BTN*5+x/(pw/5);
      if (ExGrey(w,i)) {
	if (w->place) return 0;	//In a folder the command says why not
      }
      if (w->place==EX_BIN)
	switch (i) {
	  case 4: case 6: case 8: return 0;
	  case 5: return 'o';
	  case 7: return 'e';
	}
      return ex_keys[i];
    }
  } else if (y<EX_TOP) {
    if (x<EX_SIDE) return 'd';
    return 'a';
  } else if (x<EX_SIDE) {
    i=ExDriveAt(w,x,y);
    if (i>=0) return w->drives[i];
  } else {
    i=ExItemAt(w,x,y);
    if (i>=0) {
      w->sel=i;
      if (msg==MSG_MS_L_DOWN && !w->place) {
	w->drag_x=x;
	w->drag_y=y;
	w->drag=i+1;
      }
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
    case SC_DELETE:
      if (sc&SCF_SHIFT) return EX_FOR_GOOD;
      return '-';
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

U0 ExDropped(CExplorer *w)
{//Item sel was dropped on w->drop, or on drop_dir in another window. There is no undo, so ask first.
  U8 *src=w->items[w->sel]->full_name,*dir,*dst;
  I64 i,on=w->drop,id;
  CDoc *doc;
  if (on==EX_ON_HERE)
    dir=StrNew(w->drop_dir);
  else if (on==EX_ON_UP) {
    dir=StrNew(w->path);
    *StrLastOcc(dir,"/")=0;
    if (StrLen(dir)<3) CatPrint(dir,"/"); //"C:" had the root's slash before
  } else if (on<=EX_ON_DRV)
    dir=MStrPrint("%c:/",w->drives[EX_ON_DRV-on]);
  else
    dir=StrNew(w->items[on]->full_name);
  id=ExId(w,dir);
  if (on==EX_ON_HERE) id=w->drop_id;
  if (FMSameDisk(dir,id) && FMWriteCheck(dir)) {
    doc=DocNew;
    StrCpy(doc->filename.name,"Drop");
    doc->flags|=DOCF_ESC_CANCELS;
    DocPrint(doc,"%$$Q\nto %$$Q\n\n",StrLastOcc(src,"/")+1,dir);
    if (w->writable)
      DocPrint(doc,"  $$BT,\"MOVE HERE\",LE=1,RE=1$$\n\n\n");
    DocPrint(doc,"  $$BT,\"COPY HERE\",LE=2,RE=2$$\n\n\n");
    DocPrint(doc,"  $$BT,\"CANCEL\",LE=0,RE=0$$\n");
    i=PopUpMenu(doc);
    DocDel(doc);
    if (i==1 || i==2) {
      dst=FMJoin(dir,StrLastOcc(src,"/")+1);
      FMTransfer(src,dst,i==1,ExId(w,src),id);
      Free(dst);
      if (on==EX_ON_HERE && TaskValidate(w->drop_task) && w->drop_task->task_num==w->drop_num &&
	    w->drop_task->draw_it==&ExDraw)
	TaskMsg(w->drop_task,0,MSG_KEY_DOWN,'g',0,0);	//Show it there
    }
  }
  Free(dir);
}

U0 ExStill()
{//The list is about to change: stop drawing it, and wait until the screen task is done with it.
  if (Fs->draw_it) {
    Fs->draw_it=NULL;
    Refresh;
  }
}

U0 ExDropClicks()
{//Forget clicks on Files from while it was asking, but keep keys typed ahead.
  I64 i,n=0,code,a,b,keys[32];
  while (code=ScanMsg(&a,&b,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN|1<<MSG_MS_L_UP|
	1<<MSG_MS_L_D_DOWN|1<<MSG_MS_R_UP))
    if (code==MSG_KEY_DOWN && n<32) {
      keys[n++]=a;
      keys[n++]=b;
    }
  for (i=0;i<n;i+=2)
    TaskMsg(Fs,0,MSG_KEY_DOWN,keys[i],keys[i+1],0);
}

Bool ExKeeps(I64 key)
{//Commands that ask in a window of their own. Files stays visible behind it.
  return key=='-' || key=='v' || key=='x' || key==EX_DROP || key==EX_FOR_GOOD ||
	key=='o' || key=='e';
}

Bool ExActs(I64 key)
{//Commands that change something on the disk the list came from, or remember something of it
  return key=='y' || key=='d' || key=='r' || key=='-' || key=='o' || key=='c' || key=='x' ||
	key=='v' || key==EX_DROP || key==EX_FOR_GOOD;
}

Bool ExPlaceKey(CExplorer *w,I64 key)
{//Commands that mean something where there is no folder.
  switch (key) {
    case 'A'...'Z':
    case 'a':
    case 'b':
    case 'u':
    case 'l':
    case 'g':
    case 'h':
    case CH_CTRLM:
    case CH_SPACE:
      return TRUE;
    case '-':
    case 'o':
    case 'e':
    case EX_FOR_GOOD:
      return w->place==EX_BIN;
  }
  return FALSE;
}

Bool ExOldDisk(U8 *name)
{//An Atari's floppy, as one file. Its reader is loaded only when one is opened
  U8 *ext=StrLastOcc(name,".");
  if (!ext) return FALSE;
  if (!StrICmp(ext,".ATR")) return TRUE;
  if (!StrICmp(ext,".XFD")) return TRUE;
  return FALSE;
}

public CTask *music_task=NULL;	//The music player's window, if it is open
public U8 *music_next=NULL;	//Songs for it, one a line. The player takes them and frees this

Bool ExSong(U8 *name)
{
  U8 *ext=StrLastOcc(name,".");
  if (!ext) return FALSE;
  return !StrICmp(ext,".MOD");
}

U0 ExMusic(U8 *file)
{//Play it in the player that is open, or in a new one
  U8 *look,*old=music_next;
  if (old) {			//It hasn't taken the last one yet
    music_next=MStrPrint("%s\n%s",old,file);
    look=music_next;
    music_next=AStrNew(look);
    Free(look);
    Free(old);
  } else
    music_next=AStrNew(file);
  if (music_task && TaskValidate(music_task)) WinToTop(music_task);
  else {
    look=WinNewLook;
    User("WinBorder(ON);%sDocClear;#include \"::/Programs/MusicPlayer/Run\"\nExit;\n",look);
    Free(look);
  }
}

U0 ExCommand(CExplorer *w,I64 key)
{
  CDirEntry *p=NULL;
  U8 root[4],*dst,*on;
  CEdFileName fn;
  CHashFun *f;
  U0 (*put)(U8 *name,I64 val);
  Bool (*hide)(U8 *name,Bool on);
  if (w->count) p=w->items[w->sel];
  if (w->place && !ExPlaceKey(w,key)) return;
  on=w->path;
  if (w->place && p) on=p->full_name;
  if (ExActs(key) && (p || !w->place) && !FMSameDisk(on,ExId(w,on))) key='g';	//Only read it again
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
      if (w->place==EX_COMPUTER) return;
      if (w->place || StrLen(w->path)<=3) ExGo(w,EX_COMPUTER_NAME);
      else ExGo(w,"..");
      return;
    case 'l':
      w->details=!w->details;
      w->reveal=TRUE;
      return;
    case 'g': break;
    case 'w':	//Show hidden files, or not
      ex_show_hidden=!ex_show_hidden;
      if (f=HashFind("SetNumPut",Fs->hash_table,HTT_FUN)) {	//The settings load after Files
	put=f->exe_addr;
	(*put)("show_hidden",ex_show_hidden);
      }
      break;
    case 'y':	//Hide it, or show it again
      if (!p || !FMWriteCheck(w->path)) return;
      hide=FMKernelFun("FileHide");
      if (!hide || !(*hide)(p->full_name,!(p->attr&RS_ATTR_HIDDEN)))
	PopUpOk("Hiding works on FAT drives only.");
      break;
    case EX_DROP:
      ExDropped(w);
      break;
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
      else if (ExOldDisk(p->name)) {
	dst=WinNewLook;
	User("WinBorder(ON);%sDocClear;#include \"::/Programs/OldDisks/Load\"\nOldDisk(\"%Q\");Exit;\n",dst,p->full_name);
	Free(dst);
      } else if (ExSong(p->name)) ExMusic(p->full_name);
      else if (!StrNICmp(p->full_name+1,":/Documents/",12)) Plain(p->full_name); //Not made here: $$ is only a letter
      else Ed(p->full_name);
      break;
    case 'd':
      FMNameDialog(w->path,NULL,ExId(w,w->path));
      break;
    case 'r':
      if (p) FMNameDialog(w->path,p,ExId(w,w->path));
      break;
    case '-':
      if (!p) return;
      if (w->place==EX_BIN) {
	if (FMConfirm("Delete for good:",p->name) && FMSameDisk(p->full_name,ExId(w,p->full_name))) {
	  if (!BinDel(p)) PopUpOk("Could not delete all of it.");
	  BinListSave(*p->full_name);
	  BinCount;
	}
      } else
	FMRemove(p->full_name,ToBool(p->attr&RS_ATTR_DIR),FALSE,ExId(w,p->full_name));
      break;
    case EX_FOR_GOOD:
      if (!p) return;
      if (w->place==EX_BIN) {
	ExCommand(w,'-');
	return;
      }
      FMRemove(p->full_name,ToBool(p->attr&RS_ATTR_DIR),TRUE,ExId(w,p->full_name));
      break;
    case 'o':	//Put back
      if (w->place!=EX_BIN || !p) return;
      BinBack(p);
      break;
    case 'e':	//Empty
      if (w->place!=EX_BIN || !p) return;
      StrPrint(root,"%d",MinI64(w->count,999));
      if (FMConfirm("Empty the Recycle Bin for good? Items:",root) && ExSameDisks(w)) BinEmpty;
      break;
    case 'c':
    case 'x':
      if (p && (key=='c' || FMWriteCheck(w->path))) {
	ExStill;
	Free(w->clip);
	w->clip=StrNew(p->full_name);
	w->clip_id=ExId(w,p->full_name);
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
      if (FMTransfer(w->clip,dst,w->move,w->clip_id,ExId(w,w->path)) && w->move) {
	ExStill;
	Free(w->clip);
	w->clip=NULL;
      }
      Free(dst);
      break;
    default: return;
  }
  ExStill;
  if (!w->place && !Cd(w->path)) {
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
	"  HideOrShow(,'y');"
	"  Delete(,,SC_DELETE);"
	"  DeleteForGood(,,SC_DELETE|SCF_SHIFT);"
	"  PutBack(,'o');"
	"  EmptyRecycleBin(,'e');"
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
	"  ShowHiddenFiles(,'w');"
	"  Refresh(,'g');"
	"  Tree(,'t');"
	"}"
	"Help {"
	"  Help(,,SC_F1);"
	"}";

public U0 Explorer(U8 *path=NULL)
{//Desktop Files. Keep FileMgr available for its tree, menus and picker modes.
//path: a folder, "My Computer" or "Recycle Bin". Without it, the current folder.
  CExplorer w;
  I64 a,b,msg,key,old_data=Fs->user_data,old_inhibit=Fs->win_inhibit;
  CDoc *doc=DocNew,*put=DocPut,*display=DocDisplay;
  CMenu *menu=MenuPush(exMenu);
  MemSet(&w,0,sizeof(CExplorer));
  SettingsPush;
  AutoComplete;
  doc->parent_doc=put;
  Fs->put_doc=Fs->display_doc=doc;
  if (path && !ExPlace(path)) Cd(path);
  w.path=DirCur;
  if (path && ExPlace(path)) {
    Free(w.path);
    w.path=StrNew(path);
  }
  try {
    ExRead(&w);
    while (TRUE) {
      DocCursor;
      DocScroll;
      LBtr(&Fs->vert_scroll.flags,WSSf_SET_TO_POS);
      ExLayout(Fs,&w);
      Fs->user_data=&w;
      Fs->draw_it=&ExDraw;
      //The window manager turns a double-click into Esc, which closed Files.
      Fs->win_inhibit=old_inhibit|WIF_SELF_MS_L|WIF_SELF_MS_R;
      do {
	msg=GetMsg(&a,&b,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN|
	      1<<MSG_MS_L_UP|1<<MSG_MS_L_D_DOWN|1<<MSG_MS_R_UP);
	if (msg==MSG_KEY_DOWN)
	  key=ExKey(&w,a,b);
	else
	  key=ExClick(&w,a,b,msg);
      } while (!key);
      Fs->draw_it=NULL;
      do Refresh; //Until the button is up: the Esc comes then
      while (msg!=MSG_KEY_DOWN && (ms.lb || ms.rb));
      Refresh;
      Fs->win_inhibit=old_inhibit;
      Fs->user_data=old_data;
      if (key==CH_ESC || key==CH_SHIFT_ESC) break;
      if (key==CH_SPACE && w.place==EX_BIN) key='o';	//Opening one: offer to put it back
      if (ExKeeps(key)) {
	w.drag=0;
	Fs->user_data=&w;
	Fs->draw_it=&ExDraw;
      } else {
	DocScroll(ON);
	DocCursor(ON);
	Fs->cur_menu=menu->next;	//What a file opens in has its own menu
      }
      ExCommand(&w,key);
      Fs->cur_menu=menu;
      if (ExKeeps(key)) {
	ExStill;
	Fs->user_data=old_data;
	ExDropClicks;
      }
      DocClear;
    }
  } catch
    Fs->catch_except=TRUE;
  Fs->win_inhibit=old_inhibit;
  Fs->draw_it=NULL;
  Refresh;
  if (ex_drag_task==Fs) ex_drag_task=NULL;
  Fs->user_data=old_data;
  Fs->put_doc=put;
  Fs->display_doc=display;
  SettingsPop;
  Fs->cur_menu=menu;
  MenuPop;
  DocDel(doc);
  ExFree(&w);
  Free(w.path);
  Free(w.clip);
  Free(w.drop_dir);
  while (w.depth) Free(w.history[--w.depth]);
}
