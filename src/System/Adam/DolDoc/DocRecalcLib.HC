#help_index "DolDoc"

I64 DocCharDist(CDoc *doc,I64 x,I64 y)
{
#assert FONT_WIDTH==FONT_HEIGHT
  return (SqrI64(doc->x-x)+SqrI64(doc->y-y))*FONT_WIDTH*FONT_WIDTH;
}

U0 DocDelToNum(CDoc *doc,I64 num)
{
  CDocEntry *doc_e=doc->head.next,*doc_e2;
  while (num-->0 && doc_e!=doc) {
    doc_e2=doc_e->next;
    if (!(doc_e->de_flags & (DOCEF_HOLD|DOCEF_FILTER_SKIP))) {
      if (doc_e==doc->cur_entry) {
	doc->cur_entry=doc_e2;
	doc->cur_col=doc_e2->min_col;
      }
      DocEntryDel(doc,doc_e);
    }
    doc_e=doc_e2;
  }
}

U0 DocDelToEntry(CDoc *doc,CDocEntry *clear_entry,Bool clear_holds)
{
  CDocEntry *doc_e=doc->head.next,*doc_e2;
  while (doc_e!=doc) {
    doc_e2=doc_e->next;
    if (!(doc_e->de_flags & (DOCEF_HOLD|DOCEF_FILTER_SKIP))||clear_holds) {
      if (doc_e==doc->cur_entry) {
	doc->cur_entry=doc_e2;
	doc->cur_col=doc_e2->min_col;
      }
      DocEntryDel(doc,doc_e);
    }
    if (doc_e==clear_entry)
      break;
    doc_e=doc_e2;
  }
}

//A document's letters. tall: each line is two rows of the text layer, see ATTRF_TALL_TOP.
U0 DocTextChar(CTask *task,Bool tall,Bool border,I64 x,I64 y,I64 d)
{
  if (tall) {
    TextChar(task,border,x,2*y,d&~ATTRF_UNDERLINE|ATTRF_TALL_TOP);
    TextChar(task,border,x,2*y+1,d|ATTRF_TALL_BOTTOM);
  } else
    TextChar(task,border,x,y,d);
}

U0 DocTextLenStr(CTask *task,Bool tall,I64 x,I64 y,I64 len,I64 attr,U8 *s)
{
  if (tall) {
    TextLenStr(task,x,2*y,len,attr&~ATTRF_UNDERLINE|ATTRF_TALL_TOP,s);
    TextLenStr(task,x,2*y+1,len,attr|ATTRF_TALL_BOTTOM,s);
  } else
    TextLenStr(task,x,y,len,attr,s);
}

U0 DocTextLenAttrStr(CTask *task,Bool tall,I64 x,I64 y,I64 len,U32 *_attr)
{
  I64 i;
  if (tall)
    for (i=0;i<len;i++)
      DocTextChar(task,TRUE,FALSE,x+i,y,_attr[i]);
  else
    TextLenAttrStr(task,x,y,len,_attr);
}

U0 DocTextLenAttr(CTask *task,Bool tall,I64 x,I64 y,I64 len,I64 attr)
{
  if (tall) {
    TextLenAttr(task,x,2*y,len,attr);
    TextLenAttr(task,x,2*y+1,len,attr);
  } else
    TextLenAttr(task,x,y,len,attr);
}

