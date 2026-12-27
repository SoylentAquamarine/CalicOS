//ApTrap.HC - catch a CPU fault quietly, for bringing up the other cores on the HP. While on,
//the first fault (#DE #UD #NP #SS #GP #PF) on any core is recorded and that core halts, instead
//of entering the debugger (which hangs a UEFI machine: it switches to VGA text mode).
//  ExeFile("C:/Home/ApTrap.HC"); ApTrapOn; ...test...; ApTrapRep; ApTrapOff;
//Record: [0] faults seen, [1] RIP, [2] error code (or RIP again), [3] RSP, [4] vector,
//[5] CR2, [6] APIC ID of the core.

I64 *aptrap=CAlloc(64);
U8 *aptrap_old[32];
U8 *aptrap_lapic=MmioMap(0xFEE00000,0x1000);
I64 aptrap_vecs[6]={0,6,11,12,13,14};

U8 *ApTrapStub(I64 vec,Bool err)
{//Machine code. Interrupt gate: interrupts are off on entry. Never returns.
  U8 *c=MAlloc(96,Fs->code_heap),*p=c;
  I64 ro=0,so=24;
  if (err) {
    ro=8;
    so=32;
  }
  *p++=0x48; *p++=0xBF; *p(I64 *)=aptrap; p+=8;		//MOV RDI,aptrap
  *p++=0xB8; *p(U32 *)=1; p+=4;				//MOV EAX,1
  *p++=0xF0; *p++=0x48; *p++=0x0F; *p++=0xC1; *p++=0x07;	//LOCK XADD [RDI],RAX
  *p++=0x48; *p++=0x85; *p++=0xC0;			//TEST RAX,RAX
  *p++=0x75; *p++=53;					//JNZ halt: only the first is kept
  *p++=0x48; *p++=0x8B; *p++=0x44; *p++=0x24; *p++=ro;	//MOV RAX,[RSP+ro]  RIP
  *p++=0x48; *p++=0x89; *p++=0x47; *p++=0x08;		//MOV [RDI+8],RAX
  *p++=0x48; *p++=0x8B; *p++=0x04; *p++=0x24;		//MOV RAX,[RSP]     error code
  *p++=0x48; *p++=0x89; *p++=0x47; *p++=0x10;		//MOV [RDI+16],RAX
  *p++=0x48; *p++=0x8B; *p++=0x44; *p++=0x24; *p++=so;	//MOV RAX,[RSP+so]  RSP
  *p++=0x48; *p++=0x89; *p++=0x47; *p++=0x18;		//MOV [RDI+24],RAX
  *p++=0xC6; *p++=0x47; *p++=0x20; *p++=vec;		//MOV U8 [RDI+32],vec
  *p++=0x0F; *p++=0x20; *p++=0xD0;			//MOV RAX,CR2
  *p++=0x48; *p++=0x89; *p++=0x47; *p++=0x28;		//MOV [RDI+40],RAX
  *p++=0x48; *p++=0xB8; *p(I64 *)=aptrap_lapic+0x20; p+=8;	//MOV RAX,LAPIC ID register
  *p++=0x8B; *p++=0x00;					//MOV EAX,[RAX]
  *p++=0x48; *p++=0x89; *p++=0x47; *p++=0x30;		//MOV [RDI+48],RAX
  *p++=0xFA; *p++=0xF4; *p++=0xEB; *p++=0xFD;		//halt: CLI; HLT; JMP back to HLT
  return c;
}

public U0 ApTrapOn()
{
  I64 i,v;
  MemSet(aptrap,0,64);
  for (i=0;i<6;i++) {
    v=aptrap_vecs[i];
    aptrap_old[v]=IntEntrySet(v,ApTrapStub(v,v>=10));
  }
}

public U0 ApTrapOff()
{
  I64 i;
  for (i=0;i<6;i++)
    IntEntrySet(aptrap_vecs[i],aptrap_old[aptrap_vecs[i]]);
}

public U0 ApTrapRep()
{
  "faults %d", aptrap[0];
  if (aptrap[0])
    ": vector %d on APIC %d at RIP %X (%P), error %X, RSP %X, CR2 %X",
	  aptrap[4]&0xFF,aptrap[6]>>24,aptrap[1],aptrap[1],aptrap[2],aptrap[3],aptrap[5];
  "\n";
}
