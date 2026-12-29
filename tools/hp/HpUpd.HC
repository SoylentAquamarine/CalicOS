//HpUpd.HC - bring the HP's NVMe (L:) up to the stick's system (C:), keeping L:'s own settings.
//Runs as a task; HpUpdRep shows progress. Then L:/KernelNew.BIN.C (NVME-tagged) and L:/TRYNEW.
I64 hpu_step=0;
U8 hpu_msg[256];
hpu_msg[0]=0;

U8 *HpuKeep(U8 *name,I64 *n)
{
  if (FileFind(name))
    return FileRead(name,n);
  *n=0;
  return NULL;
}

U0 HpuPut(U8 *name,U8 *b,I64 n)
{
  if (b)
    FileWrite(name,b,n);
}

U0 HpUpdTask(I64)
{
  I64 n1,n2,n3,n4,n,i,tags=0;
  U8 *cfg=HpuKeep("L:/Home/NetCfg.TXT",&n1),*fw=HpuKeep("L:/Home/FwRules.TXT",&n2),
	*reg=HpuKeep("L:/Home/Registry.HC.Z",&n3),*set=HpuKeep("L:/Home/Settings.TXT",&n4),*k;
  U8 *dirs[8];
  CDirEntry *e;
  dirs[0]="Adam";dirs[1]="Apps";dirs[2]="Compiler";dirs[3]="Demo";
  dirs[4]="Doc";dirs[5]="Kernel";dirs[6]="Misc";dirs[7]="Home";
  for (i=0;i<8;i++) {
    hpu_step=i+1;
    StrPrint(hpu_msg,"copying %s",dirs[i]);
    CopyTree(MStrPrint("C:/%s",dirs[i]),MStrPrint("L:/%s",dirs[i]));
  }
  hpu_step=9;
  StrCpy(hpu_msg,"root files");
  e=FilesFind("C:/*.Z");
  while (e) {
    Copy(MStrPrint("C:/%s",e->name),MStrPrint("L:/%s",e->name));
    e=e->next;
  }
  HpuPut("L:/Home/NetCfg.TXT",cfg,n1);
  HpuPut("L:/Home/FwRules.TXT",fw,n2);
  HpuPut("L:/Home/Registry.HC.Z",reg,n3);
  HpuPut("L:/Home/Settings.TXT",set,n4);
  hpu_step=10;
  StrCpy(hpu_msg,"kernel");
  k=FileRead("C:/Kernel.BIN.C",&n);
  for (i=0;i<n-16;i++)
    if (k[i]=='C' && !MemCmp(k+i,"CALICOS-DEV-",12) && !MemCmp(k+i+12,"USB!",4)) {
      MemCpy(k+i+12,"NVME",4);
      tags++;
    }
  if (tags) {
    FileWrite("L:/KernelNew.BIN.C",k,n);
    FileWrite("L:/TRYNEW","1",1);
    StrPrint(hpu_msg,"done, %d tag(s)",tags);
  } else
    StrCpy(hpu_msg,"FAILED: no tag in the kernel");
  hpu_step=99;
}

U0 HpUpdRep()
{
  "step %d %s\n",hpu_step,hpu_msg;
}

Spawn(&HpUpdTask,NULL,"HpUpd");
