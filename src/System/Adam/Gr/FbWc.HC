//Write combining for the screen's memory: the processor collects what is written there and sends it in
//large pieces. Measured on 1 January 2027: a copy to the screen went from 3.5 to 0.33 ms on the HP
//(640x480) and from 21 to 4.2 ms on the MacBook (1440x900). Included from GrDisp.HC.
//
//How: entry 4 of the processor's PAT register, which no page used, becomes "write combining" on every core,
//and the screen's own pages are mapped once more through it. All other device memory stays as it was, and
//so does the first mapping of the screen. A program's own page tables (ring 3) never use entry 4: no flag
//in Ring3.HC has its bit. Only the first core draws. A core without the new entry would write uncached.
//
//It is only for the standard desktop: not for the command line or safe mode, numbers 2 to 4 in the start
//menu. The file C:/etc/ScrnWc.TXT holds one word and the computer it is about:
//  ok     a desktop came up with it on this computer
//  try    being tried in this start. Found at a start: that one before didn't come up, so this one is without
//  wait   it was without, the next one tries again
//  last   the second try. Found at a start: off from then on
//  off    stays off. Anybody can write this word alone into the file. Delete the file to try again

#define FW_PAT		0x277
#define FW_FILE		"::/etc/ScrnWc.TXT"
#define FW_BIG		0x200000
#define FW_WINDOW	0x40000000

asm {
_FW_RDMSR::	//I64 number. Only called for registers that CPUID says are there
	PUSH	RBP
	MOV	RBP,RSP
	MOV	RCX,U64 SF_ARG1[RBP]
	DU8	0x0F,0x32;		//RDMSR
	SHL	RDX,32
	MOV	EAX,EAX
	OR	RAX,RDX
	POP	RBP
	RET1	8
_FW_CR3::
	DU8	0x0F,0x20,0xD8;		//MOV RAX,CR3
	RET
_FW_CR3_AGAIN::	//All addresses are looked up anew
	DU8	0x0F,0x20,0xD8;
	DU8	0x0F,0x22,0xD8;
	RET
_FW_PAT_SET::	//I64 new value, for the core it runs on. The order is that of the processor manuals: caches
//off and empty, address memory (TLB) empty, the register, both again, caches on
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	PUSHFD
	CLI
	DU8	0x0F,0x20,0xC0;		//MOV RAX,CR0
	MOV	RSI,RAX
	BTS	RAX,30			//CD
	BTR	RAX,29			//NW
	DU8	0x0F,0x22,0xC0;		//MOV CR0,RAX
	WBINVD
	DU8	0x0F,0x20,0xE0;		//MOV RAX,CR4
	MOV	RDI,RAX
	BTR	RAX,7			//PGE: global pages leave the TLB too
	DU8	0x0F,0x22,0xE0;		//MOV CR4,RAX
	DU8	0x0F,0x20,0xD8;		//MOV RAX,CR3
	DU8	0x0F,0x22,0xD8;		//MOV CR3,RAX
	MOV	RAX,U64 SF_ARG1[RBP]
	MOV	RDX,RAX
	SHR	RDX,32
	MOV	ECX,FW_PAT
	WRMSR
	WBINVD
	DU8	0x0F,0x20,0xD8;		//MOV RAX,CR3
	DU8	0x0F,0x22,0xD8;		//MOV CR3,RAX
	MOV	RAX,RDI
	DU8	0x0F,0x22,0xE0;		//MOV CR4,RAX
	MOV	RAX,RSI
	DU8	0x0F,0x22,0xC0;		//MOV CR0,RAX
	POPFD
	POP	RDI
	POP	RSI
	POP	RBP
	RET1	8
}
_extern _FW_RDMSR I64 FwRdMsr(I64 msr);
_extern _FW_CR3 I64 FwCr3();
_extern _FW_CR3_AGAIN U0 FwCr3Again();
_extern _FW_PAT_SET U0 FwPatSet(I64 val);

public Bool efi_wc=FALSE;	//The picture is written with write combining
U8 *fw_why="not tried";		//Why not
Bool fw_trying=FALSE;		//FwGood writes the "ok"
U8 fw_key[64];			//This computer and screen

I64 FwPatGet()
{
  return FwRdMsr(FW_PAT);
}

