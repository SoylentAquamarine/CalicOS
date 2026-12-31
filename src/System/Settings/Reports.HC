//Reports.HC - what this computer has, in plain words, for Start > System.
//The full technical report is under Details in each window: click it to open.

U0 RpDetails()
{//What is printed from here to RpEnd is folded away
  "\n$$TR,\"Details\"$$\n$$ID,2$$";
}

U0 RpEnd()
{
  "$$ID,-2$$\n";
  DocTop;
  ViewOnly;
}

U0 RpSize(I64 n)
{//Bytes as people say them. Disks are sold in thousands, memory in 1024s: this is the first
  if (n>=1000000000000) "%0.1f TB",n/1000000000000.0;
  else if (n>=10000000000) "%d GB",(n+500000000)/1000000000;
  else if (n>=1000000000) "%0.1f GB",n/1000000000.0;
  else "%d MB",(n+500000)/1000000;
}

U0 RpMem(I64 n)
{
  if (n>=10*1024*1024*1024) "%d GB",(n+1<<29)>>30;
  else if (n>=1024*1024*1024) "%0.1f GB",n/1073741824.0;
  else if (n>=1024*1024) "%d MB",n>>20;
  else "%d KB",(n+1023)>>10;
}

U0 RpCpuName(U8 *st)
{//The name the processor gives itself. st: 64 bytes
  CRAXRBCRCXRDX r;
  I64 i;
  U8 *src,*dst;
  *st=0;
  CPUId(0x80000000,&r);
  if (r.rax&0xFFFFFFFF<0x80000004) return;
  for (i=0;i<3;i++) {
    CPUId(0x80000002+i,&r);
    st(U32 *)[i*4]=r.rax;
    st(U32 *)[i*4+1]=r.rbx;
    st(U32 *)[i*4+2]=r.rcx;
    st(U32 *)[i*4+3]=r.rdx;
  }
  st[48]=0;
  src=dst=st;			//Some are padded with spaces
  while (*src) {
    if (*src!=CH_SPACE || dst!=st && dst[-1]!=CH_SPACE) *dst++=*src;
    src++;
  }
  if (dst!=st && dst[-1]==CH_SPACE) dst--;
  *dst=0;
}

public U0 RpComputer()
{//Start > System > Processors and drives
  U8 name[64],*st;
  I64 i,j,type;
  CDrv *dv,*d;
  CBlkDev *bd;
  Bool first;
  RpCpuName(name);
  "$$PURPLE$$Processor$$FG$$\n";
  if (*name) "  %s\n",name;
  if (mp_cnt==1) "  1 core";
  else "  %d cores",mp_cnt;
  ", %0.1f GHz\n",cnts.time_stamp_freq/1000000000.0;
  "\n$$PURPLE$$Drives$$FG$$\n";
  for (i=0;i<DRVS_NUM;i++) {
    dv=&blkdev.drvs[i];
    if (dv->dv_signature==DRV_SIGNATURE_VAL) {
      bd=dv->bd;
      first=TRUE;			//A disk once, at its first drive
      for (j=0;j<i;j++) {
	d=&blkdev.drvs[j];
	if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==bd) first=FALSE;
      }
      if (first) {
	st=DrvModelNum(Drv2Let(dv));
	if (st && *st) "  %s\n",st;
	else if (bd->type==BDT_RAM) "  In memory\n";
	else if (UsbLet && blkdev.let_to_drv[UsbLet-'A']->bd==bd) "  USB stick or disk\n";
	else if (bd->type==BDT_ATAPI) "  CD or DVD drive\n";
	else if (bd->type==BDT_ISO_FILE_READ || bd->type==BDT_ISO_FILE_WRITE) "  A disk image\n";
	else "  Disk\n";
	Free(st);
	for (j=i;j<DRVS_NUM;j++) {
	  d=&blkdev.drvs[j];
	  if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==bd) {
	    "    %C:  ",Drv2Let(d);
	    RpSize(d->size*BLK_SIZE);
	    type=d->fs_type&FSG_TYPE_MASK;
	    ", %Z",type,"ST_DRV_TYPES";
	    if (Bt(&d->fs_type,FStf_DISABLE)) ", ejected";
	    if (Drv2Let(d)==blkdev.boot_drv_let) ", CalicOS started from here";
	    '\n';
	  }
	}
      }
    }
  }
  RpDetails;
  CPURep;
  DrvRep;
  RpEnd;
}

I64 RpTaskMem(CTask *task)
{
  I64 n=task->code_heap->alloced_u8s;
  if (task->data_heap!=task->code_heap) n+=task->data_heap->alloced_u8s;
  return n;
}

public U0 RpMemory()
{//Start > System > Memory
  I64 i,j,k,n=0,used=sys_code_bp->used_u8s,all=sys_code_bp->alloced_u8s,size[64],s;
  U8 *names=CAlloc(64*STR_LEN),*st,buf[STR_LEN];
  CTask *task;
  if (sys_data_bp) {
    used+=sys_data_bp->used_u8s;
    all+=sys_data_bp->alloced_u8s;
  }
  if (sys_high_bp) {
    used+=sys_high_bp->used_u8s;
    all+=sys_high_bp->alloced_u8s;
  }
  "$$PURPLE$$Memory for CalicOS$$FG$$\n  ";
  RpMem(all);
  ", of which ";
  RpMem(used);
  " in use (%d%%)\n\n$$PURPLE$$Who uses most$$FG$$\n",used*100/all;
  PUSHFD
  CLI			//No task may leave in between
  for (i=0;i<mp_cnt;i++) {
    task=cpu_structs[i].seth_task;
    do {
      if (!TaskValidate(task)) break;
      s=RpTaskMem(task);
      k=n;
      while (k>0 && size[k-1]<s) k--;	//Largest first
      if (k<64) {
	for (j=MinI64(n,63);j>k;j--) {
	  size[j]=size[j-1];
	  MemCpy(names+j*STR_LEN,names+(j-1)*STR_LEN,STR_LEN);
	}
	size[k]=s;
	st=names+k*STR_LEN;
	if (task==adam_task) StrCpy(st,"CalicOS itself");
	else if (task==wmTopTask) StrCpy(st,"Desktop");
	else if (task==cpu_structs[i].seth_task) StrPrint(st,"Processor core %d",i+1);
	else if (*task->task_title) MemCpy(st,task->task_title,STR_LEN-1);
	else MemCpy(st,task->task_name,TASK_NAME_LEN);
	st[STR_LEN-1]=0;
	if (n<64) n++;
      }
      task=task->next_task;
    } while (task!=cpu_structs[i].seth_task);
  }
  POPFD
  for (i=0;i<n && i<10;i++) {
    MemCpy(buf,names+i*STR_LEN,STR_LEN);
    for (j=0;buf[j];j++)
      if (buf[j]=='$$') buf[j]='_';	//Not a command to the page
    buf[28]=0;
    "  %-30s",buf;
    RpMem(size[i]);
    '\n';
  }
  Free(names);
  RpDetails;
  MemRep;
  RpEnd;
}

public U0 RpUsb()
{//Start > System > USB devices
  "$$PURPLE$$USB devices$$FG$$\n";
  UsbNames;
  RpDetails;
  UsbRep;
  RpEnd;
}
