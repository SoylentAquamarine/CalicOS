//ScrnWc.HC - write combining for the screen's memory, to measure what it brings. All is put back.
//  ExeFile("C:/Home/ScrnWc.HC");	It starts by itself. Needs ScrnRep.HC and DrawTime.HC in C:/Home too.
//
//What it does, after ScrnRep and DrawTime as usual:
// 1. Checks: PAT there, entry 4 of it as the processor starts with (WB), no page in the kernel's tables
//    uses an entry from 4 up, every running core answers. If not, it says so and changes nothing.
// 2. Sets entry 4 to write combining on every running core, in the order of the processor manuals: caches
//    off and empty, address memory (TLB) empty, the register, both again, caches on.
// 3. Maps the screen a second time, at new addresses, through entry 4. Only the screen's own 4 KB pages: no
//    page has anything else in it. The old mapping and that of all devices stay as they are.
// 4. The display driver uses the new addresses, and the same times are taken.
// 5. Puts back: the driver's address, no second mapping, the old PAT on every core.
//16 bytes at a time is measured too, before and with write combining. The kernel leaves SSE switched off, so
//each such picture switches it on for its core (CR4 bit 9) and off again, with interrupts off in between: no
//other program runs meanwhile, and nobody else uses those registers.
//Nothing is stored: a restart is as before. Over SSH the watchdog first: a wrong step can hang it.

#include "C:/Home/ScrnRep"
#include "C:/Home/DrawTime"

#ifndef SC_WC_LOADED	//As in ScrnRep.HC
#define SC_WC_LOADED	1

asm {
_SC_PAT_SET::	//I64 new value: for the core it runs on. Not called where there is no PAT
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	PUSHFD
	CLI
	DU8	0x0F,0x20,0xC0;		//MOV RAX,CR0
	MOV	RSI,RAX
	BTS	RAX,30			//CD: caches take nothing new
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
	MOV	ECX,0x277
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
_SC_COPY16::	//U8 *dst,U8 *src,I64 n: n bytes, a multiple of 16; dst too
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	PUSHFD
	CLI
	MOV	RDI,U64 SF_ARG1[RBP]
	MOV	RSI,U64 SF_ARG2[RBP]
	MOV	RCX,U64 SF_ARG3[RBP]
	DU8	0x0F,0x20,0xE0;		//MOV RAX,CR4
	MOV	RDX,RAX
	BTS	RAX,9			//OSFXSR
	DU8	0x0F,0x22,0xE0;		//MOV CR4,RAX
@@05:	DU8	0xF3,0x0F,0x6F,0x06;	//MOVDQU XMM0,[RSI]
	DU8	0x66,0x0F,0x7F,0x07;	//MOVDQA [RDI],XMM0
	ADD	RSI,16
	ADD	RDI,16
	SUB	RCX,16
	JA	@@05
	DU8	0x0F,0xAE,0xF8;		//SFENCE
	MOV	RAX,RDX
	DU8	0x0F,0x22,0xE0;		//MOV CR4,RAX
	POPFD
	POP	RDI
	POP	RSI
	POP	RBP
	RET1	24
_SC_CR3_AGAIN::		//All addresses are looked up anew
	DU8	0x0F,0x20,0xD8;
	DU8	0x0F,0x22,0xD8;
	RET
_SC_CR0::
	DU8	0x0F,0x20,0xC0;
	RET
_SC_CR4::
	DU8	0x0F,0x20,0xE0;
	RET
_SC_SFENCE::
	DU8	0x0F,0xAE,0xF8;
	RET
}
_extern _SC_PAT_SET U0 ScPatSet(I64 val);
_extern _SC_COPY16 U0 ScCopy16(U8 *dst,U8 *src,I64 n);
_extern _SC_CR3_AGAIN U0 ScCr3Again();
_extern _SC_CR0 I64 ScCr0();
_extern _SC_CR4 I64 ScCr4();
_extern _SC_SFENCE U0 ScSFence();

#define SC_WINDOW	0x40000000	//1 GB of addresses, one entry in the third table
#define SC_BIG		0x200000

I64 sc_old=0,sc_new=0;		//PAT. sc_new 0: not switched on
I64 sc_cores=0;			//So many were changed, from 0 up
I64 *sc_slot=NULL,sc_slot_was=0;	//The entry for the window
U8 *sc_window=NULL,*sc_screen=NULL,*sc_base_was=NULL;
I64 *sc_tab=NULL;		//Three tables of 4 KB, the task Adam's: they may outlive this one

I64 ScPatJob(I64 val)
{//Runs on the core it is for. What is there afterwards
  ScPatSet(val);
  return ScRdMsr(MSR_PAT);
}

I64 ScPatRead(I64)
{
  return ScRdMsr(MSR_PAT);
}

