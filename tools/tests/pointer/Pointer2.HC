U8 *qo=CAlloc(4096);
I64 eat_n=0;
U0 Eat(I64)
{//Takes everything and catches nothing
  while (TRUE) {
    MAlloc(0x100000);
    eat_n++;
  }
}
Bool EfiSame()
{//Is what went to the screen the same as the picture, no old pointer left?
  I64 x,y,bad=0,c;
  for (y=0;y<GR_HEIGHT;y++)
    for (x=0;x<GR_WIDTH;x++) {
      c=gr.dc2->body[y*gr.dc2->width_internal+x];
      if (c!=TC_MARK) c&=15;
      if (c!=efi_cache[y*GR_WIDTH+x]) bad++;
    }
  return !bad;
}
U0 Ptr2(I64)
{
  I64 i,m,u,free0,free1;
  CTask *t;
  while (!desktop_drawn) Sleep(200);
  Sleep(2500);
  m=*HashFind("wm_ptr_moves",adam_task->hash_table,HTT_GLBL_VAR)(CHashGlblVar *)->data_addr(I64 *);
  u=winmgr.updates;
  for (i=0;i<250;i++) {MsSet(50+i*2,60+i);Sleep(8);}
  CatPrint(qo,"2 seconds moving: pictures %d, pointer alone %d\n",winmgr.updates-u,
	*HashFind("wm_ptr_moves",adam_task->hash_table,HTT_GLBL_VAR)(CHashGlblVar *)->data_addr(I64 *)-m);
  MsSet(638,478);Sleep(300);MsSet(0,0);Sleep(300);
  CatPrint(qo,"corners passed; screen same as picture %d\n",EfiSame);
  free0=sys_code_bp->alloced_u8s-sys_code_bp->used_u8s;
  t=Spawn(&Eat,NULL,"Eat");
  for (i=0;i<100 && TaskValidate(t);i++) Sleep(100);
  Sleep(500);
  free1=sys_code_bp->alloced_u8s-sys_code_bp->used_u8s;
  CatPrint(qo,"hungry task: took %d MB, gone %d; free before %d MB, after %d MB\n",eat_n,!TaskValidate(t),free0>>20,free1>>20);
  u=winmgr.updates;Sleep(1000);
  CatPrint(qo,"pictures in the second after it %d\n",winmgr.updates-u);
  FileWrite("::/Home/Out.TXT",qo,StrLen(qo));
}
Spawn(&Ptr2,NULL,"Ptr2");
