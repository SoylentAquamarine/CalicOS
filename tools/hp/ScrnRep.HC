//ScrnRep.HC - how does the processor treat the screen's memory? Only reads, changes nothing.
//  ExeFile("C:/Home/ScrnRep.HC");		It starts by itself. Again: ScrnRep;
//
//It prints the PAT register, the default memory type and the range registers (MTRRs) that cover the
//screen, and the page bits in use. The processor says by CPUID which of these registers it has, and only
//those are read: reading one that isn't there would be a fault.


#ifndef SC_REP_LOADED	//Loaded before by this session: the assembler's labels can't be there twice. Just start it again
#define SC_REP_LOADED	1
#define MSR_PAT		0x277
#define MSR_MTRR_CAP	0xFE
#define MSR_MTRR_DEF	0x2FF
#define MSR_MTRR_BASE	0x200	//And the mask at the next number, for each range

asm {
_SC_RDMSR::	//I64 number
	PUSH	RBP
	MOV	RBP,RSP
	MOV	RCX,U64 SF_ARG1[RBP]
	DU8	0x0F,0x32;	//RDMSR
	SHL	RDX,32
	MOV	EAX,EAX
	OR	RAX,RDX
	POP	RBP
	RET1	8
_SC_CR3::
	DU8	0x0F,0x20,0xD8;	//MOV RAX,CR3
	RET
}
_extern _SC_RDMSR I64 ScRdMsr(I64 msr);
_extern _SC_CR3 I64 ScCr3();

Bool ScHas(I64 bit)
{//A bit of CPUID 1, EDX: 5 RDMSR and WRMSR, 12 MTRRs, 16 PAT
  CRAXRBCRCXRDX r;
  CPUId(0,&r);
  if (r.rax&0xFFFFFFFF<1) return FALSE;
  CPUId(1,&r);
  return Bt(&r.rdx,bit);
}

U8 *ScType(I64 t)
{
  switch (t) {
    case 0: return "UC";
    case 1: return "WC";
    case 4: return "WT";
    case 5: return "WP";
    case 6: return "WB";
    case 7: return "UC-";
  }
  return "?";
}

I64 ScPhysMask()
{//The address bits this processor has, from bit 12 up
  CRAXRBCRCXRDX r;
  I64 bits=36;
  CPUId(0x80000000,&r);
  if (r.rax&0xFFFFFFFF>=0x80000008) {
    CPUId(0x80000008,&r);
    bits=r.rax&0xFF;
  }
  return (1<<bits-1)&~0xFFF;
}

I64 ScRanges(I64 from,I64 size,Bool say=TRUE)
{//The type the range registers give to this memory. -1: not one type, or no such registers
  I64 i,n,def,base,mask,t,res=-1,phys=ScPhysMask,bytes;
  if (!ScHas(5) || !ScHas(12)) {
    if (say) "No range registers\n";
    return -1;
  }
  n=ScRdMsr(MSR_MTRR_CAP)&0xFF;
  def=ScRdMsr(MSR_MTRR_DEF);
  if (say) "%d range registers, default type %s, ranges %d, on %d\n",n,ScType(def&0xFF),def>>10&1,def>>11&1;
  if (!Bt(&def,11)) return 0;	//Switched off: all memory is uncached
  for (i=0;i<n;i++) {
    mask=ScRdMsr(MSR_MTRR_BASE+1+2*i);
    if (Bt(&mask,11)) {	//In use
      base=ScRdMsr(MSR_MTRR_BASE+2*i);
      t=base&0xFF;
      base&=phys;
      mask&=phys;
      bytes=(~mask&(phys|0xFFF))+1;
      if (say) "  range %d: %010X, %d MB, %s",i,base,bytes>>20,ScType(t);
      if (from&mask==base&mask || from<base<from+size) {
        if (say) "  <- the screen";
        if (from&mask!=base&mask || (from+size-1)&mask!=base&mask) {
          if (say) " (only a part)";
        }
        if (res<0) res=t;
        else if (res && t!=res) {        //Two over each other: uncached wins, then write-through
          if (!t) res=0;
          else if (t==4 || res==4) res=4;
          else
            res=0;
        }
      }
      if (say) "\n";
    }
  }
  if (res<0) res=def&0xFF;
  return res;
}

I64 ScWalk(I64 v)
{//The page table entry for address V. Bit 0 clear: none
  I64 *t=ScCr3&~0xFFF,e,l;
  for (l=39;l>=12;l-=9) {
    e=t[v>>l&511];
    if (!(e&1)) return 0;
    if (l==12 || l<39 && e&0x80) {
      if (l==12 && e&0x80) e|=0x1000;		//Small page: PAT is bit 7. Large: bit 12
      else if (l==12) e&=~0x1000;
      return e;
    }
    t=e&0xFFFFFFFFFF000;
  }
  return 0;
}

public U0 ScrnRep()
{
  I64 pat=0x0007040600070406,i,e,size,t;
  if (!efi_fb) {
    "ScrnRep: no UEFI screen.\n";
    return;
  }
  size=efi_fb->pitch*efi_fb->height*4;
  "Screen at %010X, %d KB. Processor registers: read/write %d, ranges %d, PAT %d. Cores running: %d\n",
	efi_fb->fb,size>>10,ScHas(5),ScHas(12),ScHas(16),mp_cnt;
  if (ScHas(5) && ScHas(16)) {
    pat=ScRdMsr(MSR_PAT);
    "PAT %016X:",pat;
    for (i=0;i<8;i++) " %d %s",i,ScType(pat>>(i*8)&7);
    "\n";
  }
  t=ScRanges(efi_fb->fb,size);
  if (t>=0) "The ranges say for the screen: %s\n",ScType(t);
  e=ScWalk(efi_fb_base);
  i=(e>>3&3)+(e>>12&1)*4;	//PWT, PCD, PAT
  "Its page: PWT %d, PCD %d, PAT %d, so entry %d, %s. Page size in the kernel: %d MB\n",
	e>>3&1,e>>4&1,e>>12&1,i,ScType(pat>>(i*8)&7),mem_page_size>>20;
  "ScrnRep: done\n";
}
#endif
ScrnRep;