Bool ScOnCore(I64 (*fp)(I64 val),I64 val,I64 core,I64 *_res)
{//Waits for it. A core that doesn't answer in 10 seconds: FALSE, and the job stays there
  CJob *j;
  F64 end=tS+10;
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

I64 ScUses()
{//How many pages of the kernel's tables use a PAT entry from 4 up?
  I64 a,b,c,d,n=0,*t4=ScCr3&~0xFFF,*t3,*t2,*t1;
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

U0 ScTlb()
{//The window's addresses are forgotten on this core. Nobody else uses them
  I64 i;
  for (i=0;i<SC_WINDOW;i+=SC_BIG) InvlPg(sc_window+i);	//In case they were global
  ScCr3Again;
}

Bool ScMap()
{//The screen's pages once more, through PAT entry 4
  I64 i,n=1,from=efi_fb->fb,to=(from+efi_fb->pitch*efi_fb->height*4+0xFFF)&~0xFFF,
	first=from&~(SC_BIG-1),big,page,*t3,*small;
  if (from&0xFFF || to-first>SC_WINDOW) {
    "The screen's memory doesn't begin with a page\n";
    return FALSE;
  }
  if (!(sc_window=Mem64DevAlloc(&n))) {
    "No addresses left\n";
    return FALSE;
  }
  t3=ScCr3&~0xFFF;	//The first table, and from it the second
  t3=t3[sc_window(I64)>>39&511]&0xFFFFFFFFFF000;
  sc_slot=t3+(sc_window(I64)>>30&511);
  sc_slot_was=*sc_slot;
  if (!sc_tab) sc_tab=CAllocAligned(0x3000,0x1000,adam_task);
  MemSet(sc_tab,0,0x3000);
  small=sc_tab+512;	//A table for the first and one for the last piece
  i=0;
  for (big=first;big<to;big+=SC_BIG) {
    if (big>=from && big+SC_BIG<=to)
      sc_tab[i]=big|0x1083;	//There, writable, large page, PAT
    else {
      for (page=0;page<512;page++)
	if (from<=big+page*0x1000<to) small[page]=big+page*0x1000|0x83;	//There, writable, PAT
      sc_tab[i]=small(I64)|3;
      small+=512;
    }
    i++;
  }
  *sc_slot=sc_tab(I64)|3;
  ScTlb;
  sc_screen=sc_window+(from-first);
  return TRUE;
}

public Bool ScWcOff()
{//Everything as it was. Can be called at any time, also twice
  I64 i,res;
  Bool ok=TRUE;
  if (sc_base_was) {	//First nobody may use the addresses any more
    efi_fb_base=sc_base_was;
    sc_base_was=NULL;
    ScSFence;
  }
  if (sc_slot) {
    *sc_slot=sc_slot_was;
    sc_slot=NULL;
    ScTlb;
    Mem64DevFree(sc_window,1);
    sc_window=sc_screen=NULL;
  }
  if (sc_new) {
    for (i=0;i<sc_cores;i++)
      if (!ScOnCore(&ScPatJob,sc_old,i,&res) || res!=sc_old) {
	"Core %d: the old PAT is NOT back\n",i;
	ok=FALSE;
      }
    sc_cores=0;
    sc_new=0;
  }
  VGAFlush;	//The whole picture once more, the old way
  return ok;
}

public Bool ScWcOn()
{//FALSE: nothing was changed, or what was is put back
  I64 i,n,res;
  if (sc_new) return TRUE;
  if (!disp_drv || disp_drv!=&disp_fb || Gs->num || !ScHas(5) || !ScHas(16)) {
    "No write combining: needs a UEFI screen, the first core and a processor with PAT\n";
    return FALSE;
  }
  sc_old=ScRdMsr(MSR_PAT);
  if (sc_old>>32&0xFF!=6) {
    "No write combining: PAT entry 4 isn't WB: %016X\n",sc_old;
    return FALSE;
  }
  if (n=ScUses) {
    "No write combining: %d pages use PAT entries from 4 up\n",n;
    return FALSE;
  }
  for (i=0;i<mp_cnt;i++)
    if (!ScOnCore(&ScPatRead,0,i,&res) || res!=sc_old) {
      "No write combining: core %d doesn't answer or has another PAT\n",i;
      return FALSE;
    }
  sc_new=sc_old&~(0xFF<<32)|1<<32;
  for (i=0;i<mp_cnt;i++) {
    sc_cores=i+1;
    if (!ScOnCore(&ScPatJob,sc_new,i,&res) || res!=sc_new) {
      "No write combining: core %d didn't take it\n",i;
      ScWcOff;
      return FALSE;
    }
  }
  if (!ScMap) {
    ScWcOff;
    return FALSE;
  }
  sc_base_was=efi_fb_base;
  efi_fb_base=sc_screen;
  return TRUE;
}

public U0 ScrnWc()
{
  F64 t0=tS;
  Bool ok;
  U8 *b;
  if (disp_drv==&disp_fb && !Gs->num && ScHas(24) && ScHas(26)) {	//FXSAVE and SSE2
    dt_copy16=&ScCopy16;
    b=MAlloc(efi_fb->pitch*efi_fb->height*4);
    "\nAs it is now:\n";
    DtWay("16 bytes",dt_copy16,b);
    Free(b);
    DtRow("Nothing changed",FALSE);
    "CR0 %X, CR4 %X\n",ScCr0,ScCr4;
  }
  if (!ScWcOn) {
    dt_copy16=NULL;
    return;
  }
  "\nWrite combining ON, %d cores, PAT %016X, the screen also at %X\n",sc_cores,ScRdMsr(MSR_PAT),sc_screen;
  "Its page entry there: %X, %d pages use entry 4. CR0 %X, CR4 %X\n",ScWalk(sc_screen),ScUses,ScCr0,ScCr4;
  try {
    dt_most=0;
    dt_page=FALSE;
    DtRow("Nothing changed",FALSE);
    DtRow("Everything changed",TRUE);
    DtWays;
    "Held up the others for %0.3f ms at most while drawing\n",dt_most*1000;
  } catch {
    Fs->catch_except=TRUE;
    "It stopped with an exception\n";
  }
  ok=ScWcOff;
  dt_page=TRUE;
  dt_copy16=NULL;
  "Write combining OFF, all put back: %d, PAT %016X, %0.1f s\n",ok,ScRdMsr(MSR_PAT),tS-t0;
  DtRow("Nothing changed",FALSE);
  DtRow("Everything changed",TRUE);
  "CR0 %X, CR4 %X\n",ScCr0,ScCr4;
  "ScrnWc: done\n";
}
#endif
ScrnWc;