Bool FwAlready(I64 from,I64 to)
{//Do the firmware's range registers give all of the screen write combining? Then the first mapping has it too:
//its page bits leave the choice to them
  I64 i,base,mask,addrs=0xFFFFFFFFFF000,res=FALSE,def=FwRdMsr(0x2FF);	//Default type, and bit 11: in use
  CRAXRBCRCXRDX r;
  CPUId(0x80000000,&r);
  if (r.rax&0xFFFFFFFF>=0x80000008) {
    CPUId(0x80000008,&r);
    addrs=(1<<(r.rax&0xFF)-1)&~0xFFF;
  } else
    addrs=0xFFFFFF000;
  if (!Bt(&def,11)) return FALSE;
  for (i=FwRdMsr(0xFE)&0xFF;i>0;i--) {
    base=FwRdMsr(0x200+2*(i-1));
    mask=FwRdMsr(0x201+2*(i-1));
    if (Bt(&mask,11)) {
      mask&=addrs;
      if (from&mask==base&mask && (to-1)&mask==base&mask) {
	if (base&0xFF!=1) return FALSE;	//Another type over it
	res=TRUE;
      } else if (from<=base&addrs<to) return FALSE;	//A part is different
    }
  }
  return res;
}

I64 FwJobGet(I64)
{
  return FwPatGet;
}

I64 FwJobSet(I64 val)
{
  FwPatSet(val);
  return FwPatGet;
}

Bool FwOnCore(I64 (*fp)(I64 val),I64 val,I64 core,I64 *_res)
{//Run it on that core and wait. One that doesn't answer in 2 seconds: FALSE
  CJob *j;
  F64 end=tS+2;
  if (core==Gs->num) {
    *_res=(*fp)(val);
    return TRUE;
  }
  j=JobQue(fp,val,core,0);
  while (!Bt(&j->flags,JOBf_DONE) && tS<end) Sleep(1);
  if (!Bt(&j->flags,JOBf_DONE)) return FALSE;
  *_res=JobResGet(j);
  return TRUE;
}

I64 FwUses()
{//How many pages of the kernel's tables use a PAT entry from 4 up? The bit for it is 12 in a large page's
//entry and 7 in a small one's. In a table's entry 7 says "large page"
  I64 a,b,c,d,n=0,*t4=FwCr3&~0xFFF,*t3,*t2,*t1;
  for (a=0;a<512;a++)
    if (t4[a]&1) {
      t3=t4[a]&0xFFFFFFFFFF000;
      for (b=0;b<512;b++)
	if (t3[b]&1) {
	  if (t3[b]&0x80) {
	    if (t3[b]&0x1000) n++;
	  } else {
	    t2=t3[b]&0xFFFFFFFFFF000;
	    for (c=0;c<512;c++)
	      if (t2[c]&1) {
		if (t2[c]&0x80) {
		  if (t2[c]&0x1000) n++;
		} else {
		  t1=t2[c]&0xFFFFFFFFFF000;
		  for (d=0;d<512;d++)
		    if (t1[d]&1 && t1[d]&0x80) n++;
		}
	      }
	  }
	}
    }
  return n;
}

U8 *FwMap(I64 from,I64 size)
{//The screen's pages once more, through PAT entry 4, at new addresses. NULL if that can't be done. Large pages
//only where all of one is the screen's, so that nothing else is in them
  I64 i=0,k,n=1,to=(from+size+0xFFF)&~0xFFF,first=from&~(FW_BIG-1),big,page,*t,*tab,*small;
  U8 *window;
  if (from&0xFFF || to-first>FW_WINDOW || !(window=Mem64DevAlloc(&n))) return NULL;
  t=FwCr3&~0xFFF;
  t=t[window(I64)>>39&511]&0xFFFFFFFFFF000;
  tab=CAllocAligned(0x3000,0x1000,adam_task);
  small=tab+512;	//A table for the first and one for the last piece
  for (big=first;big<to;big+=FW_BIG) {
    if (big>=from && big+FW_BIG<=to)
      tab[i]=big|0x1083;	//There, writable, large page, PAT
    else {
      for (k=0;k<512;k++) {
	page=big+k<<12;
	if (from<=page<to) small[k]=page|0x83;	//There, writable, PAT
      }
      tab[i]=small(I64)|3;
      small+=512;
    }
    i++;
  }
  t[window(I64)>>30&511]=tab(I64)|3;
  for (i=0;i<FW_WINDOW;i+=FW_BIG) InvlPg(window+i);
  FwCr3Again;
  return window+(from-first);
}

