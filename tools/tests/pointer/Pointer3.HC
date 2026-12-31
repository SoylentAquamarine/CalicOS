U8 *zo=CAlloc(4096);
U0 Ptr3(I64)
{//With a real mouse of QEMU's, moved from outside
  I64 m,u,x,y,n=0,*mv,big=0,lx;
  while (!desktop_drawn) Sleep(200);
  Sleep(2500);
  x=ms.pos.x;y=ms.pos.y;
  while (ms.pos.x==x && ms.pos.y==y) Sleep(10);
  Sleep(200);
  mv=HashFind("wm_ptr_moves",adam_task->hash_table,HTT_GLBL_VAR)(CHashGlblVar *)->data_addr;
  m=*mv;u=winmgr.updates;x=ms.pos.x;y=ms.pos.y;
  Sleep(2000);
  CatPrint(zo,"2 seconds, real mouse: pictures %d, pointer alone %d, from %d,%d to %d,%d\n",winmgr.updates-u,*mv-m,x,y,ms.pos.x,ms.pos.y);
  FileWrite("::/Home/Out.TXT",zo,StrLen(zo));
}
Spawn(&Ptr3,NULL,"Ptr3");