U0 DocBorderLstDraw(CDoc *doc)
{
  CTask *win_task=doc->win_task;
  I64 i,y=-1,attr=win_task->border_attr<<8;
  U64 ch;
  CDoc *tmpl=doc;
  CD3I64 saved_scroll;
  while (tmpl && tmpl->doc_signature==DOC_SIGNATURE_VAL) {
    y+=(Bsr(tmpl->desc)+7)>>3+1; //StrLen+1
    tmpl=tmpl->parent_doc;
  }
  tmpl=doc;
  if (y>win_task->win_height)
    y=win_task->win_height;
  WinScrollNull(win_task,&saved_scroll);
  while (tmpl && tmpl->doc_signature==DOC_SIGNATURE_VAL) {
    ch=tmpl->desc;
    i=(Bsr(ch)+7)>>3;	//StrLen
    ch=EndianI64(ch<<((8-i)<<3));
    attr=win_task->border_attr<<8;
    while (i-- && y>0) {
      TextChar(win_task,TRUE,-1,--y,attr+ch&0xFF);
      ch>>=8;
    }
    y--;
    tmpl=tmpl->parent_doc;
  }
  WinScrollRestore(win_task,&saved_scroll);
}

public U0 DocTop(CDoc *doc=NULL)
{//Move cursor, cur_entry, to top.
  Bool unlock;
  if (!doc && !(doc=DocPut))
    return;
  unlock=DocLock(doc);
  doc->cur_entry=doc->head.next;
  doc->cur_col=doc->cur_entry->min_col;
  doc->x=0;
  doc->y=0;
  doc->line_start_col=0;
  doc->top_line_num=0;

  DocFormFwd(doc);
  DocRecalc(doc);
  if (unlock)
    DocUnlock(doc);
}

public U0 DocCenter(CDoc *doc=NULL,I64 recalc_flags=RECALCt_NORMAL)
{//Center win on doc cursor, cur_entry.
  Bool unlock;
  CTask *task;
  if (!doc && !(doc=DocPut))
    return;
  unlock=DocLock(doc);
  task=doc->win_task;
  DocRecalc(doc,recalc_flags);
  if (!(doc->flags&DOCF_BORDER_DOC))
    doc->top_line_num=doc->y-(task->win_height*FONT_HEIGHT/WinRowHeight(task)+1)>>1;
  if (unlock)
    DocUnlock(doc);
}

public U0 DocBottom(CDoc *doc=NULL)
{//Move cursor, cur_entry, to bottom.
  Bool unlock;
  if (!doc && !(doc=DocPut))
    return;
  unlock=DocLock(doc);
  doc->cur_entry=doc;
  doc->cur_col=0;
  DocRecalc(doc);
  if (unlock)
    DocUnlock(doc);
}

public U0 DocClear(CDoc *doc=NULL,Bool clear_holds=FALSE)
{//Clear all doc entries, except +H, hold entries.
  Bool unlock;
  if (!doc && !(doc=DocPut))
    return;
  unlock=DocLock(doc);
  DocBottom(doc);
  if (clear_holds)
    DocPrint(doc,"$$CL+H$$");
  else
    DocPrint(doc,"$$CL$$");
  DocRecalc(doc);
  if (unlock)
    DocUnlock(doc);
}

public Bool DocCursor(Bool show=OFF,CDoc *doc=NULL)
{//Show or hide cursor.
  if (!doc && !(doc=DocPut))
    return FALSE;
  return !LBEqu(&doc->flags,DOCf_HIDE_CURSOR,!show);
}

public Bool DocHighlightCursor(Bool show=OFF,CDoc *doc=NULL)
{//Highlight or Don't highlight cursor.
  if (!doc && !(doc=DocPut))
    return FALSE;
  return !LBEqu(&doc->flags,DOCf_DONT_HIGHLIGHT_CURSOR,!show);
}

public Bool DocScroll(Bool val=OFF,CDoc *doc=NULL)
{//Turn scroll bars OFF/ON.
  if (!doc && !(doc=DocPut))
    return FALSE;
  return !LBEqu(&doc->flags,DOCf_NO_SCROLL_BARS,!val);
}

public U0 DocCollapse(Bool collapse=TRUE,CDoc *doc=NULL)
{//Collapse or uncollapse all tree widgets.
  CDocEntry *doc_e;
  Bool unlock;
  if (!doc && !(doc=DocPut))
    return;
  unlock=DocLock(doc);
  doc_e=doc->head.next;
  while (doc_e!=doc) {
    if (doc_e->de_flags&DOCEF_TREE)
      BEqu(&doc_e->de_flags,DOCEf_CHECKED_COLLAPSED,collapse);
    doc_e=doc_e->next;
  }
  DocRecalc(doc);
  if (unlock)
    DocUnlock(doc);
}

