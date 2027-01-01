//Pick.HC - how long until PopUpPickFile shows its list? For video_vm.py
F64 vp_t;
U0 VpAsk(I64) {Free(PopUpPickFile("C:/Home"));}
CTask *VpList()
{//The window with the list, once it is there
  CTask *t=sys_winmgr_task->next_task;
  while (t!=sys_winmgr_task) {
    if (t->display_doc && t->display_doc->desc=='FileMan') return t;
    t=t->next_task;
  }
  return NULL;
}
U0 VpTime()
{
  CTask *t,*l;
  CDirEntry *d;
  CDocEntry *e;
  I64 i,n=0,frames;
  F64 t0;
  for (i='C';i<='D';i++) {
    t0=tS;
    if (i=='C') d=FilesFind("C:/*",FUF_RECURSE);
    else d=FilesFind("D:/*",FUF_RECURSE);
    "only reading the folders of %c: %0.2f s\n",i,tS-t0;
    DirTreeDel(d);
  }
  for (i=0;i<3;i++) {
    frames=winmgr.updates;
    t0=tS;
    t=Spawn(&VpAsk,NULL,"Ask",,Fs);
    while (!(l=VpList) && tS-t0<120) Sleep(5);
    vp_t=tS-t0;
    frames=winmgr.updates-frames;
    if (l) {
      n=0;
      e=l->display_doc->head.next;
      while (e!=l->display_doc) {
	n++;
	e=e->next;
      }
      "picker: list there after %0.2f s, %d pictures meanwhile, %d entries\n",vp_t,frames,n;
    } else
      "picker: nothing after %0.0f s\n",vp_t;
    Sleep(400);
    if (l) Kill(l);
    if (TaskValidate(t)) Kill(t);
    Sleep(400);
  }
}
;