Bool FwPut(U8 *st)
{//Write the file. A disk that refuses must stop neither the start nor the desktop. FALSE: it isn't written
  Bool res=FALSE;
  try
    res=ToBool(FileWrite(FW_FILE,st,StrLen(st)));
  catch
    if (Fs->except_ch=='NvIO' || Fs->except_ch=='BlkDev') {
      LogPut(LP_FILES,LL_ERROR,"C:/etc/ScrnWc.TXT couldn't be written");
      Fs->catch_except=TRUE;
    }
  return res;
}

Bool FwNote(U8 *word)
{
  U8 buf[96];
  StrPrint(buf,"%s %s\n",word,fw_key);
  return FwPut(buf);
}

Bool FwMay()
{//Go by the file, and write down what is tried. See the top
  U8 *st=NULL,*p,*word="try";
  Bool res=TRUE;
  if (FileFind(FW_FILE)) st=FileRead(FW_FILE);
  if (st) {
    for (p=st;*p;p++)
      if (*p=='\n' || *p=='\r') *p=0;	//Only the first line
    if (!StrNICmp(st,"off",3)) {
      fw_why="switched off in C:/etc/ScrnWc.TXT";
      res=FALSE;
    } else if ((p=StrFirstOcc(st," ")) && !StrCmp(p+1,fw_key)) {
      *p=0;
      if (!StrCmp(st,"ok")) word=NULL;
      else if (!StrCmp(st,"try")) {
	fw_why="the start before this one tried it and no desktop came up";
	FwNote("wait");
	res=FALSE;
      } else if (!StrCmp(st,"last")) {
	fw_why="two starts with it brought no desktop. Delete C:/etc/ScrnWc.TXT to try again";
	FwPut("off\n");
	res=FALSE;
      } else if (!StrCmp(st,"wait")) word="last";
    }	//Else another computer's, or nothing we know: try
    Free(st);
  }
  if (res && word) {
    if (FwNote(word))
      fw_trying=TRUE;
    else {
      fw_why="the disk can't be written, so a failed try couldn't be noticed";
      res=FALSE;
    }
  }
  return res;
}

public U0 FwGood()
{//The desktop is there. If the disk refuses the "ok", the next start finds "try" and is without, and the one
//after that tries again: one disk error costs one start. Only if the "ok" of that second try is refused too is it off
  if (fw_trying) {
    fw_trying=FALSE;
    FwNote("ok");
  }
}

U8 *FwStart(I64 from,I64 size)
{//Write combining for the screen at FROM. Its new address, or NULL: then nothing is different from before
  I64 i,res,old,new;
  U8 *a=NULL;
  CRAXRBCRCXRDX r;
  CPUId(1,&r);
  StrPrint(fw_key,"%X-%X-%X",r.rax&0xFFFFFFFF,from,size);
  if (sys_boot_blk!=1) fw_why="only for the standard desktop";
  else if (!Bt(&r.rdx,5) || !Bt(&r.rdx,16)) fw_why="this processor has no PAT";
  else if (Bt(&r.rdx,12) && FwAlready(from,from+size)) fw_why="not needed: the firmware gave it to the screen";
  else if (Gs->num) fw_why="not the first core";
  else if (FileFind("::/Temp/SelfBuild.HC")) fw_why="the system is being built";
  else if (!DrvIsWritable) fw_why="the disk can't be written, so a failed try couldn't be noticed";
  else {
    old=FwPatGet;
    new=old&~(0xFF<<32)|1<<32;
    fw_why=NULL;
    if (old!=new && old>>32&0xFF!=6) fw_why="PAT entry 4 has another use";
    else if (FwUses) fw_why="pages already use PAT entry 4";
    for (i=0;i<mp_cnt && !fw_why;i++)
      if (!FwOnCore(&FwJobGet,0,i,&res) || res!=old) fw_why="a core doesn't answer, or has another PAT";
    if (!fw_why && FwMay) {
      for (i=0;i<mp_cnt && !fw_why;i++)
	if (!FwOnCore(&FwJobSet,new,i,&res) || res!=new) fw_why="a core didn't take the new PAT";
      if (!fw_why && !(a=FwMap(from,size))) fw_why="no addresses for it";
      if (!a) {	//Put back. Nothing was mapped with it
	for (i=0;i<mp_cnt;i++) FwOnCore(&FwJobSet,old,i,&res);
	if (fw_trying) FwPut("off\n");
	fw_trying=FALSE;
      }
    }
  }
  if (a) {
    efi_wc=TRUE;
    fw_why="on";
  }
  return a;
}