#help_index "DolDoc/Cmd Line (Typically);Cmd Line (Typically)"
public I64 DocMax(I64 i=I64_MAX)
{//Set max document entries. (Cmd line buffer size.)
//Adjusts the size of the cmd line buf.
  //Normally, the cmd line deletes entries
  //when more are added and the old scroll up.
  //See $LK,"max_entries",A="FF:::/System/Adam/DolDoc/DocTerm.HC,max_entries"$.
  I64 res;
  CDoc *doc;
  if (doc=DocPut) {
    res=doc->max_entries;
    doc->max_entries=i;
    return res;
  } else
    return 0;
}

U0 DocTitleSet(CTask *task,CDoc *doc)
{//The window title is the document's file name. Pop-up lists and forms have no file.
  if (doc->flags&DOCF_FORM && !StrCmp(doc->filename.name,blkdev.tmp_filename))
    StrCpy(task->task_title,"Choose");
  else
    MemCpy(task->task_title,doc->filename.name,STR_LEN-1);
}

#help_index "DolDoc/Task;StdOut/Task"
U0 DocUpdateTaskDocs(CTask *task)
{//This is called from $LK,"GrUpdateTaskWin",A="MN:GrUpdateTaskWin"$() by the winmgr at 30fps.
  CDoc *doc;
  CD3I64 saved_scroll;
  if (task->border_src==BDS_CUR_DRV && task->cur_dv)
    task->border_attr=DrvTextAttrGet(Drv2Let(task->cur_dv));
  if (task->title_src==TTS_TASK_NAME)
    StrCpy(task->task_title,task->task_name);
  if ((doc=DocDisplay(task)) && !(doc->flags&DOCF_DONT_SHOW)) {
    if (task->border_src==BDS_ED_FILENAME_DRV)
      task->border_attr=DrvTextAttrGet(*doc->filename.name);
    if (task->title_src==TTS_ED_FILENAME)
      DocTitleSet(task,doc);
    DocRecalc(doc,RECALCt_TO_SCRN|RECALCF_HAS_CURSOR);
  }
  if ((doc=DocBorder(task)) && !(doc->flags&DOCF_DONT_SHOW)) {
    WinScrollNull(task,&saved_scroll);
    DocRecalc(doc,RECALCt_TO_SCRN);
    WinScrollRestore(task,&saved_scroll);
  }
}

U0 DocPopUpPlace(CDoc *doc,CTask *task,I64 w,I64 h,I64 *_left,I64 *_top)
{//A question or chooser that is as large as its text opens over the middle of the window that
//asks. The size settles in a few rounds. From then on it stays where it is, or is dragged to.
  CTask *p=task->parent_task;
  I64 l,t;
  if (doc->flags&DOCF_PLACED || !WinFramed(task) || !TaskValidate(p) || p->popup_task!=task)
    return;
  w=MinI64(w,WinAreaRight-WinAreaLeft-1-wf_rgt);	//DocRecalc cuts it off there too, else it's never in its place
  h=MinI64(h,WinAreaBot-wf_bot-wf_top-WinAreaTop);
  l=ClampI64((p->win_left+p->win_right-w)/2,WinAreaLeft+1,MaxI64(WinAreaLeft+1,WinAreaRight-wf_rgt-w));
  t=ClampI64((p->win_top+p->win_bottom-h)/2,WinAreaTop+wf_top,MaxI64(WinAreaTop+wf_top,WinAreaBot-wf_bot-h));
  if (l==task->win_left && t==task->win_top && task->win_right==l+w && task->win_bottom==t+h)
    doc->flags|=DOCF_PLACED;
  *_left=l;
  *_top=t;
}
